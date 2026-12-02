import EdgeCore
import SwiftUI

/// A monitor's settings on its back: the same as `MonitorSection`, sized for a finger.
struct MonitorSettings: View {
  let kind: WidgetKind
  @Binding var options: WidgetOptions

  var body: some View {
    if kind == .networkQuality {
      TouchGroup(title: kind.title) {
        TouchChoice(tr("핑 대상", "Ping"), options: PingTarget.allCases.map { ($0.title, $0) }, selection: $options.pingTarget)
        TouchNote(PingTarget.note)
      }
    }
    if kind == .activity {
      TouchGroup(title: kind.title) {
        TouchChoice(tr("정렬", "Sort by"), options: ActivitySort.allCases.map { ($0.title, $0) }, selection: $options.activitySort)
      }
    }
    TouchGroup(title: tr("경보", "Alarms")) {
      TouchToggle(title: tr("한도를 넘으면 경보", "Alarm when a limit is crossed"), isOn: $options.alarms.isOn)
      if options.alarms.isOn {
        TouchChoice(tr("넘은 채로 있어야 하는 시간", "After being over for"), options: AlarmSettings.delays.map { (AlarmSettings.title(ofDelay: $0), $0) },
                    selection: $options.alarms.delay)
        TouchToggle(title: tr("소리", "Sound"), isOn: $options.alarms.sound)
        TouchToggle(title: tr("다른 페이지를 볼 때 배너로 알림", "Banner while another page is showing"), isOn: $options.alarms.banner)
        TouchNote(AlarmSettings.note)
      }
    }
    if options.alarms.isOn {
      TouchGroup(title: tr("한도", "Limits")) {
        ForEach(kind.alarmMetrics, id: \.self) { metric in
          TouchToggle(title: metric.title, isOn: $options.alarms[metric].isOn)
          if options.alarms[metric].isOn {
            LimitStepper(metric: metric, level: .warning, limit: $options.alarms[metric])
            LimitStepper(metric: metric, level: .critical, limit: $options.alarms[metric])
          }
        }
        if options.alarms.hasOwnLimits {
          TouchButton(title: tr("기본 한도로 되돌리기", "Reset to the default limits"), symbol: "arrow.uturn.backward") { options.alarms.resetLimits() }
        }
      }
    }
  }
}

/// One limit with single steps and, where the range is long, steps of five.
private struct LimitStepper: View {
  let metric: AlarmMetric
  let level: AlarmLevel
  @Binding var limit: AlarmLimit

  var body: some View {
    let rule = metric.rule
    let isLong = (rule.range.upperBound - rule.range.lowerBound) / rule.step > 10
    TouchRow {
      Image(systemName: level.symbol).font(.system(size: 17, weight: .bold)).foregroundStyle(level.color)
      Text(level.title).foregroundStyle(Theme.textSecondary).lineLimit(1)
      Spacer(minLength: 4)
      if isLong { button("chevron.left.2", -5) }
      button("minus", -1)
      Text(metric.formatLimit(level == .critical ? limit.critical : limit.warning))
        .font(Theme.number(17)).lineLimit(1).minimumScaleFactor(0.7).frame(width: 98)
      button("plus", 1)
      if isLong { button("chevron.right.2", 5) }
    }
    .padding(.leading, 18)
  }

  private func button(_ symbol: String, _ steps: Int) -> some View {
    let next = limit.moving(level, by: steps, rule: metric.rule)
    return Button { if let next { limit = next } } label: {
      Image(systemName: symbol)
        .font(.system(size: 16, weight: .bold))
        .foregroundStyle(next == nil ? Theme.textTertiary.opacity(0.5) : Theme.textPrimary)
        .frame(width: 50, height: 46)
        .background(Capsule().fill(Theme.ink.opacity(next == nil ? 0.03 : 0.10)))
        .contentShape(Capsule())
    }
    .buttonStyle(PressableStyle())
    .disabled(next == nil)
    .accessibilityLabel(steps > 0 ? tr("올리기", "Raise") : tr("내리기", "Lower"))
  }
}
