import AppKit
import DroppyKit
import DroppySystemCore
import SwiftUI

struct TunnelActionBar: View {
    let manager: QuickTunnelManager
    @Binding var isConfirmingStop: Bool
    let height: CGFloat
    let compact: Bool
    let onStop: () -> Void

    @State private var isHolding = false
    @State private var isCompletingStop = false
    @State private var isLeftHovering = false
    @State private var isRightHovering = false
    @State private var isRightPressed = false
    @State private var holdProgress: CGFloat = 0.0
    @State private var holdTimer: Timer?
    @State private var lastHapticDate: Date = .distantPast
    @State private var idleResetTask: Task<Void, Never>?

    private static let holdDurationSeconds: Double = 1.1
    private static let splitSpring: Animation = .spring(response: 0.42, dampingFraction: 0.86)
    private static let innerLabelTransition: AnyTransition = .opacity.combined(with: .scale(scale: 0.94))

    private var copyTitle: String {
        if manager.didJustCopyURL {
            return "Copied"
        }
        return compact ? "Copy" : "Copy link"
    }

    private var holdTitle: String {
        compact ? "Hold" : "Hold to stop"
    }

    private var pillCornerRadius: CGFloat {
        height / 2.0
    }

    private var backButtonWidth: CGFloat {
        compact ? 36 : 44
    }

    private var leftForegroundColor: Color {
        if !isConfirmingStop && manager.didJustCopyURL {
            return QuickTunnelPalette.activeGreen
        }
        return Color.white
    }

    private var leftFillColor: Color {
        if !isConfirmingStop && manager.didJustCopyURL {
            return QuickTunnelPalette.activeGreen.opacity(isLeftHovering ? 0.30 : 0.24)
        }
        return Color.white.opacity(isLeftHovering ? 0.20 : 0.14)
    }

    private var leftBorderColor: Color {
        if !isConfirmingStop && manager.didJustCopyURL {
            return QuickTunnelPalette.activeGreen.opacity(0.48)
        }
        return Color.white.opacity(isLeftHovering ? 0.32 : 0.22)
    }

    var body: some View {
        NativeLiquidGlassContainer(spacing: compact ? 6 : 8) {
            HStack(spacing: compact ? 6 : 8) {
                leftActionSlot
                rightActionSlot
            }
            .frame(maxWidth: .infinity)
        }
        .animation(Self.splitSpring, value: isConfirmingStop)
        .onAppear {
            isCompletingStop = false
            holdProgress = 0.0
        }
        .onChange(of: isConfirmingStop) { _, newValue in
            if !newValue, !isCompletingStop {
                cleanupTasks()
            }
        }
        .onDisappear {
            isCompletingStop = false
            cleanupTasks()
        }
    }

    private var leftActionSlot: some View {
        let shape = RoundedRectangle(cornerRadius: pillCornerRadius, style: .continuous)

        return Button {
            if isConfirmingStop {
                cancelConfirmation()
            } else {
                manager.copyShareURL()
            }
        } label: {
            ZStack {
                if !isConfirmingStop {
                    HStack(alignment: .center, spacing: compact ? 5 : 7) {
                        if !compact {
                            Image(systemName: manager.didJustCopyURL ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(manager.didJustCopyURL ? QuickTunnelPalette.activeGreen : QuickTunnelPalette.macOSBlue)
                        }
                        Text(copyTitle)
                            .contentTransition(.opacity)
                            .foregroundStyle(leftForegroundColor)
                    }
                    .font(compact ? QuickTunnelTypography.control : .system(size: 13.5, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .transition(Self.innerLabelTransition)
                } else {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: compact ? 10.5 : 13, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .transition(Self.innerLabelTransition)
                }
            }
            .frame(
                minWidth: isConfirmingStop ? backButtonWidth : 0,
                maxWidth: isConfirmingStop ? backButtonWidth : .infinity,
                minHeight: height,
                maxHeight: height
            )
            .background {
                ZStack {
                    shape.fill(Color.black.opacity(0.28))
                    shape.fill(leftFillColor)
                }
            }
            .overlay {
                shape.strokeBorder(leftBorderColor, lineWidth: 0.85)
            }
            .clipShape(shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { isLeftHovering = $0 }
        .animation(.easeOut(duration: 0.14), value: isLeftHovering)
        .accessibilityLabel(isConfirmingStop ? "Cancel stop" : copyTitle)
    }

    private var rightActionSlot: some View {
        let shape = RoundedRectangle(cornerRadius: pillCornerRadius, style: .continuous)
        let baseFillOpacity: Double = isConfirmingStop
            ? 0.34
            : (isRightPressed ? 0.44 : (isRightHovering ? 0.36 : 0.28))
        let borderColor = isConfirmingStop
            ? Color(red: 1.0, green: 0.35, blue: 0.30).opacity(0.68)
            : Color(red: 1.0, green: 0.27, blue: 0.23).opacity(0.48)

        return ZStack {
            if !isConfirmingStop {
                HStack(alignment: .center, spacing: compact ? 5 : 7) {
                    if !compact {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    Text("Stop")
                        .fixedSize(horizontal: true, vertical: false)
                }
                .font(compact ? QuickTunnelTypography.control : .system(size: 13.5, weight: .semibold))
                .foregroundStyle(Color(red: 1.0, green: 69.0 / 255.0, blue: 58.0 / 255.0))
                .lineLimit(1)
                .transition(Self.innerLabelTransition)
            } else {
                HStack(alignment: .center, spacing: compact ? 5 : 7) {
                    Image(systemName: "xmark")
                        .font(.system(size: compact ? 10 : 13, weight: .semibold))
                    Text(holdTitle)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .font(compact ? QuickTunnelTypography.control : .system(size: 13.5, weight: .semibold))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .transition(Self.innerLabelTransition)
            }
        }
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
        .background {
            ZStack(alignment: .leading) {
                shape
                    .fill(Color(red: 1.0, green: 0.23, blue: 0.19).opacity(baseFillOpacity))

                GeometryReader { geo in
                    Rectangle()
                        .fill(Color(red: 1.0, green: 0.23, blue: 0.19).opacity(0.92))
                        .frame(width: geo.size.width * holdProgress)
                        .opacity(holdProgress > 0 ? 1.0 : 0.0)
                }
                .clipShape(shape)
            }
        }
        .overlay {
            shape.strokeBorder(borderColor, lineWidth: 1.0)
        }
        .clipShape(shape)
        .contentShape(shape)
        .opacity(isRightPressed && !isConfirmingStop ? 0.88 : 1.0)
        .onHover { isRightHovering = $0 }
        .animation(.easeOut(duration: 0.14), value: isRightHovering)
        .animation(.easeOut(duration: 0.12), value: isRightPressed)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !isRightPressed {
                        isRightPressed = true
                    }
                    if isConfirmingStop {
                        beginHoldIfNeeded()
                    }
                }
                .onEnded { _ in
                    isRightPressed = false
                    guard !isCompletingStop else { return }
                    if !isConfirmingStop {
                        manager.playTapHaptic()
                        withAnimation(Self.splitSpring) {
                            isConfirmingStop = true
                        }
                        scheduleIdleReset()
                    } else {
                        endHoldEarlyIfNeeded()
                    }
                }
        )
        .accessibilityLabel(isConfirmingStop ? "Hold to stop tunnel" : "Stop tunnel")
    }

    private func beginHoldIfNeeded() {
        guard !isHolding, !isCompletingStop else { return }
        isHolding = true
        idleResetTask?.cancel()
        idleResetTask = nil
        holdTimer?.invalidate()

        let startDate = Date()
        lastHapticDate = startDate
        let duration = Self.holdDurationSeconds
        manager.playHoldTensionPulse()

        let timer = Timer(timeInterval: 0.016, repeats: true) { _ in
            MainActor.assumeIsolated {
                guard isHolding else {
                    holdTimer?.invalidate()
                    holdTimer = nil
                    return
                }
                let now = Date()
                let elapsed = now.timeIntervalSince(startDate)
                let progress = min(1.0, max(0.0, elapsed / duration))
                holdProgress = CGFloat(progress)

                if progress >= 1.0 {
                    holdTimer?.invalidate()
                    holdTimer = nil
                    isHolding = false
                    isCompletingStop = true
                    holdProgress = 1.0
                    manager.playStopImpactHaptic()

                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(70))
                        onStop()
                    }
                    return
                }

                let dynamicInterval = max(0.03, 0.18 * pow(1.0 - progress, 1.6))
                if now.timeIntervalSince(lastHapticDate) >= dynamicInterval {
                    lastHapticDate = now
                    manager.playHoldTensionPulse()
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        holdTimer = timer
    }

    private func endHoldEarlyIfNeeded() {
        guard isHolding, !isCompletingStop else { return }
        isHolding = false
        holdTimer?.invalidate()
        holdTimer = nil
        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
            holdProgress = 0.0
        }
        scheduleIdleReset()
    }

    private func cancelConfirmation() {
        cleanupTasks()
        manager.playTapHaptic()
        withAnimation(Self.splitSpring) {
            isConfirmingStop = false
        }
    }

    private func scheduleIdleReset() {
        idleResetTask?.cancel()
        idleResetTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, !isHolding, !isCompletingStop else { return }
            withAnimation(Self.splitSpring) {
                isConfirmingStop = false
            }
        }
    }

    private func cleanupTasks() {
        isHolding = false
        isRightPressed = false
        holdTimer?.invalidate()
        holdTimer = nil
        idleResetTask?.cancel()
        idleResetTask = nil
        holdProgress = 0.0
    }
}

struct TwoStepStopButton: View {
    @Binding var isConfirming: Bool
    let height: CGFloat
    let compact: Bool
    var confirmTitle: String = "Hold to close"
    let onConfirm: () -> Void

    @State private var isHolding = false
    @State private var holdProgress: CGFloat = 0.0
    @State private var holdTask: Task<Void, Never>?
    @State private var idleResetTask: Task<Void, Never>?

    private static let holdDurationSeconds: Double = 0.85
    private static let morphSpring: Animation = .spring(response: 0.28, dampingFraction: 0.86, blendDuration: 0)
    private static let morphTransition: AnyTransition = .asymmetric(
        insertion: .scale(scale: 0.92).combined(with: .opacity),
        removal: .scale(scale: 0.95).combined(with: .opacity)
    )

    private var holdLabel: String {
        compact ? "Hold" : confirmTitle
    }

    var body: some View {
        ZStack(alignment: .leading) {
            if isConfirming {
                NativeLiquidGlassContainer(spacing: 6) {
                    HStack(spacing: 6) {
                        Button {
                            cancelConfirmation()
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.system(size: compact ? 10 : 11, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .frame(width: height, height: height)
                                .nativeLiquidGlassCircle(tint: Color.white.opacity(0.12))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Cancel stop")

                        holdToClosePill
                    }
                }
                .transition(Self.morphTransition)
            } else {
                Button {
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                    withAnimation(Self.morphSpring) {
                        isConfirming = true
                    }
                    scheduleIdleReset()
                } label: {
                    HStack(spacing: 5) {
                        if !compact {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        Text("Stop")
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(GlassCapsuleButtonStyle(role: .stopRed, height: height))
                .frame(height: height)
                .transition(Self.morphTransition)
            }
        }
        .animation(Self.morphSpring, value: isConfirming)
        .onChange(of: isConfirming) { _, newValue in
            if !newValue {
                cleanupTasks()
            }
        }
        .onDisappear {
            cleanupTasks()
        }
        .accessibilityLabel(isConfirming ? "Hold to stop tunnel" : "Stop tunnel")
    }

    private var holdToClosePill: some View {
        let label = HStack(spacing: 5) {
            Image(systemName: "xmark")
                .font(.system(size: compact ? 10 : 11, weight: .bold))
            Text(holdLabel)
                .fixedSize(horizontal: true, vertical: false)
        }
        .font(QuickTunnelTypography.control)
        .foregroundStyle(Color.white)
        .lineLimit(1)
        .padding(.horizontal, compact ? 10 : 13)
        .frame(height: height)
        .background {
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color(red: 1.0, green: 0.23, blue: 0.19).opacity(0.32))

                GeometryReader { geo in
                    Rectangle()
                        .fill(Color(red: 1.0, green: 0.23, blue: 0.19).opacity(0.88))
                        .frame(width: geo.size.width * holdProgress)
                        .opacity(holdProgress > 0 ? 1.0 : 0.0)
                        .animation(
                            isHolding ? .linear(duration: Self.holdDurationSeconds) : .easeOut(duration: 0.18),
                            value: holdProgress
                        )
                }
                .clipShape(Capsule())
            }
        }
        .overlay {
            Capsule()
                .strokeBorder(Color(red: 1.0, green: 0.35, blue: 0.30).opacity(0.65), lineWidth: 1.0)
        }
        .clipShape(Capsule())
        .contentShape(Capsule())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    beginHoldIfNeeded()
                }
                .onEnded { _ in
                    endHoldEarlyIfNeeded()
                }
        )

        return label
            .fixedSize(horizontal: true, vertical: false)
            .frame(height: height)
    }

    private func beginHoldIfNeeded() {
        guard !isHolding else { return }
        isHolding = true
        idleResetTask?.cancel()
        idleResetTask = nil
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        holdProgress = 1.0

        holdTask?.cancel()
        holdTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(Int(Self.holdDurationSeconds * 1000)))
            guard !Task.isCancelled, isHolding else { return }
            isHolding = false
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            withAnimation(Self.morphSpring) {
                isConfirming = false
                holdProgress = 0.0
            }
            onConfirm()
        }
    }

    private func endHoldEarlyIfNeeded() {
        guard isHolding else { return }
        isHolding = false
        holdTask?.cancel()
        holdTask = nil
        holdProgress = 0.0
        scheduleIdleReset()
    }

    private func cancelConfirmation() {
        cleanupTasks()
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        withAnimation(Self.morphSpring) {
            isConfirming = false
        }
    }

    private func scheduleIdleReset() {
        idleResetTask?.cancel()
        idleResetTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, !isHolding else { return }
            withAnimation(Self.morphSpring) {
                isConfirming = false
            }
        }
    }

    private func cleanupTasks() {
        isHolding = false
        holdTask?.cancel()
        holdTask = nil
        idleResetTask?.cancel()
        idleResetTask = nil
        holdProgress = 0.0
    }
}
