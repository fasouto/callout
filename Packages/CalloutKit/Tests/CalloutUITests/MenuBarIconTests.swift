import AppKit
import Testing
@testable import CalloutUI

/// The icon drawn into a bitmap; row 0 is the top.
func renderMenuBarIcon(_ image: NSImage = MenuBarIcon.image(), scale: Int) throws -> NSBitmapImageRep {
    let pixels = 18 * scale
    let bitmap = try #require(NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ))
    bitmap.size = MenuBarIcon.size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    image.draw(in: NSRect(origin: .zero, size: MenuBarIcon.size))
    NSGraphicsContext.restoreGraphicsState()
    return bitmap
}

/// Opacity at a point on the 18-point grid, measured from the top left.
func opacity(_ bitmap: NSBitmapImageRep, _ x: Double, _ y: Double) -> CGFloat {
    let scale = Double(bitmap.pixelsWide) / 18
    return bitmap.colorAt(x: Int(x * scale), y: Int(y * scale))?.alphaComponent ?? 0
}

extension OnTheMainThread {
    /// Set `CALLOUT_SNAPSHOT_DIR` to also write the icon at 8× for a look.
    @Suite("Menu-bar icon")
    struct MenuBarIconTests {
        @Test func isATemplateTheSizeOfAMenuBarIcon() {
            let image = MenuBarIcon.image()
            #expect(image.isTemplate)
            #expect(image.size == NSSize(width: 18, height: 18))
            #expect(image.accessibilityDescription == "Callout")
        }

        @Test func isAnOutlinedTileWithRowsInside() throws {
            let bitmap = try renderMenuBarIcon(scale: 2)
            func opacity(_ x: Double, _ y: Double) -> CGFloat { CalloutUITests.opacity(bitmap, x, y) }
            #expect(opacity(1.75, 9) > 0.8, "the tile's left edge")
            #expect(opacity(5, 5.5) > 0.8, "the first row")
            #expect(opacity(13.5, 13.5) == 0, "empty inside the tile")
            #expect(opacity(0.25, 0.25) == 0, "outside the rounded corner")

            if let directory = ProcessInfo.processInfo.environment["CALLOUT_SNAPSHOT_DIR"] {
                let large = try renderMenuBarIcon(scale: 8)
                try large.representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: directory).appendingPathComponent("menu-bar-icon.png"))
            }
        }

        @Test func marksAWaitingUpdateWithADotAndStaysATemplate() throws {
            let image = MenuBarIcon.image(updateWaiting: true)
            #expect(image.isTemplate)
            #expect(image.accessibilityDescription == "Callout, update available")

            let plain = try renderMenuBarIcon(scale: 2)
            let marked = try renderMenuBarIcon(image, scale: 2)
            #expect(opacity(plain, 16.2, 2) == 0, "outside the tile's corner")
            #expect(opacity(marked, 16.2, 2) > 0.8, "the dot, past the corner")
            #expect(opacity(plain, 11.2, 1.75) > 0.8, "the tile's top edge")
            #expect(opacity(marked, 11.2, 1.75) == 0, "a clear ring between the dot and the tile")
            #expect(opacity(marked, 5, 5.5) > 0.8, "the rest of the icon")

            if let directory = ProcessInfo.processInfo.environment["CALLOUT_SNAPSHOT_DIR"] {
                // The menu bar tints a template; these show it on a light and a dark bar.
                for (name, bar, ink) in [("light", NSColor(white: 0.93, alpha: 1), NSColor.black), ("dark", NSColor(white: 0.17, alpha: 1), NSColor.white)] {
                    let tinted = NSImage(size: MenuBarIcon.size, flipped: false) { rect in
                        bar.setFill()
                        rect.fill()
                        let ink = NSImage(size: rect.size, flipped: false) { inner in
                            image.draw(in: inner)
                            ink.setFill()
                            inner.fill(using: .sourceAtop)
                            return true
                        }
                        ink.draw(in: rect)
                        return true
                    }
                    try renderMenuBarIcon(tinted, scale: 8).representation(using: .png, properties: [:])?
                        .write(to: URL(fileURLWithPath: directory).appendingPathComponent("menu-bar-icon-update-\(name).png"))
                }
            }
        }
    }
}
