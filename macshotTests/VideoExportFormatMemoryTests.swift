import XCTest

/// Audio export is a one-off choice: it must never become the remembered
/// format, or every later video export comes out as sound only.
final class VideoExportFormatMemoryTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let name = "VideoExportFormatMemoryTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    func testStaleAudioDefaultLoadsAsMP4() {
        let defaults = makeDefaults()
        defaults.set("audio", forKey: VideoExportSettings.formatKey)
        XCTAssertEqual(VideoExportSettings.load(defaults: defaults).format, .mp4)
    }

    func testSavingAudioKeepsPreviousFormat() {
        let defaults = makeDefaults()
        var settings = VideoExportSettings()
        settings.format = .gif
        settings.save(defaults: defaults)
        settings.format = .audio
        settings.save(defaults: defaults)
        XCTAssertEqual(VideoExportSettings.load(defaults: defaults).format, .gif)
    }
}
