#!/usr/bin/env swift

import AppKit
import CoreGraphics
import Foundation
import SwiftUI

struct TunnelBridgeGlyph: View {
    let size: CGFloat

    private var s: CGFloat { size / 1024.0 }

    private var electricBlue: Color { Color(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 255.0 / 255.0) }
    private var vibrantCyan: Color { Color(red: 50.0 / 255.0, green: 173.0 / 255.0, blue: 230.0 / 255.0) }

    var body: some View {
        ZStack {

            glyphGeometry
                .foregroundStyle(
                    LinearGradient(
                        colors: [vibrantCyan.opacity(0.65), electricBlue.opacity(0.55)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .blur(radius: max(1.5, 28.0 * s))

            glyphGeometry
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.white, Color(red: 0.90, green: 0.96, blue: 1.0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .shadow(color: Color.black.opacity(0.55), radius: max(1.0, 16.0 * s), x: 0, y: max(0.5, 10.0 * s))
                .shadow(color: vibrantCyan.opacity(0.32), radius: max(0.8, 10.0 * s), x: 0, y: 0)
        }
        .frame(width: size, height: size)
    }

    private var glyphGeometry: some View {
        Canvas { ctx, canvasSize in
            let w = canvasSize.width
            let h = canvasSize.height
            let cx = w * 0.5
            let cy = h * 0.5
            let unit = min(w, h)

            let strokeWidth = max(1.6, unit * 0.068)
            let centerDotRadius = unit * 0.092

            let whiteGrad = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [Color.white, Color(red: 0.90, green: 0.97, blue: 1.0)]),
                startPoint: CGPoint(x: cx, y: cy - unit * 0.36),
                endPoint: CGPoint(x: cx, y: cy + unit * 0.36)
            )
            let cyanBlueGrad = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [vibrantCyan, electricBlue]),
                startPoint: CGPoint(x: cx - unit * 0.14, y: cy - unit * 0.14),
                endPoint: CGPoint(x: cx + unit * 0.14, y: cy + unit * 0.14)
            )

            let innerRadius = unit * 0.215
            var innerLeft = Path()
            innerLeft.addArc(center: CGPoint(x: cx, y: cy), radius: innerRadius, startAngle: .degrees(135), endAngle: .degrees(225), clockwise: false)
            var innerRight = Path()
            innerRight.addArc(center: CGPoint(x: cx, y: cy), radius: innerRadius, startAngle: .degrees(-45), endAngle: .degrees(45), clockwise: false)

            ctx.stroke(innerLeft, with: whiteGrad, style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round))
            ctx.stroke(innerRight, with: whiteGrad, style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round))

            let outerRadius = unit * 0.355
            var outerLeft = Path()
            outerLeft.addArc(center: CGPoint(x: cx, y: cy), radius: outerRadius, startAngle: .degrees(132), endAngle: .degrees(228), clockwise: false)
            var outerRight = Path()
            outerRight.addArc(center: CGPoint(x: cx, y: cy), radius: outerRadius, startAngle: .degrees(-48), endAngle: .degrees(48), clockwise: false)

            ctx.stroke(outerLeft, with: whiteGrad, style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round))
            ctx.stroke(outerRight, with: whiteGrad, style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round))

            let coreRingRadius = centerDotRadius * 1.18
            let coreRing = Path(ellipseIn: CGRect(
                x: cx - coreRingRadius,
                y: cy - coreRingRadius,
                width: coreRingRadius * 2,
                height: coreRingRadius * 2
            ))
            ctx.fill(coreRing, with: cyanBlueGrad)

            let coreDot = Path(ellipseIn: CGRect(
                x: cx - centerDotRadius * 0.72,
                y: cy - centerDotRadius * 0.72,
                width: centerDotRadius * 1.44,
                height: centerDotRadius * 1.44
            ))
            ctx.fill(coreDot, with: whiteGrad)
        }
    }
}

struct LiquidGlassAppIconView: View {
    let canvasSize: CGFloat

    private var squircleSize: CGFloat {
        canvasSize * (824.0 / 1024.0)
    }

    private var cornerRadius: CGFloat {
        squircleSize * 0.2237
    }

    private var scaleFactor: CGFloat {
        canvasSize / 1024.0
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        ZStack {
            Color.clear

            ZStack {

                shape
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color(red: 0x0D / 255.0, green: 0x11 / 255.0, blue: 0x17 / 255.0), location: 0.0),
                                .init(color: Color(red: 0x11 / 255.0, green: 0x16 / 255.0, blue: 0x20 / 255.0), location: 0.52),
                                .init(color: Color(red: 0x16 / 255.0, green: 0x1B / 255.0, blue: 0x26 / 255.0), location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                shape
                    .fill(
                        RadialGradient(
                            stops: [
                                .init(color: Color(red: 50.0 / 255.0, green: 173.0 / 255.0, blue: 230.0 / 255.0).opacity(0.32), location: 0.0),
                                .init(color: Color(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 255.0 / 255.0).opacity(0.22), location: 0.38),
                                .init(color: Color(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 255.0 / 255.0).opacity(0.0), location: 0.85)
                            ],
                            center: UnitPoint(x: 0.5, y: 0.14),
                            startRadius: squircleSize * 0.02,
                            endRadius: squircleSize * 0.72
                        )
                    )

                shape
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(0.12), location: 0.0),
                                .init(color: Color.white.opacity(0.03), location: 0.32),
                                .init(color: Color.clear, location: 0.60),
                                .init(color: Color(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 255.0 / 255.0).opacity(0.07), location: 1.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                TunnelBridgeGlyph(size: squircleSize * 0.76)

                shape
                    .strokeBorder(
                        LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(0.36), location: 0.0),
                                .init(color: Color.white.opacity(0.22), location: 0.35),
                                .init(color: Color.white.opacity(0.10), location: 0.75),
                                .init(color: Color.white.opacity(0.18), location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: max(0.75, 4.5 * scaleFactor)
                    )
            }
            .frame(width: squircleSize, height: squircleSize)
            .shadow(color: Color.black.opacity(0.45), radius: 22.0 * scaleFactor, x: 0, y: 14.0 * scaleFactor)
        }
        .frame(width: canvasSize, height: canvasSize)
    }
}

@MainActor
func renderPNG<V: View>(view: V, pixelSize: Int) -> Data? {
    let renderer = ImageRenderer(content: view)
    renderer.scale = 1.0
    renderer.proposedSize = ProposedViewSize(width: CGFloat(pixelSize), height: CGFloat(pixelSize))
    guard let cgImage = renderer.cgImage else { return nil }
    let rep = NSBitmapImageRep(cgImage: cgImage)
    rep.size = NSSize(width: pixelSize, height: pixelSize)
    return rep.representation(using: .png, properties: [:])
}

@MainActor
func main() throws {
    let args = CommandLine.arguments
    let projectRoot = args.count > 1 ? URL(fileURLWithPath: args[1]) : URL(fileURLWithPath: FileManager.default.currentDirectoryPath)

    let fm = FileManager.default
    let iconsetDir = projectRoot.appendingPathComponent(".build/QuickTunnel.iconset", isDirectory: true)
    let outputICNS = projectRoot.appendingPathComponent("QuickTunnel.icns")
    let iconAssetPNG = projectRoot.appendingPathComponent("QuickTunnel.icon/Assets/tunnel.png")
    let standaloneIconPNG = projectRoot.appendingPathComponent("Assets/icon.png")
    let previewPNG = projectRoot.appendingPathComponent(".build/QuickTunnel-AppIcon-1024.png")

    try? fm.removeItem(at: iconsetDir)
    try fm.createDirectory(at: iconsetDir, withIntermediateDirectories: true)

    let specs: [(name: String, pixels: Int)] = [
        ("icon_16x16.png", 16),
        ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32),
        ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128),
        ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256),
        ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512),
        ("icon_512x512@2x.png", 1024)
    ]

    var largestData: Data?
    for spec in specs {
        let view = LiquidGlassAppIconView(canvasSize: CGFloat(spec.pixels))
        guard let pngData = renderPNG(view: view, pixelSize: spec.pixels) else {
            fputs("error: failed to render \(spec.name)\n", stderr)
            exit(1)
        }
        try pngData.write(to: iconsetDir.appendingPathComponent(spec.name))
        if spec.pixels == 1024 {
            largestData = pngData
        }
    }

    if let largestData {
        try largestData.write(to: previewPNG)
        try fm.createDirectory(at: standaloneIconPNG.deletingLastPathComponent(), withIntermediateDirectories: true)
        try largestData.write(to: standaloneIconPNG)
    }

    let glyphView = ZStack {
        Color.clear
        TunnelBridgeGlyph(size: 780)
    }
    .frame(width: 1024, height: 1024)

    if let glyphData = renderPNG(view: glyphView, pixelSize: 1024) {
        try fm.createDirectory(at: iconAssetPNG.deletingLastPathComponent(), withIntermediateDirectories: true)
        try glyphData.write(to: iconAssetPNG)
    }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    process.arguments = ["-c", "icns", iconsetDir.path, "-o", outputICNS.path]
    try process.run()
    process.waitUntilExit()

    guard process.terminationStatus == 0 else {
        fputs("error: iconutil failed with status \(process.terminationStatus)\n", stderr)
        exit(process.terminationStatus)
    }

    print("Generated Liquid Glass icon: \(outputICNS.path)")
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)

    do {
        try main()
    } catch {
        fputs("error: \(error.localizedDescription)\n", stderr)
        exit(1)
    }
}
