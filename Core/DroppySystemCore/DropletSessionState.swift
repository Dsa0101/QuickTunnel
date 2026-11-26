import Foundation
import Observation

public enum DropletSessionStatus: String, Sendable, Equatable {
    case idle
    case active
    case error
}

@MainActor
@Observable
public final class DropletSessionState {
    public private(set) var status: DropletSessionStatus = .idle
    public private(set) var shortIdentifier: String = "#QT"
    public private(set) var activePort: UInt16?
    public private(set) var connectedClients: Int = 0
    public private(set) var totalServedRequests: Int = 0
    public private(set) var uniqueClientsCount: Int = 0
    public private(set) var approvedDevicesCount: Int = 0
    public private(set) var totalBytesSent: UInt64 = 0

    public var displayConnectionsCount: Int {
        max(approvedDevicesCount, max(connectedClients, totalServedRequests))
    }
    public private(set) var statusSummary: String = "Inactive"
    public private(set) var isWebMode: Bool = false
    public private(set) var connectionEventCount: Int = 0
    public private(set) var remainingSeconds: TimeInterval?
    public private(set) var hasPendingApproval: Bool = false
    public private(set) var pendingApprovalCode: String?
    public private(set) var errorMessage: String?

    public let telemetry: SystemTelemetryMonitor
    public var onStopRequested: (() -> Void)?
    public var onOpenWidgetRequested: (() -> Void)?

    public var isActive: Bool { status == .active }
    public var hasError: Bool { status == .error }

    public var liveTimerFormatted: String {
        if let remaining = remainingSeconds {
            return SystemTelemetryMonitor.formatCompactDuration(max(0, remaining))
        }
        return telemetry.elapsedCompactFormatted
    }

    public var isLowTimeRemaining: Bool {
        if let remaining = remainingSeconds {
            return remaining < 30
        }
        return false
    }

    public var formattedBytesSent: String {
        let formatted = ByteCountFormatter.string(fromByteCount: Int64(clamping: totalBytesSent), countStyle: .file)
        return "\(formatted) sent"
    }

    public init(telemetry: SystemTelemetryMonitor = SystemTelemetryMonitor()) {
        self.telemetry = telemetry
    }

    public func beginSession(
        shortIdentifier: String,
        port: UInt16?,
        statusSummary: String = "Active"
    ) {
        self.shortIdentifier = shortIdentifier
        self.activePort = port
        self.connectedClients = 0
        self.totalServedRequests = 0
        self.uniqueClientsCount = 0
        self.approvedDevicesCount = 0
        self.totalBytesSent = 0
        self.hasPendingApproval = false
        self.pendingApprovalCode = nil
        self.statusSummary = statusSummary
        self.errorMessage = nil
        self.status = .active
        self.telemetry.startSession()
    }

    public func updateStatusSummary(_ summary: String) {
        self.statusSummary = summary
    }

    public func markError(_ message: String) {
        self.status = .error
        self.errorMessage = message
        self.statusSummary = "Error"
        self.connectedClients = 0
        self.hasPendingApproval = false
        self.pendingApprovalCode = nil
        self.telemetry.stopSession()
    }

    public func setPendingApproval(_ pending: Bool, code: String? = nil) {
        hasPendingApproval = pending
        pendingApprovalCode = pending ? code : nil
    }

    public func endSession(statusSummary: String = "Inactive") {
        self.status = .idle
        self.activePort = nil
        self.connectedClients = 0
        self.totalServedRequests = 0
        self.uniqueClientsCount = 0
        self.approvedDevicesCount = 0
        self.totalBytesSent = 0
        self.hasPendingApproval = false
        self.pendingApprovalCode = nil
        self.statusSummary = statusSummary
        self.errorMessage = nil
        self.telemetry.stopSession()
    }

    public func updateMode(isWeb: Bool) {
        isWebMode = isWeb
    }

    public func updateRemainingSeconds(_ seconds: TimeInterval?) {
        remainingSeconds = seconds
    }

    public func updateApprovedDevicesCount(_ count: Int) {
        let clamped = max(0, count)
        let previous = displayConnectionsCount
        approvedDevicesCount = clamped
        if displayConnectionsCount > previous {
            connectionEventCount += 1
        }
    }

    public func updateConnectionMetrics(active: Int, totalServed: Int, uniqueClients: Int, bytesSent: UInt64 = 0) {
        let previous = displayConnectionsCount
        let previousServed = totalServedRequests
        connectedClients = max(0, active)
        totalServedRequests = max(0, totalServed)
        uniqueClientsCount = max(0, uniqueClients)
        totalBytesSent = bytesSent
        if displayConnectionsCount > previous || totalServedRequests > previousServed {
            connectionEventCount += 1
        }
    }

    public func requestStop() {
        onStopRequested?()
    }

    public func requestOpenWidget() {
        onOpenWidgetRequested?()
    }

    public var liveActivityAccessibilityTitle: String {
        switch status {
        case .idle:
            return "Quick Tunnel inactive"
        case .active:
            if let code = pendingApprovalCode, hasPendingApproval {
                return "Quick Tunnel approval requested, PIN \(code)"
            }
            return "Quick Tunnel active, \(telemetry.elapsedFormatted)"
        case .error:
            return "Quick Tunnel error: \(errorMessage ?? "Server error")"
        }
    }
}
