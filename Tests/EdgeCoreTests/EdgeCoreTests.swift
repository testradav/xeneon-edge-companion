import CoreGraphics
import Foundation
import Testing
@testable import EdgeCore

@Suite struct TouchReportTests {
  @Test func parsesWithReportID() {
    let r = TouchReport.parse([0x07, 0x01, 0xFF, 0x3F, 0x7F, 0x25, 0x00])
    #expect(r == TouchReport(isDown: true, x: 16383, y: 9599))
  }

  @Test func parsesWithoutReportID() {
    let r = TouchReport.parse([0x00, 0x10, 0x00, 0x20, 0x00, 0x00])
    #expect(r == TouchReport(isDown: false, x: 16, y: 32))
  }

  @Test func rejectsOtherReports() {
    #expect(TouchReport.parse([0x0D, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]) == nil)
    #expect(TouchReport.parse([0x07, 0x01]) == nil)
  }
}

@Suite struct CoordinateMapperTests {
  let bounds = CGRect(x: -2560, y: 1692, width: 2560, height: 720)

  @Test func mapsCornersInsideBounds() {
    let m = CoordinateMapper(displayBounds: bounds)
    #expect(m.map(x: 0, y: 0) == CGPoint(x: -2560, y: 1692))
    let far = m.map(x: 16383, y: 9599)
    #expect(far == CGPoint(x: -1, y: 2411))
    #expect(bounds.contains(far))
  }

  @Test func clampsOutOfRange() {
    let m = CoordinateMapper(displayBounds: bounds)
    #expect(bounds.contains(m.map(x: 20000, y: 12000)))
  }

  @Test func rotation180() {
    let m = CoordinateMapper(displayBounds: CGRect(x: 0, y: 0, width: 101, height: 11), rotation: 180)
    #expect(m.map(x: 0, y: 0) == CGPoint(x: 100, y: 10))
  }

  /// The model: the touch controller counts x along the long side and y down the short side of the
  /// Edge lying flat. `CGDisplayRotation` is how far the panel itself is turned clockwise (its header:
  /// at 90° "what was the physical top is now the right side"), and macOS turns the picture back the
  /// other way so it reads upright. So at 90 the panel's left end is at the top and its top edge on
  /// the right; at 270 its right end is at the top and its top edge on the left. A finger moving left
  /// on the screen moves along raw +y at 90 and raw -y at 270; moving up, along raw -x and raw +x.
  private func raw(across a: Double, down d: Double, rotation: Int) -> (x: UInt16, y: UInt16) {
    let (nx, ny): (Double, Double)
    switch rotation {
    case 90: (nx, ny) = (d, 1 - a)
    case 180: (nx, ny) = (1 - a, 1 - d)
    case 270: (nx, ny) = (1 - d, a)
    default: (nx, ny) = (a, d)
    }
    return (UInt16((nx * 16383).rounded()), UInt16((ny * 9599).rounded()))
  }

  /// The Edge as macOS lays it out, from a real one: left of the main display, upright when turned.
  private func screen(_ rotation: Int) -> CGRect {
    rotation % 180 == 0 ? CGRect(x: -2560, y: 0, width: 2560, height: 720) : CGRect(x: -2009, y: 0, width: 720, height: 2560)
  }

  @Test(arguments: [0, 90, 180, 270]) func tapsLandWhereTheFingerIs(rotation: Int) {
    let b = screen(rotation)
    let m = CoordinateMapper(displayBounds: b, rotation: rotation)
    for (a, d) in [(0.0, 0.0), (1, 0), (0, 1), (1, 1), (0.25, 0.1), (0.8, 0.6)] {
      let r = raw(across: a, down: d, rotation: rotation)
      let p = m.map(x: r.x, y: r.y)
      #expect(abs(p.x - (b.minX + a * (b.width - 1))) < 0.5 && abs(p.y - (b.minY + d * (b.height - 1))) < 0.5, "\(a), \(d)")
    }
  }

  /// A finger moving from one point of the screen to another, as fractions across and down, through
  /// the mapper and the gesture engine: the total scroll it makes.
  private func swipe(rotation: Int, from: (Double, Double), to: (Double, Double)) -> (dx: Double, dy: Double) {
    let m = CoordinateMapper(displayBounds: screen(rotation), rotation: rotation)
    var g = GestureEngine()
    var actions: [GestureAction] = []
    var last = CGPoint.zero
    for i in 0 ... 12 {
      let t = Double(i) / 12
      let r = raw(across: from.0 + (to.0 - from.0) * t, down: from.1 + (to.1 - from.1) * t, rotation: rotation)
      last = m.map(x: r.x, y: r.y)
      actions += g.handle(down: true, point: last, time: t * 0.2)
    }
    actions += g.handle(down: false, point: last, time: 0.21)
    return actions.reduce((0, 0)) { total, action in
      guard case let .scroll(_, dx, dy, _) = action else { return total }
      return (total.dx + dx, total.dy + dy)
    }
  }

  /// The dashboard turns the page on a sideways swipe of over 90 points, and offers an upward one of
  /// over 70 to the widget under it, each when it is 1.5 times its other way.
  @Test(arguments: [0, 90, 180, 270]) func swipesGoTheWayTheFingerGoes(rotation: Int) {
    let left = swipe(rotation: rotation, from: (0.8, 0.5), to: (0.2, 0.5))
    #expect(left.dx < -90 && abs(left.dx) > abs(left.dy) * 1.5)
    let right = swipe(rotation: rotation, from: (0.2, 0.5), to: (0.8, 0.5))
    #expect(right.dx > 90 && abs(right.dx) > abs(right.dy) * 1.5)
    let up = swipe(rotation: rotation, from: (0.5, 0.6), to: (0.5, 0.4))
    #expect(up.dy < -70 && abs(up.dy) > abs(up.dx) * 1.5)
    let down = swipe(rotation: rotation, from: (0.5, 0.4), to: (0.5, 0.6))
    #expect(down.dy > 70 && abs(down.dy) > abs(down.dx) * 1.5)
  }

  @Test func uprightSwipesRunAlongTheShortSide() {
    // Left on the upright screen is toward the panel's bottom edge at 90 and its top edge at 270.
    #expect(raw(across: 0.2, down: 0.5, rotation: 90).y > raw(across: 0.8, down: 0.5, rotation: 90).y)
    #expect(raw(across: 0.2, down: 0.5, rotation: 270).y < raw(across: 0.8, down: 0.5, rotation: 270).y)
    let m90 = CoordinateMapper(displayBounds: screen(90), rotation: 90)
    let m270 = CoordinateMapper(displayBounds: screen(270), rotation: 270)
    // The panel's top-left corner is at the screen's top right at 90 and bottom left at 270.
    #expect(m90.map(x: 0, y: 0) == CGPoint(x: -1290, y: 0))
    #expect(m270.map(x: 0, y: 0) == CGPoint(x: -2009, y: 2559))
  }

  @Test func calibrationSolve() throws {
    let cal = try #require(TouchCalibration.solve(
      expected: CGPoint(x: 0.1, y: 0.1), touched: CGPoint(x: 0.12, y: 0.08),
      expected: CGPoint(x: 0.9, y: 0.9), touched: CGPoint(x: 0.92, y: 0.88)))
    let (x, y) = cal.apply(0.12, 0.08)
    #expect(abs(x - 0.1) < 1e-9)
    #expect(abs(y - 0.1) < 1e-9)
  }
}

@Suite struct GestureEngineTests {
  func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

  @Test func tapProducesClick() {
    var g = GestureEngine()
    #expect(g.handle(down: true, point: p(10, 10), time: 0) == [.touchBegan(p(10, 10))])
    #expect(g.handle(down: true, point: p(12, 11), time: 0.02).isEmpty)
    #expect(g.handle(down: false, point: p(12, 11), time: 0.05) == [.click(p(10, 10), clickCount: 1), .touchEnded])
  }

  @Test func doubleTap() {
    var g = GestureEngine()
    _ = g.handle(down: true, point: p(10, 10), time: 0)
    _ = g.handle(down: false, point: p(10, 10), time: 0.05)
    _ = g.handle(down: true, point: p(14, 12), time: 0.2)
    #expect(g.handle(down: false, point: p(14, 12), time: 0.25).first == .click(p(14, 12), clickCount: 2))
  }

  @Test func verticalMoveScrollsWithMomentum() {
    var g = GestureEngine()
    _ = g.handle(down: true, point: p(100, 100), time: 0)
    let began = g.handle(down: true, point: p(100, 130), time: 0.016)
    #expect(began == [.scroll(at: p(100, 100), dx: 0, dy: 30, phase: .began)])
    #expect(g.handle(down: true, point: p(100, 160), time: 0.032) == [.scroll(at: p(100, 160), dx: 0, dy: 30, phase: .changed)])
    let end = g.handle(down: false, point: p(100, 160), time: 0.04)
    #expect(end.contains(.scroll(at: p(100, 160), dx: 0, dy: 0, phase: .ended)))
    #expect(end.contains(.momentum(at: p(100, 160), dx: 0, dy: 0, phase: .began)))
    #expect(g.needsTick)
    var t = 0.04
    var ended = false
    for _ in 0 ..< 600 {
      t += 1.0 / 60
      if g.tick(now: t).contains(where: { if case .momentum(_, _, _, .ended) = $0 { return true } else { return false } }) {
        ended = true
        break
      }
    }
    #expect(ended)
    #expect(!g.needsTick)
  }

  @Test func horizontalMoveDragsWhenEnabled() {
    var cfg = GestureConfig()
    cfg.horizontalMoveDrags = true
    var g = GestureEngine(config: cfg)
    _ = g.handle(down: true, point: p(100, 100), time: 0)
    let a = g.handle(down: true, point: p(140, 102), time: 0.02)
    #expect(a == [.pointerDown(p(100, 100), clickCount: 1), .pointerDrag(p(140, 102))])
    #expect(g.handle(down: false, point: p(150, 102), time: 0.05) == [.pointerUp(p(150, 102), clickCount: 1), .touchEnded])
  }

  @Test func horizontalMoveScrollsByDefault() {
    var g = GestureEngine()
    _ = g.handle(down: true, point: p(100, 100), time: 0)
    #expect(g.handle(down: true, point: p(140, 102), time: 0.02) == [.scroll(at: p(100, 100), dx: 40, dy: 2, phase: .began)])
  }

  @Test func holdThenMoveDrags() {
    var g = GestureEngine()
    _ = g.handle(down: true, point: p(100, 100), time: 0)
    _ = g.handle(down: true, point: p(101, 100), time: 0.35)
    #expect(g.handle(down: true, point: p(140, 100), time: 0.4).first == .pointerDown(p(100, 100), clickCount: 1))
  }

  @Test func longPressRightClicksOnce() {
    var g = GestureEngine()
    _ = g.handle(down: true, point: p(50, 50), time: 0)
    #expect(g.tick(now: 0.3).isEmpty)
    _ = g.handle(down: true, point: p(51, 50), time: 0.5)
    #expect(g.tick(now: 0.6) == [.rightClick(p(50, 50))])
    #expect(g.handle(down: true, point: p(80, 50), time: 0.7).isEmpty)
    #expect(g.handle(down: false, point: p(80, 50), time: 0.8) == [.touchEnded])
  }

  /// Feeds a finger resting near `point`, sampled every 10 ms, and returns what it caused with the times.
  private func rest(_ g: inout GestureEngine, at point: CGPoint, from start: Double = 0, to end: Double) -> [(Double, GestureAction)] {
    var out: [(Double, GestureAction)] = []
    for i in Int(start * 100) ... Int(end * 100) {
      let t = Double(i) / 100
      out += g.handle(down: true, point: point, time: t).map { (t, $0) }
      out += g.tick(now: t + 0.005).map { (t, $0) }
    }
    return out
  }

  @Test func restingTwoSecondsHoldsOnceAfterTheRightClick() {
    var g = GestureEngine()
    let out = rest(&g, at: p(50, 50), to: 4)
    #expect(out.map(\.1) == [.touchBegan(p(50, 50)), .rightClick(p(50, 50)), .hold(p(50, 50))])
    #expect(abs((out.last?.0 ?? 0) - 2) < 0.02)
    #expect(g.handle(down: false, point: p(50, 50), time: 4.1) == [.touchEnded])
  }

  @Test func liftingBeforeTwoSecondsIsNoHold() {
    var g = GestureEngine()
    #expect(!rest(&g, at: p(50, 50), to: 1.9).contains { $0.1 == .hold(p(50, 50)) })
    #expect(g.handle(down: false, point: p(50, 50), time: 1.95) == [.touchEnded])
    #expect(g.tick(now: 2.5).isEmpty)
  }

  @Test func driftingIsStillAHoldButMovingAwayIsNot() {
    var g = GestureEngine()
    _ = rest(&g, at: p(50, 50), to: 1)
    #expect(rest(&g, at: p(70, 50), from: 1.01, to: 2.5).map(\.1) == [.hold(p(50, 50))])
    _ = g.handle(down: false, point: p(70, 50), time: 2.6)

    g = GestureEngine()
    _ = rest(&g, at: p(50, 50), to: 1)
    #expect(rest(&g, at: p(100, 50), from: 1.01, to: 3).isEmpty)
  }

  /// Without the right-click, touches on other apps can still click or drag after resting.
  @Test func holdLeavesTheTouchAloneWithoutRightClick() {
    var cfg = GestureConfig()
    cfg.longPressRightClick = false
    var g = GestureEngine(config: cfg)
    #expect(rest(&g, at: p(50, 50), to: 3).map(\.1) == [.touchBegan(p(50, 50)), .hold(p(50, 50))])
    #expect(g.handle(down: false, point: p(50, 50), time: 3.1) == [.click(p(50, 50), clickCount: 1), .touchEnded])
  }

  @Test func scrollingAndDraggingNeverHold() {
    var g = GestureEngine()
    _ = g.handle(down: true, point: p(50, 50), time: 0)
    _ = g.handle(down: true, point: p(50, 90), time: 0.05)
    #expect(rest(&g, at: p(50, 90), from: 0.06, to: 3).isEmpty)

    g = GestureEngine()
    _ = g.handle(down: true, point: p(50, 50), time: 0)
    _ = g.handle(down: true, point: p(90, 50), time: 0.4)
    #expect(rest(&g, at: p(90, 50), from: 0.41, to: 3).isEmpty)
  }

  @Test func watchdogReleasesDragWithoutClick() {
    var cfg = GestureConfig()
    cfg.horizontalMoveDrags = true
    var g = GestureEngine(config: cfg)
    _ = g.handle(down: true, point: p(0, 0), time: 0)
    _ = g.handle(down: true, point: p(50, 0), time: 0.02)
    let out = g.tick(now: 2)
    #expect(out == [.pointerUp(p(50, 0), clickCount: 1), .touchEnded])
  }

  @Test func watchdogDropsPendingTapSilently() {
    var g = GestureEngine()
    var cfg = GestureConfig()
    cfg.longPressRightClick = false
    g.config = cfg
    _ = g.handle(down: true, point: p(0, 0), time: 0)
    #expect(g.tick(now: 2) == [.touchEnded])
  }
}

@Suite struct DDCTests {
  @Test func setPacketMatchesKnownGood() {
    // Verified on the panel: writing blue gain 55 read back as 140/255.
    let pkt = DDCPacket.setVCP(0x1A, value: 55)
    var chk: UInt8 = 0x6E ^ 0x51
    for b in [UInt8(0x84), 0x03, 0x1A, 0x00, 55] { chk ^= b }
    #expect(pkt == [0x84, 0x03, 0x1A, 0x00, 55, chk])
  }

  @Test func getPacket() {
    let pkt = DDCPacket.getVCP(0x14)
    #expect(pkt.prefix(3) == [0x82, 0x01, 0x14])
  }

  @Test func parsesReply() {
    var reply: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x16, 0x00, 0x00, 0xFF, 0x00, 0x97, 0]
    var c: UInt8 = 0x50
    for i in 0 ..< 10 { c ^= reply[i] }
    reply[10] = c
    #expect(DDCPacket.parseReply(reply, expecting: 0x16) == .success(.init(vcp: 0x16, current: 151, maximum: 255)))
    reply[10] ^= 1
    #expect(DDCPacket.parseReply(reply, expecting: 0x16) == .failure(.badChecksum))
  }

  @Test func whiteBalanceReadback() {
    #expect(WhiteBalance.fromReadback(red: 151, green: 127, blue: 139) == WhiteBalance(red: 59, green: 50, blue: 55))
    #expect(WhiteBalance(red: 150, green: -3, blue: 50) == WhiteBalance(red: 100, green: 0, blue: 50))
  }

  @Test func keepBrightnessPreset() {
    #expect(WhiteBalance.d65KeepBrightness == WhiteBalance(red: 62, green: 50, blue: 43))
    #expect(abs(WhiteBalance.d65KeepBrightness.luma - WhiteBalance.factory.luma) < 1)
  }

  @Test func scalingCapsAtFullGain() {
    #expect(WhiteBalance(red: 80, green: 40, blue: 20).scaled(by: 2) == WhiteBalance(red: 100, green: 50, blue: 25))
  }

}

@Suite struct PointerMathTests {
  // This Mac: 6K main on top, built-in to its upper left, Edge below the main display.
  let main = CGRect(x: 0, y: 0, width: 3008, height: 1692)
  let builtIn = CGRect(x: -1710, y: 0, width: 1710, height: 1107)
  let edge = CGRect(x: 273, y: 1692, width: 2560, height: 720)
  var all: [CGRect] { [main, builtIn, edge] }

  @Test func fenceClampsJustOutsideNearestEdge() {
    let p = PointerMath.fenceClamp(CGPoint(x: 400, y: 1700), fenced: edge, lastOutside: CGPoint(x: 380, y: 1650), displays: all, fallback: main)
    #expect(p == CGPoint(x: 400, y: 1691))
  }

  @Test func fenceDeepPointStillReturnsToNeighbour() {
    let p = PointerMath.fenceClamp(CGPoint(x: 1500, y: 2300), fenced: edge, lastOutside: nil, displays: all, fallback: main)
    #expect(p == CGPoint(x: 1500, y: 1691))
  }

  @Test func fenceFallsBackToMainCentre() {
    let lonely = CGRect(x: 5000, y: 5000, width: 100, height: 100)
    let p = PointerMath.fenceClamp(CGPoint(x: 5050, y: 5050), fenced: lonely, lastOutside: nil, displays: [main, lonely], fallback: main)
    #expect(p == CGPoint(x: main.midX, y: main.midY))
  }

  @Test func dockClampKeepsPointerOffEdgeBottom() {
    #expect(PointerMath.dockClamp(CGPoint(x: 1000, y: 2411), displays: all, blocked: [edge], edge: .bottom) == CGPoint(x: 1000, y: 2408))
    #expect(PointerMath.dockClamp(CGPoint(x: 1000, y: 2300), displays: all, blocked: [edge], edge: .bottom) == nil)
  }

  @Test func dockClampLeavesOtherDisplaysAlone() {
    // The Dock may still go to the built-in or the main display.
    #expect(PointerMath.dockClamp(CGPoint(x: -800, y: 1106), displays: all, blocked: [edge], edge: .bottom) == nil)
    #expect(PointerMath.dockClamp(CGPoint(x: 100, y: 1691), displays: all, blocked: [edge], edge: .bottom) == nil)
  }

  @Test func dockTriggerUsesLongestFreeStretchOfMainBottom() {
    // Main's bottom is shared with the Edge from x 273 to 2833; free stretches are 0–273 and 2833–3008.
    let p = PointerMath.dockTriggerPoint(on: main, edge: .bottom, displays: all)
    #expect(p?.y == 1691)
    #expect((p?.x ?? -1) > 100 && (p?.x ?? -1) < 180)
  }

  @Test func dockTriggerNilWhenEdgeFullyShared() {
    let top = CGRect(x: 0, y: 0, width: 100, height: 100)
    let below = CGRect(x: -50, y: 100, width: 200, height: 100)
    #expect(PointerMath.dockTriggerPoint(on: top, edge: .bottom, displays: [top, below]) == nil)
  }

  @Test func dockClampSkipsSharedEdges() {
    // The built-in's right edge touches the main display: crossing must stay possible.
    #expect(PointerMath.dockClamp(CGPoint(x: -1, y: 500), displays: all, blocked: [builtIn], edge: .right) == nil)
    // Its left edge is free, so a left Dock is kept off it.
    #expect(PointerMath.dockClamp(CGPoint(x: -1710, y: 500), displays: all, blocked: [builtIn], edge: .left) == CGPoint(x: -1707, y: 500))
  }
}

@Suite struct GridLayoutTests {
  typealias P = GridLayout.Placement

  private func size(_ columns: Int, _ rows: Int) -> WidgetSize { WidgetSize(columns: columns, rows: rows) }

  @Test func smallWidgetsFillColumnByColumn() throws {
    let p = try #require(GridLayout.pack([.small, .small, .small, .small]))
    #expect(p.map { [$0.column, $0.row] } == [[0, 0], [0, 1], [1, 0], [1, 1]])
  }

  @Test func grownPlacementCoversTheOriginalInsideTheGrid() throws {
    for target in [size(1, 1), size(3, 2), size(8, 2)] {
      for columns in 1 ... 8 { for rows in 1 ... 2 { for column in 0 ... 8 - columns { for row in 0 ... 2 - rows {
        let cell = P(index: 0, column: column, row: row, columns: columns, rows: rows)
        let grown = cell.grown(to: target)
        #expect(grown.columns >= target.columns && grown.rows >= target.rows)
        #expect(grown.column >= 0 && grown.column + grown.columns <= 8 && grown.row >= 0 && grown.row + grown.rows <= 2)
        #expect(grown.column <= column && grown.column + grown.columns >= column + columns)
        #expect(grown.row <= row && grown.row + grown.rows >= row + rows)
      } } } }
    }
  }

  @Test func sixteenSmallWidgetsFillThePage() throws {
    let p = try #require(GridLayout.pack(Array(repeating: .small, count: 16)))
    #expect(Set(p.map { [$0.column, $0.row] }).count == 16)
    for row in 0 ..< 2 { #expect(p.filter { $0.row == row }.map(\.column) == Array(0 ..< 8)) }
    #expect(GridLayout.pack(Array(repeating: .small, count: 17)) == nil)
  }

  @Test func tallTakesWholeColumn() throws {
    let p = try #require(GridLayout.pack([.tall, .small, .small]))
    #expect(p[0] == P(index: 0, column: 0, row: 0, columns: 1, rows: 2))
    #expect(p[1].column == 1 && p[2].column == 1)
  }

  @Test func wideAndLarge() throws {
    let p = try #require(GridLayout.pack([.small, .wide, .large, .small]))
    // small at (0,0); wide fits under it at (0,1); the last small takes the gap at (1,0).
    #expect(p[0] == P(index: 0, column: 0, row: 0, columns: 1, rows: 1))
    #expect(p[1] == P(index: 1, column: 0, row: 1, columns: 2, rows: 1))
    #expect(p[2] == P(index: 2, column: 2, row: 0, columns: 2, rows: 2))
    #expect(p[3] == P(index: 3, column: 1, row: 0, columns: 1, rows: 1))
  }

  @Test func widgetsCanSpanTheWholePage() {
    #expect(GridLayout.pack([size(8, 2)]) == [P(index: 0, column: 0, row: 0, columns: 8, rows: 2)])
    #expect(GridLayout.pack([size(8, 1), size(8, 1)])?.map(\.row) == [0, 1])
    #expect(GridLayout.pack([size(8, 2), .small]) == nil)
    // Enough free cells, but no row with five in a line left.
    #expect(GridLayout.pack([size(5, 1), size(5, 1), size(5, 1)]) == nil)
  }

  @Test func earlierWidgetsMakeRoomForLaterOnes() throws {
    // First-fit puts the 5×2 right after the first 2×1, leaving no two free cells in a row for the
    // last one; moving the 5×2 over by one column makes room.
    let sizes: [WidgetSize] = [.small, .wide, size(5, 2), .wide]
    let p = try #require(GridLayout.pack(sizes))
    #expect(p.map { [$0.column, $0.row] } == [[0, 0], [0, 1], [3, 0], [1, 0]])
    var cells = Set<[Int]>()
    for q in p { for c in 0 ..< q.columns { for r in 0 ..< q.rows { #expect(cells.insert([q.column + c, q.row + r]).inserted) } } }
    #expect(cells.allSatisfy { $0[0] < 8 && $0[1] < 2 })
    #expect(p.map { [$0.columns, $0.rows] } == sizes.map { [$0.columns, $0.rows] })
  }

  @Test func orderNeverDecidesWhetherAPageFits() {
    var rng = SystemRandomNumberGenerator()
    for _ in 0 ..< 300 {
      let sizes = (0 ..< Int.random(in: 1 ... 9, using: &rng)).map { _ in size(.random(in: 1 ... 5, using: &rng), .random(in: 1 ... 2, using: &rng)) }
      let fits = GridLayout.pack(sizes) != nil
      #expect((GridLayout.pack(sizes.shuffled(using: &rng)) != nil) == fits)
      if fits { #expect(GridLayout.pack(Array(sizes.dropFirst())) != nil) }
    }
  }

  @Test func emptyPage() {
    #expect(GridLayout.pack([]) == [])
    #expect(GridLayout.paginate([]) == [])
  }

  @Test func overflowContinuesOnTheNextPage() {
    #expect(GridLayout.paginate(Array(repeating: .small, count: 16)) == [0 ..< 16])
    #expect(GridLayout.paginate(Array(repeating: .small, count: 35)) == [0 ..< 16, 16 ..< 32, 32 ..< 35])
    #expect(GridLayout.paginate([.small, size(8, 2), .small]) == [0 ..< 1, 1 ..< 2, 2 ..< 3])
  }

  @Test func aGroupThatFitsStaysOnThePage() {
    let spread = GridLayout.spread([.small, .wide], onto: [size(6, 2)])
    #expect(spread.here == 0 ..< 2 && spread.newPages == [])
  }

  @Test func aGroupWithoutRoomGoesToNewPagesTogether() {
    let spread = GridLayout.spread([.small, .small, .small], onto: [size(7, 2)])
    #expect(spread.here.isEmpty && spread.newPages == [0 ..< 3])
    let long = GridLayout.spread(Array(repeating: .small, count: 20), onto: [.small])
    #expect(long.here.isEmpty && long.newPages == [0 ..< 16, 16 ..< 20])
  }

  @Test func anEmptyPageIsFilledBeforeNewOnes() {
    let spread = GridLayout.spread(Array(repeating: .small, count: 20), onto: [])
    #expect(spread.here == 0 ..< 16 && spread.newPages == [16 ..< 20])
    let none = GridLayout.spread([], onto: [])
    #expect(none.here.isEmpty && none.newPages == [])
  }

  @Test func cellsAreEqualAndCoverThePage() {
    let cells = GridLayout.Cells(in: CGSize(width: 2532, height: 692), gap: 12)
    #expect(cells.width == 306 && cells.height == 340)
    #expect(cells.frame(column: 7, row: 1) == CGRect(x: 2226, y: 352, width: 306, height: 340))
    #expect(cells.frame(column: 0, row: 0, columns: 8, rows: 2) == CGRect(x: 0, y: 0, width: 2532, height: 692))
  }
}

@Suite struct GridOrientationTests {
  typealias P = GridLayout.Placement

  private func size(_ columns: Int, _ rows: Int) -> WidgetSize { WidgetSize(columns: columns, rows: rows) }

  @Test func uprightWhenTallerThanWide() {
    #expect(GridLayout.Orientation(CGSize(width: 692, height: 2532)) == .portrait)
    #expect(GridLayout.Orientation(CGSize(width: 2532, height: 692)) == .landscape)
    #expect(GridLayout.Orientation(CGSize(width: 500, height: 500)) == .landscape)
    #expect(GridLayout.Orientation.portrait.columns == 2 && GridLayout.Orientation.portrait.rows == 8)
  }

  @Test func uprightCellsOnTheEdge() {
    let cells = GridLayout.Cells(in: CGSize(width: 692, height: 2532), gap: 12, orientation: .portrait)
    #expect(cells.width == 340 && cells.height == 306)
    #expect(cells.frame(column: 1, row: 7) == CGRect(x: 352, y: 2226, width: 340, height: 306))
    #expect(cells.frame(column: 0, row: 0, columns: 2, rows: 8) == CGRect(x: 0, y: 0, width: 692, height: 2532))
  }

  @Test func uprightMirrorsAcrossTheDiagonal() {
    let p = P(index: 3, column: 5, row: 1, columns: 3, rows: 1)
    #expect(p.oriented(.landscape) == p)
    #expect(p.oriented(.portrait) == P(index: 3, column: 1, row: 5, columns: 1, rows: 3))
    #expect(p.oriented(.portrait).oriented(.portrait) == p)
  }

  /// Every page fits upright as it is, and each widget gets its landscape frame turned on its side.
  @Test func everyPageFitsUprightWithItsFramesTurned() throws {
    let wide = GridLayout.Cells(in: CGSize(width: 2532, height: 692), gap: 12)
    let tall = GridLayout.Cells(in: CGSize(width: 692, height: 2532), gap: 12, orientation: .portrait)
    var rng = SystemRandomNumberGenerator()
    for _ in 0 ..< 300 {
      let sizes = (0 ..< Int.random(in: 1 ... 10, using: &rng)).map { _ in size(.random(in: 1 ... 4, using: &rng), .random(in: 1 ... 2, using: &rng)) }
      guard let placements = GridLayout.pack(sizes) else { continue }
      var taken = Set<[Int]>()
      for p in placements {
        let q = p.oriented(.portrait)
        #expect(q.column >= 0 && q.row >= 0 && q.column + q.columns <= 2 && q.row + q.rows <= 8)
        for c in 0 ..< q.columns { for r in 0 ..< q.rows { #expect(taken.insert([q.column + c, q.row + r]).inserted) } }
        let f = wide.frame(p)
        #expect(tall.frame(q) == CGRect(x: f.minY, y: f.minX, width: f.height, height: f.width))
      }
    }
  }

  @Test func defaultFirstPageStandsUp() throws {
    // The clock across the left half, eight single widgets on the right.
    let p = try #require(GridLayout.pack([size(4, 2)] + Array(repeating: .small, count: 8))).map { $0.oriented(.portrait) }
    #expect(p[0] == P(index: 0, column: 0, row: 0, columns: 2, rows: 4))
    #expect(p.dropFirst().map { [$0.column, $0.row] } == [[0, 4], [1, 4], [0, 5], [1, 5], [0, 6], [1, 6], [0, 7], [1, 7]])
  }

  /// A widget lays itself out for at most 2 rows, so a long upright one is told the nearest of those shapes.
  @Test func uprightWidgetsAreToldAShapeTheyKnow() {
    #expect(P(index: 0, column: 0, row: 0, columns: 8, rows: 2).oriented(.portrait).size == .large)
    #expect(P(index: 0, column: 0, row: 0, columns: 4, rows: 1).oriented(.portrait).size == .tall)
    #expect(P(index: 0, column: 0, row: 0, columns: 2, rows: 1).oriented(.portrait).size == .tall)
    #expect(P(index: 0, column: 0, row: 0, columns: 1, rows: 2).oriented(.portrait).size == .wide)
  }

  @Test func nativeModeEitherWayUp() {
    #expect(EdgeIdentity.isNative(width: 2560, height: 720))
    #expect(EdgeIdentity.isNative(width: 720, height: 2560))
    #expect(!EdgeIdentity.isNative(width: 1920, height: 1080))
    #expect(!EdgeIdentity.isNative(width: 2560, height: 1440))
  }

  @Test func standsAsTheDisplayIsTurned() {
    typealias O = GridLayout.Orientation
    #expect(O(rotation: 0, size: CGSize(width: 2560, height: 720)) == .landscape)
    #expect(O(rotation: 180, size: CGSize(width: 2560, height: 720)) == .landscape)
    #expect(O(rotation: 90, size: CGSize(width: 720, height: 2560)) == .portrait)
    #expect(O(rotation: 270, size: CGSize(width: 720, height: 2560)) == .portrait)
    // Either sign will do: a quarter turn whose mode still reads wide, or a tall mode unturned.
    #expect(O(rotation: 90, size: CGSize(width: 2560, height: 720)) == .portrait)
    #expect(O(rotation: -90, size: .zero) == .portrait)
    #expect(O(rotation: 0, size: CGSize(width: 720, height: 2560)) == .portrait)
  }

  @Test func screenColumnsAreSavedRowsUpright() {
    let wide = GridLayout.Orientation.landscape.oriented(columns: 1, rows: -1)
    #expect(wide.columns == 1 && wide.rows == -1)
    let tall = GridLayout.Orientation.portrait.oriented(columns: 1.5, rows: 6.0)
    #expect(tall.columns == 6 && tall.rows == 1.5)
    let back = GridLayout.Orientation.portrait.oriented(columns: tall.columns, rows: tall.rows)
    #expect(back.columns == 1.5 && back.rows == 6)
  }

  /// What the layout editor does with the Edge upright: a drop, an arrow and a size step, each given
  /// on screen, end up where they show on screen.
  @Test func editingUprightGoesByTheScreen() throws {
    let upright = GridLayout.Orientation.portrait
    func shown(_ placements: [P], _ index: Int) throws -> P { try #require(placements.first { $0.index == index }).oriented(upright) }
    let page = try #require(GridLayout.place([.small, .small], at: [GridSpot(column: 0, row: 0), GridSpot(column: 1, row: 0)]))
    #expect(try shown(page, 1) == P(index: 1, column: 0, row: 1, columns: 1, rows: 1))

    // Dropped with its corner at column 1, row 5 of the screen.
    let drop = upright.oriented(columns: 1.0, rows: 5.0)
    let dropped = GridLayout.moving(0, of: page, toColumn: drop.columns, row: drop.rows)
    #expect(try shown(dropped, 0) == P(index: 0, column: 1, row: 5, columns: 1, rows: 1))
    #expect(try shown(dropped, 1) == P(index: 1, column: 0, row: 1, columns: 1, rows: 1))

    // The right arrow, then the down arrow.
    let right = upright.oriented(columns: 1, rows: 0)
    let moved = try #require(GridLayout.stepping(1, of: page, columns: right.columns, rows: right.rows))
    #expect(try shown(moved, 1) == P(index: 1, column: 1, row: 1, columns: 1, rows: 1))
    let down = upright.oriented(columns: 0, rows: 1)
    let lower = try #require(GridLayout.stepping(1, of: page, columns: down.columns, rows: down.rows))
    #expect(try shown(lower, 1) == P(index: 1, column: 0, row: 2, columns: 1, rows: 1))
    let left = upright.oriented(columns: -1, rows: 0)
    #expect(GridLayout.stepping(1, of: page, columns: left.columns, rows: left.rows) == nil)

    // One more cell of width, then of height.
    let wider = upright.oriented(columns: 1, rows: 0)
    let grown = try #require(GridLayout.resizing(1, of: page, to: WidgetSize(columns: 1 + wider.columns, rows: 1 + wider.rows)))
    #expect(try shown(grown, 1).columns == 2 && shown(grown, 1).rows == 1)
    let taller = upright.oriented(columns: 0, rows: 1)
    let stretched = try #require(GridLayout.resizing(1, of: page, to: WidgetSize(columns: 1 + taller.columns, rows: 1 + taller.rows)))
    #expect(try shown(stretched, 1).columns == 1 && shown(stretched, 1).rows == 2)
  }
}

@Suite struct EdgeOrientationTests {
  private func report(_ head: [UInt8]) -> [UInt8] { head + [UInt8](repeating: 0, count: 64 - head.count) }

  @Test func queryAsksForTheOrientation() {
    let q = EdgeOrientation.query
    #expect(q.count == 64 && Array(q.prefix(2)) == [0x01, 0x11] && q.dropFirst(2).allSatisfy { $0 == 0 })
  }

  @Test func quarterTurnsBecomeDegrees() {
    // As read from a real Edge lying flat: 01 11 00 00 00 02 00 00.
    #expect(EdgeOrientation.rotation(fromReport: report([0x01, 0x11, 0, 0, 0, 0x02, 0, 0])) == 0)
    #expect(EdgeOrientation.rotation(fromReport: report([0x01, 0x11, 0, 0, 0, 0x02, 0, 1])) == 90)
    #expect(EdgeOrientation.rotation(fromReport: report([0x01, 0x11, 0, 0, 0, 0x02, 0, 2])) == 180)
    #expect(EdgeOrientation.rotation(fromReport: report([0x01, 0x11, 0, 0, 0, 0x02, 0, 3])) == 270)
  }

  @Test func otherReportsAreIgnored() {
    #expect(EdgeOrientation.rotation(fromReport: report([0x01, 0x11, 0, 0, 0, 0x02, 0, 4])) == nil)  // unknown code
    #expect(EdgeOrientation.rotation(fromReport: report([0x01, 0x0E, 0, 0, 0, 0x1D, 0, 1])) == nil)  // display settings
    #expect(EdgeOrientation.rotation(fromReport: report([0x01, 0x11, 0, 0, 0, 0x01, 0, 1])) == nil)  // wrong length
    #expect(EdgeOrientation.rotation(fromReport: report([0x02, 0x11, 0, 0, 0, 0x02, 0, 1])) == nil)  // other report ID
    #expect(EdgeOrientation.rotation(fromReport: [0x01, 0x11, 0, 0, 0, 0x02, 0]) == nil)  // too short
  }
}

@Suite struct GridPlacementTests {
  typealias P = GridLayout.Placement

  private func size(_ columns: Int, _ rows: Int) -> WidgetSize { WidgetSize(columns: columns, rows: rows) }
  private func spot(_ column: Int, _ row: Int) -> GridSpot { GridSpot(column: column, row: row) }

  /// Every widget once, in order, at its size, inside the grid and off the others.
  private func expectSound(_ p: [P], _ sizes: [WidgetSize], sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(p.map(\.index) == Array(sizes.indices), sourceLocation: sourceLocation)
    #expect(p.map(\.size) == sizes, sourceLocation: sourceLocation)
    var cells = Set<GridSpot>()
    for q in p {
      for c in 0 ..< q.columns { for r in 0 ..< q.rows {
        #expect(cells.insert(spot(q.column + c, q.row + r)).inserted, sourceLocation: sourceLocation)
      } }
    }
    #expect(cells.allSatisfy { 0 ..< 8 ~= $0.column && 0 ..< 2 ~= $0.row }, sourceLocation: sourceLocation)
  }

  @Test func widgetsStayApart() throws {
    let p = try #require(GridLayout.place([.small, .wide], at: [spot(0, 1), spot(6, 0)]))
    #expect(p.map(\.spot) == [spot(0, 1), spot(6, 0)])
  }

  @Test func withoutSpotsThePageLooksAsBefore() {
    for sizes in [[.small, .wide, .large, .small], Array(repeating: .small, count: 16), [size(4, 2)] + Array(repeating: .small, count: 8),
                  [.small, .wide, size(5, 2), .wide], []] as [[WidgetSize]] {
      #expect(GridLayout.place(sizes, at: sizes.map { _ in nil }) == GridLayout.pack(sizes))
    }
  }

  @Test func badSpotsNeverHideAWidget() throws {
    let sizes: [WidgetSize] = [.small, .wide, .tall, .small, size(3, 1)]
    // Good, off the right edge, off the bottom, on top of the first, negative.
    let p = try #require(GridLayout.place(sizes, at: [spot(3, 0), spot(7, 0), spot(0, 1), spot(3, 0), spot(-1, 0)]))
    expectSound(p, sizes)
    #expect(p[0].spot == spot(3, 0))
    // Spots that leave no run of five free cells give way rather than drop the last widget.
    let tight: [WidgetSize] = [.tall, .tall, size(5, 2)]
    expectSound(try #require(GridLayout.place(tight, at: [spot(2, 0), spot(5, 0), nil])), tight)
    #expect(GridLayout.place([size(8, 2), .small], at: [spot(0, 0), spot(0, 0)]) == nil)
  }

  @Test func addingTakesTheFirstFreeSpotAndMovesNobody() throws {
    let page = try #require(GridLayout.place([.small, .small], at: [spot(0, 0), spot(7, 1)]))
    let p = try #require(GridLayout.adding(.small, index: 2, to: page))
    #expect(p.map(\.spot) == [spot(0, 0), spot(7, 1), spot(0, 1)])
  }

  @Test func addingMakesRoomWhenTheFreeCellsAreScattered() throws {
    let sizes: [WidgetSize] = [.tall, .tall]
    let page = try #require(GridLayout.place(sizes, at: [spot(2, 0), spot(5, 0)]))
    let p = try #require(GridLayout.adding(size(5, 2), index: 2, to: page))
    expectSound(p, sizes + [size(5, 2)])
    #expect(zip(p, page).filter { $0.spot != $1.spot }.count == 1)   // one of the two is enough
    #expect(GridLayout.adding(size(7, 2), index: 2, to: page) == nil)
  }

  @Test func movingToFreeCellsLeavesTheOthersAlone() throws {
    let page = try #require(GridLayout.pack([.small, .small, .wide]))
    let p = GridLayout.moving(0, of: page, toColumn: 6.8, row: 0.9)
    #expect(p[0].spot == spot(7, 1))
    #expect(p[1] == page[1] && p[2] == page[2])
    #expect(GridLayout.moving(0, of: page, toColumn: 40, row: -9)[0].spot == spot(7, 0))
  }

  @Test func movingBackChangesNothing() throws {
    let page = try #require(GridLayout.place([size(2, 1), .small, size(4, 2), .wide], at: [spot(6, 1), spot(0, 1), spot(2, 0), spot(0, 0)]))
    for p in page { #expect(GridLayout.moving(p.index, of: page, toColumn: Double(p.column) + 0.3, row: Double(p.row) - 0.2) == page) }
  }

  @Test func movingOntoANeighbourSwapsThem() throws {
    let page = try #require(GridLayout.place([.small, .small], at: [spot(3, 0), spot(4, 0)]))
    #expect(GridLayout.moving(0, of: page, toColumn: 4, row: 0).map(\.spot) == [spot(4, 0), spot(3, 0)])
    let full = try #require(GridLayout.pack(Array(repeating: .small, count: 16)))
    let p = GridLayout.moving(0, of: full, toColumn: 7, row: 1)
    #expect(p[0].spot == spot(7, 1) && p[15].spot == spot(0, 0))
    #expect(p[1 ..< 15] == full[1 ..< 15])
  }

  @Test func steppingSkipsSpotsThatCannotBeFreed() throws {
    let page = try #require(GridLayout.place([.tall, size(6, 2)], at: [spot(0, 0), spot(1, 0)]))
    // Beside the 6×2 there is room only at either end.
    let p = try #require(GridLayout.stepping(0, of: page, columns: 1, rows: 0))
    expectSound(p, [.tall, size(6, 2)])
    #expect(p[0].column > 0)
    #expect(GridLayout.stepping(0, of: page, columns: -1, rows: 0) == nil)
    #expect(GridLayout.stepping(0, of: page, columns: 0, rows: 1) == nil)
    let alone = try #require(GridLayout.place([.small], at: [spot(3, 0)]))
    #expect(GridLayout.stepping(0, of: alone, columns: 1, rows: 0)?[0].spot == spot(4, 0))
    #expect(GridLayout.stepping(0, of: alone, columns: 0, rows: 1)?[0].spot == spot(3, 1))
  }

  @Test func resizingStaysInPlace() throws {
    let page = try #require(GridLayout.place([.small, .small], at: [spot(3, 0), spot(4, 0)]))
    // Free cells on the left: grows over them rather than push the neighbour away.
    #expect(GridLayout.resizing(0, of: page, to: .wide)?.map(\.spot) == [spot(2, 0), spot(4, 0)])
    #expect(GridLayout.resizing(1, of: page, to: .wide)?.map(\.spot) == [spot(3, 0), spot(4, 0)])
    let edge = try #require(GridLayout.place([.small], at: [spot(7, 1)]))
    #expect(GridLayout.resizing(0, of: edge, to: size(3, 2))?[0].spot == spot(5, 0))
    let big = try #require(GridLayout.place([size(4, 2)], at: [spot(4, 0)]))
    #expect(GridLayout.resizing(0, of: big, to: .small)?[0].spot == spot(4, 0))
  }

  @Test func everyChangeKeepsThePageSound() throws {
    var rng = SystemRandomNumberGenerator()
    for _ in 0 ..< 150 {
      var sizes = (0 ..< Int.random(in: 1 ... 8, using: &rng)).map { _ in size(.random(in: 1 ... 4, using: &rng), .random(in: 1 ... 2, using: &rng)) }
      let spots = sizes.map { _ in Bool.random(using: &rng) ? spot(.random(in: -1 ... 8, using: &rng), .random(in: -1 ... 2, using: &rng)) : nil }
      let page = GridLayout.place(sizes, at: spots)
      // Room never depends on where the widgets are.
      #expect((page != nil) == (GridLayout.pack(sizes) != nil))
      guard let page else { continue }
      expectSound(page, sizes)
      let i = Int.random(in: sizes.indices, using: &rng)
      expectSound(GridLayout.moving(i, of: page, toColumn: .random(in: -1 ... 8, using: &rng), row: .random(in: -1 ... 2, using: &rng)), sizes)
      for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
        if let p = GridLayout.stepping(i, of: page, columns: dx, rows: dy) { expectSound(p, sizes) }
      }
      let more = size(.random(in: 1 ... 8, using: &rng), .random(in: 1 ... 2, using: &rng))
      let added = GridLayout.adding(more, index: sizes.count, to: page)
      #expect((added != nil) == (GridLayout.pack(sizes + [more]) != nil))
      if let added { expectSound(added, sizes + [more]) }
      sizes[i] = more
      let resized = GridLayout.resizing(i, of: page, to: more)
      #expect((resized != nil) == (GridLayout.pack(sizes) != nil))
      if let resized { expectSound(resized, sizes) }
    }
  }
}

@Suite struct WidgetSizeTests {
  private func decode(_ json: String) throws -> WidgetSize {
    try JSONDecoder().decode([WidgetSize].self, from: Data("[\(json)]".utf8))[0]
  }

  @Test func roundTrips() throws {
    for columns in 1 ... 8 {
      for rows in 1 ... 2 {
        let size = WidgetSize(columns: columns, rows: rows)
        #expect(try JSONDecoder().decode([WidgetSize].self, from: JSONEncoder().encode([size])) == [size])
      }
    }
  }

  @Test func readsNamesFromEarlierVersions() throws {
    #expect(try decode("\"small\"") == .small)
    #expect(try decode("\"wide\"") == .wide)
    #expect(try decode("\"tall\"") == .tall)
    #expect(try decode("\"large\"") == .large)
  }

  @Test func clampsToTheGridAndRejectsGarbage() throws {
    #expect(try decode("\"12x5\"") == WidgetSize(columns: 8, rows: 2))
    #expect(try decode("\"0x0\"") == .small)
    for bad in ["\"huge\"", "\"3x\"", "\"1x2x3\"", "3"] { #expect(throws: (any Error).self) { try decode(bad) } }
  }
}
