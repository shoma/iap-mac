import SwiftUI
import AppKit
import IAPMacCore

@main
struct IAPMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var tunnelManager = TunnelManager()

    var body: some Scene {
        Window("IAP Desktop", id: "main") {
            MainWindowView(manager: tunnelManager)
                .frame(minWidth: 760, minHeight: 480)
                .onAppear {
                    appDelegate.tunnelManager = tunnelManager
                }
        }
        .defaultSize(width: 860, height: 560)

        MenuBarExtra {
            MenuBarContentView(manager: tunnelManager)
                .onAppear {
                    appDelegate.tunnelManager = tunnelManager
                }
        } label: {
            MenuBarLabelView(aggregateStatus: tunnelManager.aggregateStatus)
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView(manager: tunnelManager)
        }
    }
}

private struct MenuBarLabelView: View {
    let aggregateStatus: AggregateTunnelStatus

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: aggregateStatus.menuBarSystemImage)
            if let badge = aggregateStatus.menuBarBadgeText {
                Text(badge)
                    .font(.caption2.monospacedDigit())
            }
        }
        .accessibilityLabel("IAP Desktop: \(aggregateStatus.summaryText)")
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var tunnelManager: TunnelManager?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep running in the menu bar when the management window is closed.
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        tunnelManager?.disconnectAll()
    }
}
