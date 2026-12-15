import EdgeCore
import SwiftUI

/// Visual editor for dashboard pages: a scaled preview of the Edge where widgets can be dragged to
/// any cell, tapped to resize or move between pages, and added or removed. With the Edge upright the
/// preview stands up too, and every drag, arrow and size goes by the screen; the saved places stay
/// landscape, so laying the Edge down again shows the same layout lying down.
struct LayoutEditor: View {
  @ObservedObject var store: SettingsStore
  /// How the Edge stands.
  let orientation: EdgeCore.GridLayout.Orientation
  @State private var pageIndex = 0
  /// Whether the list of widgets to add is open.
  @State private var picking = false
  /// The widget whose size and settings are shown.
  @Binding var selected: UUID?
  /// The tile being dragged. It clears by itself when the drag ends or is interrupted.
  @GestureState private var drag: TileDrag?

  private var pages: [DashboardPage] { store.settings.pages }
  private var page: DashboardPage? { pages.indices.contains(pageIndex) ? pages[pageIndex] : nil }
  private var upright: Bool { orientation == .portrait }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        PageTabs(pages: pages.map(\.id), selection: $pageIndex) { store.settings.reorderPage($0, to: $1) }
        Button { addPage() } label: { Image(systemName: "plus") }
          .help(tr("페이지 추가", "Add page"))
        Button { removePage() } label: { Image(systemName: "trash") }
          .disabled(pages.count <= 1)
          .help(tr("이 페이지 삭제", "Delete this page"))
      }

      if upright {
        // The tall page beside the selected tile's controls, so the section stays short.
        HStack(alignment: .top, spacing: 16) {
          preview
            .frame(width: Self.uprightWidth, height: Self.uprightHeight)
          VStack(alignment: .leading, spacing: 12) {
            if let slot = selectedSlot { uprightControls(slot) } else { hint }
            addButton
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      } else {
        preview
          .frame(height: 158)

        if let slot = selectedSlot { sizeControls(slot) } else { hint }

        addButton
      }
    }
    .onChange(of: pages.count) { _, count in pageIndex = min(pageIndex, max(count - 1, 0)) }
    // Removing a media widget frees its copied file.
    .onChange(of: pages) { _, _ in
      MediaLibrary.prune()
      showSelected()
    }
    .onAppear(perform: showSelected)
    .onChange(of: selected) { _, _ in showSelected() }
    .onChange(of: pageIndex) { _, _ in if selectedSlot == nil { selected = nil } }
  }

  private var hint: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(tr("위젯을 원하는 칸으로 끌어 놓고, 눌러서 크기와 설정을 바꿀 수 있어요. 페이지 탭을 끌면 순서가 바뀌어요.", "Drag widgets to any cell; click one to change its size and settings. Drag page tabs to reorder."))
      if upright {
        Text(tr("Edge가 세워져 있어서 배치도 세워서 보여요. 너비, 높이와 화살표는 화면에 보이는 대로예요. Edge를 다시 눕히면 같은 배치가 가로로 놓여요.",
                "The Edge stands upright, so the layout does too: width, height and the arrows go by the screen. Laid down again, the Edge shows the same layout lying down."))
      }
    }
    .font(.caption).foregroundStyle(.secondary)
    .fixedSize(horizontal: false, vertical: true)
  }

  private var addButton: some View {
    Button(tr("위젯 추가…", "Add widget…")) { picking = true }
      .sheet(isPresented: $picking) {
        WidgetPicker(fits: { startingSize($0) != nil }, add: add, newPages: newPages, addAll: addAll)
      }
  }

  // MARK: Preview

  private static let previewInset: CGFloat = 3
  /// Upright, the preview has a fixed height and the proportions of the Edge's page.
  private static let uprightHeight: CGFloat = 440
  private static var uprightWidth: CGFloat {
    let page = CGSize(width: EdgeIdentity.nativeSize.height - Theme.padding * 2, height: EdgeIdentity.nativeSize.width - Theme.padding * 2)
    return ((uprightHeight - previewInset * 2) * page.width / page.height + previewInset * 2).rounded()
  }

  private var preview: some View {
    GeometryReader { geo in
      let inset = Self.previewInset
      let size = CGSize(width: max(0, geo.size.width - inset * 2), height: max(0, geo.size.height - inset * 2))
      // The gap scales with the page across: the Edge's long side lying down, its short side upright.
      let across = upright ? EdgeIdentity.nativeSize.height : EdgeIdentity.nativeSize.width
      let cells = EdgeCore.GridLayout.Cells(in: size, gap: Theme.gap * size.width / (across - Theme.padding * 2), orientation: orientation)
      let grid = PreviewGrid(cells: cells, orientation: orientation)
      ZStack(alignment: .topLeading) {
        RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.85))
        // The whole grid, so free cells are visible.
        ForEach(0 ..< EdgeCore.GridLayout.columns * EdgeCore.GridLayout.rows, id: \.self) { i in
          let frame = cells.frame(column: i / orientation.rows, row: i % orientation.rows)
          RoundedRectangle(cornerRadius: 6)
            .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
            .frame(width: frame.width, height: frame.height)
            .offset(x: inset + frame.minX, y: inset + frame.minY)
        }
        if let page {
          let tiles = Self.arrange(page, drag: drag, grid: grid)
          if let drag, let target = tiles.first(where: { $0.slot.id == drag.id }) {
            let frame = grid.frame(target.placement)
            RoundedRectangle(cornerRadius: 6)
              .fill(Color.accentColor.opacity(0.18))
              .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
              .frame(width: frame.width, height: frame.height)
              .offset(x: inset + frame.minX, y: inset + frame.minY)
          }
          // Identified by widget: the drag belongs to the tile, whatever place it has by now.
          ForEach(tiles, id: \.slot.id) { t in
            let frame = grid.frame(t.placement)
            let origin = t.lifted ?? frame.origin
            tile(t.slot)
              .background(RoundedRectangle(cornerRadius: 6).fill(Color.black))   // hides the cell outlines
              .frame(width: frame.width, height: frame.height)
              .shadow(color: .black.opacity(t.lifted == nil ? 0 : 0.6), radius: 8, y: 3)
              .opacity(t.lifted == nil ? 1 : 0.9)
              .gesture(dragGesture(t.slot.id, grid: grid))
              .offset(x: inset + origin.x, y: inset + origin.y)
              // The others slide out of the way and a dropped tile into place; a held one keeps to the pointer.
              .animation(t.lifted == nil ? .snappy(duration: 0.22) : nil, value: Spot(placement: t.placement, lifted: t.lifted != nil))
              .zIndex(t.lifted == nil ? 0 : 1)
          }
        }
      }
      .coordinateSpace(.named(Self.previewSpace))
    }
  }

  // MARK: Dragging

  private static let previewSpace = "layout preview"

  /// The preview's cells, standing as the Edge does. Tiles keep their saved, landscape placements and
  /// are drawn where those show.
  private struct PreviewGrid {
    let cells: EdgeCore.GridLayout.Cells
    let orientation: EdgeCore.GridLayout.Orientation

    func frame(_ saved: EdgeCore.GridLayout.Placement) -> CGRect { cells.frame(saved.oriented(orientation)) }
  }

  private struct TileDrag: Equatable {
    let id: UUID
    let translation: CGSize
  }

  private struct Tile {
    let slot: WidgetSlot
    let placement: EdgeCore.GridLayout.Placement
    /// Where the pointer holds the tile.
    var lifted: CGPoint?
  }

  private struct Spot: Equatable {
    let placement: EdgeCore.GridLayout.Placement
    let lifted: Bool
  }

  /// The tiles as they would be if the dragged one were dropped now. Always worked out from the saved
  /// places, so dragging back to the start restores them.
  private static func arrange(_ page: DashboardPage, drag: TileDrag?, grid: PreviewGrid) -> [Tile] {
    let placements = page.placements
    guard let drag, let target = dropTarget(page, drag: drag, grid: grid) else {
      return placements.map { Tile(slot: page.slots[$0.index], placement: $0) }
    }
    return EdgeCore.GridLayout.moving(target.index, of: placements, toColumn: target.column, row: target.row).map {
      Tile(slot: page.slots[$0.index], placement: $0, lifted: $0.index == target.index ? target.origin : nil)
    }
  }

  /// The dragged tile, its corner under the pointer, and that corner as a column and row of the saved
  /// grid. Upright, the corner's column on screen is a saved row and its row a saved column.
  private static func dropTarget(_ page: DashboardPage, drag: TileDrag, grid: PreviewGrid) -> (index: Int, origin: CGPoint, column: Double, row: Double)? {
    guard let placement = page.placements.first(where: { page.slots[$0.index].id == drag.id }) else { return nil }
    let frame = grid.frame(placement)
    let origin = CGPoint(x: frame.minX + drag.translation.width, y: frame.minY + drag.translation.height)
    let next = grid.cells.frame(column: 1, row: 1).origin   // one cell and gap each way
    guard next.x > 0, next.y > 0 else { return nil }
    let saved = grid.orientation.oriented(columns: Double(origin.x / next.x), rows: Double(origin.y / next.y))
    return (placement.index, origin, saved.columns, saved.rows)
  }

  /// Measured in the preview, which stays put while the tile moves. The dashboard changes on the drop,
  /// so its terminals and web pages don't follow every step.
  private func dragGesture(_ id: UUID, grid: PreviewGrid) -> some Gesture {
    DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.previewSpace))
      .updating($drag) { value, drag, _ in drag = TileDrag(id: id, translation: value.translation) }
      .onEnded { value in
        guard let page, let target = Self.dropTarget(page, drag: TileDrag(id: id, translation: value.translation), grid: grid) else { return }
        store.settings.moveWidget(id, toColumn: target.column, row: target.row)
      }
  }

  private func tile(_ slot: WidgetSlot) -> some View {
    let isSelected = slot.id == selected
    return VStack(spacing: 4) {
      Image(systemName: slot.kind.symbol).font(.system(size: 14, weight: .semibold))
      Text(slot.kind.title).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
    }
    .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.8))
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(RoundedRectangle(cornerRadius: 6).fill(isSelected ? Color.accentColor.opacity(0.55) : Color.white.opacity(slot.kind == .spacer ? 0.03 : 0.12)))
    .overlay(slot.kind == .spacer && !isSelected ? RoundedRectangle(cornerRadius: 6).strokeBorder(Color.white.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [4, 3])) : nil)
    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 1.5))
    .contentShape(Rectangle())
    .onTapGesture { selected = isSelected ? nil : slot.id }
  }

  // MARK: Selection

  private var selectedSlot: WidgetSlot? {
    guard let selected, let page else { return nil }
    return page.slots.first { $0.id == selected }
  }

  /// Turns to the page of a widget selected, or moved, elsewhere: on the Edge.
  private func showSelected() {
    guard let selected, selectedSlot == nil else { return }
    if let i = pages.firstIndex(where: { $0.slots.contains { $0.id == selected } }) { pageIndex = i }
  }

  /// In a row below the page lying down.
  private func sizeControls(_ slot: WidgetSlot) -> some View {
    HStack(spacing: 10) {
      Text(slot.kind.title).font(.headline)
      sizeSteppers(slot)
      moveButtons(slot)
      pageMenu(slot)
      Spacer()
      removeButton(slot)
    }
  }

  /// In a column beside the page standing up.
  private func uprightControls(_ slot: WidgetSlot) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(slot.kind.title).font(.headline)
      sizeSteppers(slot)
      moveButtons(slot)
      HStack(spacing: 10) {
        pageMenu(slot)
        removeButton(slot)
      }
    }
  }

  /// Width and height on screen. Upright, the width is the saved rows and the height the saved columns.
  @ViewBuilder
  private func sizeSteppers(_ slot: WidgetSlot) -> some View {
    let shown = orientation.oriented(columns: slot.size.columns, rows: slot.size.rows)
    sizeStepper(tr("너비 \(shown.columns)", "Width \(shown.columns)"), slot) { resized(slot, orientation.oriented(columns: $0, rows: 0)) }
    sizeStepper(tr("높이 \(shown.rows)", "Height \(shown.rows)"), slot) { resized(slot, orientation.oriented(columns: 0, rows: $0)) }
  }

  /// The widget's saved size with more or fewer saved columns and rows.
  private func resized(_ slot: WidgetSlot, _ change: (columns: Int, rows: Int)) -> WidgetSize {
    WidgetSize(columns: slot.size.columns + change.columns, rows: slot.size.rows + change.rows)
  }

  /// Left, right, up and down on screen.
  private func moveButtons(_ slot: WidgetSlot) -> some View {
    HStack(spacing: 4) {
      stepButton("arrow.left", tr("왼쪽으로", "Move left"), slot, across: -1)
      stepButton("arrow.right", tr("오른쪽으로", "Move right"), slot, across: 1)
      stepButton("arrow.up", tr("위로", "Move up"), slot, down: -1)
      stepButton("arrow.down", tr("아래로", "Move down"), slot, down: 1)
    }
  }

  @ViewBuilder
  private func pageMenu(_ slot: WidgetSlot) -> some View {
    if pages.count > 1 {
      Menu {
        ForEach(pages.indices, id: \.self) { i in
          if i != pageIndex {
            Button(tr("\(i + 1)페이지로", "To page \(i + 1)")) { moveToPage(slot.id, i) }
              .disabled(!pages[i].hasRoom(for: slot.size))
          }
        }
      } label: { Image(systemName: "rectangle.portrait.and.arrow.right") }
        .fixedSize()
        .help(tr("다른 페이지로", "Move to another page"))
    }
  }

  private func removeButton(_ slot: WidgetSlot) -> some View {
    Button(role: .destructive) { remove(slot.id) } label: { Image(systemName: "trash") }.help(tr("삭제", "Remove"))
  }

  /// Grows or shrinks one dimension by a cell; a step the widget or the page has no room for is disabled.
  private func sizeStepper(_ label: String, _ slot: WidgetSlot, size: (Int) -> WidgetSize) -> some View {
    func step(_ delta: Int) -> (() -> Void)? {
      let target = size(delta)
      guard page?.canResize(slot, to: target) == true else { return nil }
      return { store.settings.resizeWidget(slot.id, to: target) }
    }
    // The label is drawn separately: a grouped Form spreads a stepper's own label across a full row.
    return HStack(spacing: 4) {
      Text(label).monospacedDigit()
      Stepper(label, onIncrement: step(1), onDecrement: step(-1)).labelsHidden()
    }
    .fixedSize()
  }

  /// A step of a cell `across` and `down` the screen; upright, across the screen is along the saved rows.
  private func stepButton(_ symbol: String, _ help: String, _ slot: WidgetSlot, across: Int = 0, down: Int = 0) -> some View {
    let step = orientation.oriented(columns: across, rows: down)
    return Button { store.settings.stepWidget(slot.id, columns: step.columns, rows: step.rows) } label: { Image(systemName: symbol) }
      .disabled(!store.settings.canStepWidget(slot.id, columns: step.columns, rows: step.rows))
      .help(help)
  }

  // MARK: Edits

  /// The kind's usual size, or the widest smaller one this page still has room for.
  private func startingSize(_ kind: WidgetKind) -> WidgetSize? {
    guard let page else { return nil }
    let initial = kind.initialSize
    return (kind.minimumSize.columns ... initial.columns).reversed()
      .map { WidgetSize(columns: $0, rows: initial.rows) }
      .first { page.hasRoom(for: $0) }
  }

  private func add(_ kind: WidgetKind) {
    guard let size = startingSize(kind) else { return }
    selected = store.settings.addWidget(kind, size: size, toPage: pageIndex)
  }

  /// How many pages adding all of `kinds` would create.
  private func newPages(_ kinds: [WidgetKind]) -> Int {
    guard let page else { return 0 }
    return EdgeCore.GridLayout.spread(kinds.map(\.initialSize), onto: page.slots.map(\.size)).newPages.count
  }

  private func addAll(_ kinds: [WidgetKind]) {
    guard page != nil else { return }
    selected = store.settings.addWidgets(kinds, toPage: pageIndex)
  }

  private func remove(_ id: UUID) {
    store.settings.removeWidget(id)
    selected = nil
  }

  private func moveToPage(_ id: UUID, _ target: Int) {
    if store.settings.moveWidget(id, toPage: target) { selected = nil }
  }

  private func addPage() {
    store.settings.pages.append(DashboardPage(slots: []))
    pageIndex = store.settings.pages.count - 1
  }

  private func removePage() {
    guard pages.count > 1 else { return }
    var all = store.settings.pages
    all.remove(at: pageIndex)
    store.settings.pages = all
    pageIndex = max(0, pageIndex - 1)
    selected = nil
  }
}

extension WidgetKind {
  var symbol: String {
    switch self {
    case .terminal: return "terminal"
    case .clock: return "clock"
    case .cpu: return "cpu"
    case .gpu: return "square.stack.3d.up"
    case .memory: return "memorychip"
    case .network: return "arrow.up.arrow.down"
    case .sensors: return "thermometer.medium"
    case .battery: return "bolt.fill"
    case .launcher: return "square.grid.2x2"
    case .system: return "laptopcomputer"
    case .aiUsage: return "sparkle"
    case .timer: return "timer"
    case .volume: return "speaker.wave.2.fill"
    case .sleep: return "moon.fill"
    case .weather: return "cloud.sun.fill"
    case .discord: return "headphones"
    case .spotify: return "music.note"
    case .stocks: return "chart.line.uptrend.xyaxis"
    case .smartThings: return "house.fill"
    case .xFeed: return "text.bubble"
    case .homeTemperature: return "thermometer.medium"
    case .calendar: return "calendar"
    case .web: return "globe"
    case .media: return "photo.on.rectangle.angled"
    case .monitor: return "gauge.with.dots.needle.67percent"
    case .temperatures: return "thermometer.high"
    case .chipClocks: return "waveform.path.ecg"
    case .energy: return "bolt.circle"
    case .memoryPressure: return "gauge.with.dots.needle.33percent"
    case .storage: return "internaldrive"
    case .networkQuality: return "point.3.connected.trianglepath.dotted"
    case .activity: return "list.bullet.rectangle"
    case .batteryDetail: return "battery.75percent"
    case .diagnostics: return "stethoscope"
    case .spacer: return "square.dashed"
    }
  }
}
