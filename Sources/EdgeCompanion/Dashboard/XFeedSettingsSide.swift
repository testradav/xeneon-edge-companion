import AppKit
import EdgeCore
import SwiftUI

/// The X feed widget's settings on the back of the widget: what it leaves out, thumbnails, how often
/// it reads, and today's reads. The Client ID is pasted on the Mac.
struct XFeedSettings: View {
  let slotID: UUID
  @Binding var options: WidgetOptions
  @ObservedObject private var service = XFeedService.shared

  var body: some View {
    TouchGroup(title: "X") {
      TouchRow {
        Text(tr("상태", "Status"))
        Spacer(minLength: 8)
        Text(XFeedSection.status(service)).foregroundStyle(Theme.textSecondary).lineLimit(2).multilineTextAlignment(.trailing)
      }
      switch service.connection {
      case .connected:
        TouchButton(title: tr("연결 해제", "Disconnect"), symbol: "link") { service.disconnect() }
      case .waitingForBrowser:
        TouchButton(title: tr("취소", "Cancel"), symbol: "xmark") { service.cancelConnect() }
      case .connecting:
        EmptyView()
      case .off, .failed, .reconnect:
        if service.clientID.isEmpty {
          TouchNote(tr("연결하려면 X 앱의 Client ID가 필요해서 Mac에서 설정해요.", "Connecting needs your X app's Client ID, so it is set up on the Mac."))
          TouchButton(title: tr("Mac에서 설정 열기", "Open Settings on the Mac"), symbol: "macwindow") {
            WidgetFlip.releaseKeyboard()
            (NSApp.delegate as? AppDelegate)?.showSettings(widget: slotID)
          }
        } else {
          TouchButton(title: service.connection == .reconnect ? tr("다시 연결", "Reconnect") : tr("X 연결", "Connect X"), symbol: "link") { service.connect() }
          TouchNote(tr("Mac의 브라우저에서 X 로그인 페이지가 열려요.", "Opens X's sign-in page in the browser on the Mac."))
        }
      }
    }
    TouchGroup(title: tr("이 위젯", "This widget")) {
      TouchToggle(title: tr("답글 숨기기", "Hide replies"), isOn: $options.xFeed.hideReplies)
      TouchToggle(title: tr("재게시 숨기기", "Hide reposts"), isOn: $options.xFeed.hideReposts)
      TouchToggle(title: tr("사진과 동영상 미리 보기", "Image and video thumbnails"), isOn: $options.xFeed.images)
      TouchChoice(tr("새로 읽는 간격", "Read new posts every"),
                  options: XFeedInterval.allCases.map { (title: tr("\($0.rawValue)분", "\($0.rawValue) min"), value: $0) },
                  selection: $options.xFeed.interval)
      TouchNote(XFeedSection.widgetCostNote(options.xFeed))
    }
    TouchGroup(title: tr("비용", "Cost")) {
      TimelineView(.everyMinute) { context in
        TouchRow {
          Text(tr("오늘 읽은 게시물 (UTC)", "Posts loaded today (UTC)"))
          Spacer(minLength: 8)
          Text(XFeedSection.usageText(service.usage, now: context.date)).font(Theme.number(18)).foregroundStyle(Theme.textSecondary)
        }
      }
      TouchNote(tr("어림한 값이에요. 실제 청구액은 X 개발자 콘솔에 있어요.", "An estimate; X's Developer Console has the real bill."))
    }
  }
}
