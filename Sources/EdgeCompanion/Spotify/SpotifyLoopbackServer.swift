import EdgeCore
import Foundation
import Network

/// A one-shot HTTP listener on 127.0.0.1 for the OAuth redirect. It binds to the loopback
/// interface only, answers the browser with a short page, reports the result once and stops.
/// Spotify's sign-in uses it, and the X feed's.
final class SpotifyLoopbackServer {
  private let port: UInt16
  private let expectedState: String
  /// The service named on the page the browser shows, and its colour.
  private let service: String
  private let accent: String
  private let completion: (Result<String, SpotifyAuthError>) -> Void
  private let queue: DispatchQueue
  private var listener: NWListener?
  private var finished = false

  /// `completion` runs on the main queue, once.
  init(port: UInt16, expectedState: String, service: String = "Spotify", accent: String = "#1ed760",
       completion: @escaping (Result<String, SpotifyAuthError>) -> Void) {
    self.port = port
    self.expectedState = expectedState
    self.service = service
    self.accent = accent
    self.completion = completion
    queue = DispatchQueue(label: "pro.seol.EdgeCompanion.\(service.lowercased()).oauth")
  }

  func start() throws {
    let params = NWParameters.tcp
    params.allowLocalEndpointReuse = true
    params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port)!)
    let listener = try NWListener(using: params)
    listener.newConnectionHandler = { [weak self] connection in self?.serve(connection) }
    listener.stateUpdateHandler = { [weak self] state in
      if case let .failed(error) = state {
        Log.info(.dashboard, "\(self?.service.lowercased() ?? "oauth"): callback listener failed: \(error)")
        self?.finish(.failure(.provider("the local listener on port \(self?.port ?? 0) failed")))
      }
    }
    listener.start(queue: queue)
    self.listener = listener
  }

  func stop() {
    queue.async { [weak self] in
      self?.listener?.cancel()
      self?.listener = nil
    }
  }

  private func serve(_ connection: NWConnection) {
    connection.start(queue: queue)
    connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
      guard let self else { return connection.cancel() }
      let request = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
      let result = SpotifyOAuth.requestTarget(request).flatMap { SpotifyOAuth.parseCallback(target: $0, expectedState: self.expectedState) }
      let status: String
      let body: String
      switch result {
      case nil:
        status = "404 Not Found"
        body = "Not found"
      case .success?:
        status = "200 OK"
        body = self.page(title: "\(self.service) connected", text: "You can close this tab and go back to EdgeCompanion.")
      case let .failure(error)?:
        status = "400 Bad Request"
        body = self.page(title: "\(self.service) wasn't connected", text: self.message(error))
      }
      let bytes = Data(body.utf8)
      let head = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bytes.count)\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n"
      connection.send(content: Data(head.utf8) + bytes, completion: .contentProcessed { _ in connection.cancel() })
      if let result { self.finish(result) }
    }
  }

  private func finish(_ result: Result<String, SpotifyAuthError>) {
    guard !finished else { return }
    finished = true
    listener?.cancel()
    listener = nil
    DispatchQueue.main.async { self.completion(result) }
  }

  private func message(_ error: SpotifyAuthError) -> String {
    switch error {
    case .denied: return "Access wasn't allowed in \(service)."
    case let .provider(detail): return "\(service) returned \(detail)."
    default: return error.message
    }
  }

  private func page(title: String, text: String) -> String {
    let escaped = text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
    return """
    <!doctype html><html><head><meta charset="utf-8"><title>\(title)</title>
    <style>body{font:16px -apple-system,system-ui;background:#0b0c0f;color:#eee;display:flex;align-items:center;justify-content:center;height:100vh;margin:0}
    div{text-align:center}h1{font-size:22px;color:\(accent)}</style></head>
    <body><div><h1>\(title)</h1><p>\(escaped)</p></div></body></html>
    """
  }
}
