import Cocoa

@MainActor
final class ArrowPinsProbe: NSObject, NSApplicationDelegate {
    private let output: URL = {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("arrow-pins-probe", isDirectory: true)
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
        DetachedEditorWindowController.open(image: makeImage(width: 900, height: 560))
        await pause(0.8)
        guard let (window, editor) = findEditor() else { return fail("editor did not open") }
        window.setFrame(NSRect(x: 60, y: 60, width: 1200, height: 820), display: true)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        await pause(0.5)

        // A box and a numbered circle, then an arrow from the box's border to the circle's middle.
        let box = Annotation(tool: .rectangle, startPoint: NSPoint(x: 150, y: 200), endPoint: NSPoint(x: 400, y: 360),
                             color: .systemRed, strokeWidth: 4)
        let number = Annotation(tool: .number, startPoint: NSPoint(x: 720, y: 470), endPoint: NSPoint(x: 720, y: 470),
                                color: .systemRed, strokeWidth: 4)
        number.number = 1
        editor.annotations.append(contentsOf: [box, number])
        editor.cachedCompositedImage = nil
        editor.needsDisplay = true
        editor.handleToolbarAction(.tool(.arrow))
        await pause(0.2)
        await drag(editor, from: NSPoint(x: 401, y: 280), to: NSPoint(x: 720, y: 470), steps: 12, release: false)
        snap(window, "01-drop-in-middle-automatic")
        await mouse(.leftMouseUp, editor, NSPoint(x: 720, y: 470))
        await pause(0.2)
        guard let arrow = editor.annotations.last, arrow.tool == .arrow else { return fail("arrow not drawn") }
        check(arrow.connectedStartID == box.connectorID && arrow.connectedEndID == number.connectorID,
              "arrow attached to the box and the circle")
        check(arrow.connectedStartPin == nil && arrow.connectedEndPin == nil, "dropped in the middle: automatic")

        // Select it and drag its start through the box's middle onto its top edge.
        editor.handleToolbarAction(.tool(.select))
        await pause(0.2)
        let mid = NSPoint(x: (arrow.startPoint.x + arrow.endPoint.x) / 2, y: (arrow.startPoint.y + arrow.endPoint.y) / 2)
        await mouse(.leftMouseDown, editor, mid)
        await mouse(.leftMouseUp, editor, mid)
        await pause(0.2)
        snap(window, "02-selected-automatic")
        let from = arrow.startPoint
        let center = NSPoint(x: 275, y: 280)
        let edge = NSPoint(x: 200, y: 359)
        await mouse(.leftMouseDown, editor, from)
        for i in 1...10 {
            let t = CGFloat(i) / 10
            await mouse(.leftMouseDragged, editor, NSPoint(x: from.x + (center.x - from.x) * t, y: from.y + (center.y - from.y) * t))
        }
        snap(window, "03-dragging-over-middle")
        for i in 1...10 {
            let t = CGFloat(i) / 10
            await mouse(.leftMouseDragged, editor, NSPoint(x: center.x + (edge.x - center.x) * t, y: center.y + (edge.y - center.y) * t))
        }
        snap(window, "04-dragging-over-edge")
        await mouse(.leftMouseUp, editor, edge)
        await pause(0.2)
        check(arrow.connectedStartID == box.connectorID, "start attached to the box again")
        check(arrow.connectedStartPin != nil, "start pinned (pin \(String(describing: arrow.connectedStartPin)))")
        let spot = arrow.connectedStartPin.flatMap { ArrowConnectors.pinPoint(on: box, pin: $0) } ?? .zero
        check(abs(spot.x - 200) < 2 && abs(spot.y - 362) < 1, "pinned where dropped, on the top edge's paint (\(spot))")
        check(hypot(arrow.startPoint.x - spot.x, arrow.startPoint.y - spot.y) < 6,
              "start leaves the pinned spot (\(arrow.startPoint) vs \(spot))")
        snap(window, "05-pinned-selected")

        // Move the box under the arrow: the start stays on the same spot of the box.
        let offset = NSPoint(x: arrow.startPoint.x - box.boundingRect.minX, y: arrow.startPoint.y - box.boundingRect.maxY)
        await mouse(.leftMouseDown, editor, NSPoint(x: 600, y: 120))
        await mouse(.leftMouseUp, editor, NSPoint(x: 600, y: 120))
        await drag(editor, from: NSPoint(x: 150, y: 280), to: NSPoint(x: 450, y: 130), steps: 15)
        await pause(0.3)
        let moved = NSPoint(x: arrow.startPoint.x - box.boundingRect.minX, y: arrow.startPoint.y - box.boundingRect.maxY)
        check(abs(box.boundingRect.minX - 450) < 2, "box moved (\(box.boundingRect))")
        check(abs(moved.x - offset.x) < 4 && abs(moved.y - offset.y) < 4,
              "start kept its spot on the moved box (\(offset) -> \(moved))")
        check(arrow.connectedEndPin == nil, "the circle end is still automatic")
        snap(window, "06-box-moved-pinned")

        // Back to automatic from the options row.
        await mouse(.leftMouseDown, editor, NSPoint(x: (arrow.startPoint.x + arrow.endPoint.x) / 2, y: (arrow.startPoint.y + arrow.endPoint.y) / 2))
        await mouse(.leftMouseUp, editor, NSPoint(x: (arrow.startPoint.x + arrow.endPoint.x) / 2, y: (arrow.startPoint.y + arrow.endPoint.y) / 2))
        await pause(0.3)
        snap(window, "07-selected-pinned-after-move")
        let titles = [L("Automatic"), "Automatic"]
        guard let button = find(NSSegmentedControl.self, in: window.contentView!, where: {
            $0.segmentCount == 1 && titles.contains($0.label(forSegment: 0) ?? "")
        }) else {
            return fail("no Automatic button in the options row")
        }
        let pinnedStart = arrow.startPoint
        button.selectedSegment = 0
        button.sendAction(button.action, to: button.target)
        await pause(0.3)
        check(arrow.connectedStartPin == nil, "Automatic unpinned the start")
        check(hypot(arrow.startPoint.x - pinnedStart.x, arrow.startPoint.y - pinnedStart.y) > 5,
              "the start slid back to the automatic spot (\(pinnedStart) -> \(arrow.startPoint))")
        snap(window, "08-automatic-again")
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
let probeDelegate = MainActor.assumeIsolated { ArrowPinsProbe() }
probeApplication.delegate = probeDelegate
probeApplication.setActivationPolicy(.regular)
probeApplication.run()
withExtendedLifetime(probeDelegate) {}
