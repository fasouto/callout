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
            var onUpdateWaitingChange: ((Bool) -> Void)?
            func checkForUpdates() { checks += 1 }
        }

        private let actions = StatusItemController.Actions(
            markUpSelection: {}, reviewClipboard: {}, openFile: { _ in }, showHistory: {}, showSettings: {}
        )

        private func updateItem(_ controller: StatusItemController) -> NSMenuItem? {
            controller.item.menu?.items.first { $0.title == "Check for Updates…" }
        }

        private func iconHasDot(_ controller: StatusItemController) throws -> Bool {
            let image = try #require(controller.item.button?.image)
            return opacity(try renderMenuBarIcon(image, scale: 2), 16.2, 2) > 0.8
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

        @Test func marksTheIconAndOffersTheUpdateWhileOneWaits() throws {
            let updater = FakeUpdater()
            let controller = StatusItemController(actions: actions, updater: updater)
            let menu = try #require(controller.item.menu)
            let index = try #require(menu.items.firstIndex { $0.title == "Check for Updates…" })
            #expect(try !iconHasDot(controller))

            updater.onUpdateWaitingChange?(true)
            #expect(try iconHasDot(controller))
            #expect(controller.item.button?.image?.isTemplate == true)
            #expect(menu.items[index].title == "Update Available…")
            updater.canCheckForUpdates = false
            #expect(controller.validateMenuItem(menu.items[index]), "the waiting update can always be opened")

            menu.performActionForItem(at: index)
            #expect(updater.checks == 1)

            updater.onUpdateWaitingChange?(false)
            #expect(try !iconHasDot(controller))
            #expect(menu.items[index].title == "Check for Updates…")
        }
    }
}
