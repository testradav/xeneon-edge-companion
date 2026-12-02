import SwiftUI

/// A photo and video widget's settings: its file or Photos album, and how it is shown.
struct MediaSection: View {
  let slotID: UUID
  @ObservedObject var store: SettingsStore
  @State private var choosingAlbum = false

  var body: some View {
    let key = slotID.uuidString
    let item = store.settings.mediaItems[key]
    let album = store.settings.photoAlbums[key]
    Section(tr("사진·영상 위젯", "Photo & video widget")) {
      HStack(spacing: 10) {
        Image(systemName: album == nil ? "photo" : "photo.stack").foregroundStyle(.secondary)
        Text(album?.title ?? item?.originalName ?? tr("파일 없음", "No file")).lineLimit(1).truncationMode(.middle)
        Spacer()
        Button(tr("파일 선택…", "Choose file…")) { MediaLibrary.choose(for: slotID) }.fixedSize()
        Button(tr("사진 앨범…", "Photos album…")) { choosingAlbum = true }.fixedSize()
      }
      .sheet(isPresented: $choosingAlbum) { PhotoAlbumPicker(slotID: slotID) }
      if item != nil || album != nil {
        Picker(tr("맞춤", "Fit"), selection: Binding(
          get: { store.settings.photoAlbums[key]?.fill ?? store.settings.mediaItems[key]?.fill ?? true },
          set: {
            store.settings.photoAlbums[key]?.fill = $0
            store.settings.mediaItems[key]?.fill = $0
          })) {
          Text(tr("채우기", "Fill")).tag(true)
          Text(tr("맞추기", "Fit")).tag(false)
        }
        .pickerStyle(.segmented)
      }
      if let album {
        Picker(tr("사진 전환", "Change every"), selection: Binding(
          get: { album.interval },
          set: { store.settings.photoAlbums[key]?.interval = $0 })) {
          ForEach(PhotoAlbumItem.intervals, id: \.self) { Text(Self.intervalTitle($0)).tag($0) }
        }
        Toggle(tr("무작위 순서", "Shuffle"), isOn: Binding(
          get: { album.shuffle },
          set: { store.settings.photoAlbums[key]?.shuffle = $0 }))
      }
    }
  }

  static func intervalTitle(_ seconds: Double) -> String {
    let s = Int(seconds)
    if s < 60 { return tr("\(s)초", "\(s) seconds") }
    if s == 60 { return tr("1분", "1 minute") }
    if s < 3600 { return tr("\(s / 60)분", "\(s / 60) minutes") }
    return tr("1시간", "1 hour")
  }
}
