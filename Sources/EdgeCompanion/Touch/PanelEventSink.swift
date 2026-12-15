import AppKit
import EdgeCore

/// Delivers touch gestures straight into our own Edge panel through AppKit, so the system cursor
/// never moves and focus is never taken from the app the user is working in.
final class PanelEventSink {
  private weak var window: NSWindow?
  private var eventNumber = 0
  private var scrollTarget: NSView?
  /// Total finger travel of the current scroll, to recognise page swipes on the dashboard.
  private var scrollTravel: (dx: Double, dy: Double) = (0, 0)
  private var scrollStart: CGPoint = .zero
  /// This touch landed on a widget's turned-up corner and turned it over; the rest of it does nothing.
  private var turnedWidget = false
  /// A drag on a widget's open settings, which scrolls them: nothing there is dragged, and a finger
  /// that rests a moment before moving should still scroll. The last point, and whether it has moved.
  private var settingsDrag: (last: CGPoint, moved: Bool)?

  // TEMPORARY: what a touch on a widget's open settings did, logged as it ends, to find out why
  // they don't scroll on the Edge.
  private var trace: [String]?
  private var traceScroll: NSScrollView?
  private var traceStart: CGFloat = 0

  private func note(_ s: String) {
    if trace?.last != s { trace?.append(s) }
  }

  private func traceTarget() {
    guard trace != nil else { return }
    var chain: [String] = []
    var v = scrollTarget
    while let cur = v, chain.count < 5 {
      chain.append(String(String(describing: type(of: cur)).prefix(32)))
      v = cur.superview
    }
    traceScroll = (scrollTarget as? NSScrollView) ?? scrollTarget?.enclosingScrollView
    traceStart = traceScroll?.documentVisibleRect.minY ?? -1
    let sizes = traceScroll.map { "doc \(Int($0.documentView?.frame.height ?? -1)) visible \(Int($0.documentVisibleRect.height))" } ?? "no scroll view"
    note("target \(chain.isEmpty ? "none" : chain.joined(separator: "<")) (\(sizes))")
  }

  private func logTrace() {
    guard let trace else { return }
    let scroll = traceScroll, start = traceStart
    let now = scroll?.documentVisibleRect.minY ?? -1
    Log.info(.touch, "settings touch: \(trace.joined(separator: ", ")); offset \(Int(start)) -> \(Int(now))")
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
      Log.info(.touch, "settings touch, 0.8 s later: offset \(Int(scroll?.documentVisibleRect.minY ?? -1))")
    }
    self.trace = nil
  }

  private static func kind(_ a: GestureAction) -> String {
    switch a {
    case .touchBegan: return "began"
    case .touchEnded: return "ended"
    case .pointerDown: return "down"
    case .pointerDrag: return "drag"
    case .pointerUp: return "up"
    case .click: return "click"
    case .rightClick: return "rightClick"
    case let .scroll(_, _, _, phase): return "scroll.\(phase)"
    case let .momentum(_, _, _, phase): return "momentum.\(phase)"
    }
  }

  func handle(_ actions: [GestureAction], in window: NSWindow) {
    self.window = window
    for action in actions {
      if case let .touchBegan(p) = action {
        trace = isOnOpenSettings(p, in: window) ? [] : nil
        traceScroll = nil
      }
      note(Self.kind(action))
      if case .touchEnded = action { logTrace() }
      switch action {
      case let .touchBegan(p):
        // Turned as the finger lands, not on the lift.
        turnedWidget = window is KioskPanel && WidgetFlip.shared.touchCorner(at: dashboardPoint(p, in: window))
        if turnedWidget {
          note("turned a page")
          // Or the momentum of a swipe from the corner would go to the last view scrolled.
          scrollTarget = nil
        } else {
          prepareFocus(at: p, in: window)
        }
      case .touchEnded:
        turnedWidget = false
        settingsDrag = nil
      case .pointerDown where turnedWidget, .pointerDrag where turnedWidget, .pointerUp where turnedWidget,
           .click where turnedWidget, .rightClick where turnedWidget, .scroll where turnedWidget:
        break
      case let .pointerDown(p, _) where isOnOpenSettings(p, in: window):
        settingsDrag = (p, false)
        scrollTarget = scrollView(at: p, in: window)
        traceTarget()
      case let .pointerDrag(p) where settingsDrag != nil:
        guard let drag = settingsDrag, p != drag.last else { break }
        scroll(dx: p.x - drag.last.x, dy: p.y - drag.last.y, scrollPhase: drag.moved ? .changed : .began, momentumPhase: nil, at: p)
        settingsDrag = (p, true)
      case let .pointerUp(p, _) where settingsDrag != nil:
        if settingsDrag?.moved == true { scroll(dx: 0, dy: 0, scrollPhase: .ended, momentumPhase: nil, at: p) }
        settingsDrag = nil
        scrollTarget = nil
      case let .pointerDown(p, count):
        post(.leftMouseDown, at: p, clickCount: count, in: window)
      case let .pointerDrag(p):
        post(.leftMouseDragged, at: p, clickCount: 1, in: window)
      case let .pointerUp(p, count):
        post(.leftMouseUp, at: p, clickCount: count, in: window)
      case let .click(p, count):
        post(.leftMouseDown, at: p, clickCount: count, in: window)
        post(.leftMouseUp, at: p, clickCount: count, in: window)
      case let .rightClick(p):
        post(.rightMouseDown, at: p, clickCount: 1, in: window)
        post(.rightMouseUp, at: p, clickCount: 1, in: window)
      case let .scroll(p, dx, dy, phase):
        if phase == .began {
          scrollTarget = scrollView(at: p, in: window)
          scrollTravel = (0, 0)
          scrollStart = p
          traceTarget()
        }
        scrollTravel.dx += dx
        scrollTravel.dy += dy
        scroll(dx: dx, dy: dy, scrollPhase: phase, momentumPhase: nil, at: p)
        if phase == .ended { detectPageSwipe(in: window) }
      case let .momentum(p, dx, dy, phase):
        scroll(dx: dx, dy: dy, scrollPhase: nil, momentumPhase: phase, at: p)
        if phase == .ended { scrollTarget = nil }
      }
    }
  }

  /// Whether `p`, a global Quartz point, is on a widget's open settings.
  func isOnOpenSettings(_ p: CGPoint, in window: NSWindow) -> Bool {
    window is KioskPanel && WidgetFlip.shared.covers(dashboardPoint(p, in: window))
  }

  // MARK: - Helpers

  /// A mostly horizontal swipe outside the terminal turns the dashboard page; an upward one is
  /// offered to the widget it started on.
  private func detectPageSwipe(in window: NSWindow) {
    let (dx, dy) = scrollTravel
    guard !isInsideFocusable(scrollTarget) else { return }
    let start = dashboardPoint(scrollStart, in: window)
    // A widget's settings scroll under the finger; the widgets below them must not take the swipe.
    guard !WidgetFlip.shared.covers(start) else { return }
    if dy < -70, abs(dy) > abs(dx) * 1.5 {
      NotificationCenter.default.post(name: .edgeDashboardSwipeUp, object: start)
      return
    }
    guard abs(dx) > 90, abs(dx) > abs(dy) * 1.5 else { return }
    // Finger moving left reveals the next page, like a phone home screen.
    NotificationCenter.default.post(name: .edgeDashboardSwipe, object: DashboardSwipe(step: dx < 0 ? 1 : -1, start: start))
  }

  /// Global Quartz point → SwiftUI's global space in the hosting view, which has a top-left origin.
  private func dashboardPoint(_ p: CGPoint, in window: NSWindow) -> CGPoint {
    let w = windowPoint(p, in: window)
    return CGPoint(x: w.x, y: (window.contentView?.bounds.height ?? window.frame.height) - w.y)
  }

  private func isInsideFocusable(_ view: NSView?) -> Bool {
    var v = view
    while let current = v {
      if current is KeyboardFocusable { return true }
      v = current.superview
    }
    return false
  }

  /// Text-input views (the terminal) need the panel to be key; plain buttons do not.
  private func prepareFocus(at p: CGPoint, in window: NSWindow) {
    guard let view = hitView(at: p, in: window) else { return }
    var v: NSView? = view
    while let current = v {
      if current is KeyboardFocusable {
        window.makeKey()
        window.makeFirstResponder(current)
        return
      }
      v = current.superview
    }
  }

  private func post(_ type: NSEvent.EventType, at p: CGPoint, clickCount: Int, in window: NSWindow) {
    eventNumber += 1
    guard let e = NSEvent.mouseEvent(
      with: type,
      location: windowPoint(p, in: window),
      modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber,
      context: nil,
      eventNumber: eventNumber,
      clickCount: max(clickCount, 1),
      pressure: type == .leftMouseUp || type == .rightMouseUp ? 0 : 1
    ) else { return }
    NSApp.postEvent(e, atStart: false)
  }

  private func scroll(dx: Double, dy: Double, scrollPhase: ScrollPhase?, momentumPhase: ScrollPhase?, at p: CGPoint) {
    guard let target = scrollTarget, let window,
          let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32(dy.rounded()), wheel2: Int32(dx.rounded()), wheel3: 0) else { return }
    // An NSEvent built from a CGEvent has no window, so AppKit reports the location in screen
    // coordinates as `locationInWindow`. Views such as the terminal turn that into a cell position,
    // so encode the point so that the screen-space reading equals the real window-space point.
    let inWindow = windowPoint(p, in: window)
    cg.location = CGPoint(x: inWindow.x, y: primaryScreenHeight - inWindow.y)
    cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
    cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: dy)
    cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: dx)
    if let phase = scrollPhase { cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: EventTag.scrollPhaseValue(phase)) }
    if let phase = momentumPhase { cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: EventTag.momentumPhaseValue(phase)) }
    guard let e = NSEvent(cgEvent: cg) else { return }
    target.scrollWheel(with: e)
  }

  /// What a scroll at `p` goes to: on a widget's open settings, their scroll view, which the hit
  /// test below often misses; elsewhere the view under the finger.
  private func scrollView(at p: CGPoint, in window: NSWindow) -> NSView? {
    if isOnOpenSettings(p, in: window), let settings = WidgetFlip.shared.settingsScrollView(at: windowPoint(p, in: window), in: window) {
      return settings
    }
    return hitView(at: p, in: window)
  }

  private func hitView(at p: CGPoint, in window: NSWindow) -> NSView? {
    guard let content = window.contentView else { return nil }
    let local = content.convert(windowPoint(p, in: window), from: nil)
    return content.hitTest(local)
  }

  private var primaryScreenHeight: CGFloat {
    NSScreen.screens.first { $0.frame.origin == .zero }?.frame.height ?? NSScreen.screens.first?.frame.height ?? 0
  }

  /// Global Quartz point (top-left origin) → window base coordinates (bottom-left origin).
  private func windowPoint(_ p: CGPoint, in window: NSWindow) -> NSPoint {
    let screenPoint = NSPoint(x: p.x, y: primaryScreenHeight - p.y)
    return NSPoint(x: screenPoint.x - window.frame.minX, y: screenPoint.y - window.frame.minY)
  }
}

/// Marker for views that should receive keyboard focus when touched (the terminal).
protocol KeyboardFocusable: NSView {}
