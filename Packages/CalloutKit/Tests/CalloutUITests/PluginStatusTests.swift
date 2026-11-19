import ClaudeCodeAdapter
import AppKit
import SwiftUI
import Testing
@testable import CalloutUI

extension OnTheMainThread {
    /// Set `CALLOUT_SNAPSHOT_DIR` to also write the welcome step and Settings as PNGs.
    @MainActor
    @Suite("The Claude Code plugin in the app")
    struct PluginStatusTests {
        private func host<V: View>(_ view: V, width: CGFloat) -> (NSHostingView<V>, SnapshotWindow) {
            _ = NSApplication.shared
            let hosting = NSHostingView(rootView: view)
            hosting.frame = NSRect(origin: .zero, size: NSSize(width: width, height: hosting.fittingSize.height))
            let window = SnapshotWindow(contentRect: hosting.frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = hosting
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            return (hosting, window)
        }

        private func snapshot(_ view: NSView, _ window: SnapshotWindow, as name: String) {
            guard let directory = ProcessInfo.processInfo.environment["CALLOUT_SNAPSHOT_DIR"] else { return }
            for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                window.appearance = NSAppearance(named: appearance)
                view.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.15))
                try? view.snapshotBitmap()?.representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name)-\(suffix).png"))
            }
        }

        private func welcome(_ status: ClaudeCodePlugin.Status) -> (NSHostingView<WelcomeFinishView>, SnapshotWindow) {
            host(WelcomeFinishView(feedback: "> very robust and comprehensive\n\nStrike this.", plugin: status, setUpHotkey: {}, close: {}), width: 560)
        }

        private func settings(_ status: ClaudeCodePlugin.Status) -> (NSHostingView<SettingsView>, SnapshotWindow) {
            host(SettingsView(showOnboarding: {}, readPlugin: { status }), width: 500)
        }

        @Test func theWelcomeShowsTheInstallCommandWhenThePluginIsMissing() {
            let notice = PluginNotice(status: .missing)
            #expect(notice.welcomeText.contains("Claude Code needs the Callout plugin"))
            #expect(!notice.welcomeText.contains("by itself"))
            #expect(notice.command == "claude plugin install callout --marketplace fasouto/callout")
            let (view, window) = welcome(.missing)
            snapshot(view, window, as: "welcome-plugin-missing")
        }

        @Test func theWelcomeShowsTheEnableCommandWhenThePluginIsTurnedOff() {
            let notice = PluginNotice(status: .disabled)
            #expect(notice.welcomeHint?.contains("turned off") == true)
            #expect(notice.command == "claude plugin enable callout@callout")
            let (view, window) = welcome(.disabled)
            snapshot(view, window, as: "welcome-plugin-disabled")
        }

        @Test func theWelcomeKeepsItsTextWhenThePluginIsInstalled() {
            let notice = PluginNotice(status: .installed)
            #expect(notice.welcomeText.contains("goes back by itself"))
            #expect(notice.welcomeHint == nil)
            #expect(notice.command == nil)
            let (view, window) = welcome(.installed)
            snapshot(view, window, as: "welcome-plugin-installed")
        }

        @Test func copyingPutsTheCommandOnThePasteboard() {
            _ = NSApplication.shared
            let before = NSPasteboard.general.string(forType: .string)
            defer {
                NSPasteboard.general.clearContents()
                if let before { NSPasteboard.general.setString(before, forType: .string) }
            }
            PluginNotice(status: .missing).copyCommand()
            #expect(NSPasteboard.general.string(forType: .string) == ClaudeCodePlugin.installCommand)
            PluginNotice(status: .disabled).copyCommand()
            #expect(NSPasteboard.general.string(forType: .string) == ClaudeCodePlugin.enableCommand)
        }

        @Test func settingsSayEachStatus() {
            #expect(PluginNotice(status: .missing).settingsValue == "Not installed")
            #expect(PluginNotice(status: .missing).settingsHint != nil)
            #expect(PluginNotice(status: .disabled).settingsValue == "Turned off")
            #expect(PluginNotice(status: .disabled).settingsHint?.contains("Terminal") == true)
            #expect(PluginNotice(status: .installed).settingsValue == "Installed")
            #expect(PluginNotice(status: .installed).settingsHint == nil)
        }

        @Test func settingsRenderForEachStatus() {
            for (status, name) in [(ClaudeCodePlugin.Status.missing, "missing"), (.disabled, "disabled"), (.installed, "installed")] {
                let (view, window) = settings(status)
                snapshot(view, window, as: "settings-plugin-\(name)")
            }
        }

        @Test func theMenuOffersToConnectUntilThePluginIsInstalled() throws {
            _ = NSApplication.shared
            for (status, shown) in [(ClaudeCodePlugin.Status.missing, true), (.disabled, true), (.installed, false)] {
                var opened = 0
                let controller = StatusItemController(actions: .init(
                    markUpSelection: {}, reviewClipboard: {}, openFile: { _ in }, showHistory: {},
                    showSettings: { opened += 1 }, pluginStatus: { status }
                ))
                let menu = try #require(controller.menu)
                controller.menuNeedsUpdate(menu)
                let item = try #require(menu.items.first { $0.title == "Connect Claude Code…" })
                #expect(item.isHidden == !shown)
                if shown {
                    _ = item.target?.perform(item.action)
                    #expect(opened == 1)
                }
            }
        }

        @Test func theMenuFollowsThePluginBeingInstalled() throws {
            _ = NSApplication.shared
            var status = ClaudeCodePlugin.Status.missing
            let controller = StatusItemController(actions: .init(
                markUpSelection: {}, reviewClipboard: {}, openFile: { _ in }, showHistory: {},
                showSettings: {}, pluginStatus: { status }
            ))
            let menu = try #require(controller.menu)
            let item = try #require(menu.items.first { $0.title == "Connect Claude Code…" })
            controller.menuNeedsUpdate(menu)
            #expect(!item.isHidden)
            status = .installed
            controller.menuNeedsUpdate(menu)
            #expect(item.isHidden)
        }
    }
}
