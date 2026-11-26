import Darwin
import Foundation
import Observation

@MainActor
@Observable
public final class SystemTelemetryMonitor {
    public private(set) var memoryUsageMB: Double = 0.0
    public private(set) var elapsedSeconds: TimeInterval = 0
    public private(set) var isRunning: Bool = false

    private var sessionStartDate: Date?
    private var timer: Timer?

    public init() {
        sampleMemory()
    }

    public var elapsedFormatted: String {
        Self.formatDuration(elapsedSeconds)
    }

    public var elapsedCompactFormatted: String {
        Self.formatCompactDuration(elapsedSeconds)
    }

    public var memoryFormatted: String {
        String(format: "%.1f MB", memoryUsageMB)
    }

    public var compactMemoryFormatted: String {
        String(format: "%.0fMB", memoryUsageMB)
    }

    public func startSession() {
        stopTimer()
        sessionStartDate = Date()
        elapsedSeconds = 0
        isRunning = true
        sampleMemory()

        let newTimer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    public func stopSession() {
        stopTimer()
        isRunning = false
        sessionStartDate = nil
        elapsedSeconds = 0
        sampleMemory()
    }

    public func sampleMemory() {
        memoryUsageMB = Self.readProcessMemoryMB()
    }

    private func tick() {
        if let start = sessionStartDate {
            elapsedSeconds = max(0, Date().timeIntervalSince(start))
        }
        sampleMemory()
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    public nonisolated static func readProcessMemoryMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<natural_t>.stride
        )

        let kr: kern_return_t = withUnsafeMutablePointer(to: &info) { infoPtr in
            infoPtr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPtr, &count)
            }
        }

        guard kr == KERN_SUCCESS else { return 0.0 }

        let bytes = info.phys_footprint > 0 ? UInt64(info.phys_footprint) : UInt64(info.resident_size)
        return Double(bytes) / (1024.0 * 1024.0)
    }

    public nonisolated static func formatDuration(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded(.down)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    public nonisolated static func formatCompactDuration(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded(.down)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%02d:%02d", hours, minutes)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }
}
