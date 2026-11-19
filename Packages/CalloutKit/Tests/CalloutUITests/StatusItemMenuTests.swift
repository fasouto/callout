import AppKit
import Testing
@testable import CalloutUI

extension OnTheMainThread {
    @MainActor
    @Suite("The menu-bar icon's menu")
    struct StatusItemMenuTests {
        final class FakeUpdater: Updater {
            var canCheckForUpdates = true
            var checks = 0
            func checkForUpdates() { checks += 1 }
        }

        private let actions = StatusItemController.Actions(
            markUpSelection: {}, reviewClipboard: {}, openFile: { _ in }, showHistory: {}, showSettings: {}
        )

        private func updateItem(_ controller: StatusItemController) -> NSMenuItem? {
            controller.item.menu?.items.first { $0.title == "Check for Updates…" }
        }

        @Test func offersNoUpdateWithoutAnUpdater() {
            let controller = StatusItemController(actions: actions)
            #expect(updateItem(controller) == nil)
        }

        @Test func checksForUpdatesRightAfterAbout() throws {
            let updater = FakeUpdater()
            let controller = StatusItemController(actions: actions, updater: updater)
            let menu = try #require(controller.item.menu)
            let about = try #require(menu.items.firstIndex { $0.title == "About Callout" })
            #expect(menu.items[about + 1].title == "Check for Updates…")

            menu.performActionForItem(at: about + 1)
            #expect(updater.checks == 1)
        }

        @Test func isDimmedWhileACheckIsUnderWay() throws {
            let updater = FakeUpdater()
            let controller = StatusItemController(actions: actions, updater: updater)
            let item = try #require(updateItem(controller))
            #expect(controller.validateMenuItem(item))
            updater.canCheckForUpdates = false
            #expect(!controller.validateMenuItem(item))
        }
    }
}
