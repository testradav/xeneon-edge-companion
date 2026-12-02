import Combine
import EdgeCore
import Foundation

/// Quotes for the stocks widgets from Yahoo Finance's public chart endpoint (no account or key).
/// Requests are made only for the widgets on screen, plus once when a widget's symbols are applied
/// in Settings: every minute while a market is open, every 15 minutes otherwise.
@MainActor
final class StockService: ObservableObject {
  static let shared = StockService()

  enum Problem: Equatable { case notFound, failed }

  @Published private(set) var quotes: [String: StockQuote] = [:]
  /// Why the last request for a symbol brought nothing. Its earlier quote, if any, stays in `quotes`.
  @Published private(set) var problems: [String: Problem] = [:]

  /// The symbols of every placed stocks widget.
  private var symbols = Set<String>()
  /// The symbols on screen, by the view showing them.
  private var shown: [UUID: [String]] = [:]
  private var timer: Timer?
  private var inFlight = Set<String>()
  private var lastAttempt: [String: Date] = [:]
  private var failures: [String: Int] = [:]
  private var subscriptions = Set<AnyCancellable>()

  private let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 15
    config.requestCachePolicy = .reloadIgnoringLocalCacheData
    config.httpShouldSetCookies = false
    return URLSession(configuration: config)
  }()

  private init() {
    SettingsStore.shared.$settings.map { settings in
      Set(settings.pages.flatMap(\.slots).filter { $0.kind == .stocks }.flatMap(\.options.stockSymbols))
    }
    .removeDuplicates().sink { [weak self] symbols in
      MainActor.assumeIsolated { self?.use(symbols) }
    }
    .store(in: &subscriptions)
    NotificationCenter.default.publisher(for: .edgeDashboardSuspensionChanged).sink { [weak self] _ in
      MainActor.assumeIsolated { self?.updateTimer() }
    }
    .store(in: &subscriptions)
  }

  /// A widget calls this when it appears and when its symbols change.
  func show(_ symbols: [String], in view: UUID) {
    shown[view] = symbols
    if timer == nil { updateTimer() } else { fetchDue() }
  }

  func hide(_ view: UUID) {
    shown[view] = nil
    updateTimer()
  }

  /// Asks for a widget's symbols now, even when it isn't on screen, so Settings can point out typos.
  func check(_ symbols: [String]) {
    symbols.forEach(fetch)
  }

  /// The last quote is old because requests keep failing.
  func isStale(_ symbol: String) -> Bool {
    problems[symbol] != nil && failures[symbol, default: 0] >= 3
  }

  private func use(_ new: Set<String>) {
    symbols = new
    quotes = quotes.filter { new.contains($0.key) }
    problems = problems.filter { new.contains($0.key) }
    lastAttempt = lastAttempt.filter { new.contains($0.key) }
    failures = failures.filter { new.contains($0.key) }
  }

  private func updateTimer() {
    guard !shown.isEmpty, !TelemetryHub.shared.isSuspended else {
      timer?.invalidate()
      timer = nil
      return
    }
    guard timer == nil else { return }
    let t = Timer(timeInterval: StockPolling.tick, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.fetchDue() }
    }
    t.tolerance = 5
    RunLoop.main.add(t, forMode: .common)
    timer = t
    fetchDue()
  }

  private func fetchDue() {
    let now = Date()
    for symbol in Set(shown.values.joined()) {
      let delay = StockPolling.delay(
        isLive: quotes[symbol]?.isLive(at: now) ?? false,
        notFound: problems[symbol] == .notFound,
        failures: failures[symbol, default: 0])
      if let last = lastAttempt[symbol], now.timeIntervalSince(last) < delay { continue }
      fetch(symbol)
    }
  }

  private func fetch(_ symbol: String) {
    guard let url = StockChartParser.url(for: symbol), inFlight.insert(symbol).inserted else { return }
    lastAttempt[symbol] = Date()
    Task {
      var outcome: StockChartParser.Outcome?
      var detail = ""
      do {
        let (data, response) = try await session.data(from: url)
        outcome = await Task.detached(priority: .utility) { StockChartParser.parse(data, symbol: symbol) }.value
        detail = "HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)"
      } catch {
        detail = error.localizedDescription
      }
      inFlight.remove(symbol)
      // Removed in Settings while the request was under way.
      guard symbols.contains(symbol) else { return }
      apply(outcome, to: symbol, detail: detail)
    }
  }

  private func apply(_ outcome: StockChartParser.Outcome?, to symbol: String, detail: String) {
    switch outcome {
    case let .quote(quote):
      failures[symbol] = nil
      if problems[symbol] != nil { problems[symbol] = nil }
      if quotes[symbol] != quote { quotes[symbol] = quote }
    case .notFound:
      failures[symbol] = nil
      quotes[symbol] = nil
      problems[symbol] = .notFound
    case .unrecognized, nil:
      // Log the first failure of a run only; an offline Mac would fill the log otherwise.
      if failures[symbol] == nil { Log.info(.dashboard, "Stock quote failed: \(detail)") }
      failures[symbol, default: 0] += 1
      problems[symbol] = .failed
    }
  }
}
