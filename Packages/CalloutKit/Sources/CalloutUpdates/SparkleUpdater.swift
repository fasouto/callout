import CalloutUI
import Sparkle

/// Sparkle reads the appcast's address and public key from the Info.plist, asks
/// on the second launch whether to check by itself, and shows its own windows.
@MainActor
public final class SparkleUpdater: Updater {
    private let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)

    public init() {}

    public var canCheckForUpdates: Bool {
        controller.updater.canCheckForUpdates
    }

    public func checkForUpdates() {
        controller.checkForUpdates(nil)
    }
}
