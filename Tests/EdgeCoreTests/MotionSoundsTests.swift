import Foundation
import Testing
@testable import EdgeCore

/// The sounds of the dashboard's page and of a widget turning over. Those of a finger landing are in
/// TouchChirpTests.
@Suite struct MotionSoundsTests {
  private typealias PageStyle = TouchChirp.PageStyle
  private typealias OptionsStyle = TouchChirp.OptionsStyle

  /// One sound in one direction.
  private struct Case {
    let name: String
    let duration: Double
    /// How long it may last, in seconds.
    let length: ClosedRange<Double>
    /// Whether it is one of the short electronic ones, which strike instead of swelling.
    let isTech: Bool
    /// Whether it rises: to the next page, or to open.
    let rises: Bool
    let samples: (_ rate: Double, _ volume: Double) -> [Float]
  }

  private let rates = [44_100.0, 48_000, 96_000]
  private static let techPages: Set<PageStyle> = [.blip, .data]
  private static let techOptions: Set<OptionsStyle> = [.servo, .switch]
  private static let techLength = 0.05 ... 0.14

  private let cases: [Case] = PageStyle.allCases.flatMap { style in
    let isTech = techPages.contains(style)
    return [true, false].map { forward in
      Case(name: "\(style) \(forward ? "next" : "previous")", duration: style.duration,
           length: isTech ? techLength : 0.2 ... 0.35, isTech: isTech, rises: forward) {
        style.samples(forward: forward, sampleRate: $0, volume: $1)
      }
    }
  } + OptionsStyle.allCases.flatMap { style in
    let isTech = techOptions.contains(style)
    return [true, false].map { opening in
      // No longer than a widget takes to turn over, WidgetFlip.duration.
      Case(name: "\(style) \(opening ? "open" : "close")", duration: style.duration,
           length: isTech ? techLength : 0.2 ... 0.7, isTech: isTech, rises: opening) {
        style.samples(opening: opening, sampleRate: $0, volume: $1)
      }
    }
  }

  private func peak(_ samples: [Float]) -> Float { samples.map(abs).max() ?? 0 }

  /// Zero crossings per sample, which follow the pitch of a tone and the middle of a band of noise.
  private func crossings(_ samples: ArraySlice<Float>) -> Double {
    let signs = samples.filter { $0 != 0 }.map { $0 > 0 }
    return Double(zip(signs, signs.dropFirst()).filter { $0 != $1 }.count) / Double(samples.count)
  }

  @Test func everySoundLastsAsLongAsItShould() {
    #expect(cases.count == 20)
    #expect(PageStyle.allCases.count == 5 && OptionsStyle.allCases.count == 5)
    for c in cases {
      #expect(c.length.contains(c.duration), "\(c.name)")
      for rate in rates {
        let count = c.samples(rate, 1).count
        #expect(count == Int((rate * c.duration).rounded()), "\(c.name) at \(rate)")
        #expect(c.length.contains(Double(count) / rate), "\(c.name) at \(rate)")
      }
      #expect(c.samples(0, 1).isEmpty)
      #expect(c.samples(.nan, 1).isEmpty)
    }
  }

  @Test func everySoundStartsAndEndsAtExactlyZero() {
    for c in cases {
      for rate in rates {
        let s = c.samples(rate, 1)
        #expect(s.first == 0, "\(c.name) at \(rate)")
        #expect(s.last == 0, "\(c.name) at \(rate)")
        // No click: the first and last half millisecond hardly rise above it. The electronic ones start
        // crisply, but have no step either.
        let edge = Int(rate / 2_000)
        #expect(peak(Array(s.prefix(c.isTech ? 2 : edge))) < peak(s) * 0.05, "\(c.name) at \(rate)")
        #expect(peak(Array(s.suffix(edge))) < peak(s) * 0.05, "\(c.name) at \(rate)")
      }
    }
  }

  @Test func theElectronicSoundsAreShortCrispAndNotShrill() {
    #expect(cases.filter(\.isTech).count == 8)
    let shortest = cases.filter { !$0.isTech }.map(\.duration).min() ?? 0
    for c in cases where c.isTech {
      #expect(c.duration < shortest * 0.7, "\(c.name)")
      for rate in rates {
        let s = c.samples(rate, 1)
        let half = s.firstIndex { abs($0) >= peak(s) / 2 } ?? s.count
        #expect(Double(half) / rate < 0.003, "\(c.name) at \(rate)")
        // Two crossings a cycle, over each half of it.
        for part in [s[..<(s.count / 2)], s[(s.count / 2)...]] {
          let pitch = crossings(part) * rate / 2
          #expect(pitch > 350 && pitch < 2_000, "\(c.name) at \(rate): \(pitch) Hz")
        }
      }
    }
  }

  @Test func peakStaysUnderHalfTheVolume() {
    for c in cases {
      for rate in rates {
        let full = c.samples(rate, 1)
        #expect(peak(full) <= Float(TouchChirp.fullPeak), "\(c.name) at \(rate)")
        #expect(peak(full) > 0.05, "\(c.name) at \(rate)")
        for volume in [0.1, 0.5, 0.8] {
          let s = c.samples(rate, volume)
          #expect(peak(s) <= Float(TouchChirp.fullPeak * volume), "\(c.name) at \(rate), volume \(volume)")
          #expect(abs(peak(s) - peak(full) * Float(volume)) < 1e-6, "\(c.name) at \(rate), volume \(volume)")
        }
        #expect(c.samples(rate, 3) == full)
      }
    }
  }

  @Test func volumeZeroIsSilent() {
    for c in cases {
      for volume in [0, -1, .nan] {
        let silent = c.samples(48_000, volume)
        #expect(silent.count == Int((48_000 * c.duration).rounded()), "\(c.name)")
        #expect(silent.allSatisfy { $0 == 0 }, "\(c.name)")
      }
    }
  }

  @Test func theSameInputsGiveTheSameSamples() {
    for c in cases {
      for rate in rates { #expect(c.samples(rate, 0.7) == c.samples(rate, 0.7), "\(c.name) at \(rate)") }
    }
  }

  @Test func theNextPageAndOpeningRiseAndTheirReturnsFall() {
    for c in cases {
      for rate in rates {
        let s = c.samples(rate, 1), half = s.count / 2
        let change = crossings(s[half...]) / crossings(s[..<half])
        #expect(c.rises ? change > 1.2 : change < 1 / 1.2, "\(c.name) at \(rate): \(change)")
      }
    }
  }

  @Test func closingIsALittleSofterThanOpening() {
    func energy(_ s: [Float]) -> Float { s.reduce(0) { $0 + $1 * $1 } }
    for style in OptionsStyle.allCases {
      let open = energy(style.samples(opening: true, sampleRate: 48_000, volume: 1))
      let close = energy(style.samples(opening: false, sampleRate: 48_000, volume: 1))
      #expect(close > open * 0.5 && close < open * 0.8, "\(style)")
    }
  }

  /// The A-weighted energy of a sound in decibels: IEC 61672's curve, made of four high-passes and two
  /// low-passes of one pole each.
  private func loudness(_ samples: [Float], _ rate: Double) -> Double {
    var wave = samples.map(Double.init) + [Double](repeating: 0, count: Int(rate / 20))
    func pass(_ corner: Double, high: Bool) {
      let k = tan(Double.pi * corner / rate), a = (k - 1) / (k + 1)
      let b = high ? 1 / (k + 1) : k / (k + 1)
      var x1 = 0.0, y1 = 0.0
      for i in wave.indices {
        let y = b * (wave[i] + (high ? -x1 : x1)) - a * y1
        (x1, y1) = (wave[i], y)
        wave[i] = y
      }
    }
    for corner in [20.6, 20.6, 107.7, 737.9] { pass(corner, high: true) }
    for _ in 0 ..< 2 { pass(12_194, high: false) }
    return 10 * log10(wave.reduce(0) { $0 + $1 * $1 } / rate)
  }

  @Test func everySoundIsAboutAsLoudAsTheTap() {
    for rate in rates {
      let tap = loudness(TouchChirp.Style.tap.samples(sampleRate: rate, volume: 1), rate)
      for c in cases {
        let difference = loudness(c.samples(rate, 1), rate) - tap
        #expect(abs(difference) < 3.5, "\(c.name) at \(rate): \(difference) dB")
      }
    }
  }

  // MARK: - Which changes sound

  @Test func onlyAPageThatTurnsSounds() {
    typealias Event = TouchChirp.Event
    #expect(Event.turningPage(from: 0, to: 1, of: 3) == .nextPage)
    #expect(Event.turningPage(from: 2, to: 1, of: 3) == .previousPage)
    // The dots can skip pages.
    #expect(Event.turningPage(from: 0, to: 2, of: 3) == .nextPage)
    #expect(Event.turningPage(from: 2, to: 0, of: 3) == .previousPage)
    // Past the first or last page, or to the page on show.
    #expect(Event.turningPage(from: 0, to: -1, of: 3) == nil)
    #expect(Event.turningPage(from: 2, to: 3, of: 3) == nil)
    #expect(Event.turningPage(from: 1, to: 1, of: 3) == nil)
    #expect(Event.turningPage(from: 0, to: 1, of: 1) == nil)
    #expect(Event.turningPage(from: 0, to: 1, of: 0) == nil)
  }

  @Test func aWidgetTurningOverSoundsOnce() {
    typealias Event = TouchChirp.Event
    let a = UUID(), b = UUID()
    #expect(Event.turningWidget(from: nil, to: a) == .openOptions)
    #expect(Event.turningWidget(from: a, to: nil) == .closeOptions)
    // Straight from one widget's options to another's.
    #expect(Event.turningWidget(from: a, to: b) == .openOptions)
    #expect(Event.turningWidget(from: a, to: a) == nil)
    #expect(Event.turningWidget(from: nil, to: nil) == nil)
  }

  // MARK: - The setting

  private func decode(_ json: String) throws -> TouchChirp { try JSONDecoder().decode(TouchChirp.self, from: Data(json.utf8)) }

  @Test func eachSoundHasItsOwnSwitch() {
    #expect(TouchChirp().events.isEmpty)
    #expect(TouchChirp(isOn: true).events == [.touch])
    #expect(TouchChirp(pageIsOn: true).events == [.nextPage, .previousPage])
    #expect(TouchChirp(optionsIsOn: true).events == [.openOptions, .closeOptions])
    #expect(TouchChirp(isOn: true, pageIsOn: true, optionsIsOn: true).events == TouchChirp.Event.allCases)
  }

  @Test func eachEventPlaysTheChosenSound() {
    let chirp = TouchChirp(volume: 0.4, style: .pop, pageStyle: .slide, optionsStyle: .notes)
    let rate = 48_000.0
    #expect(chirp.samples(for: .touch, sampleRate: rate) == TouchChirp.Style.pop.samples(sampleRate: rate, volume: 0.4))
    #expect(chirp.samples(for: .nextPage, sampleRate: rate) == PageStyle.slide.samples(forward: true, sampleRate: rate, volume: 0.4))
    #expect(chirp.samples(for: .previousPage, sampleRate: rate) == PageStyle.slide.samples(forward: false, sampleRate: rate, volume: 0.4))
    #expect(chirp.samples(for: .openOptions, sampleRate: rate) == OptionsStyle.notes.samples(opening: true, sampleRate: rate, volume: 0.4))
    #expect(chirp.samples(for: .closeOptions, sampleRate: rate) == OptionsStyle.notes.samples(opening: false, sampleRate: rate, volume: 0.4))
  }

  @Test func settingsWithOnlyTheTouchSoundDecideTheNewOnes() throws {
    let on = try decode(#"{"isOn":true,"volume":0.35,"style":"wood"}"#)
    #expect(on == TouchChirp(isOn: true, volume: 0.35, style: .wood, pageIsOn: true, pageStyle: .swish, optionsIsOn: true, optionsStyle: .page))
    let off = try decode(#"{"isOn":false,"volume":0.35,"style":"wood"}"#)
    #expect(off == TouchChirp(volume: 0.35, style: .wood))
    #expect(off.events.isEmpty)
  }

  @Test func savedSwitchesNoLongerFollowTheTouchSound() throws {
    #expect(try decode(#"{"isOn":true,"pageIsOn":false,"optionsIsOn":false}"#).events == [.touch])
    #expect(try decode(#"{"isOn":false,"pageIsOn":true,"optionsIsOn":false}"#).events == [.nextPage, .previousPage])
  }

  @Test func unknownStylesAreTheDefaults() throws {
    #expect(try decode(#"{"pageStyle":"kazoo","optionsStyle":3}"#) == TouchChirp())
    #expect(try decode(#"{"pageStyle":null,"optionsStyle":"Notes"}"#) == TouchChirp())
    #expect(try decode(#"{"pageStyle":"paper","optionsStyle":"notes"}"#) == TouchChirp(pageStyle: .paper, optionsStyle: .notes))
  }

  @Test func savedStylesKeepTheirNames() {
    #expect(PageStyle.allCases.map(\.rawValue) == ["swish", "slide", "paper", "blip", "data"])
    #expect(OptionsStyle.allCases.map(\.rawValue) == ["page", "swoosh", "notes", "servo", "switch"])
  }

  @Test func everySettingRoundTrips() throws {
    for pageStyle in PageStyle.allCases {
      for optionsStyle in OptionsStyle.allCases {
        for on in [true, false] {
          let chirp = TouchChirp(isOn: !on, volume: 0.3, style: .glass, pageIsOn: on, pageStyle: pageStyle, optionsIsOn: !on, optionsStyle: optionsStyle)
          #expect(try JSONDecoder().decode(TouchChirp.self, from: JSONEncoder().encode(chirp)) == chirp)
        }
      }
    }
  }
}
