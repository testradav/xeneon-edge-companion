import AppKit
import EdgeCore
import Photos
import SwiftUI

/// Steps through the photos of one media widget's album. It runs only while the widget is on
/// screen, and is kept per widget so that turning dashboard pages comes back to the same photo.
/// A tap brings up actions on the photo on screen; the slideshow holds still while they're up.
@MainActor final class PhotoSlideshow: ObservableObject {
  enum Status { case loading, noAccess, missing, empty, unavailable }

  struct Frame {
    let id: Int
    let image: NSImage
    let photo: PhotosLibrary.Photo
    var isFavorite: Bool
  }

  /// A short line saying what an action did.
  struct Notice: Equatable {
    let id = UUID()
    let text: String
    let isError: Bool
  }

  /// The photo on screen; `status` says why while there is none.
  @Published private(set) var frame: Frame?
  @Published private(set) var status = Status.loading
  /// Another photo is on its way.
  @Published private(set) var isLoading = false
  /// The actions on the photo on screen are up.
  @Published private(set) var actionsShown = false
  /// Stopped on this photo with Pause, until Play.
  @Published private(set) var isPaused = false
  /// A change to the library is under way.
  @Published private(set) var isChanging = false
  @Published private(set) var notice: Notice?
  @Published private var history = SlideshowHistory<PhotosLibrary.Photo.Ref>()

  var canGoBack: Bool { history.previous != nil }

  private static var all: [UUID: PhotoSlideshow] = [:]

  static func of(_ slotID: UUID) -> PhotoSlideshow {
    if let existing = all[slotID] { return existing }
    let new = PhotoSlideshow()
    all[slotID] = new
    return new
  }

  /// Forgets the slideshows of widgets that no longer show an album.
  static func prune(keeping slots: Set<String>) {
    all = all.filter { slots.contains($0.key.uuidString) }
  }

  /// How long a photo may take to arrive from iCloud before the preview on this Mac is used.
  private static let downloadTimeout: TimeInterval = 20
  /// The album is read again this often, to pick up added and removed photos.
  private static let refetchInterval: TimeInterval = 300
  /// The actions go away after this long without a touch.
  private static let actionsTimeout: TimeInterval = 10
  private static let noticeDuration: TimeInterval = 3

  private var album: PhotoAlbumItem?
  private var targetSize = CGSize.zero
  private var viewers = 0
  private var photos: PhotosLibrary.PhotoSet?
  private var fetchedAt = Date.distantPast
  private var order = SlideshowOrder()
  private var timer: Timer?
  private var actionsTimer: Timer?
  private var noticeTimer: Timer?
  /// Bumped to make callbacks of an abandoned load do nothing.
  private var generation = 0
  private var request: PHImageRequestID?
  private var observer: NSObjectProtocol?

  private var isRunning: Bool { viewers > 0 && !TelemetryHub.shared.isSuspended }
  /// Kept on the photo on screen rather than moving on by itself.
  private var isHeld: Bool { isPaused || actionsShown }

  private init() {
    observer = NotificationCenter.default.addObserver(forName: .edgeDashboardSuspensionChanged, object: nil, queue: .main) { [weak self] _ in
      MainActor.assumeIsolated { self?.update() }
    }
  }

  deinit {
    if let observer { NotificationCenter.default.removeObserver(observer) }
  }

  func retain() {
    viewers += 1
    update()
  }

  func release() {
    viewers = max(0, viewers - 1)
    if viewers == 0 { hideActions() }
    update()
  }

  /// `size` is in pixels.
  func configure(_ new: PhotoAlbumItem, size: CGSize) {
    targetSize = size
    let old = album
    album = new
    if old?.collectionID != new.collectionID {
      closeActions()
      abandonLoad()
      stopTimer()
      photos = nil
      order = SlideshowOrder()
      history = SlideshowHistory()
      isPaused = false
      frame = nil
      status = .loading
    } else if old?.interval != new.interval {
      stopTimer()
    }
    update()
  }

  // MARK: Moving between photos

  /// Shows the next photo now: the one that came after this one before going back, or a new one.
  func advance() {
    guard begin() else { return }
    showFollowing()
  }

  /// Shows the photo before this one again.
  func goBack() {
    guard canGoBack, begin() else { return }
    showPrevious()
  }

  /// Starts a step to another photo; false when one is already under way or there is no access.
  private func begin() -> Bool {
    guard album != nil, isRunning, !isLoading else { return false }
    stopTimer()
    isLoading = true
    generation += 1
    let current = generation
    guard PhotosLibrary.isAuthorized else {
      PhotosLibrary.requestAccess { [weak self] granted in
        guard let self, self.generation == current else { return }
        self.isLoading = false
        if granted { self.advance() } else { self.fail(.noAccess) }
      }
      return false
    }
    return true
  }

  private func showFollowing() {
    while let following = history.following {
      guard let photo = PhotosLibrary.photo(following.id) else {
        history.remove(at: following.index)
        continue
      }
      load(photo) { [weak self] shown in
        guard let self else { return }
        if shown {
          self.history.moved(to: following.index)
        } else {
          self.history.remove(at: following.index)
          self.showFollowing()
        }
      }
      return
    }
    showNew()
  }

  private func showPrevious() {
    while let previous = history.previous {
      guard let photo = PhotosLibrary.photo(previous.id) else {
        history.remove(at: previous.index)
        continue
      }
      load(photo) { [weak self] shown in
        guard let self else { return }
        if shown {
          self.history.moved(to: previous.index)
        } else {
          self.history.remove(at: previous.index)
          self.showPrevious()
        }
      }
      return
    }
    // None of the earlier photos is left; this one stays.
    isLoading = false
    schedule()
  }

  private func showNew() {
    guard let album else { return }
    if let photos, photos.count > 0, Date().timeIntervalSince(fetchedAt) < Self.refetchInterval {
      showNew(of: photos, attempts: 3)
      return
    }
    let current = generation
    let id = album.collectionID
    DispatchQueue.global(qos: .utility).async { [weak self] in
      let fetched = PhotosLibrary.photos(in: id)
      DispatchQueue.main.async {
        guard let self, self.generation == current else { return }
        self.photos = fetched
        self.fetchedAt = Date()
        if let fetched { self.showNew(of: fetched, attempts: 3) } else { self.fail(.missing) }
      }
    }
  }

  /// Draws the next photo of the album; one that can't be loaded is passed over, up to `attempts` in a row.
  private func showNew(of photos: PhotosLibrary.PhotoSet, attempts: Int) {
    guard let index = order.next(count: photos.count, shuffle: album?.shuffle ?? false), let photo = photos[index] else {
      fail(.empty)
      return
    }
    load(photo) { [weak self] shown in
      guard let self else { return }
      if shown {
        self.history.append(photo.ref)
      } else if attempts > 1 {
        self.showNew(of: photos, attempts: attempts - 1)
      } else {
        self.fail(.unavailable)
      }
    }
  }

  // MARK: Loading

  private func update() {
    guard isRunning, album != nil else {
      stopTimer()
      return
    }
    guard !isLoading, timer == nil else { return }
    if frame == nil { advance() } else { schedule() }
  }

  private func schedule() {
    stopTimer()
    guard isRunning, !isHeld, let album else { return }
    let t = Timer(timeInterval: max(album.interval, 3), repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.advance() }
    }
    t.tolerance = 0.5
    RunLoop.main.add(t, forMode: .common)
    timer = t
  }

  private func stopTimer() {
    timer?.invalidate()
    timer = nil
  }

  /// Loads `photo` and puts it on screen. `done` says whether that worked; when it didn't,
  /// nothing else has happened, so `done` can try another photo.
  private func load(_ photo: PhotosLibrary.Photo, done: @escaping @MainActor (Bool) -> Void) {
    generation += 1
    let current = generation
    let options = PHImageRequestOptions()
    // A preview arrives first when there is one, as a fallback for originals that can't be downloaded.
    options.deliveryMode = .opportunistic
    options.resizeMode = .fast
    options.isNetworkAccessAllowed = true
    var preview: NSImage?

    let finish: @MainActor (NSImage?) -> Void = { [weak self] image in
      guard let self, self.generation == current else { return }
      self.generation += 1
      self.request = nil
      if let image { self.show(image, photo) }
      done(image != nil)
    }

    // Aspect-fill size covers both ways of fitting, so switching between them needs no reload.
    request = PHImageManager.default().requestImage(for: photo.asset, targetSize: targetSize, contentMode: .aspectFill, options: options) { image, info in
      let isPreview = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
      // Always through the queue: a cached photo may be delivered before `request` is assigned.
      DispatchQueue.main.async {
        if isPreview { preview = image ?? preview } else { finish(image ?? preview) }
      }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.downloadTimeout) { [weak self] in
      guard let self, self.generation == current else { return }
      if let request = self.request { PHImageManager.default().cancelImageRequest(request) }
      finish(preview)
    }
  }

  private func show(_ image: NSImage, _ photo: PhotosLibrary.Photo) {
    isLoading = false
    withAnimation(.easeInOut(duration: 0.8)) {
      frame = Frame(id: generation, image: image, photo: photo, isFavorite: photo.asset.isFavorite)
    }
    schedule()
  }

  /// Keeps a photo already on screen if loading merely failed, and tries again later.
  private func fail(_ reason: Status) {
    isLoading = false
    status = reason
    if reason != .unavailable {
      frame = nil
      closeActions()
      isPaused = false
    }
    schedule()
  }

  private func abandonLoad() {
    generation += 1
    if let request { PHImageManager.default().cancelImageRequest(request) }
    request = nil
    isLoading = false
  }

  // MARK: Actions on the photo on screen

  func showActions() {
    guard frame != nil else { return }
    actionsShown = true
    stopTimer()
    keepActions()
  }

  /// Closes the actions; the slideshow goes on unless paused.
  func hideActions() {
    let wasShown = actionsShown
    closeActions()
    if wasShown { update() }
  }

  private func closeActions() {
    actionsTimer?.invalidate()
    actionsTimer = nil
    actionsShown = false
  }

  /// Keeps the actions up a while longer; called on every touch while they're up.
  func keepActions() {
    actionsTimer?.invalidate()
    let t = Timer(timeInterval: Self.actionsTimeout, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.hideActions() }
    }
    RunLoop.main.add(t, forMode: .common)
    actionsTimer = t
  }

  func togglePause() {
    isPaused.toggle()
    keepActions()
    if isPaused { stopTimer() } else { update() }
  }

  func toggleFavorite() {
    guard let frame, !isChanging, !isLoading, PhotosLibrary.canEdit(frame.photo) else { return }
    let favorite = !frame.isFavorite
    let id = frame.id
    perform({ PhotosLibrary.setFavorite(favorite, frame.photo, done: $0) }) { [weak self] in
      guard let self else { return }
      if self.frame?.id == id { self.frame?.isFavorite = favorite }
      (favorite ? PhotoSound.favorite : .unfavorite).play()
      self.say(favorite ? tr("즐겨찾기에 추가했어요", "Added to Favorites") : tr("즐겨찾기에서 뺐어요", "Removed from Favorites"))
    }
  }

  /// Takes the photo out of the album it came from (for a folder, the album in it) and moves on.
  func removeFromAlbum() {
    guard let frame, !isChanging, !isLoading, PhotosLibrary.canRemove(frame.photo) else { return }
    let photo = frame.photo
    let title = photo.album.localizedTitle ?? album?.title ?? ""
    perform({ PhotosLibrary.remove(photo, done: $0) }) { [weak self] in
      PhotoSound.removed.play()
      self?.say(tr("\(title)에서 제거했어요", "Removed from \(title)"))
      self?.forget(photo)
    }
  }

  /// Hides the photo in Photos, which takes it out of every album, and moves on.
  func hide() {
    guard let frame, !isChanging, !isLoading, PhotosLibrary.canEdit(frame.photo) else { return }
    let photo = frame.photo
    perform({ PhotosLibrary.hide(photo, done: $0) }) { [weak self] in
      PhotoSound.hidden.play()
      self?.say(tr("가렸어요. 사진 앱의 가려진 항목에 있어요", "Hidden. It's in Hidden in Photos"))
      self?.forget(photo)
    }
  }

  /// Runs `change` on the library, then `changed` once it went through.
  private func perform(_ change: (@escaping @MainActor (Error?) -> Void) -> Void, changed: @escaping @MainActor () -> Void) {
    isChanging = true
    keepActions()
    change { [weak self] error in
      guard let self else { return }
      self.isChanging = false
      // Read the album again before the next new photo, so it reflects the change.
      self.fetchedAt = .distantPast
      if error == nil {
        changed()
      } else {
        PhotoSound.failed.play()
        self.say(tr("사진 앱에서 바꾸지 못했어요", "Photos couldn't make that change"), isError: true)
      }
    }
  }

  /// The photo on screen left the album: the slideshow goes on with the one after it.
  private func forget(_ photo: PhotosLibrary.Photo) {
    if let index = photos?.index(of: photo) { order.removed(at: index) }
    history.removeAll(photo.ref)
    advance()
  }

  private func say(_ text: String, isError: Bool = false) {
    notice = Notice(text: text, isError: isError)
    noticeTimer?.invalidate()
    let t = Timer(timeInterval: Self.noticeDuration, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.notice = nil }
    }
    RunLoop.main.add(t, forMode: .common)
    noticeTimer = t
  }
}

/// A Photos album as a slideshow filling the card. Tap for actions on the photo on screen.
struct PhotoSlideshowView: View {
  let album: PhotoAlbumItem
  @ObservedObject var slideshow: PhotoSlideshow
  @Environment(\.displayScale) private var displayScale

  var body: some View {
    GeometryReader { geo in
      ZStack {
        CardSurface()
        if let frame = slideshow.frame {
          Image(nsImage: frame.image)
            .resizable()
            .aspectRatio(contentMode: album.fill ? .fill : .fit)
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .id(frame.id)
            .transition(.opacity)
        } else {
          placeholder
        }
        if slideshow.actionsShown, let frame = slideshow.frame {
          PhotoActions(slideshow: slideshow, subject: .init(frame, albumTitle: album.title), bottomInset: Self.bottomInset(width: geo.size.width))
            .transition(.opacity)
        } else {
          if slideshow.isPaused, slideshow.frame != nil { pausedBadge }
          if let notice = slideshow.notice {
            PhotoNotice(notice: notice)
              .padding(.horizontal, 14)
              .padding(.bottom, Self.bottomInset(width: geo.size.width))
              .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
          }
        }
      }
      .animation(.easeOut(duration: 0.2), value: slideshow.actionsShown)
      .animation(.easeOut(duration: 0.2), value: slideshow.notice)
      .onAppear {
        slideshow.configure(album, size: pixels(geo.size))
        slideshow.retain()
      }
      .onDisappear { slideshow.release() }
      .onChange(of: album) { _, new in slideshow.configure(new, size: pixels(geo.size)) }
      .onChange(of: geo.size) { _, size in slideshow.configure(album, size: pixels(size)) }
    }
    .clipShape(Theme.cardShape)
    .contentShape(Rectangle())
    .onTapGesture {
      if slideshow.actionsShown {
        slideshow.hideActions()
      } else if slideshow.frame != nil {
        slideshow.showActions()
      } else {
        // Nothing to act on yet: try loading again.
        slideshow.advance()
      }
    }
  }

  /// How far above the bottom edge the controls along it sit. On a one-column card they reach the
  /// turned-up corner, where a touch turns the widget over, so they sit just above its reach.
  /// Wider cards center them well clear of it.
  static func bottomInset(width: CGFloat) -> CGFloat {
    guard width < 500 else { return 14 }
    // The row ends at least 14 pt from the right edge; x + y past the reach is clear of it.
    return max(14, CGFloat(PageCorner.reach(for: Theme.cardFrame.corners)) - 10)
  }

  private func pixels(_ size: CGSize) -> CGSize {
    CGSize(width: size.width * displayScale, height: size.height * displayScale)
  }

  private var pausedBadge: some View {
    Image(systemName: "pause.fill")
      .font(.system(size: 13, weight: .bold))
      .foregroundStyle(Theme.ink.opacity(0.9))
      .frame(width: 30, height: 30)
      .background(Circle().fill(Theme.scrim.opacity(0.45)))
      .padding(12)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
  }

  private var placeholder: some View {
    VStack(alignment: .leading, spacing: 10) {
      Image(systemName: "photo.stack").font(.system(size: 28, weight: .semibold))
      Text(message).font(Theme.text(15, weight: .medium))
    }
    .foregroundStyle(Theme.textSecondary)
    .padding(18)
  }

  private var message: String {
    switch slideshow.status {
    case .loading: return tr("\(album.title) 불러오는 중…", "Loading \(album.title)…")
    case .noAccess: return tr("시스템 설정 > 개인정보 보호 및 보안 > 사진에서 EdgeCompanion을 허용해 주세요", "Allow EdgeCompanion in System Settings > Privacy & Security > Photos")
    case .missing: return tr("\(album.title) 앨범을 찾을 수 없어요. 위젯 배치에서 다시 골라 주세요", "\(album.title) is no longer in Photos. Pick another album in Widget layout")
    case .empty: return tr("\(album.title)에 사진이 없어요", "No photos in \(album.title)")
    case .unavailable: return tr("사진을 불러오지 못했어요. 잠시 후 다시 시도할게요", "Couldn't load the photos; trying again shortly")
    }
  }
}

/// The actions over the photo on screen: back, pause and next in the middle; favorite, remove from
/// the album and hide along the bottom. Remove and Hide take a second tap, as a touch can land on
/// the wrong button. A tap anywhere else closes them.
struct PhotoActions: View {
  /// The photo on screen, as the actions show it.
  struct Subject {
    let frameID: Int
    let date: Date?
    /// The album the photo came from.
    let album: String
    let isFavorite: Bool
    let canEdit: Bool
    let canRemove: Bool
  }

  @ObservedObject var slideshow: PhotoSlideshow
  let subject: Subject
  /// Space under the bottom row, kept clear of the turned-up corner.
  var bottomInset: CGFloat = 14
  @State private var armed: Edit?

  private enum Edit { case remove, hide }

  var body: some View {
    let busy = slideshow.isLoading || slideshow.isChanging
    VStack(spacing: 8) {
      header
      Spacer(minLength: 0)
      HStack(spacing: 22) {
        PhotoActionButton(symbol: "backward.fill", size: 52, enabled: slideshow.canGoBack && !busy) {
          act { slideshow.goBack() }
        }
        PhotoActionButton(symbol: slideshow.isPaused ? "play.fill" : "pause.fill", size: 64) {
          act { slideshow.togglePause() }
        }
        PhotoActionButton(symbol: "forward.fill", size: 52, enabled: !busy) {
          act { slideshow.advance() }
        }
      }
      Spacer(minLength: 0)
      if let line = armedHint ?? slideshow.notice.map({ ($0.text, $0.isError) }) {
        PhotoNotice(text: line.0, isError: line.1)
      }
      edits(busy: busy)
    }
    .padding(.horizontal, 14)
    .padding(.top, 14)
    .padding(.bottom, bottomInset)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(
      LinearGradient(colors: [Theme.scrim.opacity(0.62), Theme.scrim.opacity(0.28), Theme.scrim.opacity(0.28), Theme.scrim.opacity(0.72)],
                     startPoint: .top, endPoint: .bottom)
    )
    .onChange(of: subject.frameID) { _, _ in armed = nil }
    .task(id: armed) {
      guard armed != nil else { return }
      try? await Task.sleep(for: .seconds(4))
      if !Task.isCancelled { armed = nil }
    }
  }

  private var header: some View {
    HStack(alignment: .top, spacing: 8) {
      VStack(alignment: .leading, spacing: 2) {
        if let date = subject.date {
          Text(Self.date(date)).font(Theme.text(16, weight: .semibold)).foregroundStyle(Theme.ink.opacity(0.95))
        }
        Text(subject.album).font(Theme.text(13, weight: .medium)).foregroundStyle(Theme.ink.opacity(0.7))
      }
      .lineLimit(1)
      Spacer(minLength: 0)
      PhotoActionButton(symbol: "xmark", size: 36) { slideshow.hideActions() }
    }
  }

  /// With labels when they fit across the card, icons only when they don't.
  @ViewBuilder private func edits(busy: Bool) -> some View {
    if subject.canEdit || subject.canRemove {
      ViewThatFits(in: .horizontal) {
        editButtons(labeled: true, busy: busy)
        editButtons(labeled: false, busy: busy)
      }
    }
  }

  private func editButtons(labeled: Bool, busy: Bool) -> some View {
    let favorite = subject.isFavorite
    return HStack(spacing: labeled ? 8 : 18) {
      if subject.canEdit {
        PhotoActionButton(symbol: favorite ? "heart.fill" : "heart",
                          // One label both ways, so the row keeps its width; the filled heart says it's on.
                          label: labeled ? tr("즐겨찾기", "Favorite") : nil,
                          tint: favorite ? Self.favoriteTint : nil, enabled: !busy) {
          act { slideshow.toggleFavorite() }
        }
      }
      if subject.canRemove {
        PhotoActionButton(symbol: "rectangle.stack.badge.minus",
                          label: labeled ? (armed == .remove ? tr("제거할까요?", "Remove?") : tr("제거", "Remove")) : nil,
                          tint: armed == .remove ? Theme.critical : nil, enabled: !busy) {
          confirm(.remove) { slideshow.removeFromAlbum() }
        }
      }
      if subject.canEdit {
        PhotoActionButton(symbol: "eye.slash",
                          label: labeled ? (armed == .hide ? tr("가릴까요?", "Hide?") : tr("가리기", "Hide")) : nil,
                          tint: armed == .hide ? Theme.critical : nil, enabled: !busy) {
          confirm(.hide) { slideshow.hide() }
        }
      }
    }
  }

  private var armedHint: (String, Bool)? {
    switch armed {
    case .remove:
      return (tr("한 번 더 누르면 \(subject.album)에서 제거해요. 보관함에는 남아요", "Tap again to remove it from \(subject.album). It stays in your library"), false)
    case .hide:
      return (tr("한 번 더 누르면 가려요. 모든 앨범에서 빠져요", "Tap again to hide it. It leaves every album"), false)
    case nil:
      return nil
    }
  }

  private func act(_ action: () -> Void) {
    armed = nil
    slideshow.keepActions()
    action()
  }

  /// The first tap asks, the second does it.
  private func confirm(_ edit: Edit, _ action: () -> Void) {
    slideshow.keepActions()
    if armed == edit {
      armed = nil
      action()
    } else {
      armed = edit
      PhotoSound.askAgain.play()
    }
  }

  private static let favoriteTint = Color(red: 1.0, green: 0.33, blue: 0.45)

  private static let dateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.setLocalizedDateFormatFromTemplate("yMMMd")
    return f
  }()

  private static func date(_ date: Date) -> String { dateFormatter.string(from: date) }
}

extension PhotoActions.Subject {
  init(_ frame: PhotoSlideshow.Frame, albumTitle: String) {
    self.init(frameID: frame.id, date: frame.photo.asset.creationDate, album: frame.photo.album.localizedTitle ?? albumTitle,
              isFavorite: frame.isFavorite, canEdit: PhotosLibrary.canEdit(frame.photo), canRemove: PhotosLibrary.canRemove(frame.photo))
  }
}

/// Short sounds for the actions on a photo, all from the ones macOS ships. A change's sound plays
/// once Photos has made it, so hearing it means it went through. Ping, Sosumi and Glass are left to
/// the alarms and the timer.
@MainActor enum PhotoSound {
  case favorite, unfavorite, removed, hidden
  /// The first tap on Remove or Hide, which asks for a second.
  case askAgain
  /// Photos didn't make the change.
  case failed

  func play() {
    guard let sound = Self.sound(self) else { return }
    // Started over, so a quick second action isn't silent while the first still plays.
    sound.stop()
    sound.play()
  }

  private static var loaded: [PhotoSound: NSSound] = [:]

  private static func sound(_ kind: PhotoSound) -> NSSound? {
    if let sound = loaded[kind] { return sound }
    let sound: NSSound? = switch kind {
    case .favorite: NSSound(named: "Hero")
    case .unfavorite: NSSound(named: "Bottle")
    // The Dock's poof: gone from this collection, not deleted.
    case .removed: NSSound(contentsOf: systemSounds.appendingPathComponent("dock/poof item off dock.aif"), byReference: true) ?? NSSound(named: "Pop")
    case .hidden: NSSound(named: "Blow")
    case .askAgain: NSSound(named: "Tink")
    case .failed: NSSound(named: "Basso")
    }
    loaded[kind] = sound
    return sound
  }

  private static let systemSounds = URL(fileURLWithPath: "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds")
}

/// A round or pill button over a photo. One that can't be used now is dimmed and does nothing, but
/// still takes the touch so it doesn't close the actions.
private struct PhotoActionButton: View {
  let symbol: String
  var label: String?
  var size: CGFloat = 52
  var tint: Color?
  var enabled = true
  let action: () -> Void

  var body: some View {
    Button {
      if enabled { action() }
    } label: {
      HStack(spacing: 6) {
        Image(systemName: symbol).font(.system(size: label == nil ? size * 0.36 : 15, weight: .semibold))
        if let label { Text(label).font(Theme.text(14, weight: .semibold)).lineLimit(1).fixedSize() }
      }
      .foregroundStyle(tint == nil ? Theme.ink.opacity(0.95) : Theme.onAccent)
      .padding(.horizontal, label == nil ? 0 : 13)
      .frame(width: label == nil ? size : nil, height: label == nil ? size : 44)
      .background(Capsule().fill(tint ?? Theme.scrim.opacity(0.5)))
      .overlay(Capsule().strokeBorder(Theme.ink.opacity(0.18), lineWidth: 1))
      .contentShape(Capsule())
      .opacity(enabled ? 1 : 0.4)
    }
    .buttonStyle(PressableStyle())
  }
}

private struct PhotoNotice: View {
  let text: String
  let isError: Bool

  init(text: String, isError: Bool) {
    self.text = text
    self.isError = isError
  }

  init(notice: PhotoSlideshow.Notice) {
    self.init(text: notice.text, isError: notice.isError)
  }

  var body: some View {
    HStack(spacing: 6) {
      if isError { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warning) }
      Text(text).lineLimit(2).multilineTextAlignment(.center)
    }
    .font(Theme.text(13, weight: .medium))
    .foregroundStyle(Theme.ink.opacity(0.95))
    .padding(.horizontal, 12)
    .padding(.vertical, 7)
    .background(Capsule().fill(Theme.scrim.opacity(0.6)))
  }
}
