import CalloutUI
import Sparkle

/// Sparkle reads the appcast's address and public key from the Info.plist, asks
/// on the second launch whether to check by itself, and shows its own windows.
@MainActor
public final class SparkleUpdater: NSObject, Updater {
    private var controller: SPUStandardUpdaterController?
    public var onUpdateWaitingChange: ((Bool) -> Void)?

    override public init() {
        super.init()
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)
    }

    public var canCheckForUpdates: Bool {
        controller?.updater.canCheckForUpdates ?? false
    }

    public func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }
}

/// A menu-bar app has no window of its own in front, so Sparkle would open a
/// scheduled update's alert behind whatever the user is working in. Outside the
/// moments it shows the alert in focus, the menu-bar icon carries a mark instead.
extension SparkleUpdater: @preconcurrency SPUStandardUserDriverDelegate {
    public var supportsGentleScheduledUpdateReminders: Bool { true }

    public func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        immediateFocus
    }

    public func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        if !handleShowingUpdate {
            onUpdateWaitingChange?(true)
        }
    }

    public func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        onUpdateWaitingChange?(false)
    }

    public func standardUserDriverWillFinishUpdateSession() {
        onUpdateWaitingChange?(false)
    }
}
