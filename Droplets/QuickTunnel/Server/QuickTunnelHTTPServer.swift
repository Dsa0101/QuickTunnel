import Foundation
import Network

public enum QuickTunnelServerError: Error, LocalizedError, Sendable {
    case listenerCreationFailed(String)
    case listenerFailed(String)
    case portUnavailable

    public var errorDescription: String? {
        switch self {
        case .listenerCreationFailed(let reason):
            return "Could not start HTTP server: \(reason)"
        case .listenerFailed(let reason):
            return "Network server error: \(reason)"
        case .portUnavailable:
            return "No available local port or local network access was denied."
        }
    }
}

public struct ServerConnectionMetrics: Sendable, Equatable {
    public let activeConnections: Int
    public let totalClientsServed: Int
    public let uniqueClients: Int
    public let totalBytesSent: UInt64
}

public final class QuickTunnelHTTPServer: @unchecked Sendable {
    private var payload: PreparedPayload
    private let approvalGate: ApprovalGate
    private let queue = DispatchQueue(label: "app.getdroppy.droplet.quick-tunnel.http", qos: .userInitiated)
    private let onMetricsChanged: @Sendable (ServerConnectionMetrics) -> Void
    private let onRuntimeError: @Sendable (String) -> Void
    private let onFileReceived: @Sendable (String) -> Void

    private var listener: NWListener?
    private var activeConnections = Set<ObjectIdentifier>()
    private var liveConnections: [ObjectIdentifier: NWConnection] = [:]
    private var totalClientsServed: Int = 0
    private var uniqueClientIPs = Set<String>()
    private var totalBytesSent: UInt64 = 0
    private var isStopped = false

    private static let streamChunkSize = 256 * 1024

    public init(
        payload: PreparedPayload,
        approvalGate: ApprovalGate,
        onMetricsChanged: @escaping @Sendable (ServerConnectionMetrics) -> Void,
        onRuntimeError: @escaping @Sendable (String) -> Void,
        onFileReceived: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        self.payload = payload
        self.approvalGate = approvalGate
        self.onMetricsChanged = onMetricsChanged
        self.onRuntimeError = onRuntimeError
        self.onFileReceived = onFileReceived
    }

    public func start(preferredPort: UInt16? = nil) async throws -> UInt16 {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [weak self] in
                guard let self else {
                    continuation.resume(throwing: QuickTunnelServerError.portUnavailable)
                    return
                }

                let parameters = NWParameters.tcp
                parameters.allowLocalEndpointReuse = true

                let listener: NWListener
                do {
                    if let preferredPort, preferredPort > 0, let nwPort = NWEndpoint.Port(rawValue: preferredPort) {
                        listener = try NWListener(using: parameters, on: nwPort)
                    } else {
                        listener = try NWListener(using: parameters, on: .any)
                    }
                } catch {
                    do {
                        listener = try NWListener(using: parameters, on: .any)
                    } catch {
                        continuation.resume(throwing: QuickTunnelServerError.listenerCreationFailed(error.localizedDescription))
                        return
                    }
                }

                final class StartupGate: @unchecked Sendable {
                    private var resumed = false
                    private let continuation: CheckedContinuation<UInt16, Error>

                    init(_ continuation: CheckedContinuation<UInt16, Error>) {
                        self.continuation = continuation
                    }

                    var hasResumed: Bool { resumed }

                    func resume(_ result: Result<UInt16, Error>) {
                        guard !resumed else { return }
                        resumed = true
                        continuation.resume(with: result)
                    }
                }

                let gate = StartupGate(continuation)

                listener.stateUpdateHandler = { [weak self] state in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        if let boundPort = listener.port?.rawValue, boundPort > 0 {
                            gate.resume(.success(boundPort))
                        } else {
                            gate.resume(.failure(QuickTunnelServerError.portUnavailable))
                        }
                    case .failed(let error):
                        let friendly = Self.describeNetworkError(error)
                        if !gate.hasResumed {
                            gate.resume(.failure(QuickTunnelServerError.listenerFailed(friendly)))
                        } else if !self.isStopped {
                            self.notifyRuntimeError(friendly)
                        }
                        self.teardownLocked()
                    case .cancelled:
                        gate.resume(.failure(QuickTunnelServerError.portUnavailable))
                    default:
                        break
                    }
                }

                listener.newConnectionHandler = { [weak self] connection in
                    self?.acceptConnectionLocked(connection)
                }

                self.listener = listener
                listener.start(queue: self.queue)
            }
        }
    }

    public func updatePayload(_ newPayload: PreparedPayload) {
        queue.sync {
            self.payload = newPayload
        }
    }

    public func stop() {
        queue.sync {
            teardownLocked()
        }
    }

    private func teardownLocked() {
        guard !isStopped else { return }
        isStopped = true

        listener?.stateUpdateHandler = nil
        listener?.newConnectionHandler = nil
        listener?.cancel()
        listener = nil

        for (_, connection) in liveConnections {
            connection.stateUpdateHandler = nil
            connection.cancel()
        }
        liveConnections.removeAll()
        activeConnections.removeAll()
        emitMetricsLocked()
    }

    private func emitMetricsLocked() {
        let snapshot = ServerConnectionMetrics(
            activeConnections: activeConnections.count,
            totalClientsServed: totalClientsServed,
            uniqueClients: uniqueClientIPs.count,
            totalBytesSent: totalBytesSent
        )
        let callback = onMetricsChanged
        DispatchQueue.main.async {
            callback(snapshot)
        }
    }

    private func notifyRuntimeError(_ message: String) {
        let callback = onRuntimeError
        DispatchQueue.main.async {
            callback(message)
        }
    }

    private func notifyFileReceived(_ fileName: String) {
        let callback = onFileReceived
        DispatchQueue.main.async {
            callback(fileName)
        }
    }

    private func acceptConnectionLocked(_ connection: NWConnection) {
        guard !isStopped else {
            connection.cancel()
            return
        }

        let connID = ObjectIdentifier(connection)
        liveConnections[connID] = connection

        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                if !self.isStopped, self.activeConnections.insert(connID).inserted {
                    self.emitMetricsLocked()
                }
            case .failed, .cancelled:
                self.removeConnectionLocked(connID)
            default:
                break
            }
        }

        connection.start(queue: queue)
        receiveHTTPRequestLocked(connID: connID, connection: connection, accumulated: Data())
    }

    private func removeConnectionLocked(_ connID: ObjectIdentifier) {
        let removedActive = activeConnections.remove(connID) != nil
        if let connection = liveConnections.removeValue(forKey: connID) {
            connection.stateUpdateHandler = nil
            connection.cancel()
        }
        if removedActive {
            emitMetricsLocked()
        }
    }

    private func receiveHTTPRequestLocked(connID: ObjectIdentifier, connection: NWConnection, accumulated: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }

            if error != nil {
                self.removeConnectionLocked(connID)
                return
            }

            var buffer = accumulated
            if let data {
                buffer.append(data)
            }

            let headerDelimiter = Data("\r\n\r\n".utf8)
            if buffer.range(of: headerDelimiter) != nil || isComplete || buffer.count > 32 * 1024 {
                self.handleHTTPRequestLocked(connID: connID, connection: connection, requestData: buffer)
            } else {
                self.receiveHTTPRequestLocked(connID: connID, connection: connection, accumulated: buffer)
            }
        }
    }

    private func handleHTTPRequestLocked(connID: ObjectIdentifier, connection: NWConnection, requestData: Data) {
        let headerDelimiter = Data("\r\n\r\n".utf8)
        let headerData: Data
        let initialBodyData: Data
        if let range = requestData.range(of: headerDelimiter) {
            headerData = requestData.subdata(in: 0..<range.lowerBound)
            initialBodyData = requestData.subdata(in: range.upperBound..<requestData.count)
        } else {
            headerData = requestData
            initialBodyData = Data()
        }

        guard let rawRequest = String(data: headerData, encoding: .utf8),
              let requestLine = rawRequest.split(separator: "\r\n", maxSplits: 1).first else {
            sendSimpleResponseLocked(connID: connID, connection: connection, status: "400 Bad Request", body: "Bad Request")
            return
        }

        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else {
            sendSimpleResponseLocked(connID: connID, connection: connection, status: "400 Bad Request", body: "Bad Request")
            return
        }

        let method = String(parts[0]).uppercased()
        let rawPath = String(parts[1])

        if Self.isIgnoredMetadataPath(rawPath) {
            sendSimpleResponseLocked(connID: connID, connection: connection, status: "404 Not Found", body: "Not Found")
            return
        }

        let pathOnly = rawPath.split(separator: "?", maxSplits: 1).first.map(String.init) ?? "/"
        let queryToken = Self.extractQueryParameter(named: "token", from: rawPath)
        let cookieToken = Self.extractCookie(named: "qt_token", from: extractHeader(named: "cookie", from: rawRequest))
        let requestToken = queryToken ?? cookieToken
        let clientIP = Self.extractRemoteIP(from: connection)
        let userAgent = extractHeader(named: "user-agent", from: rawRequest)

        if method == "POST", pathOnly == "/upload" {
            if approvalGate.isEnabled,
               approvalGate.decision(for: requestToken, clientIP: clientIP, userAgent: userAgent) != .approved {
                sendJSONResponseLocked(
                    connID: connID,
                    connection: connection,
                    status: "401 Unauthorized",
                    json: "{\"ok\":false,\"error\":\"Unauthorized\"}"
                )
                return
            }
            handleUploadRequestLocked(
                connID: connID,
                connection: connection,
                rawPath: rawPath,
                rawRequest: rawRequest,
                initialBodyData: initialBodyData
            )
            return
        }

        guard method == "GET" || method == "HEAD" else {
            sendSimpleResponseLocked(connID: connID, connection: connection, status: "405 Method Not Allowed", body: "Method Not Allowed")
            return
        }

        if pathOnly == "/api/status" {
            let statusValue: String
            if !approvalGate.isEnabled {
                statusValue = "approved"
            } else {
                statusValue = approvalGate.decision(for: requestToken, clientIP: clientIP, userAgent: userAgent)?.rawValue ?? "pending"
            }
            sendJSONResponseLocked(connID: connID, connection: connection, json: "{\"status\":\"\(statusValue)\"}")
            return
        }

        var authCookieHeader: String? = nil
        if approvalGate.isEnabled {
            switch approvalGate.decision(for: requestToken, clientIP: clientIP, userAgent: userAgent) {
            case .approved:
                if let token = requestToken, !token.isEmpty {
                    authCookieHeader = "Set-Cookie: qt_token=\(token); Path=/; HttpOnly; SameSite=Lax"
                }
            case .denied:
                let html = ApprovalPortalHTML.renderDeniedPage(fileName: payload.downloadFileName)
                sendHTMLResponseLocked(
                    connID: connID,
                    connection: connection,
                    status: "403 Forbidden",
                    html: html,
                    extraHeaders: []
                )
                return
            case .pending, .none:
                let pending = approvalGate.createOrReusePendingRequest(
                    existingToken: requestToken,
                    clientIP: clientIP,
                    userAgent: userAgent,
                    fileName: payload.downloadFileName
                )
                let html = ApprovalPortalHTML.renderWaitingPage(
                    token: pending.id,
                    code: pending.code,
                    fileName: payload.downloadFileName,
                    formattedSize: payload.formattedSize,
                    mode: payload.mode
                )
                sendHTMLResponseLocked(
                    connID: connID,
                    connection: connection,
                    status: "200 OK",
                    html: html,
                    extraHeaders: ["Set-Cookie: qt_token=\(pending.id); Path=/; HttpOnly; SameSite=Lax"]
                )
                return
            }
        } else {
            approvalGate.recordOpenAccessDeviceIfNeeded(clientIP: clientIP, userAgent: userAgent)
        }

        if !isStopped, activeConnections.insert(connID).inserted {
            emitMetricsLocked()
        }

        switch payload.mode {
        case .file:
            guard FileManager.default.fileExists(atPath: payload.fileURL.path),
                  FileManager.default.isReadableFile(atPath: payload.fileURL.path) else {
                sendSimpleResponseLocked(connID: connID, connection: connection, status: "404 Not Found", body: "File missing or unreadable")
                notifyRuntimeError("File missing")
                return
            }

            if pathOnly == "/" || pathOnly.isEmpty {
                if method == "GET" {
                    recordValidVisitLocked(clientIP: clientIP)
                }
                let html = ApprovalPortalHTML.renderDownloadPage(payload: payload, token: requestToken)
                sendHTMLResponseLocked(
                    connID: connID,
                    connection: connection,
                    status: "200 OK",
                    html: html,
                    extraHeaders: authCookieHeader.map { [$0] } ?? []
                )
                return
            }

            if method == "GET" {
                recordValidVisitLocked(clientIP: clientIP)
            }
            let mime = payload.mimeType.isEmpty ? "application/octet-stream" : payload.mimeType
            serveFileLocked(
                connID: connID,
                connection: connection,
                method: method,
                rawRequest: rawRequest,
                fileURL: payload.fileURL,
                mimeType: mime,
                dispositionHeader: makeAttachmentDisposition(fileName: payload.downloadFileName),
                extraHeaders: authCookieHeader.map { [$0] } ?? [],
                triggersRuntimeErrorOnMissing: true
            )

        case .web:
            guard FileManager.default.fileExists(atPath: payload.fileURL.path) else {
                sendSimpleResponseLocked(connID: connID, connection: connection, status: "404 Not Found", body: "Web root missing")
                notifyRuntimeError("File missing")
                return
            }

            if !payload.isDirectoryRoot, let mediaKind = MediaPreviewKind.detect(for: payload.fileURL) {
                if pathOnly == "/" || pathOnly.isEmpty {
                    if method == "GET" {
                        recordValidVisitLocked(clientIP: clientIP)
                    }
                    let html = ApprovalPortalHTML.renderMediaPreviewPage(
                        payload: payload,
                        mediaKind: mediaKind,
                        token: requestToken
                    )
                    sendHTMLResponseLocked(
                        connID: connID,
                        connection: connection,
                        status: "200 OK",
                        html: html,
                        extraHeaders: authCookieHeader.map { [$0] } ?? []
                    )
                    return
                } else if pathOnly == "/download" {
                    let mime = payload.mimeType.isEmpty ? "application/octet-stream" : payload.mimeType
                    serveFileLocked(
                        connID: connID,
                        connection: connection,
                        method: method,
                        rawRequest: rawRequest,
                        fileURL: payload.fileURL,
                        mimeType: mime,
                        dispositionHeader: makeAttachmentDisposition(fileName: payload.downloadFileName),
                        extraHeaders: authCookieHeader.map { [$0] } ?? [],
                        triggersRuntimeErrorOnMissing: false
                    )
                    return
                } else if pathOnly == "/raw" || pathOnly == "/\(payload.entryFileName)" {
                    let mime = PayloadPackager.resolveMimeType(for: payload.fileURL)
                    serveFileLocked(
                        connID: connID,
                        connection: connection,
                        method: method,
                        rawRequest: rawRequest,
                        fileURL: payload.fileURL,
                        mimeType: mime,
                        dispositionHeader: "Content-Disposition: inline",
                        extraHeaders: authCookieHeader.map { [$0] } ?? [],
                        triggersRuntimeErrorOnMissing: false
                    )
                    return
                }
            }

            guard let resolved = payload.resolveWebFile(for: rawPath) else {
                sendSimpleResponseLocked(connID: connID, connection: connection, status: "404 Not Found", body: "404 Not Found")
                return
            }
            if method == "GET", resolved.isMainDocument {
                recordValidVisitLocked(clientIP: clientIP)
            }
            serveFileLocked(
                connID: connID,
                connection: connection,
                method: method,
                rawRequest: rawRequest,
                fileURL: resolved.url,
                mimeType: resolved.mimeType,
                dispositionHeader: "Content-Disposition: inline",
                extraHeaders: authCookieHeader.map { [$0] } ?? [],
                triggersRuntimeErrorOnMissing: false
            )
        }
    }

    private func handleUploadRequestLocked(
        connID: ObjectIdentifier,
        connection: NWConnection,
        rawPath: String,
        rawRequest: String,
        initialBodyData: Data
    ) {
        guard let lengthHeader = extractHeader(named: "content-length", from: rawRequest),
              let contentLength = UInt64(lengthHeader) else {
            sendJSONResponseLocked(
                connID: connID,
                connection: connection,
                status: "411 Length Required",
                json: "{\"ok\":false,\"error\":\"Content-Length required\"}"
            )
            return
        }

        let headerFileName = extractHeader(named: "x-file-name", from: rawRequest)
            .map { $0.removingPercentEncoding ?? $0 }
        let queryFileName = Self.extractQueryParameter(named: "filename", from: rawPath)
        let rawFileName = (headerFileName?.isEmpty == false ? headerFileName : nil)
            ?? (queryFileName?.isEmpty == false ? queryFileName : nil)
            ?? "Upload_\(Int(Date().timeIntervalSince1970))"

        let sanitizedName = Self.sanitizeUploadFileName(rawFileName)

        let destinationURL: URL
        let fileHandle: FileHandle
        do {
            let downloadsFolder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
            try FileManager.default.createDirectory(at: downloadsFolder, withIntermediateDirectories: true)
            destinationURL = Self.uniqueDestinationURL(in: downloadsFolder, fileName: sanitizedName)
            guard FileManager.default.createFile(atPath: destinationURL.path, contents: nil) else {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))
            }
            fileHandle = try FileHandle(forWritingTo: destinationURL)
        } catch {
            sendJSONResponseLocked(
                connID: connID,
                connection: connection,
                status: "500 Internal Server Error",
                json: "{\"ok\":false,\"error\":\"Could not create file in Downloads\"}"
            )
            return
        }

        var remaining = contentLength
        if !initialBodyData.isEmpty && remaining > 0 {
            let toWriteCount = Int(min(UInt64(initialBodyData.count), remaining))
            let slice = initialBodyData.prefix(toWriteCount)
            do {
                try fileHandle.write(contentsOf: slice)
                remaining -= UInt64(slice.count)
            } catch {
                try? fileHandle.close()
                try? FileManager.default.removeItem(at: destinationURL)
                sendJSONResponseLocked(
                    connID: connID,
                    connection: connection,
                    status: "500 Internal Server Error",
                    json: "{\"ok\":false,\"error\":\"Write failed\"}"
                )
                return
            }
        }

        if remaining == 0 {
            try? fileHandle.close()
            let savedName = destinationURL.lastPathComponent
            notifyFileReceived(savedName)
            sendJSONResponseLocked(
                connID: connID,
                connection: connection,
                status: "200 OK",
                json: "{\"ok\":true,\"filename\":\"\(Self.escapeJSON(savedName))\"}"
            )
            return
        }

        let remainingAfterInitial = remaining

        let expectsContinue = extractHeader(named: "expect", from: rawRequest)?.lowercased().contains("100-continue") == true
        if expectsContinue {
            connection.send(content: Data("HTTP/1.1 100 Continue\r\n\r\n".utf8), completion: .contentProcessed { [weak self] error in
                guard let self else {
                    try? fileHandle.close()
                    return
                }
                if error != nil {
                    try? fileHandle.close()
                    try? FileManager.default.removeItem(at: destinationURL)
                    self.removeConnectionLocked(connID)
                    return
                }
                self.receiveUploadBodyLocked(
                    connID: connID,
                    connection: connection,
                    fileHandle: fileHandle,
                    destinationURL: destinationURL,
                    remainingBytes: remainingAfterInitial
                )
            })
        } else {
            receiveUploadBodyLocked(
                connID: connID,
                connection: connection,
                fileHandle: fileHandle,
                destinationURL: destinationURL,
                remainingBytes: remainingAfterInitial
            )
        }
    }

    private func receiveUploadBodyLocked(
        connID: ObjectIdentifier,
        connection: NWConnection,
        fileHandle: FileHandle,
        destinationURL: URL,
        remainingBytes: UInt64
    ) {
        let maxRead = Int(min(UInt64(Self.streamChunkSize), remainingBytes))
        connection.receive(minimumIncompleteLength: 1, maximumLength: maxRead) { [weak self] data, _, isComplete, error in
            guard let self else {
                try? fileHandle.close()
                return
            }

            if error != nil || self.isStopped {
                try? fileHandle.close()
                try? FileManager.default.removeItem(at: destinationURL)
                self.removeConnectionLocked(connID)
                return
            }

            var nextRemaining = remainingBytes
            if let data, !data.isEmpty {
                let toWriteCount = Int(min(UInt64(data.count), nextRemaining))
                let slice = data.prefix(toWriteCount)
                do {
                    try fileHandle.write(contentsOf: slice)
                    nextRemaining -= UInt64(slice.count)
                } catch {
                    try? fileHandle.close()
                    try? FileManager.default.removeItem(at: destinationURL)
                    self.sendJSONResponseLocked(
                        connID: connID,
                        connection: connection,
                        status: "500 Internal Server Error",
                        json: "{\"ok\":false,\"error\":\"Write failed\"}"
                    )
                    return
                }
            }

            if nextRemaining == 0 || isComplete {
                try? fileHandle.close()
                if nextRemaining == 0 {
                    let savedName = destinationURL.lastPathComponent
                    self.notifyFileReceived(savedName)
                    self.sendJSONResponseLocked(
                        connID: connID,
                        connection: connection,
                        status: "200 OK",
                        json: "{\"ok\":true,\"filename\":\"\(Self.escapeJSON(savedName))\"}"
                    )
                } else {
                    try? FileManager.default.removeItem(at: destinationURL)
                    self.removeConnectionLocked(connID)
                }
            } else {
                self.receiveUploadBodyLocked(
                    connID: connID,
                    connection: connection,
                    fileHandle: fileHandle,
                    destinationURL: destinationURL,
                    remainingBytes: nextRemaining
                )
            }
        }
    }

    private static func sanitizeUploadFileName(_ raw: String) -> String {
        let base = URL(fileURLWithPath: raw).lastPathComponent
        let cleaned = base
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "\0", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty || cleaned == "." || cleaned == ".." {
            return "Upload_\(Int(Date().timeIntervalSince1970))"
        }
        return cleaned
    }

    private static func uniqueDestinationURL(in folder: URL, fileName: String) -> URL {
        let fm = FileManager.default
        let initial = folder.appendingPathComponent(fileName)
        if !fm.fileExists(atPath: initial.path) {
            return initial
        }
        let nsName = fileName as NSString
        let ext = nsName.pathExtension
        let stem = nsName.deletingPathExtension
        var index = 1
        while true {
            let candidateName = ext.isEmpty ? "\(stem) (\(index))" : "\(stem) (\(index)).\(ext)"
            let candidate = folder.appendingPathComponent(candidateName)
            if !fm.fileExists(atPath: candidate.path) {
                return candidate
            }
            index += 1
        }
    }

    private func recordValidVisitLocked(clientIP: String?) {
        totalClientsServed += 1
        if let clientIP, !clientIP.isEmpty {
            uniqueClientIPs.insert(clientIP)
        }
        emitMetricsLocked()
    }

    private func makeAttachmentDisposition(fileName: String) -> String {
        let cleanASCII = fileName
            .replacingOccurrences(of: "\"", with: "_")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
        return "Content-Disposition: attachment; filename=\"\(cleanASCII)\""
    }

    private func serveFileLocked(
        connID: ObjectIdentifier,
        connection: NWConnection,
        method: String,
        rawRequest: String,
        fileURL: URL,
        mimeType: String,
        dispositionHeader: String,
        extraHeaders: [String] = [],
        triggersRuntimeErrorOnMissing: Bool
    ) {
        let totalLength: UInt64
        do {
            let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
            totalLength = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        } catch {
            sendSimpleResponseLocked(connID: connID, connection: connection, status: "404 Not Found", body: "File not found")
            if triggersRuntimeErrorOnMissing {
                notifyRuntimeError("Server error")
            }
            return
        }

        let rangeHeader = extractHeader(named: "range", from: rawRequest)
        let byteRange = parseByteRange(header: rangeHeader, totalLength: totalLength)

        let startOffset = byteRange?.lowerBound ?? 0
        let endOffset = byteRange?.upperBound ?? (totalLength > 0 ? totalLength - 1 : 0)
        let contentLength: UInt64 = totalLength > 0 ? (endOffset - startOffset + 1) : 0
        let isPartial = byteRange != nil

        var headers: [String] = [
            isPartial ? "HTTP/1.1 206 Partial Content" : "HTTP/1.1 200 OK",
            "Content-Type: \(mimeType)",
            "Content-Length: \(contentLength)",
            dispositionHeader,
            "Accept-Ranges: bytes",
            "Cache-Control: no-store",
            "Connection: close",
            "Server: QuickTunnel/1.0"
        ]
        if isPartial, totalLength > 0 {
            headers.append("Content-Range: bytes \(startOffset)-\(endOffset)/\(totalLength)")
        }
        headers.append(contentsOf: extraHeaders)

        let headerData = Data((headers.joined(separator: "\r\n") + "\r\n\r\n").utf8)

        if method == "HEAD" || contentLength == 0 {
            connection.send(content: headerData, isComplete: true, completion: .contentProcessed { [weak self] _ in
                self?.removeConnectionLocked(connID)
            })
            return
        }

        let fileHandle: FileHandle
        do {
            fileHandle = try FileHandle(forReadingFrom: fileURL)
            try fileHandle.seek(toOffset: startOffset)
        } catch {
            sendSimpleResponseLocked(connID: connID, connection: connection, status: "500 Internal Server Error", body: "Unable to read file")
            if triggersRuntimeErrorOnMissing {
                notifyRuntimeError("Server error")
            }
            return
        }

        connection.send(content: headerData, completion: .contentProcessed { [weak self] error in
            guard let self else {
                try? fileHandle.close()
                return
            }
            if error != nil {
                try? fileHandle.close()
                self.removeConnectionLocked(connID)
                return
            }
            self.streamNextChunkLocked(
                connID: connID,
                connection: connection,
                fileHandle: fileHandle,
                remainingBytes: contentLength
            )
        })
    }

    private func streamNextChunkLocked(
        connID: ObjectIdentifier,
        connection: NWConnection,
        fileHandle: FileHandle,
        remainingBytes: UInt64
    ) {
        guard !isStopped, liveConnections[connID] != nil else {
            try? fileHandle.close()
            return
        }

        guard remainingBytes > 0 else {
            try? fileHandle.close()
            removeConnectionLocked(connID)
            return
        }

        let bytesToRead = Int(min(UInt64(Self.streamChunkSize), remainingBytes))
        let chunk: Data?
        do {
            chunk = try fileHandle.read(upToCount: bytesToRead)
        } catch {
            try? fileHandle.close()
            removeConnectionLocked(connID)
            notifyRuntimeError("Server error")
            return
        }

        guard let chunk, !chunk.isEmpty else {
            try? fileHandle.close()
            removeConnectionLocked(connID)
            return
        }

        let sentCount = UInt64(chunk.count)
        let nextRemaining = remainingBytes - sentCount
        let isFinalChunk = nextRemaining == 0

        connection.send(
            content: chunk,
            isComplete: isFinalChunk,
            completion: .contentProcessed { [weak self] error in
                guard let self else {
                    try? fileHandle.close()
                    return
                }
                if error != nil {
                    try? fileHandle.close()
                    self.removeConnectionLocked(connID)
                    return
                }
                self.totalBytesSent += sentCount
                self.emitMetricsLocked()
                self.streamNextChunkLocked(
                    connID: connID,
                    connection: connection,
                    fileHandle: fileHandle,
                    remainingBytes: nextRemaining
                )
            }
        )
    }

    private func sendSimpleResponseLocked(connID: ObjectIdentifier, connection: NWConnection, status: String, body: String) {
        let bodyData = Data(body.utf8)
        let response = "HTTP/1.1 \(status)\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(bodyData.count)\r\nConnection: close\r\n\r\n\(body)"
        connection.send(content: Data(response.utf8), isComplete: true, completion: .contentProcessed { [weak self] _ in
            self?.removeConnectionLocked(connID)
        })
    }

    private func sendHTMLResponseLocked(
        connID: ObjectIdentifier,
        connection: NWConnection,
        status: String,
        html: String,
        extraHeaders: [String]
    ) {
        let bodyData = Data(html.utf8)
        var headers = [
            "HTTP/1.1 \(status)",
            "Content-Type: text/html; charset=utf-8",
            "Content-Length: \(bodyData.count)",
            "Cache-Control: no-store",
            "Connection: close",
            "Server: QuickTunnel/1.0"
        ]
        headers.append(contentsOf: extraHeaders)
        var data = Data((headers.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        data.append(bodyData)
        connection.send(content: data, isComplete: true, completion: .contentProcessed { [weak self] _ in
            self?.removeConnectionLocked(connID)
        })
    }

    private func sendJSONResponseLocked(
        connID: ObjectIdentifier,
        connection: NWConnection,
        status: String = "200 OK",
        json: String
    ) {
        let bodyData = Data(json.utf8)
        let response = "HTTP/1.1 \(status)\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: \(bodyData.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n\(json)"
        connection.send(content: Data(response.utf8), isComplete: true, completion: .contentProcessed { [weak self] _ in
            self?.removeConnectionLocked(connID)
        })
    }

    private static func escapeJSON(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
    }

    private static func extractQueryParameter(named name: String, from rawPath: String) -> String? {
        guard let qIndex = rawPath.firstIndex(of: "?") else { return nil }
        let query = rawPath[rawPath.index(after: qIndex)...]
        for pair in query.split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1)
            if kv.count == 2, String(kv[0]) == name {
                return String(kv[1]).removingPercentEncoding ?? String(kv[1])
            }
        }
        return nil
    }

    private static func extractCookie(named name: String, from cookieHeader: String?) -> String? {
        guard let cookieHeader else { return nil }
        for part in cookieHeader.split(separator: ";") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            let kv = trimmed.split(separator: "=", maxSplits: 1)
            if kv.count == 2, String(kv[0]) == name {
                return String(kv[1])
            }
        }
        return nil
    }

    private func extractHeader(named name: String, from rawRequest: String) -> String? {
        let target = name.lowercased()
        for line in rawRequest.split(separator: "\r\n").dropFirst() {
            guard let colonIndex = line.firstIndex(of: ":") else { continue }
            let key = line[..<colonIndex].trimmingCharacters(in: .whitespaces).lowercased()
            if key == target {
                let valueStart = line.index(after: colonIndex)
                return line[valueStart...].trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    private func parseByteRange(header: String?, totalLength: UInt64) -> ClosedRange<UInt64>? {
        guard let header, totalLength > 0, header.lowercased().hasPrefix("bytes=") else {
            return nil
        }
        let spec = header.dropFirst("bytes=".count).split(separator: ",").first ?? ""
        let bounds = spec.split(separator: "-", omittingEmptySubsequences: false)
        guard bounds.count == 2 else { return nil }

        let startStr = String(bounds[0]).trimmingCharacters(in: .whitespaces)
        let endStr = String(bounds[1]).trimmingCharacters(in: .whitespaces)

        if startStr.isEmpty, let suffixLength = UInt64(endStr), suffixLength > 0 {
            let start = totalLength > suffixLength ? totalLength - suffixLength : 0
            return start...(totalLength - 1)
        }
        guard let start = UInt64(startStr), start < totalLength else { return nil }
        let end: UInt64
        if endStr.isEmpty {
            end = totalLength - 1
        } else if let parsedEnd = UInt64(endStr) {
            end = min(parsedEnd, totalLength - 1)
        } else {
            return nil
        }
        guard start <= end else { return nil }
        return start...end
    }

    private static func isIgnoredMetadataPath(_ rawPath: String) -> Bool {
        let lower = rawPath.split(separator: "?", maxSplits: 1).first.map(String.init)?.lowercased() ?? ""
        return lower == "/favicon.ico"
            || lower == "/robots.txt"
            || lower.hasPrefix("/apple-touch-icon")
            || lower.hasSuffix("/.ds_store")
    }

    private static func extractRemoteIP(from connection: NWConnection) -> String? {
        if case let .hostPort(host, _) = connection.endpoint {
            return "\(host)"
        }
        return nil
    }

    private static func describeNetworkError(_ error: NWError) -> String {
        switch error {
        case .posix(let code):
            switch code {
            case .EADDRINUSE:
                return "Port is already in use by another process."
            case .EACCES, .EPERM:
                return "Local network permission was denied by macOS."
            case .ENETDOWN, .ENETUNREACH:
                return "No active local network connection."
            default:
                return "Network error (\(code.rawValue)): \(error.localizedDescription)"
            }
        default:
            return error.localizedDescription
        }
    }
}
