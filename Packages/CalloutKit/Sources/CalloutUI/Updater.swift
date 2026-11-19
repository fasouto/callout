/// What updates the app. Only the app bundle has one: the development build
/// and the tests run without it, and their menu offers no update.
@MainActor
public protocol Updater: AnyObject {
    /// False while a check is already under way.
    var canCheckForUpdates: Bool { get }
    func checkForUpdates()
}
