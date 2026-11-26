import AppKit
import DroppyKit
import DroppySystemCore
import SwiftUI
import UniformTypeIdentifiers

enum DesignTokens {
    enum Layout {
        static let fullWidthThreshold: CGFloat = 380
        static let ultraCompactWidthThreshold: CGFloat = 215
    }

    enum Motion {
        static let springSnappy: Animation = .spring(response: 0.24, dampingFraction: 0.85)
        static let springStandard: Animation = .spring(response: 0.28, dampingFraction: 0.78)
        static let springSplit: Animation = .spring(response: 0.28, dampingFraction: 0.84)
        static let springSurface: Animation = .spring(response: 0.38, dampingFraction: 0.84)
    }

    enum Timing {
        static let stopConfirmationTimeoutSeconds: Int = 3
        static let copyConfirmationDurationSeconds: Double = 1.5
    }
}

enum FileDisplayHelper {
    static func splitFileName(_ fileName: String) -> (base: String, extBadge: String?) {
        if fileName.hasSuffix("/") {
            let trimmed = String(fileName.dropLast())
            return (trimmed.isEmpty ? fileName : trimmed, "folder")
        }
        let nsName = fileName as NSString
        let ext = nsName.pathExtension
        let base = nsName.deletingPathExtension
        if !ext.isEmpty && !base.isEmpty {
            return (base, ".\(ext)")
        }
        return (fileName, nil)
    }

    static func iconName(for payload: PreparedPayload) -> String {
        if payload.isFolderSource || payload.isDirectoryRoot { return "folder.fill" }
        if payload.mode == .web { return "globe" }
        return payload.isTemporaryArchive ? "doc.zipper" : "doc.fill"
    }
}

enum QuickTunnelTypography {
    static let title: Font = .system(size: 13, weight: .semibold, design: .rounded)
    static let status: Font = .system(size: 11.5, weight: .medium, design: .rounded)
    static let control: Font = .system(size: 12.5, weight: .medium, design: .rounded)
    static let technical: Font = .system(size: 11.5, weight: .semibold, design: .monospaced)
}

enum QuickTunnelPalette {
    static let macOSBlue = Color(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 255.0 / 255.0)
    static let activeGreen = Color(red: 48.0 / 255.0, green: 209.0 / 255.0, blue: 88.0 / 255.0)
    static let stopTintRed = Color(red: 1.0, green: 59.0 / 255.0, blue: 48.0 / 255.0)
    static let errorRed = Color(red: 1.0, green: 69.0 / 255.0, blue: 58.0 / 255.0)
}

enum QuickTunnelDropTypes {

    static let accepted: [UTType] = [
        .fileURL,
        .folder,
        .directory,
        .archive,
        .zip,
        .content,
        .data,
        .item
    ]

    @MainActor
    static func handleDrop(_ providers: [NSItemProvider], manager: QuickTunnelManager) -> Bool {
        let validProviders = providers.filter { provider in
            accepted.contains { provider.hasItemConformingToTypeIdentifier($0.identifier) }
        }
        guard !validProviders.isEmpty else { return false }

        Task { @MainActor in
            var resolvedURLs: [URL] = []
            for provider in validProviders {
                if let url = await loadFileURL(from: provider) {
                    resolvedURLs.append(url)
                }
            }
            if !resolvedURLs.isEmpty {
                manager.handleDroppedURLs(resolvedURLs)
            }
        }
        return true
    }

    @MainActor
    private static func loadFileURL(from provider: NSItemProvider) async -> URL? {
        let preferredType = accepted
            .first(where: { provider.hasItemConformingToTypeIdentifier($0.identifier) })?
            .identifier ?? UTType.fileURL.identifier

        return await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: preferredType, options: nil) { item, _ in
                if let data = item as? Data,
                   let url = URL(dataRepresentation: data, relativeTo: nil) {
                    continuation.resume(returning: url)
                } else if let url = item as? URL {
                    continuation.resume(returning: url)
                } else if let path = item as? String, let url = URL(string: path) {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}

enum TunnelVisualPhase: Equatable {
    case idle
    case active
    case error
}

struct NativeLiquidGlassContainer<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = 8, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

struct NativeLiquidGlassModifier: ViewModifier {
    let cornerRadius: CGFloat
    let tint: Color?
    let interactive: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let glassTint = tint ?? Color.black.opacity(0.55)
        if #available(macOS 26.0, *) {
            content
                .background {
                    shape
                        .fill(Color.clear)
                        .glassEffect(
                            interactive ? .regular.tint(glassTint).interactive() : .regular.tint(glassTint),
                            in: shape
                        )
                }
        } else {
            content
                .background {
                    ZStack {
                        shape.fill(.regularMaterial)
                        shape.fill(glassTint)
                    }
                }
                .overlay {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.22),
                                Color.white.opacity(0.06)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
                }
                .clipShape(shape)
        }
    }
}

struct NativeLiquidGlassCapsuleModifier: ViewModifier {
    let tint: Color?
    let interactive: Bool
    let borderColor: Color?
    let borderWidth: CGFloat

    func body(content: Content) -> some View {
        let fill = tint ?? Color.white.opacity(0.12)
        content
            .background {
                Capsule().fill(fill)
            }
            .overlay {
                Capsule().strokeBorder(
                    borderColor ?? Color.white.opacity(0.20),
                    lineWidth: borderWidth
                )
            }
            .clipShape(Capsule())
    }
}

struct NativeLiquidGlassCircleModifier: ViewModifier {
    let tint: Color?

    func body(content: Content) -> some View {
        let fill = tint ?? Color.white.opacity(0.12)
        content
            .background {
                Circle().fill(fill)
            }
            .overlay {
                Circle().strokeBorder(Color.white.opacity(0.20), lineWidth: 0.75)
            }
            .clipShape(Circle())
    }
}

extension View {
    func nativeLiquidGlass(cornerRadius: CGFloat = 14, tint: Color? = nil, interactive: Bool = true) -> some View {
        modifier(NativeLiquidGlassModifier(cornerRadius: cornerRadius, tint: tint, interactive: interactive))
    }

    func nativeLiquidGlassCapsule(
        tint: Color? = nil,
        interactive: Bool = false,
        borderColor: Color? = nil,
        borderWidth: CGFloat = 0.75
    ) -> some View {
        modifier(
            NativeLiquidGlassCapsuleModifier(
                tint: tint,
                interactive: interactive,
                borderColor: borderColor,
                borderWidth: borderWidth
            )
        )
    }

    func nativeLiquidGlassCircle(tint: Color? = nil) -> some View {
        modifier(NativeLiquidGlassCircleModifier(tint: tint))
    }
}

enum GlassCapsuleRole: Equatable {
    case neutral
    case confirmedGreen
    case stopRed
    case stopRedHighContrast
    case stopConfirmRed
}

struct GlassCapsuleButtonStyle: ButtonStyle {
    let role: GlassCapsuleRole
    let height: CGFloat

    init(role: GlassCapsuleRole = .neutral, height: CGFloat = 32) {
        self.role = role
        self.height = height
    }

    func makeBody(configuration: Configuration) -> some View {
        GlassCapsuleButtonBody(
            configuration: configuration,
            role: role,
            height: height
        )
    }
}

private struct GlassCapsuleButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let role: GlassCapsuleRole
    let height: CGFloat
    @State private var isHovering = false

    private var foregroundColor: Color {
        switch role {
        case .neutral:
            return Color.white
        case .confirmedGreen:
            return QuickTunnelPalette.activeGreen
        case .stopRed:
            return Color(red: 1.0, green: 0.45, blue: 0.42)
        case .stopRedHighContrast, .stopConfirmRed:
            return Color.white
        }
    }

    private var tintFill: Color {
        switch role {
        case .neutral:
            let alpha = configuration.isPressed ? 0.24 : (isHovering ? 0.18 : 0.14)
            return Color.white.opacity(alpha)
        case .confirmedGreen:
            let alpha = configuration.isPressed ? 0.36 : (isHovering ? 0.30 : 0.24)
            return QuickTunnelPalette.activeGreen.opacity(alpha)
        case .stopRed:
            let alpha = configuration.isPressed ? 0.44 : (isHovering ? 0.36 : 0.28)
            return Color(red: 1.0, green: 0.27, blue: 0.23).opacity(alpha)
        case .stopRedHighContrast:
            let alpha = configuration.isPressed ? 0.56 : (isHovering ? 0.46 : 0.38)
            return Color(red: 1.0, green: 0.27, blue: 0.23).opacity(alpha)
        case .stopConfirmRed:
            let alpha = configuration.isPressed ? 0.85 : (isHovering ? 0.72 : 0.62)
            return QuickTunnelPalette.stopTintRed.opacity(alpha)
        }
    }

    private var borderColor: Color {
        switch role {
        case .neutral:
            return Color.white.opacity(isHovering ? 0.30 : 0.22)
        case .confirmedGreen:
            return QuickTunnelPalette.activeGreen.opacity(0.48)
        case .stopRed:
            return Color(red: 1.0, green: 0.27, blue: 0.23).opacity(0.48)
        case .stopRedHighContrast:
            return QuickTunnelPalette.errorRed.opacity(0.55)
        case .stopConfirmRed:
            return Color.white.opacity(0.34)
        }
    }

    private var borderLineWidth: CGFloat {
        role == .stopRed ? 1.0 : 0.75
    }

    var body: some View {
        let baseLabel = configuration.label
            .font(QuickTunnelTypography.control)
            .foregroundStyle(foregroundColor)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 14)
            .frame(height: height)

        baseLabel
            .background {
                Capsule().fill(tintFill)
            }
            .overlay {
                Capsule().strokeBorder(borderColor, lineWidth: borderLineWidth)
            }
            .clipShape(Capsule())
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
            .animation(.spring(response: 0.24, dampingFraction: 0.85), value: role)
            .animation(.easeOut(duration: 0.15), value: isHovering)
            .onHover { isHovering = $0 }
    }
}
