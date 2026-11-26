import DroppyKit
import SwiftUI

private enum LiveActivityTokens {
    static let wingHorizontalPadding: CGFloat = 8
    static let wingVerticalPadding: CGFloat = 2
    static let emeraldGreen = Color(red: 48.0 / 255.0, green: 209.0 / 255.0, blue: 88.0 / 255.0)
    static let fileBlue = Color(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 255.0 / 255.0)
    static let webCyan = Color(red: 50.0 / 255.0, green: 173.0 / 255.0, blue: 230.0 / 255.0)
    static let warningAmber = Color(red: 1.0, green: 159.0 / 255.0, blue: 10.0 / 255.0)
    static let transitionSpring: Animation = .spring(response: 0.28, dampingFraction: 0.78)
}

public struct DropletLiveActivityLeadingView: View {
    public let session: DropletSessionState

    public init(session: DropletSessionState) {
        self.session = session
    }

    private var modeSymbolName: String {
        if session.hasError {
            return "exclamationmark.triangle.fill"
        }
        return session.isWebMode ? "globe" : "doc.fill"
    }

    private var modeSymbolColor: Color {
        if session.hasError {
            return LEDTokens.errorRed
        }
        return session.isWebMode ? LiveActivityTokens.webCyan : LiveActivityTokens.fileBlue
    }

    private var dotColor: Color {
        if session.hasError {
            return LEDTokens.errorRed
        }
        if session.hasPendingApproval {
            return LiveActivityTokens.warningAmber
        }
        return LiveActivityTokens.emeraldGreen
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 4) {
            Image(systemName: modeSymbolName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(modeSymbolColor)
                .contentTransition(.symbolEffect(.replace))

            Circle()
                .fill(dotColor)
                .frame(width: 5, height: 5)
                .shadow(color: dotColor.opacity(0.65), radius: 2.5, x: 0, y: 0)
        }
        .padding(.horizontal, LiveActivityTokens.wingHorizontalPadding)
        .padding(.vertical, LiveActivityTokens.wingVerticalPadding)
        .fixedSize()
        .contentShape(Rectangle())
        .onTapGesture {
            session.requestOpenWidget()
        }
        .animation(LiveActivityTokens.transitionSpring, value: session.isWebMode)
        .animation(LiveActivityTokens.transitionSpring, value: session.hasPendingApproval)
        .animation(LiveActivityTokens.transitionSpring, value: session.hasError)
    }
}

public struct DropletLiveActivityTrailingView: View {
    public let session: DropletSessionState
    @State private var isFlashingConnection = false

    public init(session: DropletSessionState) {
        self.session = session
    }

    private var timerColor: Color {
        if session.isLowTimeRemaining {
            return LiveActivityTokens.warningAmber
        }
        return Color.white
    }

    public var body: some View {
        Group {
            if session.hasError {
                Text(verbatim: "Error")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(LEDTokens.errorRed)
            } else if session.hasPendingApproval {
                Text(verbatim: "PIN")
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(LiveActivityTokens.warningAmber)
            } else {
                HStack(alignment: .center, spacing: 4) {
                    if session.displayConnectionsCount > 0 {
                        Text(verbatim: "\(session.displayConnectionsCount)")
                            .font(.system(size: 10, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 4)
                            .frame(minWidth: 15, minHeight: 15, maxHeight: 15)
                            .background(
                                Capsule()
                                    .fill(
                                        isFlashingConnection
                                            ? LiveActivityTokens.fileBlue.opacity(0.85)
                                            : Color.white.opacity(0.18)
                                    )
                            )
                            .contentTransition(.numericText())
                            .transition(.scale(scale: 0.85).combined(with: .opacity))
                    }

                    Text(verbatim: session.liveTimerFormatted)
                        .font(.system(size: 11.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(timerColor)
                        .contentTransition(.numericText())
                }
            }
        }
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, LiveActivityTokens.wingHorizontalPadding)
        .padding(.vertical, LiveActivityTokens.wingVerticalPadding)
        .contentShape(Rectangle())
        .onTapGesture {
            session.requestOpenWidget()
        }
        .onChange(of: session.connectionEventCount) { _, _ in
            triggerConnectionFlash()
        }
        .animation(LiveActivityTokens.transitionSpring, value: session.hasPendingApproval)
        .animation(LiveActivityTokens.transitionSpring, value: session.displayConnectionsCount)
        .animation(LiveActivityTokens.transitionSpring, value: session.hasError)
        .animation(.easeInOut(duration: 0.25), value: session.isLowTimeRemaining)
    }

    private func triggerConnectionFlash() {
        withAnimation(.easeOut(duration: 0.14)) {
            isFlashingConnection = true
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(550))
            withAnimation(.easeOut(duration: 0.30)) {
                isFlashingConnection = false
            }
        }
    }
}

public struct DropletLiveActivityCompanionView: View {
    public let session: DropletSessionState
    public let slotSize: CGSize

    @State private var isBreathing = false
    @State private var isFlashingConnection = false

    public init(session: DropletSessionState, slotSize: CGSize = CGSize(width: 24, height: 24)) {
        self.session = session
        self.slotSize = slotSize
    }

    private var iconName: String {
        if session.hasError {
            return "exclamationmark.triangle.fill"
        }
        return session.isWebMode ? "globe" : "doc.fill"
    }

    private var iconTint: Color {
        if session.hasError {
            return LEDTokens.errorRed
        }
        if session.hasPendingApproval {
            return LiveActivityTokens.warningAmber
        }
        if isFlashingConnection {
            return LiveActivityTokens.fileBlue
        }
        return LiveActivityTokens.emeraldGreen
    }

    public var body: some View {
        let hasConnections = !session.hasError && !session.hasPendingApproval && session.displayConnectionsCount > 0

        Group {
            if hasConnections {
                HStack(alignment: .center, spacing: 3) {
                    Image(systemName: iconName)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(isFlashingConnection ? LiveActivityTokens.fileBlue : LiveActivityTokens.emeraldGreen)
                        .contentTransition(.symbolEffect(.replace))

                    Text(verbatim: "\(session.displayConnectionsCount)")
                        .font(.system(size: 10.5, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Color.white)
                        .contentTransition(.numericText())
                }
                .padding(.horizontal, 6)
                .fixedSize(horizontal: true, vertical: false)
            } else {
                ZStack {
                    Image(systemName: iconName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(iconTint.opacity(isBreathing ? 0.55 : 0.24))
                        .blur(radius: 4)

                    Image(systemName: iconName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(iconTint)
                        .contentTransition(.symbolEffect(.replace))
                }
                .padding(.horizontal, 6)
                .fixedSize()
            }
        }
        .frame(minHeight: max(20, min(26, slotSize.height > 0 ? slotSize.height : 22)))
        .contentShape(Capsule())
        .onTapGesture {
            session.requestOpenWidget()
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                isBreathing = true
            }
        }
        .onChange(of: session.connectionEventCount) { _, _ in
            triggerConnectionFlash()
        }
        .animation(LiveActivityTokens.transitionSpring, value: session.hasPendingApproval)
        .animation(LiveActivityTokens.transitionSpring, value: session.hasError)
        .animation(LiveActivityTokens.transitionSpring, value: session.displayConnectionsCount)
    }

    private func triggerConnectionFlash() {
        withAnimation(.easeOut(duration: 0.14)) {
            isFlashingConnection = true
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(550))
            withAnimation(.easeOut(duration: 0.32)) {
                isFlashingConnection = false
            }
        }
    }
}

public struct DropletLiveActivityCompanionDetailView: View {
    public let session: DropletSessionState
    @State private var isFlashingConnection = false

    public init(session: DropletSessionState) {
        self.session = session
    }

    private var modeIconName: String {
        session.isWebMode ? "globe" : "doc.fill"
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 4) {
            Image(systemName: session.hasError ? "exclamationmark.triangle.fill" : modeIconName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(
                    session.hasError
                        ? LEDTokens.errorRed
                        : (session.isWebMode ? LiveActivityTokens.webCyan : LiveActivityTokens.emeraldGreen)
                )

            if session.hasError {
                Text(verbatim: "Error")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(LEDTokens.errorRed)
            } else if session.hasPendingApproval {
                Text(verbatim: "PIN")
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(LiveActivityTokens.warningAmber)
            } else {
                Text(verbatim: session.liveTimerFormatted)
                    .font(.system(size: 11.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(session.isLowTimeRemaining ? LiveActivityTokens.warningAmber : Color.white)
                    .contentTransition(.numericText())

                if session.displayConnectionsCount > 0 {
                    Text(verbatim: "\(session.displayConnectionsCount)")
                        .font(.system(size: 10, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 4)
                        .frame(minWidth: 15, minHeight: 15, maxHeight: 15)
                        .background(
                            Capsule()
                                .fill(
                                    isFlashingConnection
                                        ? LiveActivityTokens.fileBlue.opacity(0.85)
                                        : Color.white.opacity(0.18)
                                )
                        )
                        .contentTransition(.numericText())
                }
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 8)
        .padding(.vertical, LiveActivityTokens.wingVerticalPadding)
        .fixedSize(horizontal: true, vertical: false)
        .contentShape(Rectangle())
        .onTapGesture {
            session.requestOpenWidget()
        }
        .onChange(of: session.connectionEventCount) { _, _ in
            withAnimation(.easeOut(duration: 0.14)) {
                isFlashingConnection = true
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(550))
                withAnimation(.easeOut(duration: 0.30)) {
                    isFlashingConnection = false
                }
            }
        }
        .animation(LiveActivityTokens.transitionSpring, value: session.hasPendingApproval)
        .animation(LiveActivityTokens.transitionSpring, value: session.displayConnectionsCount)
    }
}
