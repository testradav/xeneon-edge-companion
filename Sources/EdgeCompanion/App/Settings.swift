import Combine
import EdgeCore
import Foundation

/// Settings that belong to one physical panel, keyed by its real serial number.
struct EdgeProfile: Codable, Equatable {
  var whiteBalance: WhiteBalance = .tunedD65
  /// Gains read from the panel the first time we saw it, so "restore" can put them back.
  var originalWhiteBalance: WhiteBalance?
  var originalColorPreset: UInt16?
  var applyColorOnConnect = true
  var touchCalibration: TouchCalibration = .identity
}

enum WidgetKind: String, Codable, CaseIterable, Identifiable {
  /// `network` also pages to disk activity; `system` pages to top processes.
  case clock, cpu, gpu, memory, network, sensors, battery, launcher, system, aiUsage, timer, volume
  /// Keep-awake durations and a sleep button.
  case sleep
  /// Current weather and forecast for a chosen place.
  case weather
  /// Discord voice: on a call or not, and with a linked app, who is in it.
  case discord
  /// Spotify's current track with artwork and playback controls.
  case spotify
  /// Stock, index, currency and crypto prices (symbols in `WidgetOptions.stockSymbols`).
  case stocks
  /// Indoor temperature read through a user-selected Apple Home shortcut.
  case homeTemperature
  /// The house's SmartThings devices to switch, lock and adjust, and its scenes.
  case smartThings
  /// The signed-in X account's home timeline (options in `WidgetOptions.xFeed`).
  case xFeed
  /// Upcoming events and a month from the Mac's Calendar accounts.
  case calendar
  /// A full-height terminal, at least two columns wide.
  case terminal
  /// A web page (address in `WidgetOptions.webURL`).
  case web
  /// A photo, GIF or video on loop (file in `AppSettings.mediaItems`), or a Photos album as a
  /// slideshow (`AppSettings.photoAlbums`).
  case media
  /// The whole machine in one widget.
  case monitor
  /// Every temperature zone, chip clocks, energy use, and what the battery reports.
  case temperatures, chipClocks, energy, batteryDetail
  /// Memory pressure and swap, volumes and SSD health, ping and link, busiest apps, a list of checks.
  case memoryPressure, storage, networkQuality, activity, diagnostics
  /// An empty cell for spacing.
  case spacer
  var id: String { rawValue }

  /// Temporarily unavailable while shortcut execution causes system renderer load.
  var isAvailable: Bool { self != .homeTemperature }

  /// Whether the kind reads `WidgetOptions`. Accounts (AI usage, Discord, Spotify) belong to the
  /// whole app, and media widgets keep their files in `AppSettings`.
  var usesOptions: Bool {
    switch self {
    case .clock, .weather, .stocks, .calendar, .web, .terminal, .launcher: return true
    case .monitor, .temperatures, .chipClocks, .energy, .memoryPressure, .storage, .networkQuality, .activity, .batteryDetail, .diagnostics: return true
    case .smartThings: return true
    case .xFeed: return true
    default: return false
    }
  }

  /// Smallest footprint the widget works at.
  var minimumSize: WidgetSize {
    if self == .smartThings { return .wide }
    return self == .terminal ? .large : .small
  }

  /// Footprint when added from the layout editor; the Spotify player reads best side by side.
  var initialSize: WidgetSize {
    switch self {
    case .terminal: return WidgetSize(columns: 4, rows: 2)
    case .weather: return .wide
    case .spotify: return .wide
    case .calendar: return .wide
    case .monitor: return WidgetSize(columns: 4, rows: 2)
    case .smartThings: return WidgetSize(columns: 8, rows: 2)
    case .xFeed: return .large
    case .temperatures, .chipClocks, .energy, .memoryPressure, .storage, .networkQuality, .activity, .batteryDetail, .diagnostics: return .wide
    default: return .small
    }
  }

  /// Kinds from earlier versions, folded into the current ones (nil: dropped).
  static func migrating(_ raw: String) -> WidgetKind? {
    if let kind = WidgetKind(rawValue: raw) { return kind.isAvailable ? kind : nil }
    switch raw {
    case "disk": return .network
    case "processes": return .system
    case "claudeUsage", "codexUsage": return .aiUsage
    default: return nil   // bluetooth: shown in the power widget now
    }
  }
}

/// The settings of one placed widget. Any kind can be placed several times, each with its own; a
/// kind reads only the fields it needs.
struct WidgetOptions: Codable, Equatable {
  /// The clock's face and what it shows beside the time.
  var clock = ClockOptions()
  /// Place shown by a weather widget, or by a clock with weather or sunrise, picked from a search.
  var weatherPlace: WeatherPlace?
  var weatherUnit: WeatherUnit = .system
  /// Whether a weather widget stands on the sky as it is at the place, instead of the theme's card.
  var weatherSky = true
  /// Yahoo Finance symbols, in order.
  var stockSymbols = ["^GSPC", "^IXIC", "AAPL", "MSFT", "NVDA"]
  /// Calendars left out, by EventKit identifier.
  var hiddenCalendars: [String] = []
  /// Page shown by a web widget; a bare host gets https://.
  var webURL = ""
  var webZoom = 1.0
  var terminalFontSize = 14.0
  var terminalUseTmux = true
  /// The terminal's own tmux session, see `TmuxSessionName`.
  var terminalSession = TmuxSessionName.first
  var launcherItems = Self.defaultLauncherItems
  /// The limits of a monitor and what it does when one is crossed.
  var alarms = AlarmSettings()
  /// What the network quality widget pings; nothing until the user picks something.
  var pingTarget = PingTarget.off
  var activitySort = ActivitySort.cpu
  /// The SmartThings location a widget shows ("" for all), the devices it leaves out, and whether it lists scenes.
  var smartThingsLocation = ""
  var smartThingsHidden: [String] = []
  var smartThingsScenes = true
  /// What an X feed widget leaves out, whether it loads images, and how often it reads.
  var xFeed = XFeedOptions()

  private static let defaultLauncherItems = [
    LauncherItem(title: "Finder", target: "com.apple.finder"),
    LauncherItem(title: "Safari", target: "com.apple.Safari"),
    LauncherItem(title: "Activity Monitor", target: "com.apple.ActivityMonitor"),
    LauncherItem(title: "System Settings", target: "com.apple.systempreferences"),
  ]

  init() {}

  // Decode leniently so adding a field never wipes existing settings. The names match the fields
  // `AppSettings` had when all widgets of a kind shared them, so those can be read the same way.
  init(from decoder: Decoder) throws {
    self.init()
    let c = try decoder.container(keyedBy: CodingKeys.self)
    func v<T: Decodable>(_ key: CodingKeys, _ current: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? current }
    clock = v(.clock, clock)
    weatherPlace = v(.weatherPlace, weatherPlace)
    weatherUnit = v(.weatherUnit, weatherUnit)
    weatherSky = v(.weatherSky, weatherSky)
    stockSymbols = StockSymbols.clean(v(.stockSymbols, stockSymbols))
    hiddenCalendars = v(.hiddenCalendars, hiddenCalendars)
    webURL = v(.webURL, webURL)
    webZoom = v(.webZoom, webZoom)
    terminalFontSize = v(.terminalFontSize, terminalFontSize)
    terminalUseTmux = v(.terminalUseTmux, terminalUseTmux)
    terminalSession = v(.terminalSession, terminalSession)
    launcherItems = v(.launcherItems, launcherItems)
    alarms = v(.alarms, alarms)
    pingTarget = v(.pingTarget, pingTarget)
    activitySort = v(.activitySort, activitySort)
    smartThingsLocation = v(.smartThingsLocation, smartThingsLocation)
    smartThingsHidden = v(.smartThingsHidden, smartThingsHidden)
    smartThingsScenes = v(.smartThingsScenes, smartThingsScenes)
    xFeed = v(.xFeed, xFeed)
  }
}

/// One widget on a dashboard page.
struct WidgetSlot: Codable, Equatable, Identifiable {
  var id = UUID()
  var kind: WidgetKind
  var size: WidgetSize = .small
  /// Where the user put the widget; nil until something on its page is changed, see `DashboardPage.placements`.
  var spot: GridSpot?
  var options = WidgetOptions()
  /// How opaque the user made this widget's card, 0 to 1; nil leaves it like the others.
  var cardOpacity: Double?

  init(id: UUID = UUID(), kind: WidgetKind, size: WidgetSize = .small) {
    self.id = id
    self.kind = kind
    self.size = size
  }

  private enum CodingKeys: String, CodingKey { case id, kind, size, spot, options, cardOpacity }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    let raw = try c.decode(String.self, forKey: .kind)
    guard let kind = WidgetKind.migrating(raw) else {
      throw DecodingError.dataCorruptedError(forKey: .kind, in: c, debugDescription: "retired widget \(raw)")
    }
    self.kind = kind
    id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
    size = (try? c.decodeIfPresent(WidgetSize.self, forKey: .size)) ?? .small
    spot = try? c.decodeIfPresent(GridSpot.self, forKey: .spot)
    options = (try? c.decodeIfPresent(WidgetOptions.self, forKey: .options)) ?? WidgetOptions()
    cardOpacity = (try? c.decodeIfPresent(Double.self, forKey: .cardOpacity)).map { min(max($0, 0), 1) }
  }

  func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(id, forKey: .id)
    try c.encode(kind, forKey: .kind)
    try c.encode(size, forKey: .size)
    try c.encodeIfPresent(spot, forKey: .spot)
    if kind.usesOptions { try c.encode(options, forKey: .options) }
    try c.encodeIfPresent(cardOpacity, forKey: .cardOpacity)
  }
}

/// A swipeable dashboard page; its widgets sit anywhere on an 8 × 2 grid.
struct DashboardPage: Codable, Equatable, Identifiable {
  var id = UUID()
  var slots: [WidgetSlot]

  init(id: UUID = UUID(), slots: [WidgetSlot]) {
    self.id = id
    self.slots = slots
  }

  /// Where the widgets are. Ones without a spot, as saved by earlier versions, follow one another in order.
  var placements: [GridLayout.Placement] {
    GridLayout.place(slots.map(\.size), at: slots.map(\.spot)) ?? []
  }

  /// Takes over a new arrangement of the page's widgets.
  mutating func arrange(_ placements: [GridLayout.Placement]) {
    for p in placements where slots.indices.contains(p.index) {
      slots[p.index].size = p.size
      slots[p.index].spot = p.spot
    }
  }

  /// Puts a widget at the first free spot, or where it disturbs the others least.
  mutating func add(_ slot: WidgetSlot) {
    let placed = GridLayout.adding(slot.size, index: slots.count, to: placements)
    slots.append(slot)
    arrange(placed ?? [])
  }

  /// Takes a widget off; the others stay where they are.
  mutating func remove(at index: Int) -> WidgetSlot {
    arrange(placements)
    var slot = slots.remove(at: index)
    slot.spot = nil
    return slot
  }

  /// Whether the page has room for another widget, or for a new size of one, if need be by moving others.
  func hasRoom(for size: WidgetSize, replacing id: UUID? = nil) -> Bool {
    GridLayout.pack(slots.filter { $0.id != id }.map(\.size) + [size]) != nil
  }

  /// Whether a widget of this page works at `size` and has the room for it.
  func canResize(_ slot: WidgetSlot, to size: WidgetSize) -> Bool {
    let minimum = slot.kind.minimumSize
    return size != slot.size && size.columns >= minimum.columns && size.rows >= minimum.rows && hasRoom(for: size, replacing: slot.id)
  }

  /// The page itself, followed by extra pages for widgets that don't fit on it.
  func splitToFit() -> [DashboardPage] {
    let runs = GridLayout.paginate(slots.map(\.size))
    guard runs.count > 1 else { return [self] }
    return runs.enumerated().map { i, run in
      DashboardPage(id: i == 0 ? id : UUID(), slots: Array(slots[run]))
    }
  }

  private enum CodingKeys: String, CodingKey { case id, slots }
  private struct LenientSlot: Decodable {
    let slot: WidgetSlot?
    init(from decoder: Decoder) throws { slot = try? WidgetSlot(from: decoder) }
  }

  /// Skips retired widget kinds instead of failing the whole layout.
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
    slots = ((try? c.decode([LenientSlot].self, forKey: .slots)) ?? []).compactMap(\.slot)
  }

  static let defaultPages: [DashboardPage] = [
    DashboardPage(slots: [
      WidgetSlot(kind: .clock, size: WidgetSize(columns: 4, rows: 2)),
      WidgetSlot(kind: .network), WidgetSlot(kind: .cpu),
      WidgetSlot(kind: .sensors), WidgetSlot(kind: .gpu),
      WidgetSlot(kind: .battery), WidgetSlot(kind: .memory),
      WidgetSlot(kind: .system), WidgetSlot(kind: .aiUsage),
    ]),
    DashboardPage(slots: [
      WidgetSlot(kind: .launcher, size: WidgetSize(columns: 8, rows: 2)),
    ]),
  ]
}

struct LauncherItem: Codable, Equatable, Identifiable {
  var id = UUID()
  var title: String
  /// Bundle identifier, absolute app path, URL ("https://…"), or "shell:<command>".
  var target: String
}

/// The file shown by one media widget.
struct MediaItem: Codable, Equatable {
  /// Name of the copy in `MediaLibrary.folder`.
  var file: String
  /// Name of the file the user picked, for display.
  var originalName: String
  /// Fill the card (cropping) rather than fit inside it.
  var fill = true
}

/// The Photos album or folder shown by one media widget.
struct PhotoAlbumItem: Codable, Equatable {
  /// PhotoKit's local identifier of the album or folder.
  var collectionID: String
  /// Its name when picked, for display.
  var title: String
  /// Seconds each photo stays on screen.
  var interval = 15.0
  var shuffle = false
  /// Fill the card (cropping) rather than fit inside it.
  var fill = true

  static let intervals: [Double] = [5, 10, 15, 30, 60, 300, 900, 3600]
}

struct AppSettings: Codable, Equatable {
  var language: AppLanguage = .system

  // Touch
  var touchEnabled = true
  var longPressRightClick = true
  var horizontalMoveDrags = false
  var scrollSpeed = 1.0
  var momentumScrolling = true
  var restoreCursorAfterTouch = true
  /// Short sounds as a finger lands on the Edge, its page turns and a widget turns over.
  var touchChirp = TouchChirp()

  // Edge as a dedicated surface
  var dashboardEnabled = true
  var mouseFenceEnabled = true
  /// Entering the Edge with Option held lets the pointer roam it until it leaves.
  var fenceBypassWithOption = true
  /// Keep the Dock off the Edge.
  var dockLockEnabled = true
  var evictWindows = true
  var ensureNativeResolution = true
  /// Turn the picture when the Edge's own sensor says it was turned, as System Settings would.
  var autoRotate = true

  // Dashboard
  var theme: DashboardTheme.ID = .midnight
  /// How opaque the user made the cards of each theme, by its ID; one that isn't here keeps its own.
  var cardOpacities: [String: Double] = [:]
  /// Off shows every theme's still image.
  var liveBackgrounds = true
  /// Shows the sky over `activeSkyPlace` in place of the theme's background.
  var skyBackground = false
  /// Nil follows the widgets, see `widgetPlace`.
  var skyPlace: WeatherPlace?
  /// The widgets, each with its own settings in `WidgetSlot.options`.
  var pages: [DashboardPage] = DashboardPage.defaultPages
  /// A shortcut returning a temperature, and an optional room label.
  var homeTemperatureAutoRefresh = true
  var homeTemperatureShortcut = ""
  var homeTemperatureLabel = ""
  /// The user's own Discord application for the RPC link; its secret is in the keychain.
  var discordClientID = ""
  /// The user's own Spotify app for the optional Web API link (PKCE, no secret); tokens are in the keychain.
  var spotifyClientID = ""
  /// The user's own SmartThings API app (OAuth-In) and the address it sends the browser back to; its
  /// secret and tokens are in the keychain.
  var smartThingsClientID = ""
  var smartThingsRedirectURI = SmartThingsOAuth.defaultRedirectURI
  /// The user's own X app (OAuth 2.0 Native App, PKCE, no secret); tokens are in the keychain.
  var xClientID = ""
  /// Show each Mac notification banner across the dashboard for a moment.
  var notificationsEnabled = false
  /// Media widget files by slot id (uuidString).
  var mediaItems: [String: MediaItem] = [:]
  /// Media widgets showing a Photos album instead of a file, by slot id (uuidString).
  var photoAlbums: [String: PhotoAlbumItem] = [:]

  var profiles: [String: EdgeProfile] = [:]

  init() {}

  // Decode leniently so adding a field never wipes existing settings.
  init(from decoder: Decoder) throws {
    self.init()
    let c = try decoder.container(keyedBy: CodingKeys.self)
    func v<T: Decodable>(_ key: CodingKeys, _ current: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? current }
    language = v(.language, language)
    touchEnabled = v(.touchEnabled, touchEnabled)
    longPressRightClick = v(.longPressRightClick, longPressRightClick)
    horizontalMoveDrags = v(.horizontalMoveDrags, horizontalMoveDrags)
    scrollSpeed = v(.scrollSpeed, scrollSpeed)
    momentumScrolling = v(.momentumScrolling, momentumScrolling)
    restoreCursorAfterTouch = v(.restoreCursorAfterTouch, restoreCursorAfterTouch)
    touchChirp = v(.touchChirp, touchChirp)
    dashboardEnabled = v(.dashboardEnabled, dashboardEnabled)
    mouseFenceEnabled = v(.mouseFenceEnabled, mouseFenceEnabled)
    fenceBypassWithOption = v(.fenceBypassWithOption, fenceBypassWithOption)
    dockLockEnabled = v(.dockLockEnabled, dockLockEnabled)
    evictWindows = v(.evictWindows, evictWindows)
    ensureNativeResolution = v(.ensureNativeResolution, ensureNativeResolution)
    autoRotate = v(.autoRotate, autoRotate)
    theme = v(.theme, theme)
    cardOpacities = v(.cardOpacities, cardOpacities).mapValues { min(max($0, 0), 1) }
    liveBackgrounds = v(.liveBackgrounds, liveBackgrounds)
    skyBackground = v(.skyBackground, skyBackground)
    skyPlace = v(.skyPlace, skyPlace)
    pages = v(.pages, pages)
    // Every version that kept one set of settings per kind saved the launcher's items here.
    let sharedOptions = (try? decoder.container(keyedBy: LegacyKeys.self).contains(.launcherItems)) ?? false
    if sharedOptions {
      // Most kinds could be placed only once then, and retired kinds can map onto a widget that
      // already exists (e.g. processes → system): keep the first occurrence across all pages.
      var seen = Set<WidgetKind>()
      for i in pages.indices {
        pages[i].slots.removeAll { $0.kind != .spacer && $0.kind != .media && !seen.insert($0.kind).inserted }
      }
    }
    pages.removeAll(where: \.slots.isEmpty)
    if pages.isEmpty { pages = DashboardPage.defaultPages }
    // Settings from before pages existed: keep the user's widgets on page 1 in column order.
    if (try? c.decodeIfPresent([DashboardPage].self, forKey: .pages)) == nil,
       let legacy = try? decoder.container(keyedBy: LegacyKeys.self).decodeIfPresent([String].self, forKey: .widgets) {
      pages = Self.migratedPages(from: legacy)
    }
    // The terminal used to take one column with a width in points; give it the nearest whole columns.
    let terminalWidth = (try? decoder.container(keyedBy: LegacyKeys.self).decodeIfPresent(Double.self, forKey: .terminalWidth)) ?? 1120
    pages = pages.flatMap { page in
      var p = page
      for i in p.slots.indices where p.slots[i].kind == .terminal {
        let columns = p.slots[i].size.columns
        p.slots[i].size = WidgetSize(columns: columns > 1 ? columns : Self.terminalColumns(forWidth: terminalWidth), rows: 2)
      }
      // Pages used to grow past eight columns.
      return p.splitToFit()
    }
    if sharedOptions, let options = try? WidgetOptions(from: decoder) {
      for p in pages.indices {
        for s in pages[p].slots.indices where pages[p].slots[s].kind.usesOptions { pages[p].slots[s].options = options }
      }
    }
    homeTemperatureAutoRefresh = v(.homeTemperatureAutoRefresh, homeTemperatureAutoRefresh)
    homeTemperatureShortcut = v(.homeTemperatureShortcut, homeTemperatureShortcut)
    homeTemperatureLabel = v(.homeTemperatureLabel, homeTemperatureLabel)
    discordClientID = v(.discordClientID, discordClientID)
    spotifyClientID = v(.spotifyClientID, spotifyClientID)
    smartThingsClientID = v(.smartThingsClientID, smartThingsClientID)
    smartThingsRedirectURI = v(.smartThingsRedirectURI, smartThingsRedirectURI)
    xClientID = v(.xClientID, xClientID)
    notificationsEnabled = v(.notificationsEnabled, notificationsEnabled)
    mediaItems = v(.mediaItems, mediaItems)
    photoAlbums = v(.photoAlbums, photoAlbums)
    profiles = v(.profiles, profiles)
  }
}

extension AppSettings {
  private enum LegacyKeys: String, CodingKey { case widgets, terminalWidth, launcherItems }

  /// Whole columns nearest to a terminal width in points on the Edge's 2560 pt wide panel.
  private static func terminalColumns(forWidth width: Double) -> Int {
    let cell = GridLayout.Cells(in: CGSize(width: 2560 - Theme.padding * 2, height: 0), gap: Theme.gap).width
    return max(WidgetKind.terminal.minimumSize.columns, Int(((width + Theme.gap) / (cell + Theme.gap)).rounded()))
  }

  /// Settings from before pages: start from the default layout, keeping only the widget kinds the
  /// user had (mapped onto today's kinds) plus anything new.
  static func migratedPages(from legacy: [String]) -> [DashboardPage] {
    let had = Set(legacy.compactMap(WidgetKind.migrating))
    let keep: Set<WidgetKind> = [.aiUsage]
    return DashboardPage.defaultPages.map { page in
      DashboardPage(slots: page.slots.filter { had.contains($0.kind) || keep.contains($0.kind) })
    }.filter { !$0.slots.isEmpty }
  }
}

/// Changes to one placed widget, made from the layout editor and from the widget's own settings side.
extension AppSettings {
  private func location(of id: UUID) -> (page: Int, slot: Int)? {
    for (p, page) in pages.enumerated() {
      if let s = page.slots.firstIndex(where: { $0.id == id }) { return (p, s) }
    }
    return nil
  }

  func widget(_ id: UUID) -> WidgetSlot? {
    location(of: id).map { pages[$0.page].slots[$0.slot] }
  }

  /// The settings of one placed widget. Writing to a widget that is gone does nothing.
  subscript(widget id: UUID) -> WidgetOptions {
    get { widget(id)?.options ?? WidgetOptions() }
    set {
      guard let at = location(of: id) else { return }
      pages[at.page].slots[at.slot].options = newValue
    }
  }

  /// How opaque the user made the current theme's cards, 0 to 1; nil leaves it to the theme.
  var themeOpacity: Double? { cardOpacities[theme.rawValue] }

  /// The place of the first weather widget, or else of the first clock that has one.
  var widgetPlace: WeatherPlace? {
    let slots = pages.flatMap(\.slots)
    return slots.first { $0.kind == .weather && $0.options.weatherPlace != nil }?.options.weatherPlace
      ?? slots.first { $0.kind == .clock && $0.options.clock.needsPlace && $0.options.weatherPlace != nil }?.options.weatherPlace
  }

  /// The place whose sky is behind the dashboard; nil for the theme's own background.
  var activeSkyPlace: WeatherPlace? { skyBackground ? skyPlace ?? widgetPlace : nil }

  /// The theme as the dashboard shows it.
  var dashboardTheme: DashboardTheme {
    let theme = DashboardTheme.theme(theme)
    return activeSkyPlace == nil ? theme : theme.overSky
  }

  /// How opaque a widget's card is on the dashboard.
  func cardOpacity(of slot: WidgetSlot) -> Double {
    slot.cardOpacity ?? themeOpacity ?? (slot.kind == .terminal ? 1 : dashboardTheme.cardOpacity)
  }

  /// `WidgetSlot.cardOpacity` of one placed widget. Writing to a widget that is gone does nothing.
  subscript(opacityOf id: UUID) -> Double? {
    get { widget(id)?.cardOpacity }
    set {
      guard let at = location(of: id) else { return }
      pages[at.page].slots[at.slot].cardOpacity = newValue
    }
  }

  /// Adds a widget with settings of its own, starting from the defaults.
  mutating func addWidget(_ kind: WidgetKind, size: WidgetSize, toPage page: Int) -> UUID {
    var slot = WidgetSlot(kind: kind, size: size)
    if kind == .terminal {
      slot.options.terminalSession = TmuxSessionName.unused(by: pages.flatMap(\.slots).filter { $0.kind == .terminal }.map(\.options.terminalSession))
    }
    pages[page].add(slot)
    return slot.id
  }

  /// Adds one widget of each kind at its usual size, see `GridLayout.spread`; new pages go last.
  /// Returns the first widget.
  mutating func addWidgets(_ kinds: [WidgetKind], toPage page: Int) -> UUID? {
    let spread = GridLayout.spread(kinds.map(\.initialSize), onto: pages[page].slots.map(\.size))
    var ids = kinds[spread.here].map { addWidget($0, size: $0.initialSize, toPage: page) }
    for run in spread.newPages {
      pages.append(DashboardPage(slots: []))
      ids += kinds[run].map { addWidget($0, size: $0.initialSize, toPage: pages.count - 1) }
    }
    return ids.first
  }

  mutating func resizeWidget(_ id: UUID, to size: WidgetSize) {
    guard let at = location(of: id), let placed = GridLayout.resizing(at.slot, of: pages[at.page].placements, to: size) else { return }
    pages[at.page].arrange(placed)
  }

  mutating func removeWidget(_ id: UUID) {
    guard let at = location(of: id) else { return }
    _ = pages[at.page].remove(at: at.slot)
  }

  /// Moves the widget as close as possible to a place on its page, see `GridLayout.moving`.
  mutating func moveWidget(_ id: UUID, toColumn column: Double, row: Double) {
    guard let at = location(of: id) else { return }
    pages[at.page].arrange(GridLayout.moving(at.slot, of: pages[at.page].placements, toColumn: column, row: row))
  }

  /// The page after moving the widget one step in a direction; nil when it can't go further.
  private func stepped(_ id: UUID, columns: Int, rows: Int) -> (page: Int, placements: [GridLayout.Placement])? {
    guard let at = location(of: id) else { return nil }
    return GridLayout.stepping(at.slot, of: pages[at.page].placements, columns: columns, rows: rows).map { (at.page, $0) }
  }

  func canStepWidget(_ id: UUID, columns: Int, rows: Int) -> Bool { stepped(id, columns: columns, rows: rows) != nil }

  mutating func stepWidget(_ id: UUID, columns: Int, rows: Int) {
    guard let step = stepped(id, columns: columns, rows: rows) else { return }
    pages[step.page].arrange(step.placements)
  }

  /// Moves the page to another place in the order.
  mutating func reorderPage(_ id: UUID, to index: Int) {
    guard let from = pages.firstIndex(where: { $0.id == id }), pages.indices.contains(index), index != from else { return }
    pages.insert(pages.remove(at: from), at: index)
  }

  /// False, changing nothing, when the other page has no room.
  @discardableResult
  mutating func moveWidget(_ id: UUID, toPage target: Int) -> Bool {
    guard let at = location(of: id), pages.indices.contains(target), target != at.page,
          pages[target].hasRoom(for: pages[at.page].slots[at.slot].size) else { return false }
    pages[target].add(pages[at.page].remove(at: at.slot))
    return true
  }
}

/// Observable settings store persisted to UserDefaults as JSON.
final class SettingsStore: ObservableObject {
  static let shared = SettingsStore()
  private static let key = "settings.v1"

  @Published var settings: AppSettings {
    didSet {
      guard settings != oldValue else { return }
      ThemeStore.shared.apply(settings)
      save()
    }
  }

  private init() {
    if let data = UserDefaults.standard.data(forKey: Self.key),
       let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
      settings = decoded
    } else {
      settings = AppSettings()
    }
    ThemeStore.shared.apply(settings)
  }

  func profile(for key: String) -> EdgeProfile {
    settings.profiles[key] ?? EdgeProfile()
  }

  func updateProfile(for key: String, _ change: (inout EdgeProfile) -> Void) {
    var p = profile(for: key)
    change(&p)
    settings.profiles[key] = p
  }

  private func save() {
    guard let data = try? JSONEncoder().encode(settings) else { return }
    UserDefaults.standard.set(data, forKey: Self.key)
  }
}
