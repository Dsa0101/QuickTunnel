import AppKit
import DroppyKit
import DroppySystemCore
import SwiftUI

struct HeaderModeSelector: View {
    let selectedMode: TunnelMode
    var compact: Bool = false
    let onSelect: (TunnelMode) -> Void

    @Namespace private var modeNamespace
    @State private var pressedMode: TunnelMode?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(TunnelMode.allCases) { item in
                let isSelected = item == selectedMode
                let isPressed = pressedMode == item

                Button {
                    selectMode(item)
                } label: {
                    HStack(alignment: .center, spacing: compact ? 3 : 4) {
                        if !compact {
                            Image(systemName: item.systemImage)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(
                                    isSelected
                                        ? (item == .web
                                            ? Color(red: 50.0 / 255.0, green: 173.0 / 255.0, blue: 230.0 / 255.0)
                                            : QuickTunnelPalette.macOSBlue)
                                        : Color.white.opacity(0.65)
                                )
                        }
                        Text(item.title)
                            .font(compact ? .system(size: 10.5, weight: .semibold, design: .rounded) : QuickTunnelTypography.control)
                            .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.70))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .zIndex(1)
                    .padding(.horizontal, compact ? 7 : 11)
                    .frame(height: compact ? 19 : 24)
                    .contentShape(Rectangle())
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(Color.white.opacity(0.18))
                                .overlay {
                                    Capsule()
                                        .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.6)
                                }
                                .matchedGeometryEffect(id: "activeModePill", in: modeNamespace)
                                .zIndex(0)
                        }
                    }
                    .opacity(isPressed ? 0.84 : 1.0)
                }
                .buttonStyle(.plain)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in
                            if pressedMode != item {
                                withAnimation(.spring(response: 0.2, dampingFraction: 0.78)) {
                                    pressedMode = item
                                }
                            }
                        }
                        .onEnded { _ in
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                                pressedMode = nil
                            }
                        }
                )
            }
        }
        .padding(3)
        .nativeLiquidGlassCapsule(
            tint: Color.white.opacity(0.08),
            interactive: true,
            borderColor: Color.white.opacity(0.18),
            borderWidth: 0.75
        )
        .fixedSize(horizontal: true, vertical: false)
        .layoutPriority(2)
        .simultaneousGesture(
            DragGesture(minimumDistance: 4)
                .onEnded { value in
                    if value.translation.width > 10, selectedMode != .web {
                        selectMode(.web)
                    } else if value.translation.width < -10, selectedMode != .file {
                        selectMode(.file)
                    }
                }
        )
    }

    private func selectMode(_ target: TunnelMode) {
        guard target != selectedMode else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
            onSelect(target)
        }
    }
}

struct CompactFileNameView: View {
    let fileName: String
    let fontSize: CGFloat

    var body: some View {
        let parts = FileDisplayHelper.splitFileName(fileName)
        HStack(spacing: 4) {
            Text(verbatim: parts.base)
                .font(QuickTunnelTypography.control)
                .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                .lineLimit(1)
                .truncationMode(.tail)

            if let extBadge = parts.extBadge {
                Text(verbatim: extBadge)
                    .font(QuickTunnelTypography.technical)
                    .monospacedDigit()
                    .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(Color.white.opacity(0.10))
                    )
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct TelemetryMetricCapsule: View {
    let payload: PreparedPayload
    let manager: QuickTunnelManager

    @State private var isHovering = false
    @State private var showFileInfoPopover = false

    private var pendingRequest: PendingApprovalRequest? {
        manager.pendingRequests.first
    }

    private var isShowingPendingPIN: Bool {
        pendingRequest != nil
    }

    private var currentIcon: String {
        isShowingPendingPIN ? "lock.shield" : "doc"
    }

    private var currentLabel: String {
        if let req = pendingRequest {
            return "PIN \(req.code)"
        }
        return payload.formattedSize
    }

    private var iconColor: Color {
        if isShowingPendingPIN {
            return Color(red: 1.0, green: 159.0 / 255.0, blue: 10.0 / 255.0)
        }
        return QuickTunnelPalette.macOSBlue
    }

    private var capsuleTint: Color {
        if isShowingPendingPIN {
            return Color(red: 1.0, green: 159.0 / 255.0, blue: 10.0 / 255.0).opacity(isHovering ? 0.32 : 0.24)
        }
        return Color.white.opacity(isHovering ? 0.17 : 0.12)
    }

    private var borderTopColor: Color {
        if isShowingPendingPIN {
            return Color(red: 1.0, green: 159.0 / 255.0, blue: 10.0 / 255.0).opacity(0.55)
        }
        return Color.white.opacity(isHovering ? 0.28 : 0.20)
    }

    private var portTooltip: String {
        if let req = pendingRequest {
            return "\(req.deviceLabel) requesting access"
        }
        if let port = manager.session.activePort, port > 0 {
            return "Port \(port)"
        }
        return payload.formattedSize
    }

    var body: some View {
        Button {
            guard !isShowingPendingPIN else { return }
            manager.playTapHaptic()
            showFileInfoPopover.toggle()
        } label: {
            let content = HStack(spacing: 4) {
                Image(systemName: currentIcon)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(iconColor)
                    .contentTransition(.symbolEffect(.replace))
                Text(verbatim: currentLabel)
                    .font(QuickTunnelTypography.technical)
                    .monospacedDigit()
                    .foregroundStyle(Color.white)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 9)
            .frame(height: 24)

            content
                .background {
                    Capsule().fill(capsuleTint)
                }
                .overlay {
                    Capsule().strokeBorder(borderTopColor, lineWidth: 0.75)
                }
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
        .layoutPriority(2)
        .onHover { isHovering = $0 }
        .help(portTooltip)
        .accessibilityLabel("Tunnel size: \(currentLabel)")
        .animation(.spring(response: 0.28, dampingFraction: 0.78), value: pendingRequest?.id)
        .popover(isPresented: $showFileInfoPopover, arrowEdge: .bottom) {
            TunnelFileInfoPopoverContent(payload: payload, manager: manager)
        }
    }
}

private struct TunnelFileInfoPopoverContent: View {
    let payload: PreparedPayload
    let manager: QuickTunnelManager

    private var exactByteCount: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        let formatted = formatter.string(from: NSNumber(value: payload.byteSize)) ?? "\(payload.byteSize)"
        return "\(payload.formattedSize) (\(formatted) bytes)"
    }

    private var itemsSummary: String {
        let count = max(1, payload.itemCount)
        return count == 1 ? "1 item" : "\(count) items"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: FileDisplayHelper.iconName(for: payload))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(QuickTunnelPalette.macOSBlue)
                Text("Tunnel Info")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                if let port = manager.session.activePort, port > 0 {
                    let portLabel = Text(verbatim: ":\(port)")
                        .font(QuickTunnelTypography.technical)
                        .monospacedDigit()
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)

                    Group {
                        if #available(macOS 26.0, *) {
                            portLabel
                                .background {
                                    Capsule()
                                        .fill(Color.clear)
                                        .glassEffect(.regular.tint(Color.black.opacity(0.45)), in: Capsule())
                                }
                                .overlay {
                                    Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                                }
                        } else {
                            portLabel
                                .background(Capsule().fill(Color.white.opacity(0.12)))
                                .overlay {
                                    Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                                }
                        }
                    }
                    .environment(\.colorScheme, .dark)
                }
            }

            if let urlString = manager.shareURL?.absoluteString {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Local URL")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                    Text(verbatim: urlString)
                        .font(QuickTunnelTypography.technical)
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Size")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                    Text(verbatim: exactByteCount)
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 2) {
                    Text("Files")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                    Text(verbatim: itemsSummary)
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }
            }
        }
        .padding(14)
        .frame(minWidth: 245, maxWidth: 290)
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
    }
}

struct ConnectionsPopoverButton: View {
    let manager: QuickTunnelManager
    let showGlassChrome: Bool

    @State private var isPresented = false
    @State private var isHovering = false

    var body: some View {
        Button {
            manager.playTapHaptic()
            isPresented.toggle()
        } label: {
            let label = HStack(spacing: 4) {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(QuickTunnelPalette.macOSBlue)
                Text(verbatim: manager.connectionsDisplayText)
                    .font(QuickTunnelTypography.technical)
                    .monospacedDigit()
                    .foregroundStyle(
                        isHovering || isPresented
                            ? AdaptiveColors.notchSurfacePrimaryText
                            : AdaptiveColors.notchSurfaceSecondaryText
                    )
                    .lineLimit(1)
            }
            .padding(.horizontal, showGlassChrome ? 10 : 7)
            .frame(height: showGlassChrome ? 26 : 22)

            if showGlassChrome {
                label.nativeLiquidGlass(cornerRadius: 8)
            } else {
                label
                    .background(
                        Capsule()
                            .fill(Color.white.opacity(isHovering || isPresented ? 0.10 : 0.04))
                    )
                    .overlay {
                        Capsule()
                            .strokeBorder(
                                Color.white.opacity(isHovering || isPresented ? 0.18 : 0.08),
                                lineWidth: 0.5
                            )
                    }
            }
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help("View and manage connected devices")
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            ConnectedDevicesPopoverContent(manager: manager)
        }
    }
}

struct SplitMetricsPopoverPill: View {
    let manager: QuickTunnelManager
    var compactDuration: Bool = false

    @State private var isPresented = false
    @State private var isHovering = false

    private var userCount: Int {
        max(manager.approvedSessions.count, max(manager.session.connectedClients, manager.session.totalServedRequests))
    }

    private var formattedElapsed: String {
        manager.session.telemetry.elapsedCompactFormatted
    }

    var body: some View {
        Button {
            manager.playTapHaptic()
            isPresented.toggle()
        } label: {
            HStack(spacing: 6) {
                HStack(spacing: 3) {
                    Image(systemName: "clock")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(QuickTunnelPalette.macOSBlue)
                    Text(verbatim: formattedElapsed)
                        .font(QuickTunnelTypography.technical)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                }

                Text("·")
                    .font(QuickTunnelTypography.technical)
                    .foregroundStyle(Color.white.opacity(0.35))

                HStack(spacing: 3) {
                    Image(systemName: "person.2.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(QuickTunnelPalette.macOSBlue)
                    Text(verbatim: "\(userCount)")
                        .font(QuickTunnelTypography.technical)
                        .monospacedDigit()
                        .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 26)
            .nativeLiquidGlassCapsule(
                tint: Color.white.opacity(isHovering || isPresented ? 0.16 : 0.10),
                interactive: true,
                borderColor: Color.white.opacity(isHovering || isPresented ? 0.26 : 0.18),
                borderWidth: 0.6
            )
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
        .onHover { isHovering = $0 }
        .help("View connected devices and revoke access")
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            ConnectedDevicesPopoverContent(manager: manager)
        }
    }
}

struct ConnectedDevicesPopoverContent: View {
    let manager: QuickTunnelManager

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(QuickTunnelPalette.macOSBlue)
                Text("Connected Devices")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text("\(manager.approvedSessions.count)")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
            }

            if manager.approvedSessions.isEmpty {
                Text("No authenticated devices yet.")
                    .font(.system(size: 12, weight: .regular, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 6) {
                    ForEach(manager.approvedSessions) { device in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(QuickTunnelPalette.activeGreen)
                                .frame(width: 7, height: 7)

                            VStack(alignment: .leading, spacing: 1) {
                                Text(verbatim: device.deviceLabel)
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(verbatim: "Connected at \(device.formattedTime)")
                                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }

                            Spacer(minLength: 8)

                            Button {
                                manager.revokeSession(device.id)
                            } label: {
                                Text("Revoke")
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundStyle(QuickTunnelPalette.errorRed)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(
                                        Capsule()
                                            .fill(QuickTunnelPalette.stopTintRed.opacity(0.18))
                                    )
                                    .overlay {
                                        Capsule()
                                            .strokeBorder(QuickTunnelPalette.errorRed.opacity(0.35), lineWidth: 0.5)
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.white.opacity(0.05))
                        )
                    }
                }
            }
        }
        .padding(14)
        .frame(minWidth: 250, maxWidth: 290)
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
    }
}

struct TunnelErrorBanner: View {
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: DroppySpacing.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(QuickTunnelPalette.errorRed)

            Text(message)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(AdaptiveColors.notchSurfaceSecondaryText)
                    .frame(width: 24, height: 24)
                    .nativeLiquidGlassCircle()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss error")
        }
        .padding(.horizontal, DroppySpacing.smd)
        .padding(.vertical, DroppySpacing.sm)
        .nativeLiquidGlass(
            cornerRadius: 12,
            tint: QuickTunnelPalette.stopTintRed.opacity(0.20)
        )
    }
}

struct MinimalPlusDropZone: View {
    let compact: Bool
    let isTargeted: Bool
    let action: () -> Void
    @State private var isHovering = false

    private static let blueAccent = Color(red: 0.04, green: 0.52, blue: 1.0)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

        Button(action: action) {
            let content = Group {
                if compact {
                    VStack(spacing: 6) {
                        dropIconCircle(diameter: 34)
                        Text(isTargeted ? "Release to share" : "Drop or click")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                    }
                } else {
                    HStack(spacing: 14) {
                        dropIconCircle(diameter: 38)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(isTargeted ? "Release to share" : "Drop or click to share")
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(Color.white)
                                .lineLimit(1)

                            Text("Files or folders over local Wi-Fi")
                                .font(.system(size: 11, weight: .regular, design: .rounded))
                                .foregroundStyle(Color.white.opacity(0.65))
                                .lineLimit(1)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .padding(.horizontal, DroppySpacing.md)
            .padding(.vertical, DroppySpacing.sm)

            Group {
                if #available(macOS 26.0, *) {
                    content
                        .background {
                            shape
                                .fill(Color.clear)
                                .glassEffect(
                                    .regular
                                        .tint(isTargeted ? Self.blueAccent.opacity(0.24) : Color.black.opacity(0.45))
                                        .interactive(),
                                    in: shape
                                )
                        }
                        .overlay {
                            dropZoneBorder(shape: shape)
                        }
                } else {
                    content
                        .background {
                            ZStack {
                                shape.fill(.regularMaterial)
                                shape.fill(Color.black.opacity(0.28))
                                if isTargeted {
                                    shape.fill(Self.blueAccent.opacity(0.20))
                                }
                            }
                        }
                        .overlay {
                            dropZoneBorder(shape: shape)
                        }
                        .clipShape(shape)
                }
            }
            .environment(\.colorScheme, .dark)
            .contentShape(shape)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isTargeted)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isHovering)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .onChange(of: isTargeted) { _, targeted in
            if targeted {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
        }
        .accessibilityLabel("Drop or click to share files or folders")
    }

    private func dropIconCircle(diameter: CGFloat) -> some View {
        Image(systemName: isTargeted ? "arrow.down.circle.fill" : "plus")
            .font(.system(size: isTargeted ? 18 : 16, weight: .semibold))
            .foregroundStyle(isTargeted ? Color.white : Self.blueAccent)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: diameter, height: diameter)
            .background {
                Circle()
                    .fill(Self.blueAccent.opacity(isTargeted ? 0.42 : (isHovering ? 0.28 : 0.22)))
            }
            .overlay {
                Circle()
                    .strokeBorder(Self.blueAccent.opacity(isTargeted ? 0.75 : 0.42), lineWidth: 1)
            }
            .scaleEffect(isTargeted ? 1.08 : (isHovering ? 1.03 : 1.0))
    }

    @ViewBuilder
    private func dropZoneBorder(shape: RoundedRectangle) -> some View {
        if isTargeted {
            shape.strokeBorder(Self.blueAccent.opacity(0.90), lineWidth: 1.5)
        } else {
            shape.strokeBorder(
                Color.white.opacity(isHovering ? 0.30 : 0.16),
                lineWidth: 1
            )
        }
    }
}
