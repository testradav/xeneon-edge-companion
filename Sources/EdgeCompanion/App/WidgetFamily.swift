import EdgeCore

/// The groups widgets are listed in when adding one, in this order. A family without widgets isn't
/// shown, so one can be declared here before its first widget exists.
enum WidgetFamily: String, CaseIterable, Identifiable {
  case monitors, time, weather, photos, music, web, news, social, finance, home, developer, controls, layout
  var id: String { rawValue }

  /// The widgets of this family that can be added, in the order of `WidgetKind`.
  var kinds: [WidgetKind] { Self.members[self] ?? [] }

  private static let members = Dictionary(grouping: WidgetKind.allCases.filter(\.isAvailable), by: \.family)

  var title: String {
    switch self {
    case .monitors: return tr("모니터", "Monitors")
    case .time: return tr("시간·날짜", "Time & date")
    case .weather: return tr("날씨", "Weather")
    case .photos: return tr("사진·영상", "Photos & video")
    case .music: return tr("음악·소리", "Music & sound")
    case .web: return tr("웹페이지", "Web pages")
    case .news: return tr("뉴스", "News")
    case .social: return tr("소셜", "Social")
    case .finance: return tr("금융", "Finance")
    case .home: return tr("집", "Home")
    case .developer: return tr("개발", "Developer")
    case .controls: return tr("Mac 제어", "Mac controls")
    case .layout: return tr("배치", "Layout")
    }
  }

  var symbol: String {
    switch self {
    case .monitors: return "gauge.with.dots.needle.50percent"
    case .time: return "clock"
    case .weather: return "cloud.sun"
    case .photos: return "photo.on.rectangle.angled"
    case .music: return "music.note"
    case .web: return "globe"
    case .news: return "newspaper"
    case .social: return "bubble.left.and.bubble.right"
    case .finance: return "chart.line.uptrend.xyaxis"
    case .home: return "house"
    case .developer: return "chevron.left.forwardslash.chevron.right"
    case .controls: return "switch.2"
    case .layout: return "square.dashed"
    }
  }
}

extension WidgetKind {
  /// Where the widget is listed. Without a default, so a new widget has to pick its family.
  var family: WidgetFamily {
    switch self {
    case .cpu: return .monitors
    case .gpu: return .monitors
    case .memory: return .monitors
    case .network: return .monitors
    case .sensors: return .monitors
    case .battery: return .monitors
    case .system: return .monitors
    case .monitor, .temperatures, .chipClocks, .energy, .memoryPressure, .storage, .networkQuality, .activity, .batteryDetail, .diagnostics: return .monitors
    case .clock: return .time
    case .timer: return .time
    case .calendar: return .time
    case .weather: return .weather
    case .media: return .photos
    case .spotify: return .music
    case .volume: return .music
    case .web: return .web
    case .discord: return .social
    case .stocks: return .finance
    case .homeTemperature: return .home
    case .smartThings: return .home
    case .xFeed: return .news
    case .terminal: return .developer
    case .aiUsage: return .developer
    case .launcher: return .controls
    case .sleep: return .controls
    case .spacer: return .layout
    }
  }

  /// One line on what the widget shows, for the list. Its words can be searched for.
  var summary: String {
    switch self {
    case .cpu: return tr("전체와 코어별 CPU 사용률", "CPU load, overall and per core")
    case .gpu: return tr("GPU 사용률과 그래프", "GPU load with a graph")
    case .memory: return tr("앱, 고정, 압축 메모리 사용량", "Memory in use: apps, wired and compressed")
    case .network: return tr("네트워크와 디스크의 속도", "Network and disk activity")
    case .sensors: return tr("CPU·GPU 온도와 팬 속도", "CPU and GPU temperatures, fan speed")
    case .battery: return tr("전원과 블루투스 기기 배터리", "Power, and Bluetooth device batteries")
    case .system: return tr("칩, macOS, 가동 시간, CPU를 많이 쓰는 앱", "Chip, macOS, uptime and the busiest apps")
    case .clock: return tr("디지털·아날로그·플립·이진 시계, 세계 시계, Apple Music", "Digital, analog, flip or binary; world clocks; Apple Music")
    case .timer: return tr("1분씩 조절하는 카운트다운", "A countdown you adjust by the minute")
    case .calendar: return tr("다가오는 일정과 달력", "Upcoming events and a month")
    case .weather: return tr("고른 지역의 현재 날씨와 예보", "Current weather and forecast for a place")
    case .media: return tr("사진, GIF, 영상 또는 사진 앱 앨범", "A photo, GIF or video, or an Apple Photos album")
    case .spotify: return tr("재생 중인 곡, 재생 버튼과 볼륨", "The current track, playback buttons and volume")
    case .volume: return tr("볼륨과 출력 장치", "Volume and output device")
    case .web: return tr("원하는 주소의 웹페이지", "Any address you set")
    case .discord: return tr("음성 통화 상태와 참여자", "Voice calls and who is in them")
    case .stocks: return tr("주식, 지수, 환율, 암호화폐 시세", "Stocks, indices, currencies and crypto")
    case .homeTemperature: return tr("단축어로 읽는 실내 온도", "Indoor temperature from a shortcut")
    case .smartThings: return tr("SmartThings 조명, 플러그, 도어락, 온도 조절기와 장면", "SmartThings lights, plugs, locks, thermostats and scenes")
    case .xFeed: return tr("내 X 계정의 홈 타임라인 (X API, 사용한 만큼 요금)", "Your X account's home timeline (X API, pay-per-use)")
    case .terminal: return tr("전체 높이의 터미널", "A full-height terminal")
    case .aiUsage: return tr("Claude Code, Codex, Grok 사용 한도", "Claude Code, Codex and Grok usage limits")
    case .launcher: return tr("앱, 웹사이트, 명령 실행", "Opens apps, websites and commands")
    case .sleep: return tr("Mac을 깨어 있게 하거나 잠재우기", "Keeps the Mac awake or puts it to sleep")
    case .monitor: return tr("CPU, GPU, 메모리, 온도, 전력, 디스크, 네트워크를 한 위젯에, 경보 포함", "CPU, GPU, memory, heat, power, disk and network in one, with alarms")
    case .temperatures: return tr("코어, GPU, SSD, 배터리, 케이스 등 모든 온도와 경보", "Every zone: cores, GPU, SSD, battery, case; with alarms")
    case .chipClocks: return tr("성능·효율 코어와 GPU의 실제 클럭", "Live clocks of the CPU clusters and the GPU")
    case .energy: return tr("어댑터, 배터리, GPU, 앱별 전력", "Watts from the adapter, battery, GPU and each app")
    case .memoryPressure: return tr("압박, 스왑, 압축률, 메모리를 많이 쓰는 앱", "Pressure, swap, compression and the biggest apps")
    case .storage: return tr("볼륨, 초당 작업, 지연, SSD 수명과 SMART", "Volumes, operations, latency, SSD wear and SMART")
    case .networkQuality: return tr("핑, 지터, 패킷 손실, Wi-Fi 신호, 링크 속도", "Ping, jitter, packet loss, Wi-Fi signal, link speed")
    case .activity: return tr("앱별 CPU, 메모리, 디스크, 전력", "Each app's CPU, memory, disk and power")
    case .batteryDetail: return tr("전압, 전류, 용량, 사이클, 어댑터", "Voltage, current, capacity, cycles and adapter")
    case .diagnostics: return tr("모든 점검 항목과 충돌·패닉 보고", "Every check against its limit, crashes and panics")
    case .spacer: return tr("위젯 사이의 빈 칸", "A gap between widgets")
    }
  }

  /// The raw values let a widget be found by its English name in any language.
  func matches(_ query: String) -> Bool {
    WidgetSearch.matches(query, in: [title, summary, family.title, rawValue, family.rawValue])
  }
}
