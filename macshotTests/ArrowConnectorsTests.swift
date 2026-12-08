import Cocoa
import XCTest

final class ArrowConnectorsTests: XCTestCase {

    private func rect(_ r: NSRect) -> Annotation {
        Annotation(tool: .rectangle, startPoint: r.origin, endPoint: NSPoint(x: r.maxX, y: r.maxY),
                   color: .red, strokeWidth: 2)
    }

    private func arrow(_ a: NSPoint, _ b: NSPoint) -> Annotation {
        let link = Annotation(tool: .arrow, startPoint: a, endPoint: b, color: .red, strokeWidth: 2)
        link.arrowStyle = .single
        return link
    }

    private func assertPoint(_ p: NSPoint, _ x: CGFloat, _ y: CGFloat, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(p.x, x, accuracy: 0.001, file: file, line: line)
        XCTAssertEqual(p.y, y, accuracy: 0.001, file: file, line: line)
    }

    func testBorderPointIsTheOutsideOfThePaint() {
        // A 2 pt stroke is centered on the edge: its paint ends 1 pt outside.
        let box = rect(NSRect(x: 0, y: 0, width: 100, height: 50))
        assertPoint(ArrowConnectors.borderPoint(of: box, toward: NSPoint(x: 500, y: 25), gap: 0)!, 101, 25)
        assertPoint(ArrowConnectors.borderPoint(of: box, toward: NSPoint(x: 50, y: 400), gap: 0)!, 50, 51)
    }

    func testSlantedRayKeepsTheFullGapAcrossTheEdge() {
        // Measured perpendicular to the edge, not along the ray.
        let box = rect(NSRect(x: 0, y: 0, width: 100, height: 100))
        let slanted = ArrowConnectors.borderPoint(of: box, toward: NSPoint(x: 1050, y: 550), gap: 14)!
        XCTAssertEqual(slanted.x, 115, accuracy: 0.001, "1 pt of stroke + 14 pt out")
    }

    func testTextBoxUsesItsPillAndOutline() {
        // The pill is 4 pt bigger than the text on every side and its outline
        // stroke (2 pt) reaches 1 pt further: the case that used to pierce it.
        let text = textBox(NSRect(x: 0, y: 0, width: 100, height: 20), outline: true)
        assertPoint(ArrowConnectors.borderPoint(of: text, toward: NSPoint(x: 900, y: 10), gap: 0)!, 105, 10)
        let plain = textBox(NSRect(x: 0, y: 0, width: 100, height: 20), outline: false)
        assertPoint(ArrowConnectors.borderPoint(of: plain, toward: NSPoint(x: 900, y: 10), gap: 0)!, 100, 10)
    }

    func testRoundedCornerFollowsTheCurve() {
        let box = rect(NSRect(x: 0, y: 0, width: 100, height: 100))
        box.rectCornerRadius = 30
        box.rectFillStyle = .fill  // no stroke: the paint is the path itself
        let corner = ArrowConnectors.borderPoint(of: box, toward: NSPoint(x: 1000, y: 1000), gap: 0)!
        // Arc center (70,70), radius 30: the 45° point is 30/√2 past it.
        XCTAssertEqual(corner.x, 70 + 30 / sqrt(2), accuracy: 0.01)
    }

    func testBorderPointOfEllipseAndNumber() {
        let oval = Annotation(tool: .ellipse, startPoint: .zero, endPoint: NSPoint(x: 200, y: 100),
                              color: .red, strokeWidth: 2)
        assertPoint(ArrowConnectors.borderPoint(of: oval, toward: NSPoint(x: 100, y: 999), gap: 0)!, 100, 101)
        assertPoint(ArrowConnectors.borderPoint(of: oval, toward: NSPoint(x: -999, y: 50), gap: 0)!, -1, 50)

        let number = Annotation(tool: .number, startPoint: NSPoint(x: 10, y: 10), endPoint: NSPoint(x: 10, y: 10),
                                color: .red, strokeWidth: 2)
        let radius: CGFloat = 8 + 2 * 3
        assertPoint(ArrowConnectors.borderPoint(of: number, toward: NSPoint(x: 10, y: 100), gap: 0)!, 10, 10 + radius)
    }

    func testRotatedRectangleUsesItsOwnFrame() {
        let box = rect(NSRect(x: -50, y: -10, width: 100, height: 20))
        box.rotation = .pi / 2  // now 20 wide, 100 tall
        let up = ArrowConnectors.borderPoint(of: box, toward: NSPoint(x: 0, y: 500), gap: 0)!
        assertPoint(up, 0, 51)
    }

    func testOnlyShapesAreConnectable() {
        XCTAssertTrue(ArrowConnectors.isConnectable(rect(NSRect(x: 0, y: 0, width: 10, height: 10))))
        XCTAssertFalse(ArrowConnectors.isConnectable(arrow(.zero, NSPoint(x: 5, y: 5))))
        let emptyText = Annotation(tool: .text, startPoint: .zero, endPoint: .zero, color: .red, strokeWidth: 2)
        XCTAssertFalse(ArrowConnectors.isConnectable(emptyText), "text without a box has no outline")
    }

    func testHoverAndDropTargets() {
        let box = rect(NSRect(x: 0, y: 0, width: 100, height: 100))
        XCTAssertNotNil(ArrowConnectors.hoverTarget(in: [box], at: NSPoint(x: 104, y: 50), threshold: 6))
        XCTAssertNil(ArrowConnectors.hoverTarget(in: [box], at: NSPoint(x: 50, y: 50), threshold: 6),
                     "the middle of a shape is its body, not its border")
        XCTAssertNil(ArrowConnectors.hoverTarget(in: [box], at: NSPoint(x: 104, y: 50), threshold: 6, excluding: box))
        XCTAssertTrue(ArrowConnectors.dropTarget(in: [box], at: NSPoint(x: 50, y: 50), margin: 0) === box)
        XCTAssertNil(ArrowConnectors.dropTarget(in: [box], at: NSPoint(x: 50, y: 50), margin: 0,
                                                excluding: [box.connectorID]))
    }

    func testArrowBetweenTwoShapesFollowsThemWhenMoved() {
        let a = rect(NSRect(x: 0, y: 0, width: 100, height: 100))
        let b = rect(NSRect(x: 300, y: 0, width: 100, height: 100))
        let link = arrow(NSPoint(x: 1, y: 1), NSPoint(x: 2, y: 2))
        link.connectedStartID = a.connectorID
        link.connectedEndID = b.connectorID

        // 1 pt of rectangle stroke, then the start's 1 pt round cap; the head's tip touches.
        let startGap: CGFloat = 1 + 1
        let endGap: CGFloat = 1
        XCTAssertTrue(ArrowConnectors.resolve([a, b, link]))
        assertPoint(link.startPoint, 100 + startGap, 50)
        assertPoint(link.endPoint, 300 - endGap, 50)
        XCTAssertFalse(ArrowConnectors.resolve([a, b, link]), "resolving again changes nothing")

        b.move(dx: 0, dy: 200)
        XCTAssertTrue(ArrowConnectors.resolve([a, b, link]))
        // Diagonal neighbours: the connector runs corner to corner, each end
        // touching its shape's paint (1 pt stroke) with its own reach.
        XCTAssertGreaterThan(link.endPoint.y, link.startPoint.y)
        XCTAssertFalse(ArrowConnectors.contains(a, point: link.startPoint, margin: 0.99))
        XCTAssertTrue(ArrowConnectors.contains(a, point: link.startPoint, margin: 1.01))
        XCTAssertTrue(ArrowConnectors.contains(b, point: link.endPoint, margin: 0.01))
    }

    func testOneEndedArrowAimsAtItsFreeEnd() {
        let a = rect(NSRect(x: 0, y: 0, width: 100, height: 100))
        let link = arrow(NSPoint(x: 100, y: 50), NSPoint(x: 50, y: 400))
        link.connectedStartID = a.connectorID
        ArrowConnectors.resolve([a, link])
        assertPoint(link.startPoint, 50, 101 + 1)
        assertPoint(link.endPoint, 50, 400)
    }

    func testDeletedShapeLeavesArrowWhereItWas() {
        let link = arrow(NSPoint(x: 10, y: 10), NSPoint(x: 90, y: 90))
        link.connectedStartID = UUID()
        XCTAssertFalse(ArrowConnectors.resolve([link]))
        assertPoint(link.startPoint, 10, 10)
    }

    func testBendTravelsWithTheEnds() {
        let a = rect(NSRect(x: 0, y: 0, width: 100, height: 100))
        let link = arrow(NSPoint(x: 104, y: 50), NSPoint(x: 400, y: 50))
        link.controlPoint = NSPoint(x: 250, y: 120)
        link.connectedStartID = a.connectorID
        ArrowConnectors.resolve([a, link])
        a.move(dx: 0, dy: 40)
        let before = link.controlPoint!
        let startBefore = link.startPoint
        ArrowConnectors.resolve([a, link])
        let startShift = link.startPoint.y - startBefore.y
        XCTAssertEqual(link.controlPoint!.y - before.y, startShift / 2, accuracy: 0.01)
    }

    func testCopiesGetFreshIdentitiesAndKeepInternalLinksOnly() {
        let a = rect(NSRect(x: 0, y: 0, width: 10, height: 10))
        let outside = rect(NSRect(x: 50, y: 0, width: 10, height: 10))
        let link = arrow(.zero, NSPoint(x: 50, y: 5))
        link.connectedStartID = a.connectorID
        link.connectedEndID = outside.connectorID

        let copies = [a.clone(), link.clone()]
        ArrowConnectors.reassignIdentities(copies)
        XCTAssertNotEqual(copies[0].connectorID, a.connectorID)
        XCTAssertEqual(copies[1].connectedStartID, copies[0].connectorID)
        XCTAssertNil(copies[1].connectedEndID, "a copy must not snap onto the original's shape")
    }

    func testConnectionsSurviveSerialization() throws {
        let a = rect(NSRect(x: 0, y: 0, width: 10, height: 10))
        let link = arrow(.zero, NSPoint(x: 50, y: 5))
        link.connectedStartID = a.connectorID
        let data = try XCTUnwrap(AnnotationSerializer.encode([a, link]))
        let decoded = try XCTUnwrap(AnnotationSerializer.decode(data))
        XCTAssertEqual(decoded[1].connectedStartID, decoded[0].connectorID)
    }

    func testEndPaintFollowsWhatEachStyleDraws() {
        let link = arrow(.zero, NSPoint(x: 300, y: 50))
        link.strokeWidth = 12
        func reach(_ atStart: Bool) -> CGFloat {
            ArrowConnectors.endPaint(of: link, atStart: atStart, length: 300)
                .filter { $0.side == 0 }.map { $0.radius - $0.back }.max()!
        }
        XCTAssertEqual(reach(true), 6, "round cap")
        XCTAssertEqual(reach(false), 0, "filled head ends on its point")
        link.arrowStyle = .tail
        XCTAssertEqual(reach(true), 24, "tail circle radius")
        link.arrowReversed = true
        XCTAssertEqual(reach(false), 24, "reversed: the tail is at the end")
        link.arrowStyle = .open
        XCTAssertEqual(reach(true), 6, "stroked chevron tip")
        link.outlineColor = .black
        XCTAssertEqual(reach(true), 9)
    }

    func testHeadWingsStayOffAShallowEdge() {
        // A wide box aimed at from far to the side: pointing at its center the
        // head's wing would land on the top edge with the tip in the air, so
        // the tip moves to the nearest spot (the corner) and touches there.
        let wide = rect(NSRect(x: 0, y: 0, width: 400, height: 30))
        let link = arrow(NSPoint(x: 600, y: 120), .zero)
        link.connectedEndID = wide.connectorID
        ArrowConnectors.resolve([wide, link])
        XCTAssertTrue(ArrowConnectors.contains(wide, point: link.endPoint, margin: 0.05), "the tip touches")
        let ux = link.startPoint.x - link.endPoint.x, uy = link.startPoint.y - link.endPoint.y
        let len = hypot(ux, uy)
        for dab in ArrowConnectors.endPaint(of: link, atStart: false, length: len) where dab.back > 0.5 {
            let p = NSPoint(x: link.endPoint.x + ux / len * dab.back - uy / len * dab.side,
                            y: link.endPoint.y + uy / len * dab.back + ux / len * dab.side)
            XCTAssertFalse(ArrowConnectors.contains(wide, point: p, margin: dab.radius), "wing on the edge at \(p)")
        }
    }

    func testSteepArrowsStillPointAtTheCenter() {
        let box = rect(NSRect(x: 0, y: 0, width: 100, height: 100))
        let link = arrow(NSPoint(x: 400, y: 200), .zero)
        link.connectedEndID = box.connectorID
        ArrowConnectors.resolve([box, link])
        // On the line from (50,50) to (400,200), touching the right side's paint at x = 101.
        XCTAssertEqual(link.endPoint.x, 101, accuracy: 0.01)
        XCTAssertEqual(link.endPoint.y, 50 + 51 * 150 / 350, accuracy: 0.01)
    }

    // MARK: Fixed points

    /// Box 100x50 at the origin, arrow pinned to its top edge a quarter in from the left.
    private func pinnedSetup() -> (box: Annotation, link: Annotation) {
        let box = rect(NSRect(x: 0, y: 0, width: 100, height: 50))
        let link = arrow(NSPoint(x: 25, y: 51), NSPoint(x: 300, y: 300))
        link.connectedStartID = box.connectorID
        link.connectedStartPin = ArrowConnectors.pin(on: box, at: NSPoint(x: 25, y: 50))
        ArrowConnectors.resolve([box, link])
        return (box, link)
    }

    func testPinnedEndLeavesFromItsSpot() {
        let (box, link) = pinnedSetup()
        // Just outside the top edge's paint (1 pt), at the pinned spot.
        XCTAssertEqual(link.startPoint.x, 25, accuracy: 2)
        XCTAssertGreaterThan(link.startPoint.y, 51)
        XCTAssertLessThan(link.startPoint.y, 54)
        XCTAssertFalse(ArrowConnectors.contains(box, point: link.startPoint, margin: 0.9))
    }

    func testPinnedEndStaysOnItsSpotWhenTheShapeMoves() {
        let (box, link) = pinnedSetup()
        let before = link.startPoint
        // Far left: an automatic end would move round to the right side.
        box.move(dx: -400, dy: 0)
        ArrowConnectors.resolve([box, link])
        XCTAssertEqual(link.startPoint.x, before.x - 400, accuracy: 3)
        XCTAssertEqual(link.startPoint.y, before.y, accuracy: 2)
        assertPoint(link.endPoint, 300, 300)
    }

    func testPinnedEndScalesWithTheShape() {
        let (box, link) = pinnedSetup()
        box.endPoint = NSPoint(x: 200, y: 50)
        ArrowConnectors.resolve([box, link])
        XCTAssertEqual(link.startPoint.x, 50, accuracy: 3, "a quarter of the new width")
        XCTAssertGreaterThan(link.startPoint.y, 51)
    }

    func testPinnedEndTurnsWithTheShape() {
        let (box, link) = pinnedSetup()
        box.rotation = .pi / 2
        link.endPoint = NSPoint(x: -300, y: 0)
        ArrowConnectors.resolve([box, link])
        // The top edge is now the left one (x = 25), the spot a quarter of the way along it.
        XCTAssertLessThan(link.startPoint.x, 24)
        XCTAssertGreaterThan(link.startPoint.x, 21)
        XCTAssertEqual(link.startPoint.y, 0, accuracy: 2)
    }

    func testPinnedEndAimedThroughTheShapeLeavesAlongTheCenterLine() {
        let (box, link) = pinnedSetup()
        link.endPoint = NSPoint(x: 25, y: -400)  // below: the arrow can't run through the box
        ArrowConnectors.resolve([box, link])
        XCTAssertGreaterThan(link.startPoint.y, 51)
        XCTAssertLessThan(link.startPoint.x, 50)
    }

    func testDropOnTheBorderPinsAndInsideIsAutomatic() {
        let box = rect(NSRect(x: 0, y: 0, width: 100, height: 50))
        XCTAssertNil(ArrowConnectors.dropPin(on: box, at: NSPoint(x: 50, y: 25), band: 12))
        XCTAssertNil(ArrowConnectors.dropPin(on: box, at: NSPoint(x: 30, y: 30), band: 12))
        let pin = try? XCTUnwrap(ArrowConnectors.dropPin(on: box, at: NSPoint(x: 80, y: 46), band: 12))
        XCTAssertEqual(pin?.y ?? 0, 0.52, accuracy: 0.01, "pinned on the top edge's paint")
        XCTAssertNotNil(ArrowConnectors.dropPin(on: box, at: NSPoint(x: 103, y: 25), band: 12), "just outside")
        // A small shape keeps an automatic middle: the band shrinks to 30% of its side.
        let small = rect(NSRect(x: 0, y: 0, width: 20, height: 20))
        XCTAssertNil(ArrowConnectors.dropPin(on: small, at: NSPoint(x: 10, y: 10), band: 12))
    }

    func testChangingTheShapeDropsThePin() {
        let (_, link) = pinnedSetup()
        XCTAssertNotNil(link.connectedStartPin)
        link.connectedStartID = UUID()
        XCTAssertNil(link.connectedStartPin)
    }

    func testPinsSurviveCopiesAndSerialization() throws {
        let (box, link) = pinnedSetup()
        let pin = link.connectedStartPin
        let copies = [box.clone(), link.clone()]
        ArrowConnectors.reassignIdentities(copies)
        XCTAssertEqual(copies[1].connectedStartID, copies[0].connectorID)
        XCTAssertEqual(copies[1].connectedStartPin, pin)
        let data = try XCTUnwrap(AnnotationSerializer.encode([box, link]))
        let decoded = try XCTUnwrap(AnnotationSerializer.decode(data))
        XCTAssertEqual(decoded[1].connectedStartPin, pin)
    }

    private func textBox(_ r: NSRect, outline: Bool, background: Bool = false) -> Annotation {
        let t = Annotation(tool: .text, startPoint: r.origin, endPoint: NSPoint(x: r.maxX, y: r.maxY),
                           color: .black, strokeWidth: 2)
        t.textDrawRect = r
        t.textImage = ImageProbe.solidImage(width: max(1, Int(r.width)), height: max(1, Int(r.height)), color: CGColor(gray: 0, alpha: 1))
        if outline { t.textOutlineColor = .systemGreen }
        if background { t.textBgColor = .systemYellow }
        return t
    }
}
