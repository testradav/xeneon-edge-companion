import AppKit
import EdgeCore
import SwiftUI

/// The X account (shared by every X feed widget), this widget's options, and what today's reads cost.
struct XFeedSection: View {
  @ObservedObject var store: SettingsStore
  @Binding var options: WidgetOptions
  @ObservedObject private var service = XFeedService.shared
  @State private var clientID = ""
  @State private var showSteps = false

  var body: some View {
    Section(tr("X 피드", "X feed")) {
      Text(tr("내 X 계정의 홈 타임라인(팔로우하는 계정의 게시물)을 보여 줘요. 내 X 개발자 앱으로 X API를 쓰고, X는 읽은 게시물마다 요금을 받아요(사용한 만큼 결제). 위젯이 화면에 있을 때만 정해 둔 간격마다 새 게시물을 최대 10개 읽어요.",
              "Shows your X account's home timeline, the posts of the accounts you follow. It uses the X API through your own X developer app, and X charges for every post read (pay-per-use). New posts are read only while the widget is on screen, at most 10 at a time, at the interval you set."))
        .font(.caption).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      LabeledContent(tr("상태", "Status")) { Text(Self.status(service)).foregroundStyle(statusColor).multilineTextAlignment(.trailing) }
      HStack(spacing: 10) {
        Text("Client ID")
          .font(.callout.weight(.medium))
          .frame(width: 96, alignment: .leading)
        TextField("", text: $clientID, prompt: Text(tr("OAuth 2.0 Client ID", "OAuth 2.0 Client ID")))
          .textFieldStyle(.roundedBorder)
          .font(.system(.body, design: .monospaced))
          .labelsHidden()
          .disabled(service.isConnected)
          .onSubmit(save)
          .onChange(of: clientID) { save() }
      }
      .padding(10)
      .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
      LabeledContent(tr("콜백 URL", "Callback URL")) {
        HStack {
          Text(XOAuth.redirectURI).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
          Button(tr("복사", "Copy")) { copy(XOAuth.redirectURI) }
        }
      }
      HStack {
        Button(tr("X 개발자 콘솔 열기", "Open X Developer Console")) { NSWorkspace.shared.open(XFeedService.consoleURL) }
        Spacer()
        switch service.connection {
        case .connected:
          Button(tr("연결 해제", "Disconnect")) { service.disconnect() }
        case .waitingForBrowser:
          Button(tr("취소", "Cancel")) { service.cancelConnect() }
        case .connecting:
          ProgressView().controlSize(.small)
        case .off, .failed, .reconnect:
          if service.account != nil {
            Button(tr("연결 해제", "Disconnect")) { service.disconnect() }
          }
          Button(service.connection == .reconnect ? tr("다시 연결", "Reconnect") : tr("X 연결", "Connect X")) {
            save()
            service.connect()
          }
          .disabled(clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }
      DisclosureGroup(tr("연결 방법", "How to connect"), isExpanded: $showSteps) {
        VStack(alignment: .leading, spacing: 8) {
          step(1, tr("console.x.com에 X 계정으로 로그인하고 내 앱을 열어요. 없으면 하나 만들어요.",
                     "Sign in at console.x.com with your X account and open your app, or create one."))
          step(2, tr("User authentication settings에서 OAuth 2.0을 켜고, 앱 종류는 Native App, 권한은 Read로 해요. 콜백 URL에는 위의 \(XOAuth.redirectURI)를 그대로 넣어요.",
                     "Under User authentication settings, turn on OAuth 2.0 with app type Native App and Read permission, and add the callback URL \(XOAuth.redirectURI) exactly."))
          step(3, tr("결제(billing)에서 지출 한도를 정해 둬요.", "Set a spending limit under billing."))
          step(4, tr("OAuth 2.0 Client ID를 복사해 위에 붙여 넣어요. API Key, Secret, Bearer Token이 아니에요.",
                     "Copy the OAuth 2.0 Client ID (not the API key, secret or bearer token) and paste it here."))
          step(5, tr("X 연결을 누르고 브라우저에서 허용해요.", "Click Connect X and allow access in the browser."))
          Text(tr("Client Secret은 필요 없어요(PKCE). 토큰은 로그인 키체인에 저장돼요. 처음 연결할 때 내 계정 정보를 한 번 읽어요.",
                  "No client secret is needed (PKCE). Tokens are kept in the login keychain. Connecting reads your account's name once."))
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 6)
      }
      Text(tr("이 연결은 모든 X 피드 위젯이 함께 써요.", "All X feed widgets share this connection."))
        .font(.caption).foregroundStyle(.secondary)
    }
    .onAppear {
      clientID = store.settings.xClientID
      showSteps = !service.isConnected
    }

    Section(tr("이 위젯", "This widget")) {
      Toggle(tr("답글 숨기기", "Hide replies"), isOn: $options.xFeed.hideReplies)
      Toggle(tr("재게시 숨기기", "Hide reposts"), isOn: $options.xFeed.hideReposts)
      Toggle(tr("사진과 동영상 미리 보기", "Show image and video thumbnails"), isOn: $options.xFeed.images)
      Picker(tr("새로 읽는 간격", "Read new posts every"), selection: $options.xFeed.interval) {
        ForEach(XFeedInterval.allCases, id: \.self) { Text(tr("\($0.rawValue)분", "\($0.rawValue) min")).tag($0) }
      }
      Text(Self.widgetCostNote(options.xFeed))
        .font(.caption).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    Section(tr("비용", "Cost")) {
      TimelineView(.everyMinute) { context in
        LabeledContent(tr("오늘 읽은 게시물 (UTC)", "Posts loaded today (UTC)")) {
          Text(Self.usageText(service.usage, now: context.date)).monospacedDigit()
        }
        let c = service.usage.counts(at: context.date)
        if c.users > 0 || c.media > 0 {
          LabeledContent(tr("함께 읽은 것", "Also read")) {
            Text(tr("프로필 \(c.users)개 · 미디어 \(c.media)개", "\(c.users) profiles · \(c.media) media")).monospacedDigit()
          }
        }
      }
      Text(tr("게시물 1개 $0.005, 사용자 1명 $0.010, 미디어 1개 $0.005로 어림한 값이에요. 같은 UTC 날짜에 다시 읽은 것은 X가 다시 청구하지 않아서 한 번만 세고, UTC 자정에 0으로 돌아가요. 실제 청구액은 X 개발자 콘솔에서 확인해 주세요.",
              "An estimate at $0.005 a post, $0.010 a user and $0.005 a media object. X doesn't charge again for what it already returned that UTC day, so each counts once, and the count starts over at UTC midnight. X's Developer Console has the real bill."))
        .font(.caption).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func save() {
    store.settings.xClientID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private func copy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
  }

  private func step(_ n: Int, _ text: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Text("\(n)").font(.caption.bold()).foregroundStyle(.secondary).frame(width: 14)
      Text(text).font(.callout).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
    }
  }

  private var statusColor: Color {
    switch service.connection {
    case .connected: return .green
    case .failed, .reconnect: return .orange
    default: return .secondary
    }
  }

  static func status(_ service: XFeedService) -> String {
    switch service.connection {
    case .off: return tr("연결 안 됨", "Not connected")
    case .waitingForBrowser: return tr("브라우저에서 허용을 기다리는 중", "Waiting for you to allow access in the browser")
    case .connecting: return tr("연결하는 중…", "Connecting…")
    case .connected:
      guard let account = service.account else { return tr("연결됨 · 계정은 다음에 읽을 때 확인해요", "Connected · the account is read with the next posts") }
      return tr("연결됨 · @\(account.username)", "Connected · @\(account.username)")
    case .reconnect: return tr("다시 연결해 주세요 (X가 로그인을 받아 주지 않아요)", "Reconnect (X no longer accepts the sign-in)")
    case let .failed(message): return tr("연결 실패: \(message)", "Failed: \(message)")
    }
  }

  /// "12, about $0.06".
  static func usageText(_ usage: XUsageDay, now: Date) -> String {
    let posts = usage.counts(at: now).posts
    let cost = XFeedFormat.dollars(usage.cost(at: now))
    return tr("\(posts)개, 약 \(cost)", "\(posts), about \(cost)")
  }

  /// The most a widget can cost a day, so the choices can be weighed.
  static func widgetCostNote(_ options: XFeedOptions) -> String {
    let posts = XFeedPace.postsPerDay(interval: options.interval)
    let dollars = XFeedFormat.dollars(Double(posts) * XUsageDay.postPrice)
    var note = tr("하루 종일 화면에 두면 많아야 게시물 \(posts)개(약 \(dollars))를 읽어요. 새 게시물이 적으면 훨씬 적어요. 숨긴 답글과 재게시는 X가 빼고 보내서 요금이 들지 않아요.",
                  "On screen all day, it reads at most \(posts) posts (about \(dollars)); far fewer when there are fewer new posts. Hidden replies and reposts are left out by X, so they cost nothing.")
    if options.images {
      note += " " + tr("미리 보기는 사진이나 동영상마다 미디어 읽기로 따로 청구될 수 있어요.", "Thumbnails can be charged as a media read each.")
    }
    note += " " + tr("같은 설정의 위젯은 한 번 읽은 것을 함께 써요.", "Widgets with the same settings share one set of reads.")
    return note
  }
}
