import AppKit
import EdgeCore
import SwiftUI

/// Which widget is turned over to its settings. Touching a widget's turned-up bottom-right corner turns
/// its page at once, like a book's, uncovering the settings; touching the close tab in their corner, or
/// Done, turns it back.
final class WidgetFlip: ObservableObject {
  static let shared = WidgetFlip()

  @Published private(set) var slotID: UUID?
  /// The page on screen and the size of its grid, which sits `Theme.padding` inside the dashboard.
  private var page = DashboardPage(slots: [])
  private var gridSize: CGSize = .zero
  private var orientation = EdgeCore.GridLayout.Orientation.landscape

  /// How long a page takes to turn.
  static let duration = 0.7
  private static let turn = Animation.easeInOut(duration: duration)

  /// Room for the settings whatever the widget's own size: a single cell is too small for fingers.
  static func settingsPlacement(of p: EdgeCore.GridLayout.Placement) -> EdgeCore.GridLayout.Placement { p.grown(to: .large) }

  func show(_ page: DashboardPage, gridSize: CGSize, orientation: EdgeCore.GridLayout.Orientation) {
    self.page = page
    self.gridSize = gridSize
    self.orientation = orientation
    // Moved to another page, removed, or the page was turned.
    if let slotID, !page.slots.contains(where: { $0.id == slotID }) { close(silently: true) }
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
    TouchChirpPlayer.shared.play(.turningWidget(from: slotID, to: slot.id))
    withAnimation(Self.turn) { slotID = slot.id }
  }

  /// Silently when the widget isn't turned back but goes with its page, which has a sound of its own.
  func close(silently: Bool = false) {
    guard slotID != nil else { return }
    if !silently { TouchChirpPlayer.shared.play(.turningWidget(from: slotID, to: nil)) }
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

  // MARK: Scrolling

  /// Views inside the open settings' scroll views. AppKit's hit test often finds the dashboard's
  /// hosting view under a finger instead of the scroll view, so touches scroll these directly.
  private let scrollAnchors = NSHashTable<NSView>.weakObjects()

  fileprivate func anchor(_ view: NSView, on: Bool) {
    if on { scrollAnchors.add(view) } else { scrollAnchors.remove(view) }
  }

  /// The open settings' scroll view under `windowPoint`, in `window`'s base coordinates.
  func settingsScrollView(at windowPoint: NSPoint, in window: NSWindow) -> NSScrollView? {
    let scrolls = scrollAnchors.allObjects.filter { $0.window === window }.compactMap(\.enclosingScrollView)
    return scrolls.first { $0.convert($0.bounds, to: nil).contains(windowPoint) } ?? scrolls.first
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

/// Put inside the settings' scroll content, so `WidgetFlip` can find the scroll view around it.
struct SettingsScrollAnchor: NSViewRepresentable {
  func makeNSView(context: Context) -> Anchor { Anchor() }
  func updateNSView(_ nsView: Anchor, context: Context) {}

  final class Anchor: NSView {
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      WidgetFlip.shared.anchor(self, on: window != nil)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
  }
}

// MARK: - The turned-up corner

/// A card's bottom-right corner, turned up like a page's. Touches on the Edge turn the card as the
/// finger lands, in `WidgetFlip.touchCorner`; this takes clicks, over the same area.
struct TurnCorner: View {
  let action: () -> Void
  @Environment(\.pageTurning) private var turning

  var body: some View {
    let corners = Theme.cardFrame.corners
    let reach = PageCorner.reach(for: corners)
    CornerFold(corners: corners, page: Theme.surface, ink: Theme.ink)
      .equatable()
      .opacity(turning ? 0 : 1)
      .overlay(alignment: .bottomTrailing) {
        Color.clear
          .frame(width: reach, height: reach)
          .contentShape(CornerReach())
          .onTapGesture(perform: action)
      }
  }
}

/// The open settings' bottom-right corner: a tab that closes them, where the widget's own corner turns
/// up, over the same area. Touches on the Edge close them as the finger lands, in
/// `WidgetFlip.touchCorner`; this takes clicks.
struct CloseCorner: View {
  let action: () -> Void
  @Environment(\.pageTurning) private var turning

  var body: some View {
    let reach = PageCorner.reach(for: Theme.cardFrame.corners)
    ZStack(alignment: .bottomTrailing) {
      CornerReach()
        .fill(Theme.cpu)
        .frame(width: reach, height: reach)
        .contentShape(CornerReach())
        .onTapGesture(perform: action)
      // At the middle of the tab, a third of the way in from both edges.
      Image(systemName: "xmark")
        .font(.system(size: 18, weight: .bold))
        .foregroundStyle(Theme.onAccent)
        .frame(width: reach * 2 / 3, height: reach * 2 / 3)
        .allowsHitTesting(false)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    .clipShape(Theme.cardShape)
    .opacity(turning ? 0 : 1)
    .animation(.easeOut(duration: 0.15), value: turning)
    .accessibilityElement()
    .accessibilityLabel(tr("설정 닫기", "Close settings"))
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { action() }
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

/// The corner of the card folded back over its face, uncovering a little of the page underneath.
/// Drawn over the whole card, so the fold keeps the theme's corner shape.
struct CornerFold: View, Equatable {
  let corners: CardFrame.Corners
  /// The page underneath: the settings, or the widget seen from its settings.
  let page: Color
  let ink: Color

  var body: some View {
    let leg = CGFloat(PageCorner.leg(for: corners))
    Canvas { ctx, size in
      guard size.width > leg * 2, size.height > leg * 2 else { return }
      PageFold(corners: corners, in: CGRect(origin: .zero, size: size), leg: leg)
        .draw(in: ctx, paper: page, ink: ink, under: page)
    }
    .allowsHitTesting(false)
  }
}

/// A page with its bottom-right corner folded back over its face along a 45° crease, `leg` in from
/// the corner along both edges. The resting fold and the turning page both draw with it, so a turn
/// starts from the fold exactly as it rests.
struct PageFold {
  let card: Path
  let rect: CGRect
  let leg: CGFloat

  init(corners: CardFrame.Corners, in rect: CGRect, leg: CGFloat) {
    card = CardShape(corners).path(in: rect)
    self.rect = rect
    self.leg = leg
  }

  /// The page as `leg` grows from its resting fold, at `t` from 0 to 1, until it has turned right off.
  static func turning(_ t: Double, corners: CardFrame.Corners, in rect: CGRect) -> PageFold {
    let rest = CGFloat(PageCorner.leg(for: corners)), gone = rect.width + rect.height
    return PageFold(corners: corners, in: rect, leg: rest + (gone - rest) * CGFloat(min(max(t, 0), 1)))
  }

  /// Points on the crease have this x + y.
  private var crease: CGFloat { rect.maxX + rect.maxY - leg }

  /// Everything on the corner's side of the crease.
  private var beyond: Path {
    let c = crease, margin: CGFloat = 50
    return Path { p in
      p.move(to: CGPoint(x: c - (rect.maxY + margin), y: rect.maxY + margin))
      p.addLine(to: CGPoint(x: rect.maxX + margin, y: rect.maxY + margin))
      p.addLine(to: CGPoint(x: rect.maxX + margin, y: c - (rect.maxX + margin)))
      p.closeSubpath()
    }
  }

  /// Where the page is turned up, uncovering what lies under it.
  var uncovered: Path { card.intersection(beyond) }

  /// The turned-up part: the back of the paper, folded over the crease, and the shadows it casts.
  /// `under` fills what it uncovers, where nothing else is drawn there.
  func draw(in context: GraphicsContext, paper: Color, ink: Color, under: Color?) {
    var ctx = context
    ctx.clip(to: card)
    let uncovered = self.uncovered
    // Folded over the crease x + y = c, the corner lands on its own mirror image.
    let c = crease
    let flap = uncovered.applying(CGAffineTransform(a: 0, b: -1, c: -1, d: 0, tx: c, ty: c))
    let onCrease = CGPoint(x: rect.maxX - leg / 2, y: rect.maxY - leg / 2)
    let tip = CGPoint(x: rect.maxX - leg, y: rect.maxY - leg)

    // What it uncovers, in its shadow along the crease.
    if let under { ctx.fill(uncovered, with: .color(under)) }
    ctx.fill(uncovered, with: .linearGradient(Gradient(colors: [.black.opacity(0.45), .black.opacity(0)]),
                                              startPoint: onCrease, endPoint: CGPoint(x: onCrease.x + 18, y: onCrease.y + 18)))

    // Its shadow on the page falls back toward the middle; a larger flap stands further off.
    let lift = min(max(leg / 36, 1), 3)
    var lifted = ctx
    lifted.addFilter(.shadow(color: .black.opacity(0.5), radius: 5 * lift, x: -2 * lift, y: -2 * lift, options: .shadowOnly))
    lifted.fill(flap, with: .color(.black))

    // The back of the paper, catching the light in a band just past the crease, where it curls over.
    // The band keeps its width in points however far the page has turned.
    let across = max(leg / 2.squareRoot(), 1)
    let curl = Gradient(stops: [
      .init(color: ink.opacity(0.14), location: 0),
      .init(color: ink.opacity(0.34), location: min(10 / across, 0.3)),
      .init(color: ink.opacity(0.20), location: min(40 / across, 0.6)),
      .init(color: ink.opacity(0.12), location: 1),
    ])
    ctx.fill(flap, with: .color(paper))
    ctx.fill(flap, with: .linearGradient(curl, startPoint: onCrease, endPoint: tip))
    ctx.stroke(flap, with: .color(ink.opacity(0.22)), lineWidth: 1)
  }
}

// MARK: - Turning the page

private struct PageTurningKey: EnvironmentKey {
  static let defaultValue = false
}

extension EnvironmentValues {
  /// While the page is turning, the turning page stands in for its resting fold.
  var pageTurning: Bool {
    get { self[PageTurningKey.self] }
    set { self[PageTurningKey.self] = newValue }
  }
}

/// Hides a widget once its settings cover it, and shows it again under them the moment they start to
/// close, for its page to turn back over them.
struct UnderSettings: ViewModifier {
  let turned: Bool

  func body(content: Content) -> some View {
    content.animation(turned ? .linear(duration: 0.05).delay(WidgetFlip.duration) : nil) { $0.opacity(turned ? 0 : 1) }
  }
}

/// The settings arriving like a book's page turned from the bottom-right corner, and leaving the same
/// way backwards. Opening, the widget's page turns up from its corner and off, uncovering the
/// settings, which then spread to their full size. Closing, they draw back in to the widget's size,
/// and its page turns back down over them to its resting fold.
struct SettingsTurn: Transition {
  /// The widget's frame and that of its settings, where they are drawn on the page.
  let widget: CGRect
  let settings: CGRect

  func body(content: Content, phase: TransitionPhase) -> some View {
    content.modifier(PageTurn(open: phase.isIdentity ? 1 : 0,
                              widget: widget.offsetBy(dx: -settings.minX, dy: -settings.minY), settings: settings))
  }
}

private struct PageTurn: ViewModifier, Animatable {
  /// 0 while the widget's page lies over the settings, 1 once they are open at full size.
  var open: Double
  /// The widget, in the settings' own coordinates.
  let widget: CGRect
  let settings: CGRect

  var animatableData: Double {
    get { open }
    set { open = newValue }
  }

  private var bounds: CGRect { CGRect(origin: .zero, size: settings.size) }
  /// Whether the settings are larger than the widget, and so spread once its page is off.
  private var spreads: Bool { abs(widget.width - bounds.width) > 1 || abs(widget.height - bounds.height) > 1 }
  /// Of `open`, how much goes to turning the widget's page; the rest spreads the settings.
  private var turnShare: Double { spreads ? 0.7 : 1 }
  private var turned: Double { min(open / turnShare, 1) }
  private var spread: Double {
    guard spreads else { return 1 }
    let t = max((open - turnShare) / (1 - turnShare), 0)
    return t * t * (3 - 2 * t)
  }

  /// Where the settings show while they spread.
  private var openRect: CGRect {
    func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * CGFloat(spread) }
    return CGRect(x: mix(widget.minX, bounds.minX), y: mix(widget.minY, bounds.minY),
                  width: mix(widget.width, bounds.width), height: mix(widget.height, bounds.height))
  }

  func body(content: Content) -> some View {
    let corners = Theme.cardFrame.corners
    let widgetPage = turned < 1 ? PageFold.turning(turned, corners: corners, in: widget) : nil
    let paper = Theme.surface, ink = Theme.ink
    // The settings rest under the widget's page, so they cast no shadow until it is off.
    let rise = spreads ? spread : turned * turned * turned
    content
      .environment(\.pageTurning, open < 1)
      .mask(alignment: .topLeading) {
        TurnMask(shown: shown(widgetPage, corners: corners))
          .frame(width: settings.width, height: settings.height)
          .offset(x: settings.minX, y: settings.minY)
      }
      .overlay(alignment: .topLeading) {
        if let widgetPage {
          Canvas { ctx, _ in widgetPage.draw(in: ctx, paper: paper, ink: ink, under: nil) }
            .frame(width: settings.width, height: settings.height)
            .offset(x: settings.minX, y: settings.minY)
            .allowsHitTesting(false)
        }
      }
      .shadow(color: .black.opacity(0.4 * rise), radius: 24, y: 8)
  }

  /// What of the settings shows, in their own coordinates; nil when all of it does.
  private func shown(_ widgetPage: PageFold?, corners: CardFrame.Corners) -> Path? {
    if let widgetPage { return widgetPage.uncovered }
    return open < 1 ? CardShape(corners).path(in: openRect) : nil
  }
}

/// `shown`, or everything with room for fittings that stand out of the card.
private struct TurnMask: Shape {
  let shown: Path?

  func path(in rect: CGRect) -> Path { shown ?? Path(rect.insetBy(dx: -80, dy: -80)) }
}
