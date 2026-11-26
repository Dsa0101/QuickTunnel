import AppKit
import DroppyKit
import DroppySystemCore
import SwiftUI
import UniformTypeIdentifiers

struct QuickTunnelExpandedSurfaceView: View {
    let manager: QuickTunnelManager
    let context: ExpandedSurfaceContext

    @State private var isConfirmingStop = false
    @State private var isDropTargeted = false

    private var visualPhase: TunnelVisualPhase {
        if manager.session.hasError { return .error }
        if manager.session.isActive, manager.payload != nil { return .active }
        return .idle
    }

    private func cancelStopConfirmation() {
        guard isConfirmingStop else { return }
        withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
            isConfirmingStop = false
        }
    }

    private var safeSurfaceInsets: EdgeInsets {
        let usesNotch = context.surface == .builtInNotch
        let hostNotchHeight = manager.host?.environment.notchGeometry.closedHeight ?? DroppyShellMetrics.physicalNotchHeight
        let notchHeight = max(DroppyShellMetrics.physicalNotchHeight, hostNotchHeight)
        return DroppyShellMetrics.shelfContentInsets(
            usesNotchStyle: usesNotch,
            notchHeight: notchHeight
        )
    }

    var body: some View {
        let contentKey = "\(manager.mode.rawValue)-\(manager.shareURL?.absoluteString ?? "")"

        VStack(alignment: .leading, spacing: DroppySpacing.md) {
            if visualPhase != .idle {
                NativeLiquidGlassContainer(spacing: 8) {
                    HStack(spacing: DroppySpacing.sm) {
                        HStack(spacing: 2) {
                            PulsingStatusLED(
                                status: manager.session.status,
                                size: 9,
                                isPendingApproval: manager.session.hasPendingApproval
                            )
                            Text(statusTitle)
                                .font(QuickTunnelTypography.status)
                                .foregroundStyle(statusTitleColor)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.trailing, 8)
                        }
                        .frame(height: 26)
                        .nativeLiquidGlassCapsule(
                            tint: manager.session.hasPendingApproval ? LEDTokens.pendingAmber.opacity(0.14) : Color.white.opacity(0.05),
                            interactive: false,
                            borderColor: manager.session.hasPendingApproval ? LEDTokens.pendingAmber.opacity(0.45) : Color.white.opacity(0.14),
                            borderWidth: 0.6
                        )

                        if manager.session.isActive {
                            Text(verbatim: manager.session.telemetry.elapsedCompactFormatted)
                                .font(QuickTunnelTypography.technical)
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)

                            ConnectionsPopoverButton(manager: manager, showGlassChrome: true)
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

            if let errorMessage = manager.errorMessage {
                TunnelErrorBanner(message: errorMessage) {
                    manager.clearError()
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            Group {
                if visualPhase == .active, let payload = manager.payload {
                    HStack(alignment: .center, spacing: DroppySpacing.lg) {
                        ZStack {
                            if let qrImage = manager.qrImage {
                                Image(nsImage: qrImage)
                                    .interpolation(.none)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 136, height: 136)
                                    .padding(8)
                                    .background(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(Color.white)
                                    )
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.15), lineWidth: 0.75)
                                    }
                                    .id(contentKey)
                                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                            }
                        }
                        .animation(.spring(response: 0.36, dampingFraction: 0.84), value: contentKey)

                        VStack(alignment: .leading, spacing: DroppySpacing.sm) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 8) {
                                    Image(systemName: FileDisplayHelper.iconName(for: payload))
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(QuickTunnelPalette.macOSBlue)

                                    CompactFileNameView(fileName: payload.downloadFileName, fontSize: 14.5)

                                    TelemetryMetricCapsule(payload: payload, manager: manager)

                                    Spacer(minLength: 0)
                                }

                                Text(verbatim: payload.mode == .web ? "Web mode" : "File mode")
                                    .font(.system(size: 12, weight: .medium, design: .rounded))
                                    .foregroundStyle(AdaptiveColors.notchSurfaceTertiaryText)
                            }
                            .id("exp-meta-\(contentKey)")
                            .transition(.opacity)
                            .animation(.easeInOut(duration: 0.22), value: contentKey)

                            if let urlString = manager.shareURL?.absoluteString {
                                Text(verbatim: urlString)
                                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .padding(.horizontal, DroppySpacing.smd)
                                    .padding(.vertical, DroppySpacing.sm)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .nativeLiquidGlass(cornerRadius: 10)
                                    .id("exp-url-\(contentKey)")
                                    .transition(.opacity)
                                    .animation(.easeInOut(duration: 0.22), value: contentKey)
                            }

                            HStack(spacing: DroppySpacing.sm) {
                                if let pending = manager.pendingRequests.first {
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
                                } else {
                                    Button {
                                        cancelStopConfirmation()
                                        manager.copyShareURL()
                                    } label: {
                                        HStack(spacing: 5) {
                                            Image(systemName: manager.didJustCopyURL ? "checkmark" : "doc.on.doc")
                                                .font(.system(size: 11.5, weight: .semibold))
                                            Text(manager.didJustCopyURL ? "Copied" : "Copy link")
                                        }
                                        .contentTransition(.symbolEffect(.replace))
                                    }
                                    .buttonStyle(
                                        GlassCapsuleButtonStyle(
                                            role: manager.didJustCopyURL ? .confirmedGreen : .neutral,
                                            height: 32
                                        )
                                    )
                                    .transition(.opacity.combined(with: .scale(scale: 0.96)))

                                    TwoStepStopButton(
                                        isConfirming: $isConfirmingStop,
                                        height: 32,
                                        compact: false
                                    ) {
                                        manager.stopTunnel()
                                        manager.collapseExpandedSurface()
                                    }
                                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                                }

                                Spacer(minLength: 0)
                            }
                            .animation(.spring(response: 0.30, dampingFraction: 0.80), value: manager.pendingRequests.first?.id)
                        }
                    }
                } else if manager.errorMessage == nil {
                    MinimalPlusDropZone(compact: false, isTargeted: isDropTargeted) {
                        manager.openFilePicker()
                    }
                }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
        }
        .padding(.top, safeSurfaceInsets.top)
        .padding(.leading, safeSurfaceInsets.leading)
        .padding(.trailing, safeSurfaceInsets.trailing)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    cancelStopConfirmation()
                }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.84), value: visualPhase)
        .onChange(of: visualPhase) { _, newPhase in
            if newPhase != .active {
                cancelStopConfirmation()
            }
        }
        .onChange(of: manager.pendingRequests.first?.id) { _, _ in
            cancelStopConfirmation()
        }
        .onDrop(of: QuickTunnelDropTypes.accepted, isTargeted: $isDropTargeted) { providers in
            QuickTunnelDropTypes.handleDrop(providers, manager: manager)
        }
    }

    private var statusTitle: String {
        switch manager.session.status {
        case .active: return "Active"
        case .error: return "Error"
        case .idle: return "Quick Tunnel"
        }
    }

    private var statusTitleColor: Color {
        switch manager.session.status {
        case .active: return QuickTunnelPalette.activeGreen
        case .error: return QuickTunnelPalette.errorRed
        case .idle: return AdaptiveColors.notchSurfacePrimaryText
        }
    }
}

struct QuickTunnelSettingsView: View {
    let manager: QuickTunnelManager

    var body: some View {
        DropletSettingsPane {
            DropletSettingsCard {
                DropletToggleRow(
                    title: "Require approval code",
                    subtitle: "Clients must match a 4-digit code approved on your Mac before accessing files or web pages.",
                    isOn: Binding(
                        get: { manager.requireApprovalCode },
                        set: { manager.setRequireApprovalCode($0) }
                    )
                )
                DropletToggleRow(
                    title: "Keep shelf open while active",
                    subtitle: "Prevents Droppy from auto-collapsing the shelf while sharing.",
                    isOn: Binding(
                        get: { manager.keepsShelfOpenWhileActive },
                        set: { manager.setKeepsShelfOpenWhileActive($0) }
                    )
                )
                DropletToggleRow(
                    title: "HUD notifications in notch",
                    subtitle: "Shows brief notch notices when starting, copying a link, or stopping.",
                    isOn: Binding(
                        get: { manager.showsHUDNotifications },
                        set: { manager.setShowsHUDNotifications($0) }
                    )
                )
            }
        }
    }
}
