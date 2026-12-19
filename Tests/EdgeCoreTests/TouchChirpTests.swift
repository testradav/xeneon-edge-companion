import Foundation
import Testing
@testable import EdgeCore

@Suite struct TouchChirpTests {
  private typealias Style = TouchChirp.Style
  private let rates = [44_100.0, 48_000, 96_000]
  /// How long each sound may last, in seconds.
  private let lengths: [Style: ClosedRange<Double>] = [
    .tap: 0.02 ... 0.03, .tick: 0.005 ... 0.01, .click: 0.008 ... 0.015, .pop: 0.025 ... 0.04,
    .wood: 0.04 ... 0.06, .glass: 0.05 ... 0.08, .chirp: 0.04 ... 0.08,
  ]

  private func peak(_ samples: [Float]) -> Float { samples.map(abs).max() ?? 0 }

  private func crossings(_ samples: ArraySlice<Float>) -> Int {
    let signs = samples.filter { $0 != 0 }.map { $0 > 0 }
    return zip(signs, signs.dropFirst()).filter { $0 != $1 }.count
  }

  /// Zero crossings per second.
  private func crossingRate(_ samples: ArraySlice<Float>, _ rate: Double) -> Double {
    Double(crossings(samples)) * rate / Double(samples.count)
  }

  @Test func everyStyleLastsAsLongAsItShould() {
    #expect(Set(lengths.keys) == Set(Style.allCases))
    for style in Style.allCases {
      #expect(lengths[style]?.contains(style.duration) == true, "\(style)")
      for rate in rates {
        let count = style.samples(sampleRate: rate, volume: 1).count
        #expect(count == Int((rate * style.duration).rounded()), "\(style) at \(rate)")
        #expect(lengths[style]?.contains(Double(count) / rate) == true, "\(style) at \(rate)")
      }
      #expect(style.samples(sampleRate: 0, volume: 1).isEmpty)
      #expect(style.samples(sampleRate: .nan, volume: 1).isEmpty)
    }
    #expect(Style.chirp.samples(sampleRate: 48_000, volume: 1).count == 2_880)
  }

  @Test func everyStyleStartsAndEndsAtExactlyZero() {
    for style in Style.allCases {
      for rate in rates {
        let s = style.samples(sampleRate: rate, volume: 1)
        #expect(s.first == 0, "\(style) at \(rate)")
        #expect(s.last == 0, "\(style) at \(rate)")
        // No step: the first sound after the silent first sample is barely above it.
        #expect(abs(s[1]) < peak(s) * 0.05, "\(style) at \(rate)")
      }
    }
  }

  @Test func touchSoundsRiseWithinAMillisecond() {
    for style in Style.allCases where style != .chirp {
      for rate in rates {
        let s = style.samples(sampleRate: rate, volume: 1)
        let half = s.firstIndex { abs($0) >= peak(s) / 2 } ?? s.count
        #expect(Double(half) / rate <= 0.001, "\(style) at \(rate)")
      }
    }
  }

  @Test func theChirpSwellsAndFadesGently() {
    let s = Style.chirp.samples(sampleRate: 48_000, volume: 1)
    let edge = 24   // half a millisecond
    let quiet = peak(s) * 0.01
    #expect(peak(Array(s.prefix(edge))) < quiet)
    #expect(peak(Array(s.suffix(edge))) < quiet)
    // No sample jumps far from the one before.
    let steps = zip(s, s.dropFirst()).map { abs($1 - $0) }
    #expect(steps.prefix(edge).allSatisfy { $0 < quiet })
  }

  @Test func peakStaysUnderHalfTheVolume() {
    for style in Style.allCases {
      for rate in rates {
        let full = style.samples(sampleRate: rate, volume: 1)
        #expect(peak(full) <= Float(TouchChirp.fullPeak), "\(style) at \(rate)")
        #expect(peak(full) >= Float(TouchChirp.fullPeak * 0.4 * 0.99), "\(style) at \(rate)")
        for volume in [0.1, 0.3, 0.5, 0.8] {
          let s = style.samples(sampleRate: rate, volume: volume)
          #expect(peak(s) <= Float(TouchChirp.fullPeak * volume), "\(style) at \(rate), volume \(volume)")
        }
        let half = style.samples(sampleRate: rate, volume: 0.5)
        #expect(abs(peak(half) - peak(full) / 2) < 1e-6, "\(style) at \(rate)")
        #expect(style.samples(sampleRate: rate, volume: 3) == full)
      }
    }
  }

  @Test func volumeZeroIsSilent() {
    for style in Style.allCases {
      for volume in [0, -1, .nan] {
        let silent = style.samples(sampleRate: 48_000, volume: volume)
        #expect(silent.count == Int((48_000 * style.duration).rounded()), "\(style)")
        #expect(silent.allSatisfy { $0 == 0 }, "\(style)")
      }
    }
  }

  @Test func theSameInputsGiveTheSameSamples() {
    for style in Style.allCases {
      for rate in rates {
        #expect(style.samples(sampleRate: rate, volume: 0.7) == style.samples(sampleRate: rate, volume: 0.7), "\(style) at \(rate)")
      }
    }
    let wood = TouchChirp(isOn: true, volume: 0.3, style: .wood)
    #expect(wood.samples(for: .touch, sampleRate: 48_000) == Style.wood.samples(sampleRate: 48_000, volume: 0.3))
  }

  @Test func theStylesSoundDifferent() {
    let rate = 48_000.0
    let tap = Style.tap.samples(sampleRate: rate, volume: 1)
    let tick = Style.tick.samples(sampleRate: rate, volume: 1)
    #expect(tick.count < tap.count)
    #expect(crossingRate(tick[...], rate) > crossingRate(tap[...], rate) * 4)
    // The pop's pitch falls.
    let pop = Style.pop.samples(sampleRate: rate, volume: 1)
    let middle = pop.count / 2
    #expect(crossingRate(pop[..<middle], rate) > crossingRate(pop[middle...], rate) * 1.4)
    // The glass rings higher than the wood.
    let wood = Style.wood.samples(sampleRate: rate, volume: 1)
    let glass = Style.glass.samples(sampleRate: rate, volume: 1)
    #expect(crossingRate(glass[...], rate) > crossingRate(wood[...], rate) * 2)
  }

  @Test func theChirpRises() {
    let s = Style.chirp.samples(sampleRate: 48_000, volume: 1)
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

  /// Reads its `touchChirp` key the same lenient way AppSettings does.
  private struct Settings: Decodable {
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

  private func decode(_ json: String) throws -> TouchChirp { try JSONDecoder().decode(TouchChirp.self, from: Data(json.utf8)) }

  @Test func settingsWithoutTheFieldsLeaveItOffWithTheTap() throws {
    #expect(TouchChirp().isOn == false)
    #expect(TouchChirp().style == .tap)
    #expect(try decode("{}") == TouchChirp())
    let old = try JSONDecoder().decode(Settings.self, from: Data(#"{"touchEnabled":false,"scrollSpeed":1.5}"#.utf8))
    #expect(old.touchEnabled == false)
    #expect(old.touchChirp == TouchChirp())
  }

  /// What settings saved with only the touch sound, and it on, come to: the other sounds are on too.
  private func touchOnly(volume: Double = 0.5, style: Style = .tap) -> TouchChirp {
    TouchChirp(isOn: true, volume: volume, style: style, pageIsOn: true, optionsIsOn: true)
  }

  @Test func settingsFromBeforeTheStylesKeepTheirChoicesAndGetTheTap() throws {
    let chirp = try decode(#"{"isOn":true,"volume":0.8}"#)
    #expect(chirp == touchOnly(volume: 0.8))
    let old = try JSONDecoder().decode(Settings.self, from: Data(#"{"touchEnabled":true,"touchChirp":{"isOn":true,"volume":0.35}}"#.utf8))
    #expect(old.touchChirp == touchOnly(volume: 0.35))
  }

  @Test func anUnknownStyleIsTheTap() throws {
    #expect(try decode(#"{"isOn":true,"volume":0.3,"style":"kazoo"}"#) == touchOnly(volume: 0.3))
    #expect(try decode(#"{"isOn":true,"style":7}"#) == touchOnly())
    #expect(try decode(#"{"isOn":true,"style":null}"#) == touchOnly())
    #expect(try JSONDecoder().decode([Style].self, from: Data(#"["wood","Wood",""]"#.utf8)) == [.wood, .tap, .tap])
  }

  @Test func everyStyleRoundTrips() throws {
    for style in Style.allCases {
      let chirp = TouchChirp(isOn: true, volume: 0.3, style: style)
      let data = try JSONEncoder().encode(chirp)
      #expect(try JSONDecoder().decode(TouchChirp.self, from: data) == chirp)
      #expect(String(decoding: data, as: UTF8.self).contains(#""style":"\#(style.rawValue)""#))
    }
  }

  @Test func decodesLeniently() throws {
    #expect(try decode(#"{"isOn":true}"#) == touchOnly())
    #expect(try decode(#"{"isOn":true,"volume":0.8,"style":"glass"}"#) == touchOnly(volume: 0.8, style: .glass))
    #expect(try decode(#"{"volume":7}"#).volume == 1)
    #expect(try decode(#"{"volume":-2}"#).volume == 0)
    #expect(try decode(#"{"isOn":"yes","volume":"loud","future":1}"#) == TouchChirp())
  }
}
