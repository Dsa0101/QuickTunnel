import Foundation
import UniformTypeIdentifiers

public enum TunnelMode: String, CaseIterable, Sendable, Equatable, Identifiable {
    case file = "file"
    case web = "web"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .file: return "File"
        case .web: return "Web"
        }
    }

    public var systemImage: String {
        switch self {
        case .file: return "doc.zipper"
        case .web: return "globe"
        }
    }
}

public enum PayloadPackagerError: Error, LocalizedError, Sendable {
    case emptySelection
    case fileNotFound(String)
    case unreadableItem(String)
    case compressionFailed(Int32, String)
    case missingWebIndex(String)
    case unsupportedWebFile(String)

    public var errorDescription: String? {
        switch self {
        case .emptySelection:
            return "No files or folders were selected."
        case .fileNotFound(let name):
            return "\"\(name)\" could not be found. It may have been moved or deleted."
        case .unreadableItem(let name):
            return "Permission denied while reading \"\(name)\"."
        case .compressionFailed(let code, let details):
            return details.isEmpty
                ? "Compression failed with ditto (exit code \(code))."
                : "Compression failed with ditto (\(code)): \(details)"
        case .missingWebIndex(let folderName):
            return "\"\(folderName)\" does not contain an index.html file for Web mode."
        case .unsupportedWebFile(let fileName):
            return "\"\(fileName)\" is not an HTML file. Switch to File mode or drop an .html file or web folder."
        }
    }
}

public struct PayloadItemEntry: Sendable, Equatable {
    public let name: String
    public let formattedSize: String
    public let isDirectory: Bool

    public init(name: String, formattedSize: String, isDirectory: Bool) {
        self.name = name
        self.formattedSize = formattedSize
        self.isDirectory = isDirectory
    }
}

public final class PreparedPayload: @unchecked Sendable {
    public let mode: TunnelMode

    public let fileURL: URL

    public let isDirectoryRoot: Bool

    public let entryFileName: String

    public let downloadFileName: String
    public let mimeType: String
    public let byteSize: UInt64
    public let itemCount: Int
    public let isTemporaryArchive: Bool

    public let isFolderSource: Bool

    public let manifestItems: [PayloadItemEntry]

    private let tempDirectoryURL: URL?
    private let securityScopedURLs: [URL]
    private let lock = NSLock()
    private var isCleanedUp = false

    public init(
        mode: TunnelMode,
        fileURL: URL,
        isDirectoryRoot: Bool,
        entryFileName: String,
        downloadFileName: String,
        mimeType: String,
        byteSize: UInt64,
        itemCount: Int,
        isTemporaryArchive: Bool,
        isFolderSource: Bool = false,
        manifestItems: [PayloadItemEntry] = [],
        tempDirectoryURL: URL?,
        securityScopedURLs: [URL]
    ) {
        self.mode = mode
        self.fileURL = fileURL
        self.isDirectoryRoot = isDirectoryRoot
        self.entryFileName = entryFileName
        self.downloadFileName = downloadFileName
        self.mimeType = mimeType
        self.byteSize = byteSize
        self.itemCount = itemCount
        self.isTemporaryArchive = isTemporaryArchive
        self.isFolderSource = isFolderSource
        self.manifestItems = manifestItems
        self.tempDirectoryURL = tempDirectoryURL
        self.securityScopedURLs = securityScopedURLs
    }

    public var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: byteSize), countStyle: .file)
    }

    public func resolveWebFile(for requestPath: String) -> (url: URL, mimeType: String, isMainDocument: Bool)? {
        guard mode == .web else { return nil }

        let rawPathOnly = requestPath.split(separator: "?", maxSplits: 1).first.map(String.init) ?? "/"
        let decodedPath = rawPathOnly.removingPercentEncoding ?? rawPathOnly

        if !isDirectoryRoot {
            if decodedPath == "/" || decodedPath.isEmpty || decodedPath == "/\(entryFileName)" {
                return (fileURL, PayloadPackager.resolveMimeType(for: fileURL), true)
            }
            return nil
        }

        let rootStandard = fileURL.standardizedFileURL
        let rootPathWithSlash = rootStandard.path.hasSuffix("/") ? rootStandard.path : rootStandard.path + "/"

        var relative = decodedPath
        while relative.hasPrefix("/") {
            relative.removeFirst()
        }

        let targetURL: URL
        if relative.isEmpty {
            guard !entryFileName.isEmpty else { return nil }
            targetURL = rootStandard.appendingPathComponent(entryFileName).standardizedFileURL
        } else {
            var candidate = rootStandard.appendingPathComponent(relative).standardizedFileURL
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isDir), isDir.boolValue {
                let nestedIndex = candidate.appendingPathComponent("index.html")
                let nestedHtm = candidate.appendingPathComponent("index.htm")
                if FileManager.default.fileExists(atPath: nestedIndex.path) {
                    candidate = nestedIndex.standardizedFileURL
                } else if FileManager.default.fileExists(atPath: nestedHtm.path) {
                    candidate = nestedHtm.standardizedFileURL
                }
            }
            targetURL = candidate
        }

        guard targetURL.path.hasPrefix(rootPathWithSlash) else {
            return nil
        }

        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: targetURL.path, isDirectory: &isDir),
              !isDir.boolValue,
              FileManager.default.isReadableFile(atPath: targetURL.path) else {
            return nil
        }

        let ext = targetURL.pathExtension.lowercased()
        let isMainDocument = relative.isEmpty || ext == "html" || ext == "htm"
        return (targetURL, PayloadPackager.resolveMimeType(for: targetURL), isMainDocument)
    }

    public func cleanup() {
        lock.lock()
        guard !isCleanedUp else {
            lock.unlock()
            return
        }
        isCleanedUp = true
        lock.unlock()

        for url in securityScopedURLs {
            url.stopAccessingSecurityScopedResource()
        }

        if let tempDirectoryURL {
            try? FileManager.default.removeItem(at: tempDirectoryURL)
        }
    }

    deinit {
        cleanup()
    }
}

public enum PayloadPackager {

    public static func prepare(urls: [URL], mode: TunnelMode) async throws -> PreparedPayload {
        let uniqueURLs = deduplicate(urls)
        guard !uniqueURLs.isEmpty else {
            throw PayloadPackagerError.emptySelection
        }

        return try await Task.detached(priority: .userInitiated) {
            var accessedURLs: [URL] = []
            for url in uniqueURLs {
                if url.startAccessingSecurityScopedResource() {
                    accessedURLs.append(url)
                }
            }

            do {
                switch mode {
                case .file:
                    return try prepareFileMode(uniqueURLs: uniqueURLs, accessedURLs: &accessedURLs)
                case .web:
                    return try prepareWebMode(uniqueURLs: uniqueURLs, accessedURLs: &accessedURLs)
                }
            } catch {
                for url in accessedURLs {
                    url.stopAccessingSecurityScopedResource()
                }
                throw error
            }
        }.value
    }

    private static func prepareFileMode(
        uniqueURLs: [URL],
        accessedURLs: inout [URL]
    ) throws -> PreparedPayload {
        let fm = FileManager.default

        if uniqueURLs.count == 1, let singleURL = uniqueURLs.first {
            var isDirFlag: ObjCBool = false
            guard fm.fileExists(atPath: singleURL.path, isDirectory: &isDirFlag) else {
                throw PayloadPackagerError.fileNotFound(singleURL.lastPathComponent)
            }
            let values = try? singleURL.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .fileSizeKey])
            let isDir = isDirFlag.boolValue || (values?.isDirectory ?? false) || (values?.isPackage ?? false)

            if !isDir {
                guard fm.isReadableFile(atPath: singleURL.path) else {
                    throw PayloadPackagerError.unreadableItem(singleURL.lastPathComponent)
                }
                let attrs = try fm.attributesOfItem(atPath: singleURL.path)
                let fileSize = (attrs[.size] as? NSNumber)?.uint64Value ?? UInt64(max(0, values?.fileSize ?? 0))
                let fileName = singleURL.lastPathComponent

                return PreparedPayload(
                    mode: .file,
                    fileURL: singleURL,
                    isDirectoryRoot: false,
                    entryFileName: fileName,
                    downloadFileName: fileName,
                    mimeType: resolveMimeType(for: singleURL),
                    byteSize: fileSize,
                    itemCount: 1,
                    isTemporaryArchive: false,
                    isFolderSource: false,
                    tempDirectoryURL: nil,
                    securityScopedURLs: accessedURLs
                )
            }
        }

        let tempRoot = fm.temporaryDirectory
            .appendingPathComponent("QuickTunnel-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)

        let archiveName: String
        let archiveURL: URL
        var collectedItems: [PayloadItemEntry] = []

        if uniqueURLs.count == 1, let folderURL = uniqueURLs.first {
            guard fm.fileExists(atPath: folderURL.path) else {
                throw PayloadPackagerError.fileNotFound(folderURL.lastPathComponent)
            }
            let baseName = sanitizeFileName(folderURL.deletingPathExtension().lastPathComponent)
            archiveName = "\(baseName.isEmpty ? "Archive" : baseName).zip"
            archiveURL = tempRoot.appendingPathComponent(archiveName)

            collectedItems = listTopLevelEntries(in: folderURL)
            try runDittoArchive(source: folderURL, destinationZip: archiveURL)
        } else {
            let bundleFolderName = "QuickTunnel_\(uniqueURLs.count)_Items"
            let stagingDir = tempRoot.appendingPathComponent(bundleFolderName, isDirectory: true)
            try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)

            for (index, itemURL) in uniqueURLs.enumerated() {
                guard fm.fileExists(atPath: itemURL.path) else {
                    throw PayloadPackagerError.fileNotFound(itemURL.lastPathComponent)
                }
                var isItemDir: ObjCBool = false
                fm.fileExists(atPath: itemURL.path, isDirectory: &isItemDir)
                let itemBytes: UInt64 = isItemDir.boolValue
                    ? directoryByteSize(at: itemURL)
                    : ((try? fm.attributesOfItem(atPath: itemURL.path)[.size] as? NSNumber)?.uint64Value ?? 0)
                collectedItems.append(
                    PayloadItemEntry(
                        name: itemURL.lastPathComponent,
                        formattedSize: ByteCountFormatter.string(fromByteCount: Int64(clamping: itemBytes), countStyle: .file),
                        isDirectory: isItemDir.boolValue
                    )
                )

                var destURL = stagingDir.appendingPathComponent(itemURL.lastPathComponent)
                if fm.fileExists(atPath: destURL.path) {
                    let stem = itemURL.deletingPathExtension().lastPathComponent
                    let ext = itemURL.pathExtension
                    let dedupName = ext.isEmpty ? "\(stem)_\(index + 1)" : "\(stem)_\(index + 1).\(ext)"
                    destURL = stagingDir.appendingPathComponent(dedupName)
                }
                do {
                    try fm.copyItem(at: itemURL, to: destURL)
                } catch {
                    throw PayloadPackagerError.unreadableItem(itemURL.lastPathComponent)
                }
            }

            archiveName = "\(bundleFolderName).zip"
            archiveURL = tempRoot.appendingPathComponent(archiveName)

            try runDittoArchive(source: stagingDir, destinationZip: archiveURL)
            try? fm.removeItem(at: stagingDir)
        }

        for url in accessedURLs {
            url.stopAccessingSecurityScopedResource()
        }
        accessedURLs.removeAll()

        let attrs = try fm.attributesOfItem(atPath: archiveURL.path)
        let zipSize = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        let isSingleFolderSource = uniqueURLs.count == 1

        return PreparedPayload(
            mode: .file,
            fileURL: archiveURL,
            isDirectoryRoot: false,
            entryFileName: archiveName,
            downloadFileName: archiveName,
            mimeType: "application/zip",
            byteSize: zipSize,
            itemCount: uniqueURLs.count,
            isTemporaryArchive: true,
            isFolderSource: isSingleFolderSource,
            manifestItems: collectedItems,
            tempDirectoryURL: tempRoot,
            securityScopedURLs: []
        )
    }

    private static func prepareWebMode(
        uniqueURLs: [URL],
        accessedURLs: inout [URL]
    ) throws -> PreparedPayload {
        let fm = FileManager.default

        if uniqueURLs.count == 1, let singleURL = uniqueURLs.first {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: singleURL.path, isDirectory: &isDir) else {
                throw PayloadPackagerError.fileNotFound(singleURL.lastPathComponent)
            }

            if isDir.boolValue {
                let entryName: String
                if fm.fileExists(atPath: singleURL.appendingPathComponent("index.html").path) {
                    entryName = "index.html"
                } else if fm.fileExists(atPath: singleURL.appendingPathComponent("index.htm").path) {
                    entryName = "index.htm"
                } else if let firstHTML = try? fm.contentsOfDirectory(atPath: singleURL.path)
                    .sorted()
                    .first(where: { $0.lowercased().hasSuffix(".html") || $0.lowercased().hasSuffix(".htm") }) {
                    entryName = firstHTML
                } else if let firstFile = try? fm.contentsOfDirectory(atPath: singleURL.path)
                    .sorted()
                    .first(where: { !$0.hasPrefix(".") }) {
                    entryName = firstFile
                } else {
                    entryName = ""
                }

                let totalSize = directoryByteSize(at: singleURL)
                let items = listTopLevelEntries(in: singleURL)
                return PreparedPayload(
                    mode: .web,
                    fileURL: singleURL,
                    isDirectoryRoot: true,
                    entryFileName: entryName,
                    downloadFileName: "\(singleURL.lastPathComponent)/",
                    mimeType: "text/html; charset=utf-8",
                    byteSize: totalSize,
                    itemCount: max(1, items.count),
                    isTemporaryArchive: false,
                    isFolderSource: true,
                    manifestItems: items,
                    tempDirectoryURL: nil,
                    securityScopedURLs: accessedURLs
                )
            } else {
                guard fm.isReadableFile(atPath: singleURL.path) else {
                    throw PayloadPackagerError.unreadableItem(singleURL.lastPathComponent)
                }

                if singleURL.pathExtension.lowercased() == "zip" {
                    let tempRoot = fm.temporaryDirectory
                        .appendingPathComponent("QuickTunnel-WebZip-\(UUID().uuidString)", isDirectory: true)
                    try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)

                    do {
                        try runUnzipArchive(sourceZip: singleURL, destinationDir: tempRoot)
                    } catch {
                        try? fm.removeItem(at: tempRoot)
                        throw error
                    }

                    let webRoot = resolveExtractedWebRoot(in: tempRoot)
                    let entryName = findWebEntryFile(in: webRoot)
                    let totalSize = directoryByteSize(at: webRoot)
                    let items = listTopLevelEntries(in: webRoot)

                    for url in accessedURLs {
                        url.stopAccessingSecurityScopedResource()
                    }
                    accessedURLs.removeAll()

                    return PreparedPayload(
                        mode: .web,
                        fileURL: webRoot,
                        isDirectoryRoot: true,
                        entryFileName: entryName,
                        downloadFileName: singleURL.lastPathComponent,
                        mimeType: "text/html; charset=utf-8",
                        byteSize: totalSize,
                        itemCount: max(1, items.count),
                        isTemporaryArchive: true,
                        isFolderSource: false,
                        manifestItems: items,
                        tempDirectoryURL: tempRoot,
                        securityScopedURLs: []
                    )
                }

                let attrs = try fm.attributesOfItem(atPath: singleURL.path)
                let fileSize = (attrs[.size] as? NSNumber)?.uint64Value ?? 0

                return PreparedPayload(
                    mode: .web,
                    fileURL: singleURL,
                    isDirectoryRoot: false,
                    entryFileName: singleURL.lastPathComponent,
                    downloadFileName: singleURL.lastPathComponent,
                    mimeType: resolveMimeType(for: singleURL),
                    byteSize: fileSize,
                    itemCount: 1,
                    isTemporaryArchive: false,
                    isFolderSource: false,
                    tempDirectoryURL: nil,
                    securityScopedURLs: accessedURLs
                )
            }
        }

        let tempRoot = fm.temporaryDirectory
            .appendingPathComponent("QuickTunnel-Web-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)

        var totalBytes: UInt64 = 0
        for itemURL in uniqueURLs {
            guard fm.fileExists(atPath: itemURL.path) else {
                throw PayloadPackagerError.fileNotFound(itemURL.lastPathComponent)
            }
            let destURL = tempRoot.appendingPathComponent(itemURL.lastPathComponent)
            do {
                try fm.copyItem(at: itemURL, to: destURL)
                var isItemDir: ObjCBool = false
                fm.fileExists(atPath: destURL.path, isDirectory: &isItemDir)
                if isItemDir.boolValue {
                    totalBytes += directoryByteSize(at: destURL)
                } else {
                    let attrs = try? fm.attributesOfItem(atPath: destURL.path)
                    totalBytes += (attrs?[.size] as? NSNumber)?.uint64Value ?? 0
                }
            } catch {
                throw PayloadPackagerError.unreadableItem(itemURL.lastPathComponent)
            }
        }

        let entryName: String
        if fm.fileExists(atPath: tempRoot.appendingPathComponent("index.html").path) {
            entryName = "index.html"
        } else if fm.fileExists(atPath: tempRoot.appendingPathComponent("index.htm").path) {
            entryName = "index.htm"
        } else if let firstHTML = try? fm.contentsOfDirectory(atPath: tempRoot.path)
            .sorted()
            .first(where: { $0.lowercased().hasSuffix(".html") || $0.lowercased().hasSuffix(".htm") }) {
            entryName = firstHTML
        } else if let firstFile = try? fm.contentsOfDirectory(atPath: tempRoot.path)
            .sorted()
            .first(where: { !$0.hasPrefix(".") }) {
            entryName = firstFile
        } else {
            entryName = ""
        }

        for url in accessedURLs {
            url.stopAccessingSecurityScopedResource()
        }
        accessedURLs.removeAll()

        return PreparedPayload(
            mode: .web,
            fileURL: tempRoot,
            isDirectoryRoot: true,
            entryFileName: entryName,
            downloadFileName: entryName.isEmpty ? "WebBundle/" : entryName,
            mimeType: "text/html; charset=utf-8",
            byteSize: totalBytes,
            itemCount: uniqueURLs.count,
            isTemporaryArchive: true,
            isFolderSource: true,
            manifestItems: listTopLevelEntries(in: tempRoot),
            tempDirectoryURL: tempRoot,
            securityScopedURLs: []
        )
    }

    private static func runDittoArchive(source: URL, destinationZip: URL) throws {

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = source.deletingLastPathComponent()
        process.arguments = [
            "-r",
            "-q",
            "-X",
            destinationZip.path,
            source.lastPathComponent,
            "-x",
            "*/.DS_Store",
            ".DS_Store",
            "*/__MACOSX/*",
            "__MACOSX/*"
        ]

        let errPipe = Pipe()
        process.standardError = errPipe
        process.standardOutput = Pipe()

        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let errText = String(data: errData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw PayloadPackagerError.compressionFailed(process.terminationStatus, errText)
        }
    }

    private static func runUnzipArchive(sourceZip: URL, destinationDir: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = [
            "-q",
            "-o",
            sourceZip.path,
            "-d",
            destinationDir.path
        ]

        let errPipe = Pipe()
        process.standardError = errPipe
        process.standardOutput = Pipe()

        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0 || process.terminationStatus == 1 else {
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let errText = String(data: errData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw PayloadPackagerError.compressionFailed(process.terminationStatus, errText.isEmpty ? "Unable to extract ZIP archive." : errText)
        }
    }

    private static func resolveExtractedWebRoot(in directory: URL) -> URL {
        let fm = FileManager.default
        var current = directory

        for _ in 0..<3 {
            if fm.fileExists(atPath: current.appendingPathComponent("index.html").path)
                || fm.fileExists(atPath: current.appendingPathComponent("index.htm").path) {
                return current
            }

            guard let contents = try? fm.contentsOfDirectory(
                at: current,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else {
                break
            }

            let visible = contents.filter { $0.lastPathComponent != "__MACOSX" }
            if visible.count == 1,
               let onlyChild = visible.first,
               (try? onlyChild.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                current = onlyChild
            } else {
                break
            }
        }

        return current
    }

    private static func findWebEntryFile(in directory: URL) -> String {
        let fm = FileManager.default
        if fm.fileExists(atPath: directory.appendingPathComponent("index.html").path) {
            return "index.html"
        }
        if fm.fileExists(atPath: directory.appendingPathComponent("index.htm").path) {
            return "index.htm"
        }
        if let firstHTML = try? fm.contentsOfDirectory(atPath: directory.path)
            .sorted()
            .first(where: { $0.lowercased().hasSuffix(".html") || $0.lowercased().hasSuffix(".htm") }) {
            return firstHTML
        }
        if let firstFile = try? fm.contentsOfDirectory(atPath: directory.path)
            .sorted()
            .first(where: { !$0.hasPrefix(".") && $0 != "__MACOSX" }) {
            return firstFile
        }
        return ""
    }

    private static func listTopLevelEntries(in directoryURL: URL) -> [PayloadItemEntry] {
        let fm = FileManager.default
        guard let contents = try? fm.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        return contents
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
            .prefix(25)
            .map { itemURL in
                let values = try? itemURL.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                let isDir = values?.isDirectory ?? false
                let bytes = isDir ? directoryByteSize(at: itemURL) : UInt64(max(0, values?.fileSize ?? 0))
                let sizeStr = ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .file)
                return PayloadItemEntry(name: itemURL.lastPathComponent, formattedSize: sizeStr, isDirectory: isDir)
            }
    }

    private static func directoryByteSize(at url: URL) -> UInt64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }

        var total: UInt64 = 0
        for case let fileURL as URL in enumerator {
            if let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
               values.isRegularFile == true,
               let size = values.fileSize {
                total += UInt64(max(0, size))
            }
        }
        return total
    }

    private static func deduplicate(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        var result: [URL] = []
        for url in urls where url.isFileURL {
            let standardized = url.standardizedFileURL
            if seen.insert(standardized.path).inserted {
                result.append(standardized)
            }
        }
        return result
    }

    public static func resolveMimeType(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "html", "htm": return "text/html; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "js", "mjs": return "application/javascript; charset=utf-8"
        case "json": return "application/json; charset=utf-8"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "ico": return "image/x-icon"
        case "woff2": return "font/woff2"
        case "woff": return "font/woff"
        case "ttf": return "font/ttf"
        case "otf": return "font/otf"
        case "wasm": return "application/wasm"
        case "txt": return "text/plain; charset=utf-8"
        case "xml": return "application/xml; charset=utf-8"
        case "pdf": return "application/pdf"
        case "mp4": return "video/mp4"
        case "mov": return "video/quicktime"
        case "m4v": return "video/x-m4v"
        case "webm": return "video/webm"
        case "mp3": return "audio/mpeg"
        case "m4a": return "audio/mp4"
        case "wav": return "audio/wav"
        case "aac": return "audio/aac"
        case "ogg": return "audio/ogg"
        case "flac": return "audio/flac"
        case "zip": return "application/zip"
        default:
            let ext = url.pathExtension
            if !ext.isEmpty, let utType = UTType(filenameExtension: ext), let mime = utType.preferredMIMEType {
                return mime
            }
            return "application/octet-stream"
        }
    }

    private static func sanitizeFileName(_ raw: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        return raw.components(separatedBy: invalid).joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
