import AppKit
import EdgeCore
import SwiftUI

/// The SmartThings widget's settings on the back of the widget: location, scenes and which devices
/// it shows. Connecting needs keys from a browser, so that is done on the Mac.
struct SmartThingsSettings: View {
  let slotID: UUID
  @Binding var options: WidgetOptions
  @ObservedObject private var service = SmartThingsService.shared

  var body: some View {
    TouchGroup(title: "SmartThings") {
      TouchRow {
        Text(tr("상태", "Status"))
        Spacer(minLength: 8)
        Text(SmartThingsSection.status(service)).foregroundStyle(Theme.textSecondary).lineLimit(2)
      }
      if service.isConnected {
        TouchButton(title: tr("연결 해제", "Disconnect"), symbol: "link") { service.disconnect() }
      } else {
        TouchNote(tr("연결하려면 브라우저에서 키나 토큰을 복사해 와야 해서 Mac에서 설정해요.", "Connecting needs keys or a token copied from a browser, so it is set up on the Mac."))
        TouchButton(title: tr("Mac에서 설정 열기", "Open Settings on the Mac"), symbol: "macwindow") {
          WidgetFlip.releaseKeyboard()
          (NSApp.delegate as? AppDelegate)?.showSettings(widget: slotID)
        }
      }
    }
    if service.isConnected {
      TouchGroup(title: tr("이 위젯", "This widget")) {
        if service.locations.count > 1 {
          TouchChoice(tr("위치", "Location"),
                      options: [(title: tr("모든 위치", "All locations"), value: "")] + service.locations.map { (title: $0.name, value: $0.id) },
                      selection: $options.smartThingsLocation)
        }
        TouchToggle(title: tr("장면 보여 주기", "Show scenes"), isOn: $options.smartThingsScenes)
      }
      TouchGroup(title: tr("보여 줄 기기", "Devices shown")) {
        let location = options.smartThingsLocation.isEmpty ? nil : options.smartThingsLocation
        let devices = SmartThingsBoard.devices(service.devices, rooms: service.rooms, location: location, room: nil, hidden: [])
        if devices.isEmpty {
          TouchNote(service.loaded ? tr("기기가 없어요", "No devices") : tr("불러오는 중…", "Loading…"))
        }
        ForEach(devices) { device in
          TouchToggle(title: title(device), isOn: visible(device.id))
        }
      }
      .onAppear { service.refreshIfStale() }
    }
  }

  private func title(_ device: SmartThingsDevice) -> String {
    guard let room = device.roomID.flatMap({ r in service.rooms.first { $0.id == r }?.name }) else { return device.label }
    return "\(device.label) · \(room)"
  }

  private func visible(_ id: String) -> Binding<Bool> {
    Binding(
      get: { !options.smartThingsHidden.contains(id) },
      set: { show in
        options.smartThingsHidden.removeAll { $0 == id }
        if !show { options.smartThingsHidden.append(id) }
      })
  }
}
