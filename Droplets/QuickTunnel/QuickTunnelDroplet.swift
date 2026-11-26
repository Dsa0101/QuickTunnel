import Combine
import DroppyKit
import DroppySystemCore
import Foundation
import SwiftUI

@objc(QuickTunnelPrincipal)
public final class QuickTunnelPrincipal: NSObject, DropletPrincipal {
    public override init() {
        super.init()
    }

    @MainActor
    public func makeDroplet() -> AnyObject {
        QuickTunnelDroplet()
    }
}

@MainActor
public final class QuickTunnelDroplet: NSObject, Droplet {
    public nonisolated static let id: DropletID = "quick-tunnel"

    private let manager = QuickTunnelManager()
    private var host: DropletHost?

    public func activate(host: DropletHost) throws {
        self.host = host
        self.manager.host = host
        self.manager.requestNotificationPermissionIfNeeded()
        host.log.info("Quick Tunnel activated (Droppy \(host.environment.appVersion))")
    }

    public func deactivate() {
        manager.stopTunnel()
        manager.host = nil
        host = nil
    }

    public func prepareForRemoval() -> Bool {
        manager.stopTunnel()
        return true
    }
}

extension QuickTunnelDroplet: ShelfWidgetProviding {
    public var widgetDescriptors: [ShelfWidgetDescriptor] {
        [
            ShelfWidgetDescriptor(
                id: "tunnel",
                title: "Quick Tunnel",
                systemImage: "antenna.radiowaves.left.and.right",
                layoutTraits: ShelfWidgetLayoutTraits(
                    preferredSoloWidth: 430,
                    preferredPairedWidth: 215,
                    contentHeight: .fixed(154)
                ),
                searchKeywords: ["tunnel", "http", "share", "web", "html", "qr", "lan", "server", "files"]
            )
        ]
    }

    public func makeWidgetView(_ id: ShelfWidgetID, context: ShelfWidgetContext) -> AnyView {
        AnyView(QuickTunnelShelfWidgetView(manager: manager, context: context))
    }

    public func makeWidgetSettingsPopover(_ id: ShelfWidgetID) -> AnyView? {
        nil
    }
}

extension QuickTunnelDroplet: LiveActivityProviding {
    public var liveActivityState: AnyPublisher<LiveActivityState?, Never> {
        manager.liveActivitySubject.eraseToAnyPublisher()
    }

    public func liveActivitySeatDidChange(_ seat: DropletLiveActivitySeat) {
        host?.log.debug("Quick Tunnel live activity seat: \(seat)")
    }

    public func makeCompactLeading() -> AnyView {
        AnyView(DropletLiveActivityLeadingView(session: manager.session))
    }

    public func makeCompactTrailing() -> AnyView {
        AnyView(DropletLiveActivityTrailingView(session: manager.session))
    }

    public func makeExpanded(context: LiveActivityContext) -> AnyView {
        AnyView(EmptyView())
    }

    public func makeCompanionCompact(context: CompactLiveActivityContext) -> AnyView {
        AnyView(DropletLiveActivityCompanionView(session: manager.session, slotSize: context.slotSize))
    }

    public func makeCompanionDetail(context: LiveActivityContext) -> AnyView? {
        AnyView(DropletLiveActivityCompanionDetailView(session: manager.session))
    }
}

extension QuickTunnelDroplet: SettingsPaneProviding {
    public func makeSettingsPane(context: SettingsPaneContext) -> AnyView {
        AnyView(QuickTunnelSettingsView(manager: manager))
    }

    public var settingsSearchEntries: [SettingsSearchEntry] {
        [
            SettingsSearchEntry(
                title: "Quick Tunnel",
                keywords: ["tunnel", "http", "share", "web", "html", "qr", "lan", "server"]
            )
        ]
    }
}

extension QuickTunnelDroplet: HUDPresenting {}

extension QuickTunnelDroplet: DropletURLHandling {
    public func handle(_ request: DropletURLRequest) {
        if let rawPath = request.query["path"], !rawPath.isEmpty {
            let fileURL = URL(fileURLWithPath: rawPath)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                if let modeParam = request.query["mode"]?.lowercased(),
                   let requestedMode = TunnelMode(rawValue: modeParam) {
                    manager.setMode(requestedMode)
                }
                manager.handleDroppedURLs([fileURL])
            }
        }
        _ = host?.shelf.open(revealing: "tunnel")
    }
}
