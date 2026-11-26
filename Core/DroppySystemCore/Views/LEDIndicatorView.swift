import SwiftUI

public enum LEDTokens {
    public static let defaultSize: CGFloat = 9
    public static let minContainerSize: CGFloat = 22
    public static let haloScale: CGFloat = 2.1
    public static let coreMinScale: CGFloat = 0.94
    public static let coreMaxScale: CGFloat = 1.05
    public static let activeDuration: Double = 2.4
    public static let pendingDuration: Double = 1.3
    public static let activeHaloOpacity: Double = 0.45
    public static let pendingHaloOpacity: Double = 0.65
    public static let coreShadowOpacity: Double = 0.65
    public static let innerRimOpacity: Double = 0.25

    public static let activeGreen = Color(red: 0.19, green: 0.82, blue: 0.35)
    public static let pendingAmber = Color(red: 1.0, green: 0.62, blue: 0.04)
    public static let errorRed = Color(red: 1.0, green: 0.23, blue: 0.19)
}

public struct PulsingStatusLED: View {
    public let status: DropletSessionStatus
    public let size: CGFloat
    public let isPendingApproval: Bool

    @State private var isPulsing = false
    @State private var haloExpanded = false

    public init(
        status: DropletSessionStatus,
        size: CGFloat = LEDTokens.defaultSize,
        isPendingApproval: Bool = false
    ) {
        self.status = status
        self.size = size
        self.isPendingApproval = isPendingApproval
    }

    private var statusColor: Color {
        switch status {
        case .active:
            return isPendingApproval ? LEDTokens.pendingAmber : LEDTokens.activeGreen
        case .error:
            return LEDTokens.errorRed
        case .idle:
            return Color.secondary.opacity(0.45)
        }
    }

    private var shouldPulse: Bool {
        status == .active
    }

    private var pulseDuration: Double {
        isPendingApproval ? LEDTokens.pendingDuration : LEDTokens.activeDuration
    }

    private var haloStartOpacity: Double {
        isPendingApproval ? LEDTokens.pendingHaloOpacity : LEDTokens.activeHaloOpacity
    }

    private var containerSize: CGFloat {
        max(LEDTokens.minContainerSize, ceil(size * 2.45))
    }

    public var body: some View {
        ZStack {
            if shouldPulse {
                Circle()
                    .fill(statusColor)
                    .frame(width: size, height: size)
                    .scaleEffect(haloExpanded ? LEDTokens.haloScale : 1.0)
                    .opacity(haloExpanded ? 0.0 : haloStartOpacity)
            }

            Circle()
                .fill(statusColor)
                .overlay {
                    Circle()
                        .strokeBorder(Color.white.opacity(LEDTokens.innerRimOpacity), lineWidth: 0.5)
                }
                .frame(width: size, height: size)
                .shadow(
                    color: statusColor.opacity(LEDTokens.coreShadowOpacity),
                    radius: (shouldPulse && isPulsing) ? 6 : 3,
                    x: 0,
                    y: 0
                )
                .scaleEffect(shouldPulse ? (isPulsing ? LEDTokens.coreMaxScale : LEDTokens.coreMinScale) : 1.0)
        }
        .frame(width: containerSize, height: containerSize)
        .compositingGroup()
        .id("\(status.rawValue)-\(isPendingApproval)")
        .onAppear(perform: startAnimations)
        .onChange(of: status) { _, _ in startAnimations() }
        .onChange(of: isPendingApproval) { _, _ in startAnimations() }
    }

    private func startAnimations() {
        isPulsing = false
        haloExpanded = false
        guard shouldPulse else { return }

        let duration = pulseDuration
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: duration).repeatForever(autoreverses: false)) {
                haloExpanded = true
            }
            withAnimation(.easeInOut(duration: duration).repeatForever(autoreverses: true)) {
                isPulsing = true
            }
        }
    }
}
