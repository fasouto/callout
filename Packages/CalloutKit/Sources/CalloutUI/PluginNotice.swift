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
        case .disabled: "The plugin is installed but turned off. Paste this in Terminal, then start a new Claude Code session."
        case .missing: "Paste this in Terminal, then start a new Claude Code session."
        }
    }

    /// What the person pastes in Terminal.
    var command: String? {
        switch status {
        case .installed: nil
        case .disabled: ClaudeCodePlugin.enableCommand
        case .missing: ClaudeCodePlugin.installCommand
        }
    }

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
        case .disabled: "Paste the copied command in Terminal to turn it on, then start a new Claude Code session."
        case .missing: "Paste the copied command in Terminal, then start a new Claude Code session."
        }
    }

    static let copyButton = "Copy Command"

    func copyCommand() {
        guard let command else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
    }
}
