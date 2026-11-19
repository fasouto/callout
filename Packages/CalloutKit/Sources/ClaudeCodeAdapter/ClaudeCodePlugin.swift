import Foundation

/// Whether Claude Code has Callout's plugin, from the two files it keeps its
/// plugins in. Without the plugin nothing from Claude Code reaches the app.
public enum ClaudeCodePlugin {
    public enum Status: Equatable, Sendable {
        case installed
        /// Installed, but switched off in Claude Code.
        case disabled
        case missing
    }

    /// Typed in a terminal. It adds the marketplace first, so it is the only step.
    public static let installCommand = "claude plugin install callout --marketplace fasouto/callout"

    public static let enableCommand = "claude plugin enable callout@callout"

    /// Reads `~/.claude` under `home`. A file that is missing or unreadable counts as no plugin.
    public static func status(home: String = NSHomeDirectory()) -> Status {
        let directory = home + "/.claude"
        return status(
            installedPlugins: FileManager.default.contents(atPath: directory + "/plugins/installed_plugins.json"),
            settings: FileManager.default.contents(atPath: directory + "/settings.json")
        )
    }

    /// The marketplace is not checked, since one added from a folder has its own name.
    public static func status(installedPlugins: Data?, settings: Data?) -> Status {
        guard let installedPlugins,
              let root = (try? JSONSerialization.jsonObject(with: installedPlugins)) as? [String: Any],
              let plugins = root["plugins"] as? [String: Any]
        else { return .missing }
        let names = plugins.filter { isCallout($0.key) && !(($0.value as? [Any]) ?? []).isEmpty }.map(\.key)
        guard !names.isEmpty else { return .missing }

        let settingsRoot = settings.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
        let enabled = settingsRoot?["enabledPlugins"] as? [String: Any] ?? [:]
        // Claude Code treats a plugin with no entry as on.
        return names.contains { (enabled[$0] as? Bool) != false } ? .installed : .disabled
    }

    private static func isCallout(_ name: String) -> Bool {
        name.hasPrefix("callout@")
    }
}
