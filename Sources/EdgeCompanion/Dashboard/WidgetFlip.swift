import AppKit
import EdgeCore
import SwiftUI

/// Which widget is turned over to its settings. Touching a widget's turned-up bottom-right corner turns
/// it at once, and touching that of its settings, or Done, turns it back.
final class WidgetFlip: ObservableObject {
  static let shared = WidgetFlip()

  @Published private(set) var slotID: UUID?
  /// The page on screen and the size of its grid, which sits `Theme.padding` inside the dashboard.
  private var page = DashboardPage(slots: [])
  private var gridSize: CGSize = .zero
  private var orientation = EdgeCore.GridLayout.Orientation.landscape

  private static let turn = Animation.easeInOut(duration: 0.5)

  /// Room for the settings whatever the widget's own size: a single cell is too small for fingers.
  static func settingsPlacement(of p: EdgeCore.GridLayout.Placement) -> EdgeCore.GridLayout.Placement { p.grown(to: .large) }

  func show(_ page: DashboardPage, gridSize: CGSize, orientation: EdgeCore.GridLayout.Orientation) {
    self.page = page
    self.gridSize = gridSize
    self.orientation = orientation
    // Moved to another page, removed, or the page was turned.
    if let slotID, !page.slots.contains(where: { $0.id == slotID }) { close() }
  }

  /// A finger landing at `point`, in the dashboard's top-left coordinates. True when it was on the
  /// corner of a widget or of the open settings, which it turned.
  func touchCorner(at point: CGPoint) -> Bool {
    guard SpotifyWebAPI.shared.panel == nil else { return false }
    let corners = Theme.cardFrame.corners
    if let open = openFrame {
      if PageCorner.contains(point, in: open, corners: corners) {
        close()
        return true
      }
      // The widgets under the settings, and their corners, are out of reach.
      if open.contains(point) { return false }
    }
    guard let slot = placements.first(where: {
      $0.slot.kind != .spacer && PageCorner.contains(point, in: frame($0.placement), corners: corners)
    })?.slot else { return false }
    toggle(slot)
    return true
  }

  /// Turns the widget over to its settings, or back if they are open.
  func toggle(_ slot: WidgetSlot) {
    guard slot.id != slotID else { return close() }
    // The terminal would go on taking what is typed behind its settings.
    if slot.kind == .terminal { Self.releaseKeyboard() }
    withAnimation(Self.turn) { slotID = slot.id }
  }

  func close() {
    guard slotID != nil else { return }
    if Self.panel?.firstResponder is NSTextView { Self.releaseKeyboard() }
    withAnimation(Self.turn) { slotID = nil }
  }

  /// Whether the open settings are at `point`, in the dashboard's top-left coordinates.
  func covers(_ point: CGPoint) -> Bool { openFrame?.contains(point) ?? false }

  /// Where the open settings are, in the dashboard's top-left coordinates.
  private var openFrame: CGRect? {
    guard let slotID, let open = placements.first(where: { $0.slot.id == slotID }) else { return nil }
    return frame(Self.settingsPlacement(of: open.placement))
  }

  private var placements: [(slot: WidgetSlot, placement: EdgeCore.GridLayout.Placement)] {
    page.placements.map { (page.slots[$0.index], $0) }
  }

  private func frame(_ p: EdgeCore.GridLayout.Placement) -> CGRect {
    EdgeCore.GridLayout.Cells(in: gridSize, gap: Theme.gap, orientation: orientation).frame(p.oriented(orientation))
      .offsetBy(dx: Theme.padding, dy: Theme.padding)
  }

  // MARK: Keyboard

  private static var panel: NSWindow? { NSApp.windows.first { $0 is KioskPanel } }

  /// Typing goes to the dashboard without activating the app, as for the terminal.
  static func takeKeyboard() { panel?.makeKey() }

  static func releaseKeyboard() {
    guard let panel, panel.isKeyWindow else { return }
    panel.makeFirstResponder(nil)
    panel.resignKey()
  }
}

/// One side of a turning card: rotated about its vertical axis and gone once it faces away.
struct CardSide: ViewModifier, Animatable {
  /// Degrees; 0 faces the viewer.
  var angle: Double
  var anchor: UnitPoint = .center

  var animatableData: Double {
    get { angle }
    set { angle = newValue }
  }

  func body(content: Content) -> some View {
    content
      .opacity(abs(angle) < 90 ? 1 : 0)
      .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), anchor: anchor, perspective: 0.2)
  }
}

/// The settings side, which grows out of the widget's own frame while it turns to face the viewer.
/// Its content is already offset to `settings`, so it turns about that frame's centre, not its own.
private struct SettingsSideTurn: ViewModifier, Animatable {
  /// 0 is the back of the widget, 1 the settings in place.
  var progress: Double
  let widget: CGRect
  let settings: CGRect

  var animatableData: Double {
    get { progress }
    set { progress = newValue }
  }

  func body(content: Content) -> some View {
    let center = UnitPoint(x: settings.midX / max(settings.width, 1), y: settings.midY / max(settings.height, 1))
    content
      .modifier(CardSide(angle: (progress - 1) * 180, anchor: center))
      .scaleEffect(x: between(widget.width / max(settings.width, 1), 1), y: between(widget.height / max(settings.height, 1), 1), anchor: center)
      .offset(x: between(widget.midX - settings.midX, 0), y: between(widget.midY - settings.midY, 0))
  }

  private func between(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * progress }
}

extension AnyTransition {
  static func settingsSide(widget: CGRect, settings: CGRect) -> AnyTransition {
    .modifier(active: SettingsSideTurn(progress: 0, widget: widget, settings: settings),
              identity: SettingsSideTurn(progress: 1, widget: widget, settings: settings))
  }
}

// MARK: - The turned-up corner

/// A card's bottom-right corner, turned up like a page's. Touches on the Edge turn the card as the
/// finger lands, in `WidgetFlip.touchCorner`; this takes clicks, over the same area.
struct TurnCorner: View {
  let action: () -> Void

  var body: some View {
    let corners = Theme.cardFrame.corners
    let reach = PageCorner.reach(for: corners)
    CornerFold(corners: corners, page: Theme.surface, ink: Theme.ink)
      .equatable()
      .overlay(alignment: .bottomTrailing) {
        Color.clear
          .frame(width: reach, height: reach)
          .contentShape(CornerReach())
          .onTapGesture(perform: action)
      }
  }
}

/// The triangle in the bottom-right half of its frame.
private struct CornerReach: Shape {
  func path(in rect: CGRect) -> Path {
    Path { p in
      p.move(to: CGPoint(x: rect.maxX, y: rect.minY))
      p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
      p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
      p.closeSubpath()
    }
  }
}

/// The corner of the card folded back over its face along a 45° crease, uncovering a little of the
/// page underneath. Drawn over the whole card, so the fold keeps the theme's corner shape.
struct CornerFold: View, Equatable {
  let corners: CardFrame.Corners
  /// The page underneath: the settings, or the widget seen from its settings.
  let page: Color
  let ink: Color

  var body: some View {
    let leg = CGFloat(PageCorner.leg(for: corners))
    Canvas { ctx, size in
      let w = size.width, h = size.height
      guard w > leg * 2, h > leg * 2 else { return }
      let card = CardShape(corners).path(in: CGRect(origin: .zero, size: size))
      ctx.clip(to: card)

      // The crease runs from (w - leg, h) to (w, h - leg); the paper beyond it is turned up.
      let corner = Path { p in
        p.move(to: CGPoint(x: w - leg, y: h))
        p.addLine(to: CGPoint(x: w + 1, y: h + 1))
        p.addLine(to: CGPoint(x: w, y: h - leg))
        p.closeSubpath()
      }
      let uncovered = card.intersection(corner)
      // Folded over the crease x + y = c, the corner lands on its own mirror image.
      let c = w + h - leg
      let flap = uncovered.applying(CGAffineTransform(a: 0, b: -1, c: -1, d: 0, tx: c, ty: c))
      let crease = CGPoint(x: w - leg / 2, y: h - leg / 2)
      let tip = CGPoint(x: w - leg, y: h - leg)
      let bottom = CGPoint(x: w, y: h)

      // The page underneath, in the flap's shadow along the crease.
      ctx.fill(uncovered, with: .color(page))
      ctx.fill(uncovered, with: .linearGradient(Gradient(colors: [.black.opacity(0.45), .black.opacity(0.08)]),
                                                startPoint: crease, endPoint: bottom))

      // The flap lifts off the face: its shadow falls back toward the middle of the card.
      var lifted = ctx
      lifted.addFilter(.shadow(color: .black.opacity(0.5), radius: 5, x: -2, y: -2, options: .shadowOnly))
      lifted.fill(flap, with: .color(.black))

      // The back of the paper, brightest where it curls over the crease.
      ctx.fill(flap, with: .color(page))
      ctx.fill(flap, with: .linearGradient(Gradient(colors: [ink.opacity(0.30), ink.opacity(0.12)]),
                                           startPoint: crease, endPoint: tip))
      ctx.stroke(flap, with: .color(ink.opacity(0.22)), lineWidth: 1)
    }
    .allowsHitTesting(false)
  }
}
