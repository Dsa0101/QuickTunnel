import Foundation

public enum ApprovalDecision: String, Sendable, Equatable {
    case pending
    case approved
    case denied
}

public struct PendingApprovalRequest: Identifiable, Sendable, Equatable {
    public let id: String
    public let code: String
    public let deviceLabel: String
    public let clientKey: String
    public let fileName: String
    public let createdAt: Date

    public init(
        id: String,
        code: String,
        deviceLabel: String,
        clientKey: String = "",
        fileName: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.code = code
        self.deviceLabel = deviceLabel
        self.clientKey = clientKey
        self.fileName = fileName
        self.createdAt = createdAt
    }
}

public struct ApprovedDeviceSession: Identifiable, Sendable, Equatable {
    public let id: String
    public let deviceLabel: String
    public let clientKey: String
    public let connectedAt: Date

    public init(
        id: String,
        deviceLabel: String,
        clientKey: String,
        connectedAt: Date = Date()
    ) {
        self.id = id
        self.deviceLabel = deviceLabel
        self.clientKey = clientKey
        self.connectedAt = connectedAt
    }

    public var formattedTime: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: connectedAt)
    }
}

public enum MediaPreviewKind: Sendable, Equatable {
    case video
    case audio
    case image
    case pdf

    public static func detect(for url: URL) -> MediaPreviewKind? {
        switch url.pathExtension.lowercased() {
        case "mp4", "mov", "webm", "m4v":
            return .video
        case "mp3", "m4a", "wav", "aac", "ogg", "flac":
            return .audio
        case "png", "jpg", "jpeg", "webp", "gif", "svg":
            return .image
        case "pdf":
            return .pdf
        default:
            return nil
        }
    }
}

public final class ApprovalGate: @unchecked Sendable {
    private let lock = NSLock()
    private var _isEnabled: Bool
    private var approvedTokens = Set<String>()
    private var approvedClientKeys = Set<String>()
    private var approvedSessionsByToken: [String: ApprovedDeviceSession] = [:]
    private var deniedTokens = Set<String>()
    private var pendingByToken: [String: PendingApprovalRequest] = [:]

    public var onPendingRequestsChanged: (@Sendable ([PendingApprovalRequest]) -> Void)?
    public var onNewRequest: (@Sendable (PendingApprovalRequest) -> Void)?
    public var onApprovedSessionsChanged: (@Sendable ([ApprovedDeviceSession]) -> Void)?

    public init(isEnabled: Bool = true) {
        self._isEnabled = isEnabled
    }

    public var isEnabled: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _isEnabled
        }
        set {
            lock.lock()
            _isEnabled = newValue
            var cleared = false
            if !newValue && !pendingByToken.isEmpty {
                pendingByToken.removeAll()
                cleared = true
            }
            let callback = onPendingRequestsChanged
            lock.unlock()

            if cleared, let callback {
                DispatchQueue.main.async {
                    callback([])
                }
            }
        }
    }

    public static func clientFingerprint(ip: String?, userAgent: String?) -> String {
        let cleanIP = (ip ?? "unknown").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanUA = (userAgent ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return "\(cleanIP)|\(cleanUA)"
    }

    public func decision(for token: String?, clientIP: String? = nil, userAgent: String? = nil) -> ApprovalDecision? {
        lock.lock()
        defer { lock.unlock() }

        if let token, !token.isEmpty, approvedTokens.contains(token) {
            return .approved
        }
        if clientIP != nil || userAgent != nil {
            let key = Self.clientFingerprint(ip: clientIP, userAgent: userAgent)
            if approvedClientKeys.contains(key) {
                if let token, !token.isEmpty {
                    approvedTokens.insert(token)
                }
                return .approved
            }
        }
        if let token, !token.isEmpty {
            if deniedTokens.contains(token) { return .denied }
            if pendingByToken[token] != nil { return .pending }
        }
        return nil
    }

    public func isApproved(token: String?, clientIP: String? = nil, userAgent: String? = nil) -> Bool {
        decision(for: token, clientIP: clientIP, userAgent: userAgent) == .approved
    }

    public func createOrReusePendingRequest(
        existingToken: String?,
        clientIP: String?,
        userAgent: String?,
        fileName: String
    ) -> PendingApprovalRequest {
        lock.lock()
        if let existingToken, let existing = pendingByToken[existingToken] {
            lock.unlock()
            return existing
        }

        let key = Self.clientFingerprint(ip: clientIP, userAgent: userAgent)
        if let existingForDevice = pendingByToken.values.first(where: { $0.clientKey == key }) {
            lock.unlock()
            return existingForDevice
        }

        let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let code = String(format: "%04d", Int.random(in: 1000...9999))
        let device = Self.parseDeviceLabel(from: userAgent)
        let request = PendingApprovalRequest(
            id: token,
            code: code,
            deviceLabel: device,
            clientKey: key,
            fileName: fileName
        )
        pendingByToken[token] = request

        let sorted = pendingByToken.values.sorted { $0.createdAt < $1.createdAt }
        let listCallback = onPendingRequestsChanged
        let newCallback = onNewRequest
        lock.unlock()

        DispatchQueue.main.async {
            listCallback?(sorted)
            newCallback?(request)
        }
        return request
    }

    public func approve(token: String) {
        lock.lock()
        let approvedRequest = pendingByToken.removeValue(forKey: token)
        deniedTokens.remove(token)
        approvedTokens.insert(token)
        if let req = approvedRequest {
            let key = req.clientKey
            if !key.isEmpty {
                approvedClientKeys.insert(key)
                for (otherToken, pendingReq) in pendingByToken where pendingReq.clientKey == key {
                    pendingByToken.removeValue(forKey: otherToken)
                    approvedTokens.insert(otherToken)
                }
                approvedSessionsByToken = approvedSessionsByToken.filter { $0.value.clientKey != key }
            }
            approvedSessionsByToken[token] = ApprovedDeviceSession(
                id: token,
                deviceLabel: req.deviceLabel,
                clientKey: key,
                connectedAt: Date()
            )
        }
        let sortedPending = pendingByToken.values.sorted { $0.createdAt < $1.createdAt }
        let sortedSessions = approvedSessionsByToken.values.sorted { $0.connectedAt > $1.connectedAt }
        let listCallback = onPendingRequestsChanged
        let sessionsCallback = onApprovedSessionsChanged
        lock.unlock()

        DispatchQueue.main.async {
            listCallback?(sortedPending)
            sessionsCallback?(sortedSessions)
        }
    }

    public func revoke(sessionID: String) {
        lock.lock()
        let removed = approvedSessionsByToken.removeValue(forKey: sessionID)
        approvedTokens.remove(sessionID)
        deniedTokens.remove(sessionID)
        if let key = removed?.clientKey, !key.isEmpty {
            approvedClientKeys.remove(key)
        }
        let sortedSessions = approvedSessionsByToken.values.sorted { $0.connectedAt > $1.connectedAt }
        let sessionsCallback = onApprovedSessionsChanged
        lock.unlock()

        DispatchQueue.main.async {
            sessionsCallback?(sortedSessions)
        }
    }

    public func recordOpenAccessDeviceIfNeeded(clientIP: String?, userAgent: String?) {
        lock.lock()
        guard !_isEnabled else {
            lock.unlock()
            return
        }
        let key = Self.clientFingerprint(ip: clientIP, userAgent: userAgent)
        if approvedSessionsByToken.values.contains(where: { $0.clientKey == key }) {
            lock.unlock()
            return
        }
        let id = "open-\(UUID().uuidString.prefix(8))"
        approvedSessionsByToken[id] = ApprovedDeviceSession(
            id: id,
            deviceLabel: Self.parseDeviceLabel(from: userAgent),
            clientKey: key,
            connectedAt: Date()
        )
        let sortedSessions = approvedSessionsByToken.values.sorted { $0.connectedAt > $1.connectedAt }
        let sessionsCallback = onApprovedSessionsChanged
        lock.unlock()

        DispatchQueue.main.async {
            sessionsCallback?(sortedSessions)
        }
    }

    public func deny(token: String) {
        lock.lock()
        pendingByToken.removeValue(forKey: token)
        approvedTokens.remove(token)
        deniedTokens.insert(token)
        let sorted = pendingByToken.values.sorted { $0.createdAt < $1.createdAt }
        let listCallback = onPendingRequestsChanged
        lock.unlock()

        DispatchQueue.main.async {
            listCallback?(sorted)
        }
    }

    public func reset() {
        lock.lock()
        approvedTokens.removeAll()
        approvedClientKeys.removeAll()
        approvedSessionsByToken.removeAll()
        deniedTokens.removeAll()
        pendingByToken.removeAll()
        let listCallback = onPendingRequestsChanged
        let sessionsCallback = onApprovedSessionsChanged
        lock.unlock()

        DispatchQueue.main.async {
            listCallback?([])
            sessionsCallback?([])
        }
    }

    public static func parseDeviceLabel(from userAgent: String?) -> String {
        guard let ua = userAgent, !ua.isEmpty else { return "Unknown device" }
        let lower = ua.lowercased()

        let device: String
        if lower.contains("iphone") {
            device = "iPhone"
        } else if lower.contains("ipad") {
            device = "iPad"
        } else if lower.contains("android") {
            device = "Android"
        } else if lower.contains("macintosh") || lower.contains("mac os x") {
            device = "Mac"
        } else if lower.contains("windows") {
            device = "Windows"
        } else if lower.contains("linux") {
            device = "Linux"
        } else if lower.contains("curl") {
            return "curl"
        } else {
            device = "Device"
        }

        let browser: String
        if lower.contains("edg/") || lower.contains("edgios") {
            browser = "Edge"
        } else if lower.contains("firefox") || lower.contains("fxios") {
            browser = "Firefox"
        } else if lower.contains("crios") || (lower.contains("chrome") && !lower.contains("edg")) {
            browser = "Chrome"
        } else if lower.contains("safari") {
            browser = "Safari"
        } else {
            return device
        }

        return "\(device) · \(browser)"
    }
}
