import ClaudeCodeAdapter
import AppKit

/// What the app says about Callout's Claude Code plugin, for each status.
struct PluginNotice {
    let status: ClaudeCodePlugin.Status

    /// Under "Handed in" in the first review.
    var welcomeText: String {
        status == .installed
            ? "This is what Claude receives. In Claude Code it goes back by itself: when you review a plan, or a reply with /callout."
            : "This is what Claude receives. To get a plan or a reply into Callout, and your feedback back, Claude Code needs the Callout plugin."
    }

    /// Above the commands, or in place of them.
    var welcomeHint: String? {
        switch status {
        case .installed: nil
        case .disabled: "The plugin is installed but turned off. Turn it on in /plugin, in Claude Code."
        case .missing: "Type these in Claude Code."
        }
    }

    var showsCommands: Bool { status == .missing }

    var settingsValue: String {
        switch status {
        case .installed: "Installed"
        case .disabled: "Turned off"
        case .missing: "Not installed"
        }
    }

    var settingsHint: String? {
        switch status {
        case .installed: nil
        case .disabled: "Turn it on in /plugin, in Claude Code, then start a new session."
        case .missing: "Paste the two lines in Claude Code, then start a new session."
        }
    }

    static let copyButton = "Copy Commands"

    static func copyCommands() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(ClaudeCodePlugin.installCommands.joined(separator: "\n"), forType: .string)
    }
}
