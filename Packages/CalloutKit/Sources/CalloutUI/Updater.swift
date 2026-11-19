/// What updates the app. Only the app bundle has one: the development build
/// and the tests run without it, and their menu offers no update.
@MainActor
public protocol Updater: AnyObject {
    /// False while a check is already under way.
    var canCheckForUpdates: Bool { get }
    /// Checks for updates, or brings a waiting update to the front.
    func checkForUpdates()
    /// Called with true when a scheduled check finds an update and leaves it to
    /// the menu-bar icon to say so, and with false once the user has seen it.
    var onUpdateWaitingChange: ((Bool) -> Void)? { get set }
}
