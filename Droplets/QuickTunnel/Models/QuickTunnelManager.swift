import AppKit
import Combine
import Darwin
import DroppyKit
import DroppySystemCore
import Foundation
import Observation
import os
import SwiftUI
import UniformTypeIdentifiers

@MainActor
@Observable
public final class QuickTunnelManager {
    private static let logger = Logger(
        subsystem: "app.getdroppy.droplet.quick-tunnel",
        category: "Tunnel"
    )

    public let session: DropletSessionState

    public private(set) var mode: TunnelMode = .file
    public private(set) var payload: PreparedPayload?
    public private(set) var shareURL: URL?
    public private(set) var localInterfaceName: String = "en0"
    public private(set) var qrImage: NSImage?
    public private(set) var errorMessage: String?
    public private(set) var didJustCopyURL: Bool = false
    public private(set) var pendingRequests: [PendingApprovalRequest] = []
    public private(set) var approvedSessions: [ApprovedDeviceSession] = []
    public private(set) var recentReceivedFileName: String?

    public var host: DropletHost? {
        didSet {
            approvalGate.isEnabled = requireApprovalCode
        }
    }

    private let approvalGate = ApprovalGate(isEnabled: true)
    private let notificationService = ApprovalNotificationService()

    private var lastSourceURLs: [URL] = []
    private var server: QuickTunnelHTTPServer?
    private var prepareTask: Task<Void, Never>?
    private var copyResetTask: Task<Void, Never>?
    private var receivedBadgeResetTask: Task<Void, Never>?
    private var activityPublishTimer: Timer?
    private var fileMonitorSource: DispatchSourceFileSystemObject?
    private var monitoredFileDescriptor: Int32 = -1

    public let liveActivitySubject = CurrentValueSubject<LiveActivityState?, Never>(nil)

    public init() {
        self.session = DropletSessionState()
        self.session.onStopRequested = { [weak self] in
            self?.stopTunnel()
        }
        self.session.onOpenWidgetRequested = { [weak self] in
            self?.openExpandedWidgetFromLiveActivity()
        }

        self.approvalGate.onPendingRequestsChanged = { [weak self] requests in
            Task { @MainActor [weak self] in
                guard let self else { return }
                withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                    self.pendingRequests = requests
                    self.session.setPendingApproval(!requests.isEmpty, code: requests.first?.code)
                }
                self.publishLiveActivityIfNeeded()
            }
        }

        self.approvalGate.onNewRequest = { [weak self] request in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.notificationService.postRequestNotification(request)
                self.host?.feedback.play(.tick)
            }
        }

        self.approvalGate.onApprovedSessionsChanged = { [weak self] sessions in
            Task { @MainActor [weak self] in
                guard let self else { return }
                withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                    self.approvedSessions = sessions
                    self.session.updateApprovedDevicesCount(sessions.count)
                }
                self.publishLiveActivityIfNeeded()
            }
        }

        self.notificationService.onNotificationDecision = { [weak self] token, approved in
            if approved {
                self?.approveRequest(token: token)
            } else {
                self?.denyRequest(token: token)
            }
        }
    }

    public func requestNotificationPermissionIfNeeded() {
        notificationService.configureAndRequestPermission()
    }

    public func revokeSession(_ sessionID: String) {
        approvalGate.revoke(sessionID: sessionID)
        host?.feedback.play(.tick)
    }

    private func handleReceivedUpload(fileName: String) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
            recentReceivedFileName = fileName
        }
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        host?.feedback.play(.success)
        Self.logger.info("Received file from client in Downloads: \(fileName, privacy: .public)")
        host?.log.info("Quick Tunnel received file in Downloads: \(fileName)")
        presentTransientHUD(
            id: "quicktunnel.received",
            icon: "arrow.down.circle.fill",
            title: "Saved to Downloads",
            detail: fileName
        )

        receivedBadgeResetTask?.cancel()
        receivedBadgeResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3.0))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                self?.recentReceivedFileName = nil
            }
        }
    }

    public var requireApprovalCode: Bool {
        host?.preferences.value(forKey: "requireApprovalCode", default: true) ?? true
    }

    public func setRequireApprovalCode(_ enabled: Bool) {
        host?.preferences.setValue(enabled, forKey: "requireApprovalCode")
        approvalGate.isEnabled = enabled
        if enabled {
            notificationService.configureAndRequestPermission()
        } else {
            notificationService.cancelAllNotifications()
            withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                pendingRequests = []
            }
            session.setPendingApproval(false)
        }
    }

    public func approveRequest(token: String) {
        approvalGate.approve(token: token)
        notificationService.removeNotification(for: token)
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        host?.feedback.play(.success)
    }

    public func denyRequest(token: String) {
        approvalGate.deny(token: token)
        notificationService.removeNotification(for: token)
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        host?.feedback.play(.tick)
    }

    public func playTapHaptic() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        host?.feedback.play(.tick)
    }

    public func openExpandedWidgetFromLiveActivity() {
        playTapHaptic()
        _ = host?.shelf.open(revealing: "tunnel")
    }

    public func playHoldTensionPulse() {
        host?.feedback.play(.tick)
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    public func playStopImpactHaptic() {
        host?.feedback.play(.success)
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }

    public var keepsShelfOpenWhileActive: Bool {
        host?.preferences.value(forKey: "keepShelfOpen", default: false) ?? false
    }

    public func setKeepsShelfOpenWhileActive(_ enabled: Bool) {
        host?.preferences.setValue(enabled, forKey: "keepShelfOpen")
        if session.isActive {
            _ = host?.shelf.setHoldsOpen(enabled)
        }
    }

    public var showsHUDNotifications: Bool {
        host?.preferences.value(forKey: "showHUD", default: true) ?? true
    }

    public func setShowsHUDNotifications(_ enabled: Bool) {
        host?.preferences.setValue(enabled, forKey: "showHUD")
    }

    public var preferredPort: Int {
        host?.preferences.value(forKey: "preferredPort", default: 0) ?? 0
    }

    public func setPreferredPort(_ port: Int) {
        let clamped = port == 0 ? 0 : min(max(port, 1024), 65535)
        host?.preferences.setValue(clamped, forKey: "preferredPort")
    }

    public func setMode(_ newMode: TunnelMode) {
        guard mode != newMode else { return }
        withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
            mode = newMode
        }
        session.updateMode(isWeb: newMode == .web)
        host?.feedback.play(.tick)

        if !lastSourceURLs.isEmpty {
            handleDroppedURLs(lastSourceURLs)
        }
    }

    public func handleDroppedURLs(_ urls: [URL]) {
        guard !urls.isEmpty else { return }

        let isNewPayloadSelection = urls.map(\.standardizedFileURL) != lastSourceURLs.map(\.standardizedFileURL)
        if isNewPayloadSelection {
            approvalGate.reset()
            notificationService.cancelAllNotifications()
            pendingRequests = []
            session.setPendingApproval(false)
        }

        lastSourceURLs = urls
        prepareTask?.cancel()
        errorMessage = nil

        let activeMode = mode
        session.updateMode(isWeb: activeMode == .web)
        approvalGate.isEnabled = requireApprovalCode
        if requireApprovalCode {
            notificationService.configureAndRequestPermission()
        }

        host?.feedback.play(.drop)
        host?.log.info("Quick Tunnel starting \(urls.count) item(s) in \(activeMode.rawValue) mode")

        prepareTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let prepared = try await PayloadPackager.prepare(urls: urls, mode: activeMode)
                if Task.isCancelled {
                    prepared.cleanup()
                    return
                }

                if !isNewPayloadSelection, let existingServer = self.server, self.session.isActive {
                    let oldPayload = self.payload
                    existingServer.updatePayload(prepared)

                    withAnimation(.easeInOut(duration: 0.22)) {
                        self.payload = prepared
                        self.errorMessage = nil
                    }

                    oldPayload?.cleanup()
                    self.session.updateStatusSummary(prepared.downloadFileName)
                    self.publishLiveActivityIfNeeded()
                    self.host?.log.info("Quick Tunnel hot-swapped to \(prepared.mode.rawValue) mode on port \(self.session.activePort ?? 0)")
                    self.presentTransientHUD(
                        id: "quicktunnel.mode",
                        icon: prepared.mode == .web ? "globe" : "doc.zipper",
                        title: prepared.mode == .web ? "Web mode" : "File mode",
                        detail: prepared.mode.title
                    )
                    return
                }

                let httpServer = QuickTunnelHTTPServer(
                    payload: prepared,
                    approvalGate: self.approvalGate,
                    onMetricsChanged: { [weak self] metrics in
                        Task { @MainActor [weak self] in
                            self?.session.updateConnectionMetrics(
                                active: metrics.activeConnections,
                                totalServed: metrics.totalClientsServed,
                                uniqueClients: metrics.uniqueClients,
                                bytesSent: metrics.totalBytesSent
                            )
                        }
                    },
                    onRuntimeError: { [weak self] message in
                        Task { @MainActor [weak self] in
                            self?.reportError(message)
                        }
                    },
                    onFileReceived: { [weak self] fileName in
                        Task { @MainActor [weak self] in
                            self?.handleReceivedUpload(fileName: fileName)
                        }
                    }
                )

                let oldServer = self.server
                let oldPayload = self.payload
                if self.preferredPort > 0 {
                    oldServer?.stop()
                }

                let requestedPort = UInt16(exactly: self.preferredPort)
                let boundPort = try await httpServer.start(preferredPort: requestedPort)
                if Task.isCancelled {
                    httpServer.stop()
                    prepared.cleanup()
                    return
                }

                let resolvedNet = NetworkInterfaceResolver.localIPv4Address()
                let cleanIP = resolvedNet.ipAddress.trimmingCharacters(in: .whitespacesAndNewlines)
                let urlString = "http://\(cleanIP):\(boundPort)/"
                guard let validURL = URL(string: urlString) else {
                    httpServer.stop()
                    prepared.cleanup()
                    self.reportError("Could not build a valid local URL.")
                    return
                }

                let generatedQR = QRCodeGenerator.generate(from: urlString, dimension: 240)

                self.stopFileMonitor()
                withAnimation(.spring(response: 0.38, dampingFraction: 0.84)) {
                    self.payload = prepared
                    self.server = httpServer
                    self.localInterfaceName = resolvedNet.interfaceName
                    self.shareURL = validURL
                    self.qrImage = generatedQR
                    self.errorMessage = nil
                }

                if self.preferredPort == 0 {
                    oldServer?.stop()
                }
                oldPayload?.cleanup()

                let shortID = "#QT-\(boundPort)"
                self.session.beginSession(
                    shortIdentifier: shortID,
                    port: boundPort,
                    statusSummary: prepared.downloadFileName
                )

                if self.keepsShelfOpenWhileActive {
                    _ = self.host?.shelf.setHoldsOpen(true)
                }

                self.startFileMonitor(for: urls.first ?? prepared.fileURL)
                self.startLiveActivityHeartbeat()
                self.publishLiveActivityIfNeeded()
                self.host?.feedback.play(.success)
                self.host?.log.info("Quick Tunnel live (\(prepared.mode.rawValue)) at \(urlString)")
                self.presentTransientHUD(
                    id: "quicktunnel.live",
                    icon: prepared.mode == .web ? "globe" : "antenna.radiowaves.left.and.right",
                    title: prepared.mode == .web ? "Web live" : "Tunnel live",
                    detail: ":\(boundPort)"
                )
            } catch {
                self.reportError(error.localizedDescription)
            }
        }
    }

    public func clearError() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
            errorMessage = nil
        }
        if session.hasError {
            session.endSession(statusSummary: "Inactive")
            liveActivitySubject.send(nil)
            host?.liveActivity.yield(reason: .idle)
        }
    }

    public func openFilePicker() {
        playTapHaptic()
        let panel = NSOpenPanel()
        panel.title = "Select files or folders to share"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.resolvesAliases = true

        if panel.runModal() == .OK, !panel.urls.isEmpty {
            handleDroppedURLs(panel.urls)
        }
    }

    public func copyShareURL() {
        guard let urlString = shareURL?.absoluteString.trimmingCharacters(in: .whitespacesAndNewlines),
              !urlString.isEmpty else { return }

        if let host, host.isGranted(.clipboardWrite) {
            _ = host.workspace.copyToPasteboard(urlString)
        } else {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(urlString, forType: .string)
        }

        withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
            didJustCopyURL = true
        }
        playTapHaptic()
        presentTransientHUD(
            id: "quicktunnel.copied",
            icon: "doc.on.doc.fill",
            title: "Link copied",
            detail: mode.title
        )

        copyResetTask?.cancel()
        copyResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                self?.didJustCopyURL = false
            }
        }
    }

    public func collapseExpandedSurface() {
        host?.notchSurface.dismissExpandedSurface("tunnel-detail")
    }

    public func stopTunnel() {
        prepareTask?.cancel()
        prepareTask = nil
        copyResetTask?.cancel()
        copyResetTask = nil
        receivedBadgeResetTask?.cancel()
        receivedBadgeResetTask = nil
        stopFileMonitor()
        stopLiveActivityHeartbeat()

        let wasRunning = session.isActive || session.hasError || server != nil || payload != nil
        stopServerAndCleanupPayloadOnly()
        approvalGate.reset()
        notificationService.cancelAllNotifications()

        lastSourceURLs.removeAll()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
            errorMessage = nil
            shareURL = nil
            qrImage = nil
            didJustCopyURL = false
            pendingRequests = []
            approvedSessions = []
            recentReceivedFileName = nil
        }

        session.endSession(statusSummary: "Inactive")
        liveActivitySubject.send(nil)
        host?.liveActivity.yield(reason: .idle)
        _ = host?.shelf.setHoldsOpen(false)

        if wasRunning {
            host?.feedback.play(.tick)
            host?.log.info("Quick Tunnel stopped and temporary files cleaned up")
            presentTransientHUD(
                id: "quicktunnel.stopped",
                icon: "stop.circle.fill",
                title: "Tunnel stopped",
                detail: "Cleaned"
            )
        }
    }

    public var connectionsDisplayText: String {
        let active = session.connectedClients
        let served = session.totalServedRequests
        if active > 0 && served > 0 {
            return "\(active) active · \(served) total"
        } else if active > 0 {
            return "\(active) active"
        } else {
            return "\(served) \(served == 1 ? "connection" : "connections")"
        }
    }

    private func startFileMonitor(for url: URL) {
        stopFileMonitor()

        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else {
            reportError("File not found")
            return
        }
        monitoredFileDescriptor = fd

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.delete, .rename, .revoke],
            queue: .main
        )

        source.setEventHandler { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.session.isActive else { return }
                    self.verifyServedFileIntegrity(forceMissingOnRenameOrDelete: true)
                }
            }
        }

        source.setCancelHandler {
            close(fd)
        }

        fileMonitorSource = source
        source.resume()
    }

    private func stopFileMonitor() {
        if let source = fileMonitorSource {
            source.cancel()
            fileMonitorSource = nil
            monitoredFileDescriptor = -1
        } else if monitoredFileDescriptor >= 0 {
            close(monitoredFileDescriptor)
            monitoredFileDescriptor = -1
        }
    }

    private func verifyServedFileIntegrity(forceMissingOnRenameOrDelete: Bool = false) {
        guard session.isActive, let activePayload = payload else { return }
        let fm = FileManager.default

        for sourceURL in lastSourceURLs {
            if !fm.fileExists(atPath: sourceURL.path) || !fm.isReadableFile(atPath: sourceURL.path) {
                reportError("File not found")
                return
            }
        }

        let targetPath = activePayload.fileURL.path
        if !fm.fileExists(atPath: targetPath) || !fm.isReadableFile(atPath: targetPath) {
            reportError("File not found")
            return
        }
        if activePayload.mode == .web, activePayload.isDirectoryRoot, !activePayload.entryFileName.isEmpty {
            let entryPath = activePayload.fileURL.appendingPathComponent(activePayload.entryFileName).path
            if !fm.fileExists(atPath: entryPath) || !fm.isReadableFile(atPath: entryPath) {
                reportError("File not found")
                return
            }
        }

        if forceMissingOnRenameOrDelete {
            reportError("File not found")
        }
    }

    private func reportError(_ message: String) {
        stopFileMonitor()
        stopLiveActivityHeartbeat()
        stopServerAndCleanupPayloadOnly()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
            shareURL = nil
            qrImage = nil
            errorMessage = message
        }
        session.markError(message)
        publishLiveActivityIfNeeded()
        host?.feedback.play(.failure)
        Self.logger.error("Tunnel error: \(message, privacy: .public)")
        host?.log.error("Quick Tunnel error: \(message)")
    }

    private func stopServerAndCleanupPayloadOnly() {
        server?.stop()
        server = nil
        payload?.cleanup()
        payload = nil
    }

    private func startLiveActivityHeartbeat() {
        stopLiveActivityHeartbeat()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.verifyServedFileIntegrity()
                self.publishLiveActivityIfNeeded()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        activityPublishTimer = timer
    }

    private func stopLiveActivityHeartbeat() {
        activityPublishTimer?.invalidate()
        activityPublishTimer = nil
    }

    private func publishLiveActivityIfNeeded() {
        guard session.isActive || session.hasError else {
            liveActivitySubject.send(nil)
            return
        }

        let metadata = CompactLiveActivityPresentationMetadata(
            id: "quick-tunnel-live",
            accessibilityLabel: "Quick Tunnel",
            accessibilityValue: session.liveActivityAccessibilityTitle,
            preferredWidth: nil
        )

        liveActivitySubject.send(
            LiveActivityState(
                priority: 250,
                accessibilityTitle: session.liveActivityAccessibilityTitle,
                isInteractive: false,
                joinsPersistentActivitySet: true,
                compactPresentation: metadata,
                expandedWidgetID: "tunnel"
            )
        )
    }

    private func presentTransientHUD(id: String, icon: String, title: String, detail: String) {
        guard showsHUDNotifications, let host, host.isGranted(.hud) else { return }
        let trailingBadge = detail.isEmpty ? title : detail
        let request = DropletHUDRequest(
            id: id,
            duration: 2.0,
            priority: .normal,
            accessibilityLabel: "\(title) \(detail)"
        ) {
            HStack(spacing: 0) {
                Image(systemName: icon)
                    .font(.system(size: DroppyLiveActivityMetrics.iconSize, weight: .semibold))
                    .foregroundStyle(Color(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 255.0 / 255.0))
                    .fixedSize()
                Spacer(minLength: 8)
                Text(verbatim: trailingBadge)
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity)
        }
        _ = host.hud.present(request)
    }
}
