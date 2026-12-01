import Cocoa

@MainActor
final class FitWindowProbe: NSObject, NSApplicationDelegate {
    private let output: URL = {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("fit-window-probe", isDirectory: true)
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()
    private var failures = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.set(false, forKey: "beautifyEnabled")
        UserDefaults.standard.set(0, forKey: "historySize")
        log("OUTPUT \(output.path)")
        Task { @MainActor in
            await run()
            log("DONE failures=\(failures)")
            NSApp.terminate(nil)
        }
    }

    private func run() async {
        // A big capture: opening fits it (capped at 1x).
        DetachedEditorWindowController.open(image: makeImage(width: 2400, height: 1600))
        await pause(0.8)
        guard let (window, editor) = findEditor() else { return fail("editor did not open") }
        window.setFrame(NSRect(x: 60, y: 60, width: 1300, height: 860), display: true)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        await pause(0.4)
        editor.fitEditorCanvasToWindow(maxMagnification: 1)
        await pause(0.3)
        checkFit(window, editor, "01-open-big", capped: true)

        let topBar = find(EditorTopBarView.self, in: window.contentView!, where: { _ in true })

        // Crops of different shapes, starting at different zooms.
        let crops: [(String, NSRect, Int)] = [
            ("02-crop-small", NSRect(x: 300, y: 300, width: 320, height: 210), 0),
            ("03-crop-wide", NSRect(x: 10, y: 20, width: 230, height: 40), 2),
            ("04-crop-tall", NSRect(x: 20, y: 0, width: 25, height: 150), -2),
            ("05-crop-tiny", NSRect(x: 2, y: 2, width: 12, height: 9), 1),
        ]
        for (name, rect, zoomSteps) in crops {
            for _ in 0..<abs(zoomSteps) { zoomSteps > 0 ? topBar?.zoomInAction() : topBar?.zoomOutAction() }
            await pause(0.2)
            editor.areaRect = rect
            editor.cropToArea()
            await pause(0.4)
            checkFit(window, editor, name, capped: false)
        }

        // Undo back to the big image, zoom around, then Fit (menu / Cmd+1).
        for _ in 0..<4 { editor.undo() }
        await pause(0.3)
        log("after undo canvas \(editor.selectionRect)")
        topBar?.zoomInAction(); topBar?.zoomInAction(); topBar?.zoomInAction()
        await pause(0.2)
        topBar?.fitCanvasAction()
        await pause(0.3)
        checkFit(window, editor, "06-fit-after-zoom-in", capped: false)
        for _ in 0..<5 { topBar?.zoomOutAction() }
        await pause(0.2)
        topBar?.fitCanvasAction()
        await pause(0.3)
        checkFit(window, editor, "07-fit-after-zoom-out", capped: false)

        // Window resized: Fit follows the new size.
        window.setFrame(NSRect(x: 80, y: 80, width: 900, height: 1000), display: true)
        await pause(0.4)
        topBar?.fitCanvasAction()
        await pause(0.3)
        checkFit(window, editor, "08-fit-tall-window", capped: false)
        editor.areaRect = NSRect(x: 100, y: 100, width: 700, height: 300)
        editor.cropToArea()
        await pause(0.4)
        checkFit(window, editor, "09-crop-in-tall-window", capped: false)

        // A small capture opens at 1x, centered in the free area.
        window.close()
        await pause(0.4)
        DetachedEditorWindowController.open(image: makeImage(width: 500, height: 300))
        await pause(0.8)
        guard let (w2, e2) = findEditor() else { return fail("second editor did not open") }
        checkFit(w2, e2, "10-open-small", capped: true)
    }

    /// The canvas must fill the toolbar-free area on one axis, fit on the
    /// other, and sit centered.
    private func checkFit(_ window: NSWindow, _ editor: EditorView, _ name: String, capped: Bool) {
        guard let sv = editor.enclosingScrollView else { return fail("\(name): no scroll view") }
        let clip = sv.contentView
        let insets = sv.contentInsets
        let f = clip.convert(clip.bounds, to: nil)
        // clip.bounds in window coords = the clip's frame on screen
        let clipFrame = clip.superview!.convert(clip.frame, to: nil)
        let usable = NSRect(x: clipFrame.minX + insets.left, y: clipFrame.minY + insets.bottom,
                            width: clipFrame.width - insets.left - insets.right,
                            height: clipFrame.height - insets.top - insets.bottom)
        let img = editor.convert(editor.selectionRect, to: nil)
        let mag = sv.magnification
        let label = find(NSButton.self, in: window.contentView!, where: { $0.title.hasSuffix("% ▾") })?.title ?? "?"
        log("\(name): mag \(String(format: "%.4f", mag)) label \(label) canvas \(editor.selectionRect.size) image \(img) usable \(usable) clipBoundsWin \(f)")
        let tol: CGFloat = 1.0
        let inside = img.minX >= usable.minX - tol && img.maxX <= usable.maxX + tol
            && img.minY >= usable.minY - tol && img.maxY <= usable.maxY + tol
        check(inside, "\(name): canvas fully inside the free area")
        let fillsW = abs(img.width - usable.width) <= tol, fillsH = abs(img.height - usable.height) <= tol
        if capped && mag >= 0.999 {
            check(abs(mag - 1) < 0.001, "\(name): small capture at 1x")
        } else {
            check(fillsW || fillsH || mag >= sv.maxMagnification - 0.001,
                  "\(name): canvas fills the free area (w \(img.width)/\(usable.width), h \(img.height)/\(usable.height))")
        }
        check(abs(img.midX - usable.midX) <= tol && abs(img.midY - usable.midY) <= tol,
              "\(name): canvas centered (dx \(img.midX - usable.midX), dy \(img.midY - usable.midY))")
        check(label == "\(Int(mag * 100))% ▾" || label == "?", "\(name): zoom label \(label) matches")
        snap(window, name)
    }

    private func findEditor() -> (NSWindow, EditorView)? {
        for window in NSApp.windows.reversed() where window.isVisible {
            if let view = find(EditorView.self, in: window.contentView ?? NSView(), where: { _ in true }) {
                return (window, view)
            }
        }
        return nil
    }

    private func find<T: NSView>(_ type: T.Type, in root: NSView, where predicate: (T) -> Bool) -> T? {
        if let match = root as? T, predicate(match) { return match }
        for sub in root.subviews {
            if let found = find(type, in: sub, where: predicate) { return found }
        }
        return nil
    }

    private var popoverWindows: [NSWindow] {
        NSApp.windows.filter { $0.isVisible && String(describing: type(of: $0)).contains("Popover") }
    }

    private func popoverView<T: NSView>(_ type: T.Type, where predicate: (T) -> Bool) -> T? {
        for window in popoverWindows {
            if let root = window.contentView, let found = find(type, in: root, where: predicate) { return found }
        }
        return nil
    }

    private func popoverButton(titled title: String) -> NSButton? {
        popoverView(NSButton.self, where: { $0.title == title })
    }

    private func mouse(_ type: NSEvent.EventType, _ view: NSView, _ canvasPoint: NSPoint) async {
        guard let window = view.window else { return }
        let point = view.convert(canvasPoint, to: nil)
        guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                             timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: window.windowNumber, context: nil,
                                             eventNumber: 0, clickCount: 1, pressure: 1) else { return }
        NSApp.sendEvent(event)
        await pause(0.03)
    }

    private func drag(_ view: NSView, from: NSPoint, to: NSPoint, steps: Int, release: Bool = true) async {
        await mouse(.leftMouseDown, view, from)
        for i in 1...steps {
            let t = CGFloat(i) / CGFloat(steps)
            await mouse(.leftMouseDragged, view, NSPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
        }
        if release { await mouse(.leftMouseUp, view, to) }
    }

    private func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    private func write(_ view: NSView, _ name: String) {
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        let url = output.appendingPathComponent(name + ".png")
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        log("SNAP \(url.path)")
    }

    private func snap(_ window: NSWindow, _ name: String) {
        window.displayIfNeeded()
        if let content = window.contentView { write(content, name) }
    }

    private func snapPopover(_ name: String) {
        guard let window = popoverWindows.last, let content = window.contentView else { return log("no popover for \(name)") }
        write(content.superview ?? content, name)
    }

    private func snapSheet(_ window: NSWindow, _ name: String) {
        guard let sheet = window.attachedSheet, let content = sheet.contentView else { return log("no sheet for \(name)") }
        write(content.superview ?? content, name)
    }

    private func check(_ condition: Bool, _ message: String) {
        if condition { log("PASS \(message)") } else { fail(message) }
    }

    private func fail(_ message: String) {
        failures += 1
        log("FAIL \(message)")
    }

    private func log(_ message: String) {
        print(message)
        fflush(stdout)
    }

    private func makeImage(width: Int = 900, height: Int = 560, hue: CGFloat = 0.58) -> NSImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let base = NSColor(hue: hue, saturation: 0.45, brightness: 0.35, alpha: 1)
        context.setFillColor(base.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(NSColor(hue: hue, saturation: 0.3, brightness: 0.8, alpha: 1).cgColor)
        for i in 0..<6 {
            context.fill(CGRect(x: 30 + i * width / 7, y: height / 3, width: width / 9, height: height / 3))
        }
        return NSImage(cgImage: context.makeImage()!, size: NSSize(width: width, height: height))
    }
}

let probeApplication = NSApplication.shared
let probeDelegate = MainActor.assumeIsolated { FitWindowProbe() }
probeApplication.delegate = probeDelegate
probeApplication.setActivationPolicy(.regular)
probeApplication.run()
withExtendedLifetime(probeDelegate) {}
