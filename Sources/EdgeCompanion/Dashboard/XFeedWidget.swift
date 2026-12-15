import AppKit
import EdgeCore
import SwiftUI

/// The signed-in X account's home timeline: the newest post on a 1×1, a list when narrow, and
/// columns of posts side by side when wide, all scrolled together. A tap on the arrow reads new
/// posts, at most once a minute. Nothing opens another app.
struct XFeedWidget: View {
  let id: UUID
  let options: XFeedOptions
  @ObservedObject private var service = XFeedService.shared
  /// Not the slot's id: while a page slides back in, the widget can be on screen twice for a moment.
  @State private var viewID = UUID()

  var body: some View {
    WidgetCard {
      XFeedBoard(snapshot: snapshot, refresh: { service.refreshNow(options.request) }) {
        WidgetFlip.releaseKeyboard()
        (NSApp.delegate as? AppDelegate)?.showSettings(widget: id)
      }
    }
    .onAppear { service.show(viewID, options: options) }
    .onChange(of: options) { _, new in service.show(viewID, options: new) }
    .onDisappear { service.hide(viewID) }
  }

  private var snapshot: XFeedSnapshot {
    let feed = service.feeds[options.request] ?? XFeedService.Feed()
    let phase: XFeedSnapshot.Phase
    switch service.connection {
    case .connected: phase = feed.loaded || feed.problem != nil ? .feed : .loading
    case .waitingForBrowser: phase = .waitingForBrowser
    case .connecting: phase = .connecting
    case .reconnect: phase = .reconnect
    case let .failed(message): phase = .notConnected(message)
    case .off: phase = service.clientID.isEmpty ? .notSetUp : .notConnected(nil)
    }
    return XFeedSnapshot(phase: phase, handle: service.account.map { "@" + $0.username }, posts: feed.posts, authors: service.authors,
                         schedule: feed.schedule, problem: feed.problem, loading: feed.loading, images: options.images, interval: options.interval)
  }
}

/// Everything the board draws, so it can be drawn without the service.
struct XFeedSnapshot {
  enum Phase: Equatable {
    case notSetUp
    case notConnected(String?)
    case reconnect
    case waitingForBrowser
    case connecting
    case loading
    case feed
  }

  var phase: Phase
  var handle: String?
  var posts: [XPost] = []
  var authors: [String: XAuthor] = [:]
  var schedule = XFeedSchedule()
  var problem: XAPIError?
  var loading = false
  var images = true
  var interval = XFeedInterval.fifteen

  /// Why reading has stopped or failed, if it has.
  enum Notice: Equatable {
    case notSetUp, notConnected(String?), reconnect, outOfCredits, spendingCapped, rateLimited(Date), problem(String)
  }

  func notice(now: Date) -> Notice? {
    switch phase {
    case .notSetUp: return .notSetUp
    case let .notConnected(message): return .notConnected(message)
    case .reconnect: return .reconnect
    case .waitingForBrowser, .connecting, .loading: return nil
    case .feed: break
    }
    switch schedule.halt {
    case .outOfCredits?: return .outOfCredits
    case .spendingCapped?: return .spendingCapped
    case .reconnect?: return .reconnect
    case nil: break
    }
    if schedule.rateLimited, let until = schedule.waitUntil, until > now { return .rateLimited(until) }
    if let problem, !schedule.rateLimited { return .problem(problem.userMessage) }
    return nil
  }
}

/// How the board is laid out at a size.
struct XFeedLayout {
  let size: CGSize

  static let columnGap: CGFloat = 22
  static let minColumn: CGFloat = 360

  /// One narrow column.
  var compact: Bool { size.width < 420 }
  /// A 1×1: the newest post, then the rest below it.
  var small: Bool { compact && size.height < 420 }
  var columns: Int { compact ? 1 : max(1, Int((size.width + Self.columnGap) / (Self.minColumn + Self.columnGap))) }
  var avatar: CGFloat { compact ? 30 : 38 }
  var textSize: CGFloat { compact ? 15 : 16 }
  var lineLimit: Int { small ? 8 : 14 }
  var thumbnail: CGFloat { small ? 92 : compact ? 120 : 150 }
}

struct XFeedBoard: View {
  let snapshot: XFeedSnapshot
  let refresh: () -> Void
  let openSettings: () -> Void

  var body: some View {
    GeometryReader { geo in
      let layout = XFeedLayout(size: geo.size)
      let notice = snapshot.notice(now: Date())
      if snapshot.posts.isEmpty {
        VStack(spacing: 0) {
          if snapshot.phase == .feed { header(layout) }
          message(layout, notice: notice)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      } else {
        VStack(alignment: .leading, spacing: layout.compact ? 6 : 10) {
          header(layout)
          list(layout, bottomRoom: notice == nil ? 0 : 52)
        }
        .overlay(alignment: .bottom) {
          if let notice { banner(notice, layout: layout) }
        }
      }
    }
  }

  // MARK: Header

  private func header(_ layout: XFeedLayout) -> some View {
    TimelineView(.periodic(from: .now, by: 10)) { context in
      let now = context.date
      HStack(spacing: 8) {
        Image(systemName: "text.bubble.fill")
          .font(.system(size: layout.compact ? 14 : 17, weight: .semibold))
          .foregroundStyle(Theme.textSecondary)
        Text(snapshot.handle ?? tr("X 피드", "X feed"))
          .font(Theme.text(layout.compact ? 15 : 18, weight: .bold))
          .foregroundStyle(Theme.textPrimary)
          .lineLimit(1)
        Spacer(minLength: 4)
        if snapshot.loading {
          ProgressView().controlSize(.small)
        } else if let last = snapshot.schedule.lastSuccess, !layout.small {
          Text(XFeedFormat.updated(last, now: now))
            .font(Theme.text(13, weight: .medium))
            .foregroundStyle(Theme.textTertiary)
            .lineLimit(1)
        }
        refreshButton(layout, enabled: snapshot.phase == .feed && !snapshot.loading && snapshot.schedule.canReadNow(now: now))
      }
      .frame(height: layout.compact ? 36 : 40)
    }
  }

  private func refreshButton(_ layout: XFeedLayout, enabled: Bool) -> some View {
    Button(action: refresh) {
      Image(systemName: "arrow.clockwise")
        .font(.system(size: layout.compact ? 15 : 17, weight: .bold))
        .foregroundStyle(Theme.textSecondary)
        .frame(width: layout.compact ? 40 : 46, height: layout.compact ? 34 : 40)
        .background(Capsule().fill(Theme.ink.opacity(0.07)))
        .contentShape(Capsule())
    }
    .buttonStyle(PressableStyle())
    .disabled(!enabled)
    .opacity(enabled ? 1 : 0.35)
    .accessibilityLabel(tr("새로 읽기", "Read new posts"))
  }

  // MARK: Posts

  private func list(_ layout: XFeedLayout, bottomRoom: CGFloat) -> some View {
    let posts = snapshot.posts
    let columns = min(layout.columns, max(posts.count, 1))
    return TimelineView(.everyMinute) { context in
      ScrollView(.vertical) {
        HStack(alignment: .top, spacing: XFeedLayout.columnGap) {
          ForEach(0 ..< columns, id: \.self) { column in
            LazyVStack(alignment: .leading, spacing: 0) {
              // Across, then down: the newest posts are all at the top.
              ForEach(Array(stride(from: column, to: posts.count, by: columns)), id: \.self) { index in
                if index >= columns {
                  Rectangle().fill(Theme.ink.opacity(0.08)).frame(height: 1)
                }
                XPostRow(post: posts[index], author: snapshot.authors[posts[index].authorID], layout: layout,
                         images: snapshot.images, now: context.date)
              }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
          }
        }
        .padding(.bottom, bottomRoom)
      }
      .scrollIndicators(.never)
    }
  }

  // MARK: States

  @ViewBuilder
  private func message(_ layout: XFeedLayout, notice: XFeedSnapshot.Notice?) -> some View {
    let small = layout.small
    switch snapshot.phase {
    case .loading:
      XFeedMessage(symbol: nil, title: tr("게시물을 불러오는 중…", "Loading posts…"), detail: nil, small: small)
    case .connecting:
      XFeedMessage(symbol: nil, title: tr("연결하는 중…", "Connecting…"), detail: nil, small: small)
    case .waitingForBrowser:
      XFeedMessage(symbol: "macwindow", title: tr("브라우저에서 허용해 주세요", "Allow access in the browser"),
                   detail: tr("Mac의 브라우저에서 X 로그인을 마쳐 주세요.", "Finish signing in to X in the browser on the Mac."), small: small)
    default:
      if let notice {
        noticeMessage(notice, small: small)
      } else {
        XFeedMessage(symbol: "text.bubble", title: tr("아직 게시물이 없어요", "No posts yet"),
                     detail: tr("팔로우하는 계정의 새 게시물이 여기에 나와요. \(snapshot.interval.rawValue)분마다 확인해요.",
                                "New posts from the accounts you follow show up here, checked every \(snapshot.interval.rawValue) min."),
                     small: small)
      }
    }
  }

  @ViewBuilder
  private func noticeMessage(_ notice: XFeedSnapshot.Notice, small: Bool) -> some View {
    let settings = XFeedMessage.Action(title: tr("설정 열기", "Open Settings"), symbol: "macwindow", run: openSettings)
    let again: XFeedMessage.Action? = snapshot.schedule.canReadNow(now: Date())
      ? XFeedMessage.Action(title: tr("다시 시도", "Try again"), symbol: "arrow.clockwise", run: refresh) : nil
    switch notice {
    case .notSetUp:
      XFeedMessage(symbol: "text.bubble", title: tr("X 피드", "X feed"),
                   detail: tr("설정에서 내 X 앱의 Client ID를 넣고 연결하면 홈 타임라인을 보여 줘요.", "Add your X app's Client ID in Settings and connect to see your home timeline."),
                   small: small, action: settings)
    case let .notConnected(detail):
      XFeedMessage(symbol: "link", title: tr("연결 안 됨", "Not connected"),
                   detail: detail ?? tr("설정에서 X 계정을 연결해 주세요.", "Connect your X account in Settings."), small: small, action: settings)
    case .reconnect:
      XFeedMessage(symbol: "exclamationmark.triangle", title: tr("설정에서 다시 연결해 주세요", "Reconnect in Settings"),
                   detail: tr("X가 로그인을 받아 주지 않아요.", "X no longer accepts the sign-in."), small: small, action: settings)
    case .outOfCredits:
      XFeedMessage(symbol: "creditcard", title: tr("X API 크레딧이 떨어졌어요", "Out of X API credits"),
                   detail: tr("console.x.com에서 크레딧을 충전해 주세요. 다시 시도를 누르거나 다음 UTC 날짜까지 읽지 않아요.",
                              "Add credits at console.x.com. Reading stops until you tap Try again or the next UTC day."),
                   small: small, action: again)
    case .spendingCapped:
      XFeedMessage(symbol: "gauge.with.dots.needle.100percent", title: tr("지출 한도에 닿았어요", "Spending limit reached"),
                   detail: tr("console.x.com에서 한도를 올리거나 기다려 주세요. 다시 시도를 누르거나 다음 UTC 날짜까지 읽지 않아요.",
                              "Raise the limit at console.x.com, or wait. Reading stops until you tap Try again or the next UTC day."),
                   small: small, action: again)
    case let .rateLimited(until):
      XFeedMessage(symbol: "hourglass", title: tr("요청 한도에 닿았어요", "Rate limited"),
                   detail: tr("\(until.formatted(date: .omitted, time: .shortened))에 다시 읽어요.", "Reading again at \(until.formatted(date: .omitted, time: .shortened))."),
                   small: small)
    case let .problem(text):
      XFeedMessage(symbol: "exclamationmark.icloud", title: tr("게시물을 읽지 못했어요", "Couldn't load posts"), detail: text,
                   small: small, action: again)
    }
  }

  private func banner(_ notice: XFeedSnapshot.Notice, layout: XFeedLayout) -> some View {
    let text: String
    let symbol: String
    var tint = Theme.warning
    var action: (() -> Void)? = refresh
    switch notice {
    case .notSetUp, .notConnected:
      text = tr("설정에서 X를 연결해 주세요", "Connect X in Settings")
      symbol = "link"
      action = openSettings
    case .reconnect:
      text = tr("설정에서 다시 연결해 주세요", "Reconnect in Settings")
      symbol = "exclamationmark.triangle.fill"
      action = openSettings
    case .outOfCredits:
      text = layout.small ? tr("크레딧 없음", "Out of credits") : tr("크레딧이 떨어졌어요 · 눌러서 다시 시도", "Out of credits · tap to try again")
      symbol = "creditcard.fill"
      tint = Theme.critical
    case .spendingCapped:
      text = layout.small ? tr("지출 한도", "Spending limit") : tr("지출 한도에 닿았어요 · 눌러서 다시 시도", "Spending limit reached · tap to try again")
      symbol = "gauge.with.dots.needle.100percent"
      tint = Theme.critical
    case let .rateLimited(until):
      text = tr("요청 한도 · \(until.formatted(date: .omitted, time: .shortened))에 다시", "Rate limited · again at \(until.formatted(date: .omitted, time: .shortened))")
      symbol = "hourglass"
      action = nil
    case let .problem(message):
      text = message
      symbol = "exclamationmark.icloud.fill"
    }
    return Button { action?() } label: {
      HStack(spacing: 8) {
        Image(systemName: symbol).foregroundStyle(tint)
        Text(text).lineLimit(2).multilineTextAlignment(.leading)
      }
      .font(Theme.text(layout.compact ? 13 : 14, weight: .semibold))
      .foregroundStyle(Theme.textPrimary)
      .padding(.horizontal, 14)
      .padding(.vertical, 8)
      .frame(minHeight: 40)
      .background {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        shape.fill(Theme.surface).overlay(shape.stroke(tint.opacity(0.55), lineWidth: 1))
      }
      .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
    .buttonStyle(PressableStyle())
    .disabled(action == nil)
    .padding(.bottom, 2)
  }
}

/// A symbol (or a spinner), a title, a line or two, and maybe a button, in the middle of the card.
private struct XFeedMessage: View {
  let symbol: String?
  let title: String
  let detail: String?
  let small: Bool
  var action: Action?

  struct Action {
    let title: String
    let symbol: String
    let run: () -> Void
  }

  var body: some View {
    VStack(spacing: small ? 8 : 12) {
      if let symbol {
        Image(systemName: symbol)
          .font(.system(size: small ? 26 : 34, weight: .semibold))
          .foregroundStyle(Theme.textSecondary)
      } else {
        ProgressView().controlSize(small ? .small : .regular)
      }
      Text(title)
        .font(Theme.text(small ? 17 : 22, weight: .bold))
        .foregroundStyle(Theme.textPrimary)
        .multilineTextAlignment(.center)
        .lineLimit(2)
      if let detail {
        Text(detail)
          .font(Theme.text(small ? 13.5 : 15, weight: .medium))
          .foregroundStyle(Theme.textSecondary)
          .multilineTextAlignment(.center)
          .lineLimit(small ? 4 : 5)
          .frame(maxWidth: 520)
      }
      if let action {
        Button(action: action.run) {
          Label(action.title, systemImage: action.symbol)
            .font(Theme.text(small ? 14 : 15, weight: .semibold))
            .foregroundStyle(Theme.textPrimary)
            .lineLimit(1)
            .padding(.horizontal, 18)
            .frame(height: 42)
            .background(Capsule().fill(Theme.ink.opacity(0.10)))
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .padding(.top, 2)
      }
    }
    .padding(.horizontal, 6)
  }
}

/// One post: picture, name, handle and time, the text, a thumbnail, and its counts.
struct XPostRow: View {
  let post: XPost
  let author: XAuthor?
  let layout: XFeedLayout
  let images: Bool
  let now: Date

  var body: some View {
    HStack(alignment: .top, spacing: layout.compact ? 9 : 12) {
      XAvatar(author: author, size: layout.avatar)
      VStack(alignment: .leading, spacing: layout.compact ? 3 : 5) {
        nameLine
        if !post.text.isEmpty {
          Text(post.text)
            .font(Theme.text(layout.textSize))
            .foregroundStyle(Theme.textPrimary)
            .lineLimit(layout.lineLimit)
            .lineSpacing(1.5)
            .fixedSize(horizontal: false, vertical: true)
        }
        if images, let media = post.media.first {
          XMediaThumbnail(media: media, more: post.mediaCount - 1, height: layout.thumbnail)
            .padding(.top, 3)
        } else if post.mediaCount > 0 {
          Label("\(post.mediaCount)", systemImage: "photo")
            .font(Theme.text(12.5, weight: .medium))
            .foregroundStyle(Theme.textTertiary)
        }
        if post.kind != .repost { counts }
      }
    }
    .padding(.vertical, layout.compact ? 8 : 11)
    .accessibilityElement(children: .combine)
  }

  private var nameLine: some View {
    HStack(spacing: 5) {
      Text(author.map { $0.name.isEmpty ? ($0.username.isEmpty ? "—" : $0.username) : $0.name } ?? "…")
        .font(Theme.text(layout.compact ? 14.5 : 15.5, weight: .bold))
        .foregroundStyle(Theme.textPrimary)
        .lineLimit(1)
        .layoutPriority(1)
      if post.kind == .repost, let original = post.repostOf {
        Image(systemName: "arrow.2.squarepath").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.battery)
        Text("@" + original).font(Theme.text(13.5)).foregroundStyle(Theme.textTertiary).lineLimit(1)
      } else if let username = author?.username, !username.isEmpty {
        Text("@" + username).font(Theme.text(13.5)).foregroundStyle(Theme.textTertiary).lineLimit(1)
      }
      Spacer(minLength: 4)
      if let created = post.created {
        Text(XFeedFormat.ago(created, now: now))
          .font(Theme.text(13, weight: .medium))
          .foregroundStyle(Theme.textTertiary)
          .lineLimit(1)
          .fixedSize()
      }
    }
  }

  @ViewBuilder
  private var counts: some View {
    if post.replies != nil || post.reposts != nil || post.likes != nil {
      HStack(spacing: layout.compact ? 12 : 16) {
        count("bubble.left", post.replies)
        count("arrow.2.squarepath", post.reposts)
        count("heart", post.likes)
      }
      .font(Theme.number(12.5, weight: .medium))
      .foregroundStyle(Theme.textTertiary)
      .padding(.top, 2)
    }
  }

  private func count(_ symbol: String, _ value: Int?) -> some View {
    HStack(spacing: 4) {
      Image(systemName: symbol).font(.system(size: 11.5, weight: .semibold))
      Text(XFeedFormat.count(value ?? 0))
    }
  }
}

private struct XAvatar: View {
  let author: XAuthor?
  let size: CGFloat

  var body: some View {
    XRemoteImage(url: author?.imageURL) {
      ZStack {
        Circle().fill(Theme.ink.opacity(0.10))
        Text(initial)
          .font(Theme.text(size * 0.42, weight: .bold))
          .foregroundStyle(Theme.textSecondary)
      }
    }
    .frame(width: size, height: size)
    .clipShape(Circle())
  }

  private var initial: String {
    let name = author?.name.isEmpty == false ? author!.name : author?.username ?? ""
    return name.first.map { String($0).uppercased() } ?? ""
  }
}

private struct XMediaThumbnail: View {
  let media: XMedia
  let more: Int
  let height: CGFloat

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
    Color.clear
      .frame(maxWidth: 560)
      .frame(height: height)
      .overlay {
        XRemoteImage(url: media.thumbnailURL) {
          ZStack {
            Theme.ink.opacity(0.06)
            Image(systemName: media.isVideo ? "film" : "photo").font(.system(size: 22)).foregroundStyle(Theme.textTertiary)
          }
        }
      }
      .clipShape(shape)
      .overlay(shape.strokeBorder(Theme.ink.opacity(0.08), lineWidth: 1))
      .overlay {
        if media.isVideo {
          Image(systemName: "play.fill")
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(Theme.ink)
            .frame(width: 40, height: 40)
            .background(Circle().fill(Theme.scrim.opacity(0.55)))
        }
      }
      .overlay(alignment: .bottomTrailing) {
        if more > 0 {
          Text("+\(more)")
            .font(Theme.number(13, weight: .bold))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(Capsule().fill(Theme.scrim.opacity(0.6)))
            .padding(6)
        }
      }
      .accessibilityLabel(media.altText ?? (media.isVideo ? tr("동영상", "Video") : tr("사진", "Photo")))
  }
}

enum XFeedFormat {
  /// "5m", "3h", "2d", then the date.
  static func ago(_ date: Date, now: Date) -> String {
    guard let ago = XTime.ago(date, now: now) else {
      let sameYear = Calendar.current.component(.year, from: date) == Calendar.current.component(.year, from: now)
      return date.formatted(sameYear ? .dateTime.month(.abbreviated).day() : .dateTime.year().month(.abbreviated).day())
    }
    switch ago.unit {
    case .minute: return ago.value == 0 ? tr("방금", "now") : tr("\(ago.value)분", "\(ago.value)m")
    case .hour: return tr("\(ago.value)시간", "\(ago.value)h")
    case .day: return tr("\(ago.value)일", "\(ago.value)d")
    }
  }

  static func updated(_ date: Date, now: Date) -> String {
    let minutes = Int(max(0, now.timeIntervalSince(date)) / 60)
    if minutes == 0 { return tr("방금 읽음", "Read just now") }
    if minutes < 60 { return tr("\(minutes)분 전에 읽음", "Read \(minutes) min ago") }
    return tr("\(date.formatted(date: .omitted, time: .shortened))에 읽음", "Read at \(date.formatted(date: .omitted, time: .shortened))")
  }

  /// 999, 1.2K, 34K, 1.5M.
  static func count(_ n: Int) -> String {
    func short(_ value: Double, _ unit: String) -> String {
      let text = value < 10 ? String(format: "%.1f", value) : String(format: "%.0f", value)
      return (text.hasSuffix(".0") ? String(text.dropLast(2)) : text) + unit
    }
    if n < 1000 { return "\(max(n, 0))" }
    if n < 1_000_000 { return short(Double(n) / 1000, "K") }
    return short(Double(n) / 1_000_000, "M")
  }

  /// "$0.045", "$4.80", "$12".
  static func dollars(_ value: Double) -> String {
    String(format: value < 1 ? "$%.3f" : value < 10 ? "$%.2f" : "$%.0f", value)
  }
}
