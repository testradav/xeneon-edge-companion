import AppKit
import EdgeCore
import SwiftUI

/// The back of a widget: its own settings, then its background, size and place on the page. The same settings
/// are in the Settings window; changes here apply at once.
struct WidgetSettingsSide: View {
  let slot: WidgetSlot

  var body: some View {
    let shape = Theme.cardShape
    VStack(spacing: 14) {
      header
      GeometryReader { geo in
        if slot.kind.hasOwnSettings, geo.size.width > 1000 {
          HStack(alignment: .top, spacing: 24) {
            scroll { WidgetOwnSettings(slot: slot) }
            scroll { GeneralSettings(slot: slot) }
          }
        } else {
          scroll {
            if slot.kind.hasOwnSettings { WidgetOwnSettings(slot: slot) }
            GeneralSettings(slot: slot)
          }
        }
      }
    }
    .padding(18)
    // Opaque: in themes with see-through cards the neighbours it covers would show.
    .background(shape.fill(Theme.surface))
    .clipShape(shape)
    // Under the card's edge, which goes on round the corner.
    .overlay { CloseCorner { WidgetFlip.shared.close() } }
    .overlay(CardEdge(frame: Theme.cardFrame).equatable())
    // Its shadow comes with it as its page turns, in SettingsTurn.
  }

  private var header: some View {
    HStack(spacing: 12) {
      Image(systemName: slot.kind.symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.textSecondary)
      Text(slot.kind.title).font(Theme.text(21, weight: .bold)).foregroundStyle(Theme.textPrimary).lineLimit(1)
      Spacer()
      TouchChip(title: tr("완료", "Done"), selected: true) { WidgetFlip.shared.close() }
    }
  }

  private func scroll<Content: View>(@ViewBuilder content: () -> Content) -> some View {
    ScrollView(.vertical) {
      VStack(alignment: .leading, spacing: 20) { content() }
        // So the last settings scroll clear of the close tab in the corner.
        .padding(.bottom, PageCorner.reach(for: Theme.cardFrame.corners))
        // So a finger scrolls them wherever it lands.
        .background(alignment: .topLeading) { SettingsScrollAnchor().frame(width: 1, height: 1) }
        .frame(maxWidth: 1000)
        .frame(maxWidth: .infinity)
    }
    .scrollIndicators(.visible)
    .scrollIndicatorsFlash(onAppear: true)
    // Settings that go on below fade into the edge; the last ones scroll clear of it.
    .overlay(alignment: .bottom) {
      LinearGradient(colors: [Theme.surface.opacity(0), Theme.surface], startPoint: .top, endPoint: .bottom)
        .frame(height: 24)
        .allowsHitTesting(false)
    }
  }
}

extension WidgetKind {
  /// Whether the widget has settings besides its background, size and place.
  var hasOwnSettings: Bool {
    switch self {
    case .clock, .weather, .stocks, .calendar, .web, .media, .terminal, .launcher, .aiUsage, .discord, .spotify: return true
    case .monitor, .temperatures, .chipClocks, .energy, .memoryPressure, .storage, .networkQuality, .activity, .batteryDetail, .diagnostics: return true
    case .smartThings: return true
    case .xFeed: return true
    case .cpu, .gpu, .memory, .network, .sensors, .battery, .system, .timer, .volume, .sleep, .homeTemperature, .spacer: return false
    }
  }
}

private struct WidgetOwnSettings: View {
  let slot: WidgetSlot
  @ObservedObject private var store = SettingsStore.shared

  var body: some View {
    let options = $store.settings[widget: slot.id]
    switch slot.kind {
    case .clock: ClockSettings(options: options)
    case .weather: WeatherSettings(options: options)
    case .stocks: StocksSettings(options: options)
    case .calendar: CalendarSettings(options: options)
    case .web: WebSettings(slotID: slot.id, options: options)
    case .media: MediaSettings(slotID: slot.id)
    case .terminal: TerminalSettings(options: options)
    case .launcher: LauncherSettings(options: options)
    case .aiUsage: UsageSettings()
    case .discord: DiscordSettings(slotID: slot.id)
    case .spotify: SpotifySettings(slotID: slot.id)
    case .smartThings: SmartThingsSettings(slotID: slot.id, options: options)
    case .xFeed: XFeedSettings(slotID: slot.id, options: options)
    case .monitor, .temperatures, .chipClocks, .energy, .memoryPressure, .storage, .networkQuality, .activity, .batteryDetail, .diagnostics:
      MonitorSettings(kind: slot.kind, options: options)
    default: EmptyView()
    }
  }
}

/// For steps that need a browser, pasted keys or a Mac-sized list.
private struct OpenSettingsButton: View {
  let slotID: UUID

  var body: some View {
    TouchButton(title: tr("Mac에서 설정 열기", "Open Settings on the Mac"), symbol: "macwindow") {
      WidgetFlip.releaseKeyboard()
      (NSApp.delegate as? AppDelegate)?.showSettings(widget: slotID)
    }
  }
}

// MARK: - Background, size and place

private struct GeneralSettings: View {
  let slot: WidgetSlot

  var body: some View {
    if slot.kind.hasCardBackground { BackgroundSettings(slot: slot) }
    PlacementSettings(slot: slot)
  }
}

private struct BackgroundSettings: View {
  let slot: WidgetSlot
  @ObservedObject private var store = SettingsStore.shared

  var body: some View {
    // Tenths, from 0 for solid to 10 for clear; the theme's own may lie between two.
    let tenths = (1 - store.settings.cardOpacity(of: slot)) * 10
    TouchGroup(title: tr("배경", "Background")) {
      TouchStepper(title: tr("투명도", "Transparency"), value: Format.percent(tenths / 10),
                   less: tenths > 0.01 ? { set((tenths - 0.01).rounded(.up) - 1) } : nil,
                   more: tenths < 9.99 ? { set((tenths + 0.01).rounded(.down) + 1) } : nil)
      if slot.cardOpacity != nil {
        TouchButton(title: tr("테마대로", "Same as theme"), symbol: "arrow.uturn.backward") { store.settings[opacityOf: slot.id] = nil }
      }
    }
  }

  private func set(_ tenths: Double) {
    store.settings[opacityOf: slot.id] = (10 - min(max(tenths, 0), 10)) / 10
  }
}

private struct PlacementSettings: View {
  let slot: WidgetSlot
  @ObservedObject private var store = SettingsStore.shared
  @Environment(\.dashboardOrientation) private var orientation
  @State private var confirmingRemoval = false

  var body: some View {
    let pages = store.settings.pages
    if let pageIndex = pages.firstIndex(where: { $0.slots.contains { $0.id == slot.id } }),
       let place = pages[pageIndex].placements.first(where: { pages[pageIndex].slots[$0.index].id == slot.id }) {
      let page = pages[pageIndex]
      // Everything goes by the screen. Upright, its columns are the saved rows and its rows the saved columns.
      let upright = orientation == .portrait
      let shown = place.oriented(orientation)
      TouchGroup(title: tr("크기와 위치", "Size and place")) {
        sizeStepper(tr("너비", "Width"), shown.columns, page) { upright ? resized(rows: $0) : resized(columns: $0) }
        sizeStepper(tr("높이", "Height"), shown.rows, page) { upright ? resized(columns: $0) : resized(rows: $0) }
        // Along the short side there is room to move only when the widget doesn't span it.
        if !upright || shown.columns < orientation.columns {
          TouchStepper(title: tr("열", "Column"), value: "\(shown.column + 1)", symbols: ("arrow.left", "arrow.right"),
                       less: upright ? step(rows: -1) : step(columns: -1), more: upright ? step(rows: 1) : step(columns: 1))
        }
        if upright || shown.rows < orientation.rows {
          TouchStepper(title: tr("행", "Row"), value: "\(shown.row + 1)", symbols: ("arrow.up", "arrow.down"),
                       less: upright ? step(columns: -1) : step(rows: -1), more: upright ? step(columns: 1) : step(rows: 1))
        }
        if pages.count > 1 {
          TouchChoice(title: tr("페이지", "Page"), options: pages.indices.map { ("\($0 + 1)", $0) }, selection: pageIndex,
                      isEnabled: { $0 == pageIndex || pages[$0].hasRoom(for: slot.size) }) { store.settings.moveWidget(slot.id, toPage: $0) }
        }
        TouchButton(title: confirmingRemoval ? tr("한 번 더 눌러 삭제", "Tap again to remove") : tr("위젯 삭제", "Remove widget"),
                    symbol: "trash", tint: Theme.critical, action: remove)
      }
    }
  }

  /// The widget's saved size with more or fewer columns and rows.
  private func resized(columns: Int = 0, rows: Int = 0) -> WidgetSize {
    WidgetSize(columns: slot.size.columns + columns, rows: slot.size.rows + rows)
  }

  private func step(columns: Int = 0, rows: Int = 0) -> (() -> Void)? {
    guard store.settings.canStepWidget(slot.id, columns: columns, rows: rows) else { return nil }
    return { store.settings.stepWidget(slot.id, columns: columns, rows: rows) }
  }

  private func sizeStepper(_ title: String, _ value: Int, _ page: DashboardPage, size: (Int) -> WidgetSize) -> some View {
    func step(_ delta: Int) -> (() -> Void)? {
      let target = size(delta)
      guard page.canResize(slot, to: target) else { return nil }
      return { store.settings.resizeWidget(slot.id, to: target) }
    }
    return TouchStepper(title: title, value: "\(value)", less: step(-1), more: step(1))
  }

  private func remove() {
    guard confirmingRemoval else {
      confirmingRemoval = true
      DispatchQueue.main.asyncAfter(deadline: .now() + 4) { confirmingRemoval = false }
      return
    }
    store.settings.removeWidget(slot.id)
    // A removed media widget's copied file goes too.
    MediaLibrary.prune()
  }
}

// MARK: - Clock

private struct ClockSettings: View {
  @Binding var options: WidgetOptions
  @State private var addingZone = false
  @State private var region: String?

  var body: some View {
    let clock = options.clock
    TouchGroup(title: tr("시계", "Clock")) {
      TouchChoice(tr("모양", "Style"), options: ClockStyle.allCases.map { ($0.title, $0) }, selection: $options.clock.style)
      TouchChoice(tr("시간 형식", "Hours"), options: [
        (tr("시스템 설정", "System"), ClockHours.system), (tr("12시간", "12-hour"), .twelve), (tr("24시간", "24-hour"), .twentyFour),
      ], selection: $options.clock.hours)
      TouchToggle(title: tr("초 표시", "Show seconds"), isOn: $options.clock.showSeconds)
      TouchToggle(title: tr("날짜 표시", "Show the date"), isOn: $options.clock.showDate)
    }
    TouchGroup(title: tr("함께 표시", "Also show")) {
      ForEach(ClockDetail.allCases, id: \.self) { detail in
        TouchToggle(title: detail.title, isOn: shows(detail))
      }
    }
    if clock.needsPlace {
      TouchGroup(title: tr("날씨와 일출·일몰", "Weather, sunrise and sunset")) {
        if options.weatherPlace == nil {
          TouchNote(tr("날씨와 일출·일몰은 지역을 골라야 나와요.", "Weather, sunrise and sunset appear once a place is set."))
        }
        PlaceRows(options: $options)
      }
    }
    TouchGroup(title: tr("세계 시계", "World clocks")) {
      ForEach(clock.zones, id: \.self) { id in
        RemovableRow(title: ClockCalendar.city(id), detail: id) { options.clock.zones.removeAll { $0 == id } }
      }
      if clock.zones.count < ClockOptions.zoneLimit {
        TouchButton(title: addingZone ? tr("취소", "Cancel") : tr("세계 시계 추가", "Add world clock"), symbol: addingZone ? "xmark" : "plus") {
          addingZone.toggle()
          region = nil
        }
        if addingZone { zonePicker(clock) }
      }
    }
  }

  @ViewBuilder
  private func zonePicker(_ clock: ClockOptions) -> some View {
    TouchChoice(title: tr("지역", "Region"), options: ClockSection.regions.map { ($0.name, $0.name) }, selection: region) { region = $0 }
    if let zones = ClockSection.regions.first(where: { $0.name == region })?.zones {
      TouchChoice(title: tr("도시", "City"), options: zones.map { (ClockSection.menuTitle($0), $0) }, selection: nil,
                  isEnabled: { !clock.zones.contains($0) }) { id in
        options.clock.zones.append(id)
        addingZone = false
      }
    }
  }

  private func shows(_ detail: ClockDetail) -> Binding<Bool> {
    Binding(
      get: { options.clock.details.contains(detail) },
      set: { on in
        if on { options.clock.details.insert(detail) } else { options.clock.details.remove(detail) }
      })
  }
}

private struct RemovableRow: View {
  let title: String
  var detail: String?
  var tint: Color?
  let remove: () -> Void

  var body: some View {
    TouchRow {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).foregroundStyle(tint ?? Theme.textPrimary).lineLimit(1)
        if let detail { Text(detail).font(Theme.text(14)).foregroundStyle(Theme.textSecondary).lineLimit(1) }
      }
      Spacer(minLength: 8)
      Button(action: remove) {
        Image(systemName: "minus")
          .font(.system(size: 17, weight: .bold))
          .foregroundStyle(Theme.critical)
          .frame(width: 46, height: 46)
          .background(Circle().fill(Theme.critical.opacity(0.12)))
          .contentShape(Circle())
      }
      .buttonStyle(PressableStyle())
      .accessibilityLabel(tr("삭제", "Remove"))
    }
  }
}

// MARK: - Weather

private struct WeatherSettings: View {
  @Binding var options: WidgetOptions

  var body: some View {
    TouchGroup(title: tr("날씨", "Weather")) {
      PlaceRows(options: $options)
      TouchToggle(title: tr("하늘 배경", "Sky background"), isOn: $options.weatherSky)
    }
  }
}

/// The place and the unit, for a weather widget or a clock showing the weather.
private struct PlaceRows: View {
  @Binding var options: WidgetOptions

  var body: some View {
    if let place = options.weatherPlace {
      RemovableRow(title: WeatherPlaceRows.label(place)) { options.weatherPlace = nil }
    }
    PlaceSearch { options.weatherPlace = $0 }
    TouchChoice(tr("온도 단위", "Temperature unit"), options: [(tr("시스템 설정", "System"), WeatherUnit.system), ("°C", .celsius), ("°F", .fahrenheit)],
                selection: $options.weatherUnit)
  }
}

/// Finds the place for the weather, typed on the Mac's keyboard.
private struct PlaceSearch: View {
  let choose: (WeatherPlace) -> Void
  @State private var query = ""
  @State private var results: [WeatherPlace] = []
  @State private var message: String?
  @State private var searching = false

  var body: some View {
    TouchField(prompt: tr("도시 이름이나 우편번호", "City name or postal code"), text: $query, button: tr("검색", "Search"), submit: search)
    ForEach(results, id: \.self) { place in
      TouchButton(title: WeatherPlaceRows.label(place), symbol: "mappin") {
        choose(place)
        results = []
        query = ""
      }
    }
    if let message { TouchNote(message, tint: Theme.warning) }
    TouchNote(tr("Mac 키보드로 입력해요. 검색어와 고른 지역의 좌표를 Open-Meteo로 보내요.",
                 "Type on the Mac's keyboard. Your search and the chosen place's coordinates are sent to Open-Meteo."))
  }

  private func search() {
    let name = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, !searching else { return }
    searching = true
    message = nil
    results = []
    Task { @MainActor in
      defer { searching = false }
      do {
        results = try await WeatherModel.search(name)
        if results.isEmpty { message = tr("찾은 지역이 없어요", "No places found") }
      } catch {
        message = tr("검색하지 못했어요. 인터넷 연결을 확인해 주세요.", "Couldn't search. Check the internet connection.")
      }
    }
  }
}

// MARK: - Stocks

private struct StocksSettings: View {
  @Binding var options: WidgetOptions
  @ObservedObject private var service = StockService.shared
  @State private var draft = ""

  var body: some View {
    TouchGroup(title: tr("종목", "Symbols")) {
      ForEach(options.stockSymbols, id: \.self) { symbol in
        let missing = service.problems[symbol] == .notFound
        RemovableRow(title: symbol, detail: missing ? tr("찾을 수 없는 종목", "Not found") : nil, tint: missing ? Theme.warning : nil) {
          options.stockSymbols.removeAll { $0 == symbol }
        }
      }
      if options.stockSymbols.count < StockSymbols.limit {
        TouchField(prompt: "AAPL, ^GSPC, BTC-USD", text: $draft, button: tr("추가", "Add"), submit: add)
        TouchNote(tr("Mac 키보드로 Yahoo Finance 종목 코드를 입력해요.", "Type Yahoo Finance symbols on the Mac's keyboard."))
      }
    }
  }

  private func add() {
    let symbols = StockSymbols.clean(options.stockSymbols + StockSymbols.parse(draft))
    draft = ""
    guard symbols != options.stockSymbols else { return }
    options.stockSymbols = symbols
    service.check(symbols)
  }
}

// MARK: - Calendar

private struct CalendarSettings: View {
  @Binding var options: WidgetOptions
  @ObservedObject private var model = CalendarAccounts.shared

  var body: some View {
    TouchGroup(title: tr("캘린더", "Calendars")) {
      if model.access == .allowed {
        ForEach(model.sources) { source in
          TouchToggle(title: source.title, dot: Color(source.color), isOn: shown(source.id))
        }
      } else {
        TouchButton(title: model.access == .denied ? tr("시스템 설정 열기", "Open System Settings") : tr("캘린더 접근 허용하기…", "Allow calendar access…"),
                    symbol: "calendar") { model.requestAccess() }
      }
    }
    .onAppear { model.loadSources() }
  }

  private func shown(_ id: String) -> Binding<Bool> {
    Binding {
      !options.hiddenCalendars.contains(id)
    } set: { show in
      options.hiddenCalendars.removeAll { $0 == id }
      if !show { options.hiddenCalendars.append(id) }
    }
  }
}

// MARK: - Web page

private struct WebSettings: View {
  let slotID: UUID
  @Binding var options: WidgetOptions
  @State private var draft = ""

  var body: some View {
    let usable = WebWidgetModel.url(from: options.webURL) != nil
    let zoom = options.webZoom
    TouchGroup(title: tr("웹페이지", "Web page")) {
      TouchField(prompt: "https://…", text: $draft, button: tr("적용", "Apply"), submit: apply)
      if !draft.isEmpty, WebWidgetModel.url(from: draft) == nil {
        TouchNote(tr("주소 형식이 올바르지 않아요", "That doesn't look like a web address"), tint: Theme.warning)
      }
      TouchNote(tr("Mac 키보드로 입력해요.", "Type on the Mac's keyboard."))
      TouchStepper(title: tr("확대", "Zoom"), value: "\(Int((zoom * 100).rounded()))%",
                   less: zoom > 0.501 ? { setZoom(zoom - 0.05) } : nil,
                   more: zoom < 1.499 ? { setZoom(zoom + 0.05) } : nil)
      TouchButton(title: tr("새로고침", "Reload"), symbol: "arrow.clockwise") { WebWidgetModel.of(slotID).reload() }
        .disabled(!usable)
      TouchButton(title: tr("Mac에서 로그인", "Sign in on the Mac"), symbol: "macwindow") {
        WidgetFlip.releaseKeyboard()
        WebLoginWindow.show(options.webURL, for: slotID)
      }
      .disabled(!usable)
    }
    .onAppear { draft = options.webURL }
  }

  private func setZoom(_ value: Double) {
    options.webZoom = min(max((value * 20).rounded() / 20, 0.5), 1.5)
  }

  private func apply() {
    let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.isEmpty || WebWidgetModel.url(from: trimmed) != nil else { return }
    draft = trimmed
    options.webURL = trimmed
  }
}

// MARK: - Photo and video

private struct MediaSettings: View {
  let slotID: UUID
  @ObservedObject private var store = SettingsStore.shared
  @State private var choosingAlbum = false
  @State private var catalog: PhotosLibrary.Catalog?
  @State private var denied = false

  var body: some View {
    let key = slotID.uuidString
    let item = store.settings.mediaItems[key]
    let album = store.settings.photoAlbums[key]
    TouchGroup(title: tr("사진·영상", "Photo & video")) {
      TouchRow {
        Image(systemName: album == nil ? "photo" : "photo.stack").foregroundStyle(Theme.textSecondary)
        Text(album?.title ?? item?.originalName ?? tr("파일 없음", "No file")).lineLimit(1).truncationMode(.middle)
      }
      TouchButton(title: tr("Mac에서 파일 선택…", "Choose a file on the Mac…"), symbol: "macwindow") { MediaLibrary.choose(for: slotID) }
      TouchButton(title: choosingAlbum ? tr("취소", "Cancel") : tr("사진 앨범 선택", "Choose a Photos album"), symbol: choosingAlbum ? "xmark" : "photo.stack") {
        choosingAlbum.toggle()
        if choosingAlbum { loadAlbums() }
      }
      if choosingAlbum { albums(current: album?.collectionID) }
      if item != nil || album != nil {
        TouchChoice(title: tr("맞춤", "Fit"), options: [(tr("채우기", "Fill"), true), (tr("맞추기", "Fit"), false)],
                    selection: album?.fill ?? item?.fill ?? true) { fill in
          store.settings.photoAlbums[key]?.fill = fill
          store.settings.mediaItems[key]?.fill = fill
        }
      }
      if let album {
        TouchChoice(title: tr("사진 전환", "Change every"), options: PhotoAlbumItem.intervals.map { (MediaSection.intervalTitle($0), $0) },
                    selection: album.interval) { store.settings.photoAlbums[key]?.interval = $0 }
        TouchToggle(title: tr("무작위 순서", "Shuffle"), isOn: Binding(
          get: { store.settings.photoAlbums[key]?.shuffle ?? false },
          set: { store.settings.photoAlbums[key]?.shuffle = $0 }))
      }
    }
  }

  @ViewBuilder
  private func albums(current: String?) -> some View {
    if denied {
      TouchButton(title: tr("시스템 설정 열기", "Open System Settings"), symbol: "gearshape") { Permissions.openPhotosSettings() }
      TouchNote(tr("EdgeCompanion이 사진을 볼 수 없어요. 시스템 설정에서 허용해 주세요.", "EdgeCompanion isn't allowed to see your photos. Allow it in System Settings."))
    } else if let catalog {
      ForEach(Self.flattened(catalog), id: \.node.id) { entry in
        Button {
          MediaLibrary.assign(albumID: entry.node.id, title: entry.node.title, to: slotID)
          choosingAlbum = false
        } label: {
          TouchRow {
            Image(systemName: entry.node.symbol).foregroundStyle(Theme.textSecondary).frame(width: 26)
            Text(entry.node.title).lineLimit(1)
            Spacer(minLength: 8)
            if entry.node.id == current { Image(systemName: "checkmark").foregroundStyle(Theme.cpu) }
            Text("\(entry.node.count)").font(Theme.number(16)).foregroundStyle(Theme.textSecondary)
          }
          .padding(.leading, CGFloat(entry.depth) * 24)
          .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
      }
      if catalog.isEmpty { TouchNote(tr("사진 보관함이 비어 있어요", "The photo library is empty")) }
    } else {
      ProgressView().frame(maxWidth: .infinity, minHeight: TouchMetrics.row)
    }
  }

  private static func flattened(_ catalog: PhotosLibrary.Catalog) -> [(node: PhotosLibrary.Node, depth: Int)] {
    func walk(_ nodes: [PhotosLibrary.Node], _ depth: Int) -> [(node: PhotosLibrary.Node, depth: Int)] {
      nodes.flatMap { [($0, depth)] + walk($0.children ?? [], depth + 1) }
    }
    return walk(catalog.library + catalog.albums + catalog.shared, 0)
  }

  private func loadAlbums() {
    PhotosLibrary.requestAccess { granted in
      denied = !granted
      guard granted else { return }
      DispatchQueue.global(qos: .userInitiated).async {
        let loaded = PhotosLibrary.catalog()
        DispatchQueue.main.async { catalog = loaded }
      }
    }
  }
}

// MARK: - Terminal

private struct TerminalSettings: View {
  @Binding var options: WidgetOptions

  var body: some View {
    let size = options.terminalFontSize
    TouchGroup(title: tr("터미널", "Terminal")) {
      TouchStepper(title: tr("글자 크기", "Font size"), value: "\(Int(size)) pt",
                   less: size > 10 ? { options.terminalFontSize = size - 1 } : nil,
                   more: size < 22 ? { options.terminalFontSize = size + 1 } : nil)
      TouchToggle(title: tr("tmux 세션으로 실행", "Run inside tmux"), isOn: $options.terminalUseTmux)
      TouchNote(TerminalSession.findTmux() == nil
        ? tr("tmux가 설치돼 있지 않아서 일반 셸로 실행돼요.", "tmux isn't installed, so a plain shell runs.")
        : tr("앱을 다시 켜도 작업이 유지돼요. 다음에 터미널이 시작될 때 적용돼요.", "Work survives app restarts. Applies the next time the terminal starts."))
    }
  }
}

// MARK: - Launcher

private struct LauncherSettings: View {
  @Binding var options: WidgetOptions

  var body: some View {
    TouchGroup(title: tr("런처", "Launcher")) {
      ForEach(options.launcherItems) { item in
        RemovableRow(title: item.title, detail: item.target) { options.launcherItems.removeAll { $0.id == item.id } }
      }
      TouchButton(title: tr("Mac에서 앱 추가…", "Add apps on the Mac…"), symbol: "plus") {
        let picked = Launcher.pickApps()
        options.launcherItems += picked
      }
    }
  }
}

// MARK: - Linked services

private struct UsageSettings: View {
  @State private var claudeConnected = ClaudeStatusLine.isConnected
  @State private var message: String?

  var body: some View {
    TouchGroup(title: tr("사용량", "Usage limits")) {
      TouchRow {
        Text("Claude Code")
        Spacer(minLength: 8)
        TouchChip(title: claudeConnected ? tr("연결 해제", "Disconnect") : tr("연결", "Connect"), selected: !claudeConnected) {
          message = ClaudeStatusLine.toggle()
          claudeConnected = ClaudeStatusLine.isConnected
        }
      }
      if let message { TouchNote(message, tint: Theme.warning) }
      TouchNote(claudeConnected
        ? tr("응답할 때마다 상태줄이 사용량을 전해 줘요.", "The status line reports usage after each reply.")
        : tr("Claude Code 상태줄에 이 앱을 연결해요 (~/.claude/settings.json을 백업한 뒤 다시 저장해요).", "Adds this app as Claude Code's status line (~/.claude/settings.json is backed up, then rewritten)."))
      TouchRow {
        Text("Codex")
        Spacer(minLength: 8)
        Text(CodexUsage.findBinary() == nil ? tr("마지막 세션 기록", "Last session log") : tr("실시간 조회", "Live")).foregroundStyle(Theme.textSecondary)
      }
    }
  }
}

private struct DiscordSettings: View {
  let slotID: UUID
  @ObservedObject private var discord = DiscordController.shared

  var body: some View {
    TouchGroup(title: "Discord") {
      TouchRow {
        Text(tr("상태", "Status"))
        Spacer(minLength: 8)
        Text(discord.linked ? tr("연결됨", "Linked") : tr("기본 모드 (연결 안 됨)", "Basic (not linked)")).foregroundStyle(Theme.textSecondary)
      }
      if discord.linked {
        TouchButton(title: tr("연결 해제", "Unlink"), symbol: "link") { discord.unlink() }
      } else {
        TouchNote(tr("연결하려면 브라우저에서 키를 복사해 와야 해서 Mac에서 설정해요.", "Linking needs keys copied from a browser, so it is set up on the Mac."))
        OpenSettingsButton(slotID: slotID)
      }
    }
  }
}

private struct SpotifySettings: View {
  let slotID: UUID
  @ObservedObject private var store = SettingsStore.shared
  @ObservedObject private var web = SpotifyWebAPI.shared

  var body: some View {
    TouchGroup(title: "Spotify") {
      TouchRow {
        Text(tr("상태", "Status"))
        Spacer(minLength: 8)
        Text(status).foregroundStyle(Theme.textSecondary).lineLimit(2)
      }
      switch web.connection {
      case .connected:
        TouchButton(title: tr("연결 해제", "Disconnect"), symbol: "link") { web.disconnect() }
      case .waitingForBrowser:
        TouchButton(title: tr("취소", "Cancel"), symbol: "xmark") { web.cancelConnect() }
      case .off, .failed:
        if store.settings.spotifyClientID.isEmpty {
          TouchNote(tr("연결하려면 Spotify 앱의 Client ID가 필요해서 Mac에서 설정해요.", "Connecting needs your Spotify app's Client ID, so it is set up on the Mac."))
          OpenSettingsButton(slotID: slotID)
        } else {
          TouchButton(title: tr("Spotify 연결", "Connect Spotify"), symbol: "link") { web.connect() }
        }
      }
    }
  }

  private var status: String {
    switch web.connection {
    case .off: return tr("기본 모드 (연결 안 됨)", "Basic (not connected)")
    case .waitingForBrowser: return tr("브라우저에서 동의를 기다리는 중", "Waiting for you to agree in the browser")
    case let .connected(user): return user.isEmpty ? tr("연결됨", "Connected") : tr("연결됨 · \(user)", "Connected · \(user)")
    case let .failed(message): return tr("연결 실패: \(message)", "Failed: \(message)")
    }
  }
}
