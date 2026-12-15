import AppKit
import Combine
import EdgeCore
import Foundation

/// The signed-in X account's home timeline for the X feed widgets, through the user's own X app on
/// X's pay-per-use API, where every post, user and media object read costs money.
///
/// Reads are few by design. A feed is read only while a widget showing it is on screen and the Edge
/// is awake: every 15, 30 or 60 minutes, at most 10 posts newer than the last one seen, so a read
/// pays only for new posts. Replies and reposts a widget hides are left out by X. Authors aren't
/// expanded on every read but looked up once and kept for a month. Widgets asking the same share
/// one feed. The last 50 posts stay in a small file, so a relaunch shows them without reading
/// again. A tap reads now at most once a minute. Network failures back off, a rate limit waits for
/// its reset, and running out of credits or reaching the spending limit stops reading until a tap
/// or the next UTC day. Tokens live in the login keychain and are never logged.
@MainActor
final class XFeedService: ObservableObject {
  static let shared = XFeedService()
  static let consoleURL = URL(string: "https://console.x.com")!

  enum Connection: Equatable {
    case off
    case waitingForBrowser
    /// Swapping the code for tokens.
    case connecting
    case connected
    /// X refused the sign-in, even after a refresh: connect again in Settings.
    case reconnect
    case failed(String)
  }

  struct Feed: Equatable {
    var posts: [XPost] = []
    var sinceID: String?
    var schedule = XFeedSchedule()
    var loading = false
    /// Why the last read failed; cleared by the next success.
    var problem: XAPIError?
    /// Read at least once, or restored from the cache file.
    var loaded = false
  }

  @Published private(set) var connection: Connection = .off
  /// The signed-in user, from /2/users/me once per sign-in.
  @Published private(set) var account: XAccount?
  @Published private(set) var feeds: [XFeedRequest: Feed] = [:]
  @Published private(set) var authors: [String: XAuthor] = [:]
  /// What was read today, as X bills it.
  @Published private(set) var usage = XUsageDay(at: Date())

  var isConnected: Bool { connection == .connected }
  var clientID: String { SettingsStore.shared.settings.xClientID.trimmingCharacters(in: .whitespacesAndNewlines) }

  private var token: XToken?
  /// The saved sign-in is still being read. A new sign-in or a disconnect meanwhile wins.
  private var restoring = true
  private var refreshTask: Task<Result<String, XAPIError>, Never>?
  private var accountTask: Task<Result<XAccount, XAPIError>, Never>?
  private var server: SpotifyLoopbackServer?
  private var authTimeout: DispatchWorkItem?
  /// The feed and interval of each widget on screen, by view.
  private var shown: [UUID: (request: XFeedRequest, interval: XFeedInterval)] = [:]
  private var timer: Timer?
  private var lookingUp = false
  /// Whose posts the cache file holds.
  private var cachedAccountID: String?
  private var subscriptions = Set<AnyCancellable>()
  private let cacheQueue = DispatchQueue(label: "pro.seol.EdgeCompanion.x.cache", qos: .utility)

  private let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 20
    config.requestCachePolicy = .reloadIgnoringLocalCacheData
    config.httpShouldSetCookies = false
    config.urlCache = nil
    return URLSession(configuration: config)
  }()

  private init() {
    loadCache()
    XKeychain.load { [weak self] token, account in
      MainActor.assumeIsolated { self?.restore(token, account: account) }
    }
    NotificationCenter.default.publisher(for: .edgeDashboardSuspensionChanged).sink { [weak self] _ in
      MainActor.assumeIsolated { self?.updateTimer() }
    }
    .store(in: &subscriptions)
  }

  private func restore(_ saved: XToken?, account savedAccount: XAccount?) {
    guard restoring else { return }
    restoring = false
    if let savedAccount { adoptCache(for: savedAccount.id) }
    account = savedAccount
    // A sign-in under way goes on; cancelling it falls back to this one.
    guard connection == .off else { return }
    if let saved, !saved.access.isEmpty {
      token = saved
      connection = .connected
    } else if savedAccount != nil {
      connection = .reconnect
    }
    updateTimer()
  }

  // MARK: Widget lifecycle

  /// A widget calls this when it appears and when its settings change; reads happen only meanwhile.
  func show(_ view: UUID, options: XFeedOptions) {
    shown[view] = (options.request, options.interval)
    if feeds[options.request] == nil { feeds[options.request] = Feed() }
    if timer == nil { updateTimer() } else { tick() }
  }

  func hide(_ view: UUID) {
    shown[view] = nil
    updateTimer()
  }

  /// A tap: reads now, at most once a minute, and starts again after credits, the spending limit or failures stopped it.
  func refreshNow(_ request: XFeedRequest) {
    let now = Date()
    guard isConnected, var feed = feeds[request], !feed.loading, feed.schedule.canReadNow(now: now) else { return }
    feed.schedule.retry()
    feeds[request] = feed
    Task { await read(request) }
  }

  /// The shortest interval of the widgets on screen showing each feed.
  private var active: [XFeedRequest: XFeedInterval] {
    var out: [XFeedRequest: XFeedInterval] = [:]
    for (request, interval) in shown.values where interval.rawValue < (out[request]?.rawValue ?? .max) {
      out[request] = interval
    }
    return out
  }

  private func updateTimer() {
    guard isConnected, !shown.isEmpty, !TelemetryHub.shared.isSuspended else {
      timer?.invalidate()
      timer = nil
      return
    }
    guard timer == nil else { return }
    let t = Timer(timeInterval: 20, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.tick() }
    }
    t.tolerance = 5
    RunLoop.main.add(t, forMode: .common)
    timer = t
    tick()
  }

  private func tick() {
    guard isConnected, !TelemetryHub.shared.isSuspended else { return }
    let now = Date()
    for (request, interval) in active {
      var feed = feeds[request] ?? Feed()
      feed.schedule.dayTurned(now: now)
      if feed != feeds[request] { feeds[request] = feed }
      if !feed.loading, feed.schedule.isDue(interval: interval.seconds, now: now) {
        Task { await read(request) }
      }
    }
  }

  // MARK: Reads

  private func read(_ request: XFeedRequest) async {
    guard isConnected, feeds[request]?.loading != true else { return }
    feeds[request, default: Feed()].loading = true
    feeds[request]?.schedule.attempted(at: Date())
    defer { feeds[request]?.loading = false }

    let me: XAccount
    switch await ensureAccount() {
    case let .success(a): me = a
    case let .failure(error): return failed(request, error)
    }
    let since = feeds[request]?.sinceID
    switch await get(request.timelineURL(userID: me.id, sinceID: since)) {
    case let .success(data):
      guard let page = XTimeline.parse(data) else {
        Log.info(.dashboard, "x: unreadable timeline response")
        return failed(request, .server(status: 200, message: nil))
      }
      let now = Date()
      usage.record(posts: page.posts.map(\.id), users: page.authors.map(\.id), media: page.posts.flatMap { $0.media.map(\.key) }, at: now)
      for author in page.authors { authors[author.id] = author }
      var feed = feeds[request] ?? Feed()
      feed.posts = XFeedMerge.merge(page.posts, into: feed.posts)
      feed.sinceID = XFeedMerge.sinceID(feed.sinceID, after: page)
      feed.schedule.succeeded(at: now)
      feed.problem = nil
      feed.loaded = true
      feeds[request] = feed
      // Credits or the limit came back for one feed: the others may read again at their own time.
      for (other, f) in feeds where other != request {
        switch f.schedule.halt {
        case .outOfCredits?, .spendingCapped?: feeds[other]?.schedule.retry()
        default: break
        }
      }
      await lookUpAuthors()
      saveCache()
    case let .failure(error):
      failed(request, error)
    }
  }

  private func failed(_ request: XFeedRequest, _ error: XAPIError) {
    // Signed out, or a sign-in began, while the read was under way: nothing to hold against the feed.
    guard error != .notConnected else { return }
    let now = Date()
    if feeds[request]?.problem != error {
      Log.info(.dashboard, "x: timeline read failed: \(Self.logText(error))")
    }
    // Credits, the spending limit, the rate limit and the sign-in belong to the account, not the feed.
    let everyFeed: Bool
    switch error {
    case .outOfCredits, .spendingCapped, .rateLimited, .unauthorized: everyFeed = true
    default: everyFeed = false
    }
    for key in everyFeed ? Array(feeds.keys) : [request] {
      feeds[key]?.schedule.failed(error, at: now)
      feeds[key]?.problem = error
    }
    if error == .unauthorized { signInLost() }
    saveCache()
  }

  /// /2/users/me, once per sign-in; it's a paid user read.
  private func ensureAccount() async -> Result<XAccount, XAPIError> {
    if let account { return .success(account) }
    if let accountTask { return await accountTask.value }
    let task = Task { () -> Result<XAccount, XAPIError> in
      switch await self.get(XAPI.meURL) {
      case let .success(data):
        guard let me = XAccount.parse(data) else { return .failure(.server(status: 200, message: nil)) }
        return .success(me)
      case let .failure(error):
        return .failure(error)
      }
    }
    accountTask = task
    let result = await task.value
    accountTask = nil
    if case let .success(me) = result {
      usage.record(users: [me.id], at: Date())
      adoptCache(for: me.id)
      account = me
      XKeychain.saveAccount(me)
      Log.info(.dashboard, "x: account read")
    }
    return result
  }

  /// Names and pictures of the authors not yet known, in one request.
  private func lookUpAuthors() async {
    guard !lookingUp else { return }
    let now = Date()
    let ids = XAuthors.missing(for: feeds.values.flatMap(\.posts), known: authors, now: now)
    guard let url = XAPI.usersURL(ids: ids) else { return }
    lookingUp = true
    defer { lookingUp = false }
    guard case let .success(data) = await get(url), let found = XAuthor.parseList(data, now: now) else { return }
    usage.record(users: found.map(\.id), at: now)
    for author in found + XAuthors.placeholders(asked: ids, got: found, now: now) { authors[author.id] = author }
  }

  // MARK: Requests

  /// An authorised GET. A 401 refreshes the token and tries once more.
  private func get(_ url: URL, retried: Bool = false) async -> Result<Data, XAPIError> {
    guard isConnected else { return .failure(.notConnected) }
    let access: String
    switch await accessToken(force: retried) {
    case let .success(a): access = a
    case let .failure(error): return .failure(error)
    }
    var request = URLRequest(url: url)
    request.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
    let data: Data
    let http: HTTPURLResponse
    do {
      let (d, response) = try await session.data(for: request)
      guard let h = response as? HTTPURLResponse else { return .failure(.offline) }
      data = d
      http = h
    } catch {
      return .failure(.offline)
    }
    if http.statusCode == 401, !retried { return await get(url, retried: true) }
    var headers: [String: String] = [:]
    for (key, value) in http.allHeaderFields {
      if let key = key as? String, let value = value as? String { headers[key] = value }
    }
    if let failure = XAPIError.classify(status: http.statusCode, body: data, headers: headers) {
      Log.debug(.dashboard, "x: GET …/\(url.lastPathComponent) → \(http.statusCode)")
      return .failure(failure)
    }
    return .success(data)
  }

  /// A valid access token, refreshed when it is about to lapse (or `force`d after a 401). Refresh
  /// tokens work once, so concurrent callers share one refresh.
  private func accessToken(force: Bool) async -> Result<String, XAPIError> {
    guard let token else { return .failure(.notConnected) }
    if !force, !token.needsRefresh() { return .success(token.access) }
    if let refreshTask { return await refreshTask.value }
    let task = Task { await self.refresh(token) }
    refreshTask = task
    let result = await task.value
    refreshTask = nil
    return result
  }

  private func refresh(_ current: XToken) async -> Result<String, XAPIError> {
    guard !current.refresh.isEmpty, !clientID.isEmpty else {
      signInLost()
      return .failure(.unauthorized)
    }
    var request = URLRequest(url: XOAuth.tokenEndpoint)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    request.httpBody = XOAuth.refreshRequestBody(refreshToken: current.refresh, clientID: clientID)
    do {
      let (data, response) = try await session.data(for: request)
      let status = (response as? HTTPURLResponse)?.statusCode ?? 0
      if (200 ..< 300).contains(status), let fresh = try? XToken.parse(data, previous: current) {
        token = fresh
        XKeychain.saveToken(fresh)
        return .success(fresh.access)
      }
      if XOAuth.isSignInGone(status: status, body: data) {
        Log.info(.dashboard, "x: refresh token refused; connect again")
        signInLost()
        return .failure(.unauthorized)
      }
      return .failure(.server(status: status, message: nil))
    } catch {
      return .failure(.offline)
    }
  }

  /// The tokens are no good any more. What was read stays on show until the user connects again.
  private func signInLost() {
    token = nil
    refreshTask = nil
    XKeychain.set(nil, for: "token")
    connection = .reconnect
    for key in feeds.keys {
      feeds[key]?.schedule.failed(.unauthorized, at: Date())
      feeds[key]?.problem = .unauthorized
    }
    updateTimer()
  }

  // MARK: Connect

  /// From Settings or the widget's back: opens X's consent page in the default browser and waits on the loopback port.
  func connect() {
    let clientID = clientID
    guard !clientID.isEmpty else { return }
    server?.stop()
    let verifier = SpotifyPKCE.makeVerifier()
    let state = SpotifyPKCE.makeState()
    let server = SpotifyLoopbackServer(port: XOAuth.port, expectedState: state, service: "X", accent: "#e7e9ea") { [weak self] result in
      MainActor.assumeIsolated {
        guard let self else { return }
        self.server = nil
        self.authTimeout?.cancel()
        switch result {
        case let .success(code): Task { await self.exchange(code: code, verifier: verifier, clientID: clientID) }
        case let .failure(error): self.connection = .failed(Self.message(for: error))
        }
      }
    }
    do {
      try server.start()
    } catch {
      connection = .failed(tr("포트 \(XOAuth.port)을 열 수 없어요", "Couldn't listen on port \(XOAuth.port)"))
      return
    }
    self.server = server
    connection = .waitingForBrowser
    updateTimer()
    let timeout = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated {
        guard let self, self.connection == .waitingForBrowser else { return }
        self.server?.stop()
        self.server = nil
        self.connection = .failed(tr("시간이 초과됐어요. 다시 시도해 주세요.", "Timed out. Try again."))
      }
    }
    authTimeout = timeout
    DispatchQueue.main.asyncAfter(deadline: .now() + 300, execute: timeout)
    NSWorkspace.shared.open(XOAuth.authorizeURL(clientID: clientID, challenge: SpotifyPKCE.challenge(for: verifier), state: state))
  }

  func cancelConnect() {
    server?.stop()
    server = nil
    authTimeout?.cancel()
    guard connection == .waitingForBrowser else { return }
    connection = token != nil ? .connected : account != nil ? .reconnect : .off
    updateTimer()
  }

  /// The code lasts 30 seconds, so it is swapped at once.
  private func exchange(code: String, verifier: String, clientID: String) async {
    connection = .connecting
    var request = URLRequest(url: XOAuth.tokenEndpoint)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    request.httpBody = XOAuth.tokenRequestBody(code: code, verifier: verifier, clientID: clientID)
    do {
      let (data, response) = try await session.data(for: request)
      let status = (response as? HTTPURLResponse)?.statusCode ?? 0
      do {
        let fresh = try XToken.parse(data)
        restoring = false
        token = fresh
        refreshTask = nil
        // Another account may have signed in: read who it is, once.
        account = nil
        accountTask = nil
        XKeychain.saveToken(fresh)
        connection = .connected
        Log.info(.dashboard, "x: connected")
        for key in feeds.keys {
          feeds[key]?.schedule.signedIn()
          feeds[key]?.problem = nil
        }
        _ = await ensureAccount()
        updateTimer()
      } catch {
        let detail = (error as? SpotifyAuthError)?.message ?? "HTTP \(status)"
        Log.info(.dashboard, "x: token exchange failed (HTTP \(status))")
        connection = .failed(tr("토큰을 받지 못했어요: \(detail)", "Couldn't get a token: \(detail)"))
      }
    } catch {
      connection = .failed(tr("오프라인이에요", "You're offline"))
    }
  }

  /// Signs out, ends the grant on X, and forgets the posts read with it. Today's usage count stays.
  func disconnect() {
    cancelConnect()
    restoring = false
    if let refresh = token?.refresh, !refresh.isEmpty, !clientID.isEmpty {
      var request = URLRequest(url: XOAuth.revokeEndpoint)
      request.httpMethod = "POST"
      request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
      request.httpBody = XOAuth.revokeRequestBody(token: refresh, clientID: clientID)
      session.dataTask(with: request).resume()
    }
    token = nil
    refreshTask = nil
    account = nil
    accountTask = nil
    cachedAccountID = nil
    XKeychain.set(nil, for: "token")
    XKeychain.set(nil, for: "account")
    feeds = feeds.mapValues { _ in Feed() }
    authors = [:]
    connection = .off
    saveCache()
    updateTimer()
  }

  private static func message(for error: SpotifyAuthError) -> String {
    switch error {
    case .stateMismatch: return tr("다른 요청의 응답이에요. 다시 연결해 주세요.", "That answer belongs to another request. Connect again.")
    case .denied: return tr("X에서 허용하지 않았어요", "Access wasn't allowed on X")
    case let .provider(e): return "X: \(e)"
    case let .tokenResponse(e): return e
    }
  }

  private static func logText(_ error: XAPIError) -> String {
    switch error {
    case .notConnected: return "not connected"
    case .unauthorized: return "unauthorized"
    case .outOfCredits: return "out of credits"
    case .spendingCapped: return "spending limit"
    case .rateLimited: return "rate limited"
    case .forbidden: return "forbidden"
    case .offline: return "offline"
    case let .server(status, _): return "HTTP \(status)"
    }
  }

  // MARK: Cache file

  private static var cacheURL: URL {
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    return support.appendingPathComponent("EdgeCompanion/x-feed.json")
  }

  /// The feeds placed widgets ask for; others aren't kept.
  private var placedRequests: Set<XFeedRequest> {
    Set(SettingsStore.shared.settings.pages.flatMap(\.slots).filter { $0.kind == .xFeed }.map(\.options.xFeed.request))
  }

  private func loadCache() {
    guard let data = try? Data(contentsOf: Self.cacheURL), let cache = XFeedCache.decode(data) else { return }
    cachedAccountID = cache.accountID
    for (key, entry) in cache.feeds {
      guard let request = XFeedRequest(key: key) else { continue }
      feeds[request] = Feed(posts: entry.posts, sinceID: entry.sinceID, schedule: entry.schedule,
                            loaded: !entry.posts.isEmpty || entry.schedule.lastSuccess != nil)
    }
    authors = Dictionary(cache.authors.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    if let saved = cache.usage, saved.day == XUsageDay.day(of: Date()) { usage = saved }
  }

  /// Posts read for another account aren't shown to this one.
  private func adoptCache(for accountID: String) {
    if let cachedAccountID, cachedAccountID != accountID {
      feeds = feeds.mapValues { _ in Feed() }
      authors = [:]
    }
    cachedAccountID = accountID
  }

  private func saveCache() {
    var cache = XFeedCache()
    cache.accountID = account?.id ?? cachedAccountID
    let placed = placedRequests
    for (request, feed) in feeds where placed.contains(request) {
      cache.feeds[request.key] = .init(posts: feed.posts, sinceID: feed.sinceID, schedule: feed.schedule)
    }
    let pruned = XAuthors.pruned(authors, posts: feeds.values.flatMap(\.posts))
    if pruned.count != authors.count { authors = pruned }
    cache.authors = Array(pruned.values)
    cache.usage = usage
    guard let data = cache.encoded() else { return }
    let url = Self.cacheURL
    cacheQueue.async {
      try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try? data.write(to: url, options: .atomic)
    }
  }
}

extension XAPIError {
  /// What the widget and Settings say.
  var userMessage: String {
    switch self {
    case .notConnected: return tr("X가 연결되어 있지 않아요", "X isn't connected")
    case .unauthorized: return tr("설정에서 다시 연결해 주세요", "Reconnect in Settings")
    case .outOfCredits: return tr("X API 크레딧이 떨어졌어요", "Out of X API credits")
    case .spendingCapped: return tr("X API 지출 한도에 닿았어요", "X API spending limit reached")
    case let .rateLimited(until):
      return tr("요청이 많아요. \(until.formatted(date: .omitted, time: .shortened))에 다시 읽어요.", "Rate limited. Reading again at \(until.formatted(date: .omitted, time: .shortened)).")
    case let .forbidden(detail):
      return detail.map { "X: \($0)" } ?? tr("X가 거부했어요. 앱의 권한을 확인해 주세요.", "X refused it. Check the app's permissions.")
    case .offline: return tr("X에 연결할 수 없어요", "Can't reach X")
    case let .server(status, message): return message.map { "X: \($0)" } ?? tr("X 오류 (\(status))", "X error (\(status))")
    }
  }
}

/// X tokens and the signed-in account in the login keychain. macOS may hold a call until a password
/// prompt is answered, so every call runs on one background queue, in order.
enum XKeychain {
  private static let service = "pro.seol.EdgeCompanion.x"
  private static let queue = DispatchQueue(label: "pro.seol.EdgeCompanion.x.keychain", qos: .userInitiated)

  /// `completion` runs on the main thread.
  static func load(completion: @escaping (XToken?, XAccount?) -> Void) {
    queue.async {
      let token = get("token").flatMap { try? JSONDecoder().decode(XToken.self, from: Data($0.utf8)) }
      let account = get("account").flatMap { try? JSONDecoder().decode(XAccount.self, from: Data($0.utf8)) }
      DispatchQueue.main.async { completion(token, account) }
    }
  }

  private static func get(_ account: String) -> String? {
    let query: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account,
      kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne,
    ]
    var out: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }

  static func set(_ value: String?, for account: String) {
    queue.async {
      let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
      SecItemDelete(query as CFDictionary)
      guard let value, !value.isEmpty else { return }
      var add = query
      add[kSecValueData] = Data(value.utf8)
      SecItemAdd(add as CFDictionary, nil)
    }
  }

  static func saveToken(_ token: XToken) {
    guard let data = try? JSONEncoder().encode(token) else { return }
    set(String(data: data, encoding: .utf8), for: "token")
  }

  static func saveAccount(_ account: XAccount) {
    guard let data = try? JSONEncoder().encode(account) else { return }
    set(String(data: data, encoding: .utf8), for: "account")
  }
}
