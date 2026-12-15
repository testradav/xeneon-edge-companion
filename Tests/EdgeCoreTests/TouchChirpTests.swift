import Foundation
import Testing
@testable import EdgeCore

@Suite struct TouchChirpTests {
  private func peak(_ samples: [Float]) -> Float { samples.map(abs).max() ?? 0 }

  private func crossings(_ samples: ArraySlice<Float>) -> Int {
    let signs = samples.filter { $0 != 0 }.map { $0 > 0 }
    return zip(signs, signs.dropFirst()).filter { $0 != $1 }.count
  }

  @Test func lengthFollowsTheSampleRate() {
    #expect(TouchChirp.duration >= 0.04 && TouchChirp.duration <= 0.08)
    for rate in [44_100.0, 48_000, 96_000] {
      #expect(TouchChirp.samples(sampleRate: rate, volume: 1).count == Int((rate * TouchChirp.duration).rounded()))
    }
    #expect(TouchChirp.samples(sampleRate: 48_000, volume: 1).count == 2_880)
    #expect(TouchChirp.samples(sampleRate: 0, volume: 1).isEmpty)
    #expect(TouchChirp.samples(sampleRate: .nan, volume: 1).isEmpty)
  }

  @Test func peakScalesWithVolume() {
    let full = TouchChirp.samples(sampleRate: 48_000, volume: 1)
    let half = TouchChirp.samples(sampleRate: 48_000, volume: 0.5)
    #expect(peak(full) > Float(TouchChirp.fullPeak) * 0.95)
    #expect(peak(full) <= Float(TouchChirp.fullPeak))
    #expect(abs(peak(half) - peak(full) / 2) < 1e-6)
    #expect(TouchChirp.samples(sampleRate: 48_000, volume: 3) == full)
  }

  @Test func volumeZeroIsSilent() {
    for volume in [0, -1, .nan] {
      let silent = TouchChirp.samples(sampleRate: 48_000, volume: volume)
      #expect(silent.count == 2_880)
      #expect(silent.allSatisfy { $0 == 0 })
    }
  }

  @Test func startsAndEndsAtZero() {
    let s = TouchChirp.samples(sampleRate: 48_000, volume: 1)
    let edge = 24   // half a millisecond
    let quiet = peak(s) * 0.01
    #expect(s.first == 0)
    #expect(abs(s.last ?? 1) < 1e-6)
    #expect(peak(Array(s.prefix(edge))) < quiet)
    #expect(peak(Array(s.suffix(edge))) < quiet)
    // The swell is gradual: no sample jumps far from the one before.
    let steps = zip(s, s.dropFirst()).map { abs($1 - $0) }
    #expect(steps.prefix(edge).allSatisfy { $0 < quiet })
  }

  @Test func pitchRises() {
    let s = TouchChirp.samples(sampleRate: 48_000, volume: 1)
    let half = s.count / 2
    let first = crossings(s[..<half])
    let second = crossings(s[half...])
    #expect(second > first * 6 / 5)
    // About twice the mean frequency over each half.
    #expect(first > 120 && first < 170)
    #expect(second > 180 && second < 230)
  }

  @Test func onlyALandingFingerChirps() {
    let p = CGPoint(x: 10, y: 10)
    #expect(TouchChirp.plays(for: [.touchBegan(p)]))
    #expect(TouchChirp.plays(for: [.momentum(at: p, dx: 0, dy: 0, phase: .ended), .touchBegan(p)]))
    let others: [GestureAction] = [
      .pointerDown(p, clickCount: 1), .pointerDrag(p), .pointerUp(p, clickCount: 1), .click(p, clickCount: 1),
      .rightClick(p), .scroll(at: p, dx: 0, dy: 4, phase: .changed), .momentum(at: p, dx: 0, dy: 4, phase: .changed), .touchEnded,
    ]
    for action in others { #expect(!TouchChirp.plays(for: [action])) }
    #expect(!TouchChirp.plays(for: []))
  }

  @Test func oneChirpPerTouchThroughHoldsDragsAndMomentum() {
    var g = GestureEngine()
    var batches: [[GestureAction]] = []
    func p(_ y: Double) -> CGPoint { CGPoint(x: 100, y: y) }
    // A long press, then a scroll that coasts on, then two quick taps.
    batches.append(g.handle(down: true, point: p(100), time: 0))
    batches.append(g.tick(now: 0.6))
    batches.append(g.handle(down: false, point: p(100), time: 0.7))
    batches.append(g.handle(down: true, point: p(100), time: 1))
    batches.append(g.handle(down: true, point: p(140), time: 1.016))
    batches.append(g.handle(down: true, point: p(180), time: 1.032))
    batches.append(g.handle(down: false, point: p(180), time: 1.04))
    var t = 1.04
    for _ in 0 ..< 120 {
      t += 1.0 / 60
      batches.append(g.tick(now: t))
    }
    for start in [4.0, 4.12] {
      batches.append(g.handle(down: true, point: p(300), time: start))
      batches.append(g.handle(down: false, point: p(300), time: start + 0.04))
    }
    #expect(batches.filter { TouchChirp.plays(for: $0) }.count == 4)
  }

  @Test func settingsWithoutTheFieldsLeaveItOff() throws {
    #expect(TouchChirp().isOn == false)
    #expect(try JSONDecoder().decode(TouchChirp.self, from: Data("{}".utf8)) == TouchChirp())
    // AppSettings reads its `touchChirp` key the same lenient way, so older settings keep it off.
    struct Settings: Decodable {
      var touchEnabled = true
      var touchChirp = TouchChirp()
      private enum CodingKeys: String, CodingKey { case touchEnabled, touchChirp }
      init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func v<T: Decodable>(_ key: CodingKeys, _ current: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? current }
        touchEnabled = v(.touchEnabled, touchEnabled)
        touchChirp = v(.touchChirp, touchChirp)
      }
    }
    let old = try JSONDecoder().decode(Settings.self, from: Data(#"{"touchEnabled":false,"scrollSpeed":1.5}"#.utf8))
    #expect(old.touchEnabled == false)
    #expect(old.touchChirp == TouchChirp())
  }

  @Test func decodesLeniently() throws {
    func decode(_ json: String) throws -> TouchChirp { try JSONDecoder().decode(TouchChirp.self, from: Data(json.utf8)) }
    #expect(try decode(#"{"isOn":true}"#) == TouchChirp(isOn: true, volume: 0.5))
    #expect(try decode(#"{"isOn":true,"volume":0.8}"#) == TouchChirp(isOn: true, volume: 0.8))
    #expect(try decode(#"{"volume":7}"#).volume == 1)
    #expect(try decode(#"{"volume":-2}"#).volume == 0)
    #expect(try decode(#"{"isOn":"yes","volume":"loud","future":1}"#) == TouchChirp())
    let chirp = TouchChirp(isOn: true, volume: 0.3)
    #expect(try JSONDecoder().decode(TouchChirp.self, from: JSONEncoder().encode(chirp)) == chirp)
  }
}
