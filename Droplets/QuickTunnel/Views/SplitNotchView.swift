import AppKit
import DroppyKit
import DroppySystemCore
import SwiftUI
import UniformTypeIdentifiers

struct QuickTunnelShelfWidgetView: View {
    let manager: QuickTunnelManager
    let context: ShelfWidgetContext

    private enum LayoutTier: Equatable {
        case full
        case splitHorizontal
        case ultraCompact
    }

    @State private var isDropTargeted = false
    @State private var isConfirmingStop = false
    @State private var showSplitControls = false

    private var visualPhase: TunnelVisualPhase {
        if manager.session.hasError { return .error }
        if manager.session.isActive, manager.payload != nil { return .active }
        return .idle
    }

    private func layoutTier(for width: CGFloat) -> LayoutTier {
        if width <= 0 {
            return context.isCompact ? .splitHorizontal : .full
        }
        if width >= DesignTokens.Layout.fullWidthThreshold {
            return .full
        }
        if width >= DesignTokens.Layout.ultraCompactWidthThreshold {
            return .splitHorizontal
        }
        return .ultraCompact
    }

    private func cancelStopConfirmation() {
        guard isConfirmingStop else { return }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
            isConfirmingStop = false
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let tier = layoutTier(for: proxy.size.width)

            Group {
                switch tier {
                case .full:
                    fullExpandedView
                case .splitHorizontal:
                    splitExpandedView
                case .ultraCompact:
                    ultraCompactVerticalView
                }
            }
            .padding(.top, max(8, context.contentInsets.top))
            .padding(.bottom, max(10, context.contentInsets.bottom))
            .padding(.leading, tier == .ultraCompact ? max(6, context.contentInsets.leading) : context.contentInsets.leading)
            .padding(.trailing, tier == .ultraCompact ? max(6, context.contentInsets.trailing) : context.contentInsets.trailing)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: tier == .ultraCompact ? .center : .topLeading)
        }
        .background {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    cancelStopConfirmation()
                }
        }
        .animation(DesignTokens.Motion.springSurface, value: visualPhase)
        .onChange(of: visualPhase) { _, newPhase in
            if newPhase != .active {
                cancelStopConfirmation()
                showSplitControls = false
            }
        }
        .onChange(of: manager.pendingRequests.first?.id) { _, _ in
            cancelStopConfirmation()
            showSplitControls = false
        }
        .onDrop(of: QuickTunnelDropTypes.accepted, isTargeted: $isDropTargeted) { providers in
            QuickTunnelDropTypes.handleDrop(providers, manager: manager)
        }
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
    }

    private var fullExpandedView: some View {
        VStack(alignment: .leading, spacing: 6) {
            if visualPhase != .idle {
                fullHeaderRow
            }

            if let errorMessage = manager.errorMessage {
                TunnelErrorBanner(message: errorMessage) {
                    manager.clearError()
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            Group {
                if visualPhase == .active, let payload = manager.payload {
                    soloActiveView(payload: payload)
                } else {
                    MinimalPlusDropZone(
                        compact: false,
                        isTargeted: isDropTargeted
                    ) {
                        manager.openFilePicker()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .transition(.opacity)
        }
    }

    private var fullHeaderRow: some View {
        let isPending = manager.session.hasPendingApproval
        let statusLabel: String = {
            if manager.session.hasError { return "Error" }
            if isPending { return "Pending" }
            return "Active"
        }()

        return NativeLiquidGlassContainer(spacing: 8) {
            HStack(spacing: DroppySpacing.xsm) {
                splitStatusPill(isPending: isPending, label: statusLabel)

                if manager.session.isActive, manager.recentReceivedFileName != nil {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("Received")
                            .font(QuickTunnelTypography.status)
                    }
                    .foregroundStyle(QuickTunnelPalette.activeGreen)
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .nativeLiquidGlassCapsule(
                        tint: QuickTunnelPalette.activeGreen.opacity(0.18),
                        interactive: false,
                        borderColor: QuickTunnelPalette.activeGreen.opacity(0.38),
                        borderWidth: 0.6
                    )
                    .transition(.opacity)
                }

                Spacer(minLength: 8)

                if manager.session.isActive {
                    HeaderModeSelector(selectedMode: manager.mode) { newMode in
                        cancelStopConfirmation()
                        manager.setMode(newMode)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
            }
        }
    }

    private func soloActiveView(payload: PreparedPayload) -> some View {
        let tunnelURL = manager.shareURL?.absoluteString ?? ""

        return HStack(alignment: .center, spacing: DroppySpacing.md) {
            ZStack {
                if let qrImage = manager.qrImage {
                    Image(nsImage: qrImage)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 78, height: 78)
                        .id(tunnelURL)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
            }
            .frame(width: 86, height: 86)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.15), lineWidth: 0.75)
            }
            .animation(.easeInOut(duration: 0.22), value: tunnelURL)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: payloadIconName(for: payload))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(
                            payload.mode == .web
                                ? Color(red: 50.0 / 255.0, green: 173.0 / 255.0, blue: 230.0 / 255.0)
                                : QuickTunnelPalette.macOSBlue
                        )

                    CompactFileNameView(fileName: payload.downloadFileName, fontSize: 13)

                    TelemetryMetricCapsule(payload: payload, manager: manager)

                    Spacer(minLength: 0)
                }
                .animation(.easeInOut(duration: 0.22), value: payload.downloadFileName)

                HStack(spacing: DroppySpacing.md) {
                    HStack(spacing: 4) {
                        Image(systemName: "clock")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(QuickTunnelPalette.macOSBlue)
                        Text(verbatim: manager.session.telemetry.elapsedCompactFormatted)
                            .font(QuickTunnelTypography.technical)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                    }

                    ConnectionsPopoverButton(manager: manager, showGlassChrome: false)

                    Spacer(minLength: 0)
                }

                Group {
                    if let pending = manager.pendingRequests.first {
                        NativeLiquidGlassContainer(spacing: DroppySpacing.sm) {
                            HStack(spacing: DroppySpacing.sm) {
                                Button {
                                    manager.approveRequest(token: pending.id)
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 11.5, weight: .bold))
                                        Text("Approve")
                                    }
                                }
                                .buttonStyle(GlassCapsuleButtonStyle(role: .confirmedGreen, height: 32))
                                .transition(.opacity.combined(with: .scale(scale: 0.96)))

                                Button {
                                    manager.denyRequest(token: pending.id)
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 11.5, weight: .bold))
                                        Text("Deny")
                                    }
                                }
                                .buttonStyle(GlassCapsuleButtonStyle(role: .stopRed, height: 32))
                                .transition(.opacity.combined(with: .scale(scale: 0.96)))

                                Spacer(minLength: 0)
                            }
                        }
                    } else {
                        TunnelActionBar(
                            manager: manager,
                            isConfirmingStop: $isConfirmingStop,
                            height: 33,
                            compact: false
                        ) {
                            manager.stopTunnel()
                        }
                    }
                }
                .animation(.spring(response: 0.30, dampingFraction: 0.80), value: manager.pendingRequests.first?.id)
            }
        }
    }

    private var splitExpandedView: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let errorMessage = manager.errorMessage {
                TunnelErrorBanner(message: errorMessage) {
                    manager.clearError()
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            if visualPhase == .active, let payload = manager.payload {
                Group {
                    if let pending = manager.pendingRequests.first {
                        splitPendingPINView(pending: pending)
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    } else if showSplitControls {
                        splitControlPanelView(payload: payload)
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    } else {
                        splitHorizontalMainView(payload: payload)
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    }
                }
                .animation(.spring(response: 0.28, dampingFraction: 0.84), value: showSplitControls)
                .animation(.spring(response: 0.28, dampingFraction: 0.84), value: manager.pendingRequests.first?.id)
            } else {
                MinimalPlusDropZone(
                    compact: true,
                    isTargeted: isDropTargeted
                ) {
                    manager.openFilePicker()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func splitHorizontalMainView(payload: PreparedPayload) -> some View {
        let tunnelURL = manager.shareURL?.absoluteString ?? ""

        return HStack(alignment: .center, spacing: 10) {
            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                    showSplitControls = true
                }
            } label: {
                ZStack {
                    if let qrImage = manager.qrImage {
                        Image(nsImage: qrImage)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 90, height: 90)
                            .id(tunnelURL)
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    }
                }
                .frame(width: 102, height: 102)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75)
                }
                .animation(.easeInOut(duration: 0.22), value: tunnelURL)
            }
            .buttonStyle(.plain)
            .help("Tap QR to open controls")

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    splitStatusPill(isPending: false, label: "Active")
                    HeaderModeSelector(selectedMode: manager.mode, compact: true) { newMode in
                        cancelStopConfirmation()
                        manager.setMode(newMode)
                    }
                    Spacer(minLength: 0)
                }

                Spacer(minLength: 4)

                HStack(spacing: 5) {
                    Image(systemName: payloadIconName(for: payload))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(QuickTunnelPalette.macOSBlue)
                    splitFileNameBadge(fileName: payload.downloadFileName)
                    Spacer(minLength: 0)
                }

                Spacer(minLength: 4)

                SplitMetricsPopoverPill(manager: manager)
            }
            .frame(height: 102)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func splitControlPanelView(payload: PreparedPayload) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                splitStatusPill(isPending: false, label: "Active")
                HeaderModeSelector(selectedMode: manager.mode, compact: true) { newMode in
                    cancelStopConfirmation()
                    manager.setMode(newMode)
                }
                Spacer(minLength: 4)
                Button {
                    cancelStopConfirmation()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                        showSplitControls = false
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "qrcode")
                            .font(.system(size: 10, weight: .semibold))
                        Text("QR")
                            .font(QuickTunnelTypography.status)
                    }
                    .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(Capsule().fill(Color.white.opacity(0.10)))
                    .overlay {
                        Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
                    }
                }
                .buttonStyle(.plain)
                .help("Back to QR code")
            }

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                Image(systemName: payloadIconName(for: payload))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(QuickTunnelPalette.macOSBlue)
                splitFileNameBadge(fileName: payload.downloadFileName)
                Spacer(minLength: 4)
                SplitMetricsPopoverPill(manager: manager)
            }

            Spacer(minLength: 4)

            TunnelActionBar(
                manager: manager,
                isConfirmingStop: $isConfirmingStop,
                height: 30,
                compact: false
            ) {
                manager.stopTunnel()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func splitPendingPINView(pending: PendingApprovalRequest) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                splitStatusPill(isPending: true, label: "Pending")
                Text(verbatim: pending.deviceLabel)
                    .font(QuickTunnelTypography.status)
                    .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }

            Spacer(minLength: 6)

            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(LEDTokens.pendingAmber)
                    Text(verbatim: "PIN \(pending.code)")
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background {
                    Capsule()
                        .fill(LEDTokens.pendingAmber.opacity(0.20))
                        .overlay {
                            Capsule().strokeBorder(LEDTokens.pendingAmber.opacity(0.55), lineWidth: 0.75)
                        }
                }

                Button {
                    manager.approveRequest(token: pending.id)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                        Text("Approve")
                    }
                }
                .buttonStyle(GlassCapsuleButtonStyle(role: .confirmedGreen, height: 34))

                Button {
                    manager.denyRequest(token: pending.id)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                        Text("Deny")
                    }
                }
                .buttonStyle(GlassCapsuleButtonStyle(role: .stopRed, height: 34))

                Spacer(minLength: 0)
            }

            Spacer(minLength: 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var ultraCompactVerticalView: some View {
        VStack(spacing: 6) {
            if let errorMessage = manager.errorMessage {
                TunnelErrorBanner(message: errorMessage) {
                    manager.clearError()
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            if visualPhase == .active {
                Group {
                    if let pending = manager.pendingRequests.first {
                        ultraCompactPendingPINView(pending: pending)
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    } else if showSplitControls {
                        ultraCompactControlsView
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    } else {
                        ultraCompactQRView
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    }
                }
                .animation(.spring(response: 0.28, dampingFraction: 0.84), value: showSplitControls)
                .animation(.spring(response: 0.28, dampingFraction: 0.84), value: manager.pendingRequests.first?.id)
            } else {
                MinimalPlusDropZone(
                    compact: true,
                    isTargeted: isDropTargeted
                ) {
                    manager.openFilePicker()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private var ultraCompactQRView: some View {
        VStack(spacing: 6) {
            splitStatusPill(isPending: false, label: "Active")

            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                    showSplitControls = true
                }
            } label: {
                if let qrImage = manager.qrImage {
                    Image(nsImage: qrImage)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 72, height: 72)
                        .padding(5)
                        .frame(width: 82, height: 82)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.white)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75)
                        }
                }
            }
            .buttonStyle(.plain)
            .help("Tap QR to open controls")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private var ultraCompactControlsView: some View {
        VStack(spacing: 6) {
            SplitMetricsPopoverPill(manager: manager, compactDuration: true)

            TunnelActionBar(
                manager: manager,
                isConfirmingStop: $isConfirmingStop,
                height: 26,
                compact: true
            ) {
                manager.stopTunnel()
            }

            Button {
                cancelStopConfirmation()
                withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                    showSplitControls = false
                }
            } label: {
                Text("← QR")
                    .font(QuickTunnelTypography.status)
                    .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Back to QR code")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private func ultraCompactPendingPINView(pending: PendingApprovalRequest) -> some View {
        VStack(spacing: 6) {
            splitStatusPill(isPending: true, label: "Pending")

            HStack(spacing: 4) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(LEDTokens.pendingAmber)
                Text(verbatim: "PIN \(pending.code)")
                    .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background {
                Capsule()
                    .fill(LEDTokens.pendingAmber.opacity(0.20))
                    .overlay {
                        Capsule().strokeBorder(LEDTokens.pendingAmber.opacity(0.55), lineWidth: 0.75)
                    }
            }

            HStack(spacing: 6) {
                Button {
                    manager.approveRequest(token: pending.id)
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                }
                .buttonStyle(GlassCapsuleButtonStyle(role: .confirmedGreen, height: 28))
                .accessibilityLabel("Approve")

                Button {
                    manager.denyRequest(token: pending.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                }
                .buttonStyle(GlassCapsuleButtonStyle(role: .stopRed, height: 28))
                .accessibilityLabel("Deny")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private func splitStatusPill(isPending: Bool, label: String) -> some View {
        let statusColor: Color = {
            if manager.session.hasError { return QuickTunnelPalette.errorRed }
            if isPending { return LEDTokens.pendingAmber }
            return Color.white
        }()

        return HStack(spacing: 2) {
            if manager.session.isActive || manager.session.hasError {
                PulsingStatusLED(
                    status: manager.session.status,
                    size: 8,
                    isPendingApproval: isPending
                )
            } else {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(QuickTunnelPalette.macOSBlue)
                    .padding(.leading, 5)
            }

            Text(label)
                .font(QuickTunnelTypography.status)
                .foregroundStyle(statusColor)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.trailing, 8)
        }
        .frame(height: 26)
        .nativeLiquidGlassCapsule(
            tint: isPending ? LEDTokens.pendingAmber.opacity(0.24) : Color.white.opacity(0.14),
            interactive: false,
            borderColor: isPending ? LEDTokens.pendingAmber.opacity(0.45) : Color.white.opacity(0.22),
            borderWidth: 0.75
        )
        .fixedSize(horizontal: true, vertical: false)
    }

    private func splitFileNameBadge(fileName: String) -> some View {
        let parts = FileDisplayHelper.splitFileName(fileName)

        return HStack(spacing: 4) {
            Text(verbatim: parts.base)
                .font(QuickTunnelTypography.control)
                .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                .lineLimit(1)
                .truncationMode(.middle)
                .layoutPriority(0)

            if let ext = parts.extBadge {
                Text(verbatim: ext)
                    .font(QuickTunnelTypography.technical)
                    .monospacedDigit()
                    .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(Color.white.opacity(0.10))
                    )
                    .layoutPriority(1)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func payloadIconName(for payload: PreparedPayload) -> String {
        FileDisplayHelper.iconName(for: payload)
    }
}
