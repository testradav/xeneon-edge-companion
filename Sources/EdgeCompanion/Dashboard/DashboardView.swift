import EdgeCore
import SwiftUI

extension Notification.Name {
  /// Posted with a `DashboardSwipe` when a horizontal swipe lands on the dashboard.
  static let edgeDashboardSwipe = Notification.Name("EdgeDashboardSwipe")
  /// Posted with the start point (dashboard top-left coordinates) of an upward swipe.
  static let edgeDashboardSwipeUp = Notification.Name("EdgeDashboardSwipeUp")
}

struct DashboardSwipe {
  /// +1 next page, -1 previous.
  var step: Int
  /// Where the swipe started, in the dashboard's top-left coordinates.
  var start: CGPoint
}

/// Swipeable dashboard pages.
struct DashboardView: View {
  @ObservedObject var store: SettingsStore
  /// The page on show is found by its id, so reordering pages doesn't turn it. Once it is deleted,
  /// whichever page took its place shows.
  @State private var page = 0
  @State private var pageID: UUID?
  @State private var forward = true
  /// The page dots appear only briefly after a page change, so they never sit over content.
  @State private var showDots = false
  @State private var hideDots: DispatchWorkItem?

  var body: some View {
    // Turning the Edge upright reshapes the window, and with it every page and overlay.
    GeometryReader { geo in
      dashboard.environment(\.dashboardOrientation, EdgeCore.GridLayout.Orientation(geo.size))
    }
  }

  @ViewBuilder
  private var dashboard: some View {
    let s = store.settings
    let current = index(in: s.pages)
    GeometryReader { geo in
      pages(s, current: current, width: geo.size.width)
    }
    .overlay {
      AlarmBanner(visible: s.pages.indices.contains(current) ? s.pages[current].slots : []) { id in
        if let target = s.pages.firstIndex(where: { $0.slots.contains { $0.id == id } }) { go(to: target, in: s.pages) }
      }
    }
    .overlay { SpotifyOverlay() }
    .overlay { NotificationOverlay() }
    .background(DashboardBackground(isCovered: s.pages.indices.contains(current) && s.pages[current].coversBackground))
    .preferredColorScheme(Theme.colorScheme)
    .onReceive(NotificationCenter.default.publisher(for: .edgeDashboardSwipe)) { note in
      guard let swipe = note.object as? DashboardSwipe else { return }
      // The Spotify sheet covers the page; a sideways drag there shouldn't turn it underneath.
      guard SpotifyWebAPI.shared.panel == nil else { return }
      // A widget with its own pages takes the swipe; otherwise turn the dashboard page.
      if !TilePager.shared.handleSwipe(step: swipe.step, at: swipe.start) {
        go(to: current + swipe.step, in: s.pages)
      }
    }
    .onChange(of: s.pages.map(\.id), initial: true) { _, _ in
      page = current
      pageID = s.pages.indices.contains(current) ? s.pages[current].id : nil
    }
  }

  private func index(in pages: [DashboardPage]) -> Int {
    pages.firstIndex { $0.id == pageID } ?? min(page, max(pages.count - 1, 0))
  }

  @ViewBuilder
  private func pages(_ s: AppSettings, current: Int, width: CGFloat) -> some View {
    let count = s.pages.count
    ZStack {
      if count > 0 {
        PageGrid(page: s.pages[current])
          .padding(Theme.padding)
          .frame(width: width)
          .compositingGroup()
          .id(s.pages[current].id)
          .transition(.asymmetric(
            insertion: .move(edge: forward ? .trailing : .leading),
            removal: .move(edge: forward ? .leading : .trailing)))
      }
    }
    // Clip only the sliding pages; the dots sit in the padding below them.
    .clipped()
    .overlay(alignment: .bottom) {
      if count > 1, showDots {
        PageDots(count: count, current: current) { go(to: $0, in: s.pages) }
          .padding(.horizontal, 10).padding(.vertical, 3)
          .background(Capsule().fill(Theme.scrim.opacity(0.55)))
          .padding(.bottom, 1)
          .transition(.opacity)
      }
    }
  }

  private func go(to target: Int, in pages: [DashboardPage]) {
    guard !pages.isEmpty else { return }
    let next = min(max(target, 0), pages.count - 1)
    let current = index(in: pages)
    // Only a finger or a click gets here: a swipe, a dot or the alarm banner.
    TouchChirpPlayer.shared.play(.turningPage(from: current, to: target, of: pages.count))
    guard next != current else { return }
    forward = next > current
    // Commit the new direction before removing the old page, which owns its previous transition.
    DispatchQueue.main.async {
      withAnimation(.easeInOut(duration: 0.28)) {
        page = next
        pageID = pages[next].id
        showDots = true
      }
    }
    hideDots?.cancel()
    let work = DispatchWorkItem { withAnimation(.easeOut(duration: 0.3)) { showDots = false } }
    hideDots = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
  }

}

extension DashboardPage {
  /// Whether widgets that let nothing through fill the whole grid.
  fileprivate var coversBackground: Bool {
    let solid = placements.filter { p in
      let slot = slots[p.index]
      switch slot.kind {
      // Without an address its card shows a hint, and the background through it.
      case .web: return WebWidgetModel.url(from: slot.options.webURL) != nil
      case .terminal: return (slot.cardOpacity ?? ThemeStore.shared.cardOpacity ?? 1) >= 1
      default: return false
      }
    }
    return solid.reduce(0) { $0 + $1.columns * $1.rows } == GridLayout.columns * GridLayout.rows
  }
}

private struct DashboardOrientationKey: EnvironmentKey {
  static let defaultValue = EdgeCore.GridLayout.Orientation.landscape
}

extension EnvironmentValues {
  /// Whether the Edge stands upright, going by the dashboard's shape.
  var dashboardOrientation: EdgeCore.GridLayout.Orientation {
    get { self[DashboardOrientationKey.self] }
    set { self[DashboardOrientationKey.self] = newValue }
  }
}

extension WidgetSlot {
  /// The slot as its widget draws it: upright, with the shape it has on screen instead of the saved one.
  fileprivate func shown(as size: WidgetSize) -> WidgetSlot {
    var slot = self
    slot.size = size
    return slot
  }
}

/// One page: widgets on the 8 × 2 grid, or 2 × 8 with the Edge upright. Every cell gets an exact
/// frame, so a value changing inside a widget never makes the rest of the page lay out again.
struct PageGrid: View {
  let page: DashboardPage
  @ObservedObject private var flip = WidgetFlip.shared
  @Environment(\.dashboardOrientation) private var orientation

  var body: some View {
    GeometryReader { geo in
      let cells = GridLayout.Cells(in: geo.size, gap: Theme.gap, orientation: orientation)
      let placements = page.placements
      ZStack(alignment: .topLeading) {
        // Identified by widget, so one that changes places keeps its state and never takes over
        // that of another widget of its kind.
        ForEach(placements.map { (slot: page.slots[$0.index], placement: $0) }, id: \.slot.id) { slot, saved in
          let p = saved.oriented(orientation)
          let frame = cells.frame(p)
          let turned = slot.id == flip.slotID
          if slot.kind != .spacer {
            // Below all the widgets: cast over a neighbour it would dirty that one's edge.
            CardShadow(frame: Theme.cardFrame).equatable()
              .frame(width: floor(frame.width), height: floor(frame.height))
              .modifier(UnderSettings(turned: turned))
              .offset(x: floor(frame.minX), y: floor(frame.minY))
              .zIndex(-1)
          }
          WidgetHost(slot: slot.shown(as: p.size))
            .environment(\.cardOpacity, slot.cardOpacity ?? ThemeStore.shared.cardOpacity)
            .frame(width: floor(frame.width), height: floor(frame.height))
            .clipped()
            .overlay { if slot.kind != .spacer { CardEdge(frame: Theme.cardFrame).equatable() } }
            .overlay { if !slot.kind.alarmMetrics.isEmpty { AlarmEdge(slotID: slot.id) } }
            .overlay { if slot.kind != .spacer { TurnCorner { flip.toggle(slot) } } }
            // Turned over, the widget stays in place under its settings, so it keeps its state.
            .modifier(UnderSettings(turned: turned))
            .allowsHitTesting(!turned)
            .offset(x: floor(frame.minX), y: floor(frame.minY))
            .zIndex(turned ? 1 : 0)
        }
        if let p = placements.first(where: { page.slots[$0.index].id == flip.slotID }) {
          let slot = page.slots[p.index]
          let frame = Self.drawn(cells.frame(WidgetFlip.settingsPlacement(of: p).oriented(orientation)))
          WidgetSettingsSide(slot: slot)
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY)
            .id(slot.id)
            .transition(SettingsTurn(widget: Self.drawn(cells.frame(p.oriented(orientation))), settings: frame))
            .zIndex(2)
        }
      }
      .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
      .onAppear { flip.show(page, gridSize: geo.size, orientation: orientation) }
      .onChange(of: page) { _, page in flip.show(page, gridSize: geo.size, orientation: orientation) }
      .onChange(of: geo.size) { _, size in flip.show(page, gridSize: size, orientation: orientation) }
      .onChange(of: orientation) { _, orientation in flip.show(page, gridSize: geo.size, orientation: orientation) }
    }
  }

  /// A cell's frame as it is drawn, on whole points.
  private static func drawn(_ frame: CGRect) -> CGRect {
    CGRect(x: floor(frame.minX), y: floor(frame.minY), width: floor(frame.width), height: floor(frame.height))
  }
}

struct PageDots: View {
  let count: Int
  let current: Int
  let select: (Int) -> Void

  var body: some View {
    HStack(spacing: 8) {
      ForEach(0 ..< count, id: \.self) { i in
        Capsule()
          .fill(i == current ? Theme.textSecondary : Theme.track)
          .frame(width: i == current ? 18 : 7, height: 7)
          .contentShape(Rectangle().inset(by: -8))
          .onTapGesture { select(i) }
      }
    }
  }
}

struct WidgetHost: View {
  let slot: WidgetSlot

  var body: some View {
    switch slot.kind {
    case .terminal: TerminalCard(session: .of(slot))
    case .clock: ClockWidget(id: slot.id, options: slot.options)
    case .launcher: LauncherWidget(items: slot.options.launcherItems)
    case .aiUsage: UsageWidget(id: slot.id)
    case .timer: TimerWidget(timer: .of(slot.id))
    case .volume: VolumeWidget(id: slot.id)
    case .sleep: SleepWidget()
    case .weather: WeatherWidget(options: slot.options)
    case .discord: DiscordWidget(id: slot.id)
    case .spotify: SpotifyWidget()
    case .stocks: StocksWidget(id: slot.id, size: slot.size, symbols: slot.options.stockSymbols)
    case .homeTemperature: HomeTemperatureWidget()
    case .smartThings: SmartThingsWidget(id: slot.id, options: slot.options)
    case .xFeed: XFeedWidget(id: slot.id, options: slot.options.xFeed)
    case .calendar: CalendarWidget(id: slot.id, size: slot.size, hidden: slot.options.hiddenCalendars, model: .of(slot.id))
    case .web: WebWidget(address: slot.options.webURL, zoom: slot.options.webZoom, web: .of(slot.id))
    case .media: MediaWidget(slotID: slot.id)
    case .monitor: MonitorWidget(slot: slot)
    case .temperatures: TemperaturesWidget(slot: slot)
    case .chipClocks: ChipClocksWidget(slot: slot)
    case .energy: EnergyWidget(slot: slot)
    case .memoryPressure: MemoryPressureWidget(slot: slot)
    case .storage: StorageWidget(slot: slot)
    case .networkQuality: NetworkQualityWidget(slot: slot)
    case .activity: ActivityWidget(slot: slot)
    case .batteryDetail: BatteryDetailWidget(slot: slot)
    case .diagnostics: DiagnosticsWidget(slot: slot)
    case .spacer: Color.clear
    default: TelemetryWidget(kind: slot.kind, slotID: slot.id)
    }
  }
}
