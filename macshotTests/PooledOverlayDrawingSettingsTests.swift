import Cocoa
import XCTest

/// Overlays are pooled for the app's lifetime. A color picked in an editor
/// window after the overlay was created must reach the next capture, and the
/// overlay must not hand its old color back to the editor (which saved it).
@MainActor
final class PooledOverlayDrawingSettingsTests: XCTestCase {
    private func archived(_ color: NSColor) -> Data {
        try! NSKeyedArchiver.archivedData(withRootObject: color, requiringSecureCoding: true)
    }

    private func hex(_ color: NSColor) -> String {
        let c = color.usingColorSpace(.sRGB)!
        return String(format: "%02X%02X%02X",
                      Int(round(c.redComponent * 255)), Int(round(c.greenComponent * 255)),
                      Int(round(c.blueComponent * 255)))
    }

    func testPooledOverlayPicksUpColorSavedElsewhere() {
        let old = NSColor(srgbRed: 0.2, green: 0.8, blue: 0.3, alpha: 1)
        let picked = NSColor(srgbRed: 1, green: 0x37 / 255.0, blue: 0x5F / 255.0, alpha: 1)
        withDefaults([
            "lastUsedColor": archived(old), "lastUsedColorOpacity": 1.0,
            "currentStrokeWidth": 3.0, "customColors": nil,
        ]) {
            let overlay = OverlayView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
            XCTAssertEqual(hex(overlay.currentColor), hex(old))

            // An editor window (a separate view) saves the user's new choices.
            let editor = EditorView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
            editor.currentColor = picked
            UserDefaults.standard.set(0.6, forKey: "lastUsedColorOpacity")
            UserDefaults.standard.set(8.0, forKey: "currentStrokeWidth")
            UserDefaults.standard.set(["FF375F", "", "00FF00"], forKey: "customColors")

            // The next capture on the pooled overlay starts from them.
            overlay.reloadPersistedDrawingSettings()
            XCTAssertEqual(hex(overlay.currentColor), "FF375F")
            XCTAssertEqual(overlay.currentStrokeWidth, 8)

            // And handing the overlay's color to an editor keeps the new pick saved.
            let next = EditorView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
            next.currentColor = overlay.currentColor
            XCTAssertEqual(hex(OverlayView.savedDrawColor()), "FF375F")
        }
    }

    func testResetAlsoReloadsColor() {
        let old = NSColor(srgbRed: 0.2, green: 0.8, blue: 0.3, alpha: 1)
        withDefaults(["lastUsedColor": archived(old)]) {
            let overlay = OverlayView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
            UserDefaults.standard.set(archived(.blue), forKey: "lastUsedColor")
            overlay.reset()
            XCTAssertEqual(hex(overlay.currentColor), hex(.blue))
        }
    }
}
