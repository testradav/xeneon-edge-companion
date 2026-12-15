import AppKit
import SwiftUI

/// Profile pictures and media thumbnails from X's image CDN (pbs.twimg.com), which is separate from
/// the API and not charged for. Kept in memory and on disk, so turning pages or relaunching doesn't
/// load them again. Nothing else is loaded through it.
final class XImageCache: @unchecked Sendable {
  static let shared = XImageCache()

  private let memory = NSCache<NSURL, NSImage>()
  private let session: URLSession

  private init() {
    let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    let config = URLSessionConfiguration.default
    config.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 100 << 20,
                               directory: caches.appendingPathComponent("EdgeCompanion/XImages", isDirectory: true))
    // The CDN's addresses change when the picture does, so a copy on disk never needs checking.
    config.requestCachePolicy = .returnCacheDataElseLoad
    config.httpCookieStorage = nil
    config.httpShouldSetCookies = false
    config.timeoutIntervalForRequest = 20
    session = URLSession(configuration: config)
    memory.countLimit = 400
  }

  func cached(_ url: URL) -> NSImage? { memory.object(forKey: url as NSURL) }

  func image(for url: URL) async -> NSImage? {
    if let hit = cached(url) { return hit }
    guard url.scheme == "https", url.host?.hasSuffix(".twimg.com") == true else { return nil }
    guard let (data, response) = try? await session.data(from: url),
          (response as? HTTPURLResponse)?.statusCode == 200, let image = NSImage(data: data) else { return nil }
    memory.setObject(image, forKey: url as NSURL)
    return image
  }
}

/// A picture from X's CDN, filling its frame; `placeholder` until it arrives or if it can't.
struct XRemoteImage<Placeholder: View>: View {
  let url: URL?
  @ViewBuilder var placeholder: Placeholder
  @State private var loaded: NSImage?
  @State private var loadedURL: URL?

  var body: some View {
    let image = loadedURL == url ? loaded : url.flatMap(XImageCache.shared.cached)
    ZStack {
      if let image {
        Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
      } else {
        placeholder
      }
    }
    .task(id: url) {
      guard let url else { return }
      let image = await XImageCache.shared.image(for: url)
      loaded = image
      loadedURL = url
    }
  }
}
