import Foundation
import Testing
@testable import ClaudeCodeAdapter

@Suite("Claude Code plugin")
struct ClaudeCodePluginTests {
    private func installed(_ names: String...) -> Data {
        let entries = names.map { "\"\($0)\": [{\"scope\": \"user\", \"version\": \"0.1.1\"}]" }.joined(separator: ",")
        return Data("{\"version\": 2, \"plugins\": {\(entries)}}".utf8)
    }

    private func settings(_ flags: String) -> Data {
        Data("{\"model\": \"opus\", \"enabledPlugins\": {\(flags)}}".utf8)
    }

    @Test func installedAndOnIsInstalled() {
        let status = ClaudeCodePlugin.status(installedPlugins: installed("callout@callout"), settings: settings("\"callout@callout\": true"))
        #expect(status == .installed)
    }

    @Test func installedButTurnedOffIsDisabled() {
        let status = ClaudeCodePlugin.status(installedPlugins: installed("callout@callout"), settings: settings("\"callout@callout\": false"))
        #expect(status == .disabled)
    }

    @Test func noFilesIsMissing() {
        #expect(ClaudeCodePlugin.status(installedPlugins: nil, settings: nil) == .missing)
    }

    @Test func otherPluginsOnlyIsMissing() {
        let status = ClaudeCodePlugin.status(installedPlugins: installed("posthog@official"), settings: settings("\"posthog@official\": true"))
        #expect(status == .missing)
    }

    @Test func malformedFilesAreMissing() {
        #expect(ClaudeCodePlugin.status(installedPlugins: Data("{nope".utf8), settings: nil) == .missing)
        #expect(ClaudeCodePlugin.status(installedPlugins: Data("[1, 2]".utf8), settings: nil) == .missing)
    }

    @Test func malformedSettingsDoNotHideAnInstalledPlugin() {
        #expect(ClaudeCodePlugin.status(installedPlugins: installed("callout@callout"), settings: Data("{nope".utf8)) == .installed)
    }

    @Test func anotherMarketplaceNameCounts() {
        let status = ClaudeCodePlugin.status(installedPlugins: installed("callout@my-checkout"), settings: settings("\"callout@my-checkout\": true"))
        #expect(status == .installed)
        let off = ClaudeCodePlugin.status(installedPlugins: installed("callout@my-checkout"), settings: settings("\"callout@my-checkout\": false"))
        #expect(off == .disabled)
    }

    @Test func aPluginWithNoSettingsEntryIsOn() {
        #expect(ClaudeCodePlugin.status(installedPlugins: installed("callout@callout"), settings: nil) == .installed)
    }

    @Test func readsTheFilesUnderTheHomeDirectory() throws {
        let home = NSTemporaryDirectory() + "plugin-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: home) }
        #expect(ClaudeCodePlugin.status(home: home) == .missing)
        try FileManager.default.createDirectory(atPath: home + "/.claude/plugins", withIntermediateDirectories: true)
        try installed("callout@callout").write(to: URL(fileURLWithPath: home + "/.claude/plugins/installed_plugins.json"))
        try settings("\"callout@callout\": false").write(to: URL(fileURLWithPath: home + "/.claude/settings.json"))
        #expect(ClaudeCodePlugin.status(home: home) == .disabled)
    }
}
