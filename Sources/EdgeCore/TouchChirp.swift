import Foundation

/// The short sounds the Edge can make, and the user's settings for them: one each time a finger lands
/// on it, one as the dashboard's page turns, and a pair as a widget turns over to its options and back.
public struct TouchChirp: Codable, Equatable, Sendable {
  /// Whether a finger landing sounds.
  public var isOn = false
  /// 0 to 1, under the Mac's own output volume. All the sounds share it.
  public var volume = 0.5
  public var style = Style.tap
  /// Whether turning the dashboard's page sounds.
  public var pageIsOn = false
  public var pageStyle = PageStyle.swish
  /// Whether a widget turning over to its options, and back, sounds.
  public var optionsIsOn = false
  public var optionsStyle = OptionsStyle.page

  public init(isOn: Bool = false, volume: Double = 0.5, style: Style = .tap,
              pageIsOn: Bool = false, pageStyle: PageStyle = .swish,
              optionsIsOn: Bool = false, optionsStyle: OptionsStyle = .page) {
    self.isOn = isOn
    self.volume = Self.clamped(volume)
    self.style = style
    self.pageIsOn = pageIsOn
    self.pageStyle = pageStyle
    self.optionsIsOn = optionsIsOn
    self.optionsStyle = optionsStyle
  }

  private enum CodingKeys: String, CodingKey { case isOn, volume, style, pageIsOn, pageStyle, optionsIsOn, optionsStyle }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    func v<T: Decodable>(_ key: CodingKeys, _ current: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? current }
    isOn = v(.isOn, isOn)
    volume = Self.clamped(v(.volume, volume))
    // Settings from before there was a choice have no style, and get the default rather than the chirp.
    style = v(.style, style)
    // Settings from when only touches sounded: whoever wanted that sound gets the others too.
    pageIsOn = v(.pageIsOn, isOn)
    pageStyle = v(.pageStyle, pageStyle)
    optionsIsOn = v(.optionsIsOn, isOn)
    optionsStyle = v(.optionsStyle, optionsStyle)
  }

  static func clamped(_ volume: Double) -> Double { volume.isFinite ? min(max(volume, 0), 1) : 0 }
}

extension TouchChirp {
  /// The sounds to choose from, each made here sample by sample, so there are no audio files.
  public enum Style: String, Codable, CaseIterable, Sendable {
    /// A soft fingertip on glass, the default.
    case tap
    /// A phone keyboard's crisp tick.
    case tick
    /// A mouse button or a switch.
    case click
    /// A soft bubble pop.
    case pop
    /// A knock on a wood block.
    case wood
    /// A light tap on a glass.
    case glass
    /// The first sound there was: a sine gliding up an octave, a little like a bird.
    case chirp

    /// A missing or unknown style, such as one from a later version, is the default.
    public init(from decoder: Decoder) throws {
      let raw = try? decoder.singleValueContainer().decode(String.self)
      self = raw.flatMap(Self.init(rawValue:)) ?? .tap
    }
  }
}

extension TouchChirp {
  /// The loudest sample at full volume, low enough that two overlapping sounds can't clip.
  public static let fullPeak = 0.5

  /// The chosen sound for `event` at the chosen volume, on or not.
  public func samples(for event: Event, sampleRate: Double) -> [Float] {
    switch event {
    case .touch: style.samples(sampleRate: sampleRate, volume: volume)
    case .nextPage: pageStyle.samples(forward: true, sampleRate: sampleRate, volume: volume)
    case .previousPage: pageStyle.samples(forward: false, sampleRate: sampleRate, volume: volume)
    case .openOptions: optionsStyle.samples(opening: true, sampleRate: sampleRate, volume: volume)
    case .closeOptions: optionsStyle.samples(opening: false, sampleRate: sampleRate, volume: volume)
    }
  }

  /// Whether a batch of gestures has a finger landing in it. Only that sounds: not drags, scrolls,
  /// momentum, a long press or the lift.
  public static func plays(for actions: [GestureAction]) -> Bool {
    actions.contains { if case .touchBegan = $0 { true } else { false } }
  }
}

extension TouchChirp.Style {
  /// Seconds from the first sample to the last.
  public var duration: Double {
    switch self {
    case .tap: 0.026
    case .tick: 0.007
    case .click: 0.013
    case .pop: 0.032
    case .wood: 0.05
    case .glass: 0.07
    case .chirp: 0.06
    }
  }

  /// The loudest sample at full volume, as a share of `TouchChirp.fullPeak`. The short sounds get all
  /// of it; ones that ring on longer, or nearer the pitches the ear hears best, less, so they come out
  /// about as loud as the tap. The chirp keeps the level it always had.
  var level: Double {
    switch self {
    case .tap, .tick, .click, .chirp: 1
    case .pop, .wood: 0.8
    case .glass: 0.4
    }
  }

  /// One sound, mono, at `sampleRate`. It starts at exactly zero and rises within a millisecond, so
  /// it is crisp but has no step (only the chirp swells slowly), and ends at exactly zero. Its loudest
  /// sample is `level` × `TouchChirp.fullPeak` × `volume` (0 to 1). Noise comes from a fixed seed, so
  /// the same arguments always give the same samples.
  public func samples(sampleRate: Double, volume: Double) -> [Float] {
    Sound.samples(duration: duration, level: level, sampleRate: sampleRate, volume: volume, make: make)
  }

  private func make(_ s: inout Sound) {
    switch self {
    case .tap:
      // The fingertip's soft thud, its pitch settling a little as it dies away…
      s.ring(560, settlingTo: 380, settle: 0.005, decay: 0.005, rise: 0.0006)
      s.ring(1_450, decay: 0.0018, amplitude: 0.12, rise: 0.0006)
      // …and the barest click of skin meeting glass.
      s.hiss(around: 4_000, q: 0.8, decay: 0.00035, amplitude: 0.25, rise: 0.0003, seed: 0x7A9)
      s.fadeOut(0.008)
    case .tick:
      // A high ring and a breath of hiss around it, gone in a few milliseconds.
      s.ring(3_900, decay: 0.0011, rise: 0.0003)
      s.hiss(around: 4_600, q: 1.2, decay: 0.0009, amplitude: 0.5, rise: 0.0003, seed: 0x71C)
      s.fadeOut(0.002)
    case .click:
      // The press: a sharp burst of mid-high noise over the plastic's short ring…
      s.hiss(around: 2_300, q: 1.3, decay: 0.0009, rise: 0.0003, seed: 0xC11)
      s.ring(1_900, decay: 0.0014, amplitude: 0.3, rise: 0.0003)
      // …and the switch settling a moment later, quieter and a little brighter.
      s.hiss(around: 2_900, q: 1.3, decay: 0.0008, amplitude: 0.5, rise: 0.0003, at: 0.0052, seed: 0xC12)
      s.fadeOut(0.003)
    case .pop:
      // One round sine whose pitch falls fast, 900 to 250 Hz.
      s.ring(900, settlingTo: 250, settle: 0.005, decay: 0.01, rise: 0.0008)
      s.fadeOut(0.01)
    case .wood:
      // A wood block's few inharmonic partials, the higher dying faster, and the strike itself.
      s.ring(720, decay: 0.012, rise: 0.0004)
      s.ring(1_820, decay: 0.006, amplitude: 0.5, rise: 0.0004)
      s.ring(2_960, decay: 0.003, amplitude: 0.25, rise: 0.0004)
      s.hiss(around: 2_500, q: 0.8, decay: 0.0004, amplitude: 0.25, rise: 0.0003, seed: 0x00D)
      s.fadeOut(0.012)
    case .glass:
      // High partials that don't line up, ringing on a little after a fingernail's tick.
      s.ring(2_610, decay: 0.017, rise: 0.0004)
      s.ring(4_080, decay: 0.012, amplitude: 0.3, rise: 0.0004)
      s.ring(5_530, decay: 0.009, amplitude: 0.45, rise: 0.0004)
      s.hiss(around: 6_000, q: 0.9, decay: 0.0003, amplitude: 0.2, rise: 0.0003, seed: 0x61A)
      s.fadeOut(0.016)
    case .chirp:
      // A sine gliding up an octave, swelling and fading over its whole length.
      s.sweep(from: 2_000, to: 4_000, swell: 0.15)
    }
  }
}

/// A sound being put together before it is scaled to its peak. Each part rises from zero on a
/// raised cosine from its start, and `fadeOut` brings the whole to exactly zero at the last sample.
struct Sound {
  let rate: Double
  var wave: [Double]

  init(count: Int, rate: Double) {
    self.rate = rate
    wave = [Double](repeating: 0, count: count)
  }

  /// What `make` puts together over `duration` seconds, its loudest sample scaled to `level` ×
  /// `TouchChirp.fullPeak` × `volume` (0 to 1). With `strength`, that is only the limit: it is scaled
  /// to `strength` × `volume` root mean square, which follows loudness better for sounds that last.
  static func samples(duration: Double, level: Double = 1, strength: Double? = nil, sampleRate: Double, volume: Double,
                      make: (inout Sound) -> Void) -> [Float] {
    guard sampleRate.isFinite, sampleRate > 0 else { return [] }
    let count = Int((sampleRate * duration).rounded())
    guard count > 1 else { return [] }
    let silence = [Float](repeating: 0, count: count)
    let peak = TouchChirp.fullPeak * level * TouchChirp.clamped(volume)
    guard peak > 0 else { return silence }
    var sound = Sound(count: count, rate: sampleRate)
    make(&sound)
    let top = sound.wave.map(abs).max() ?? 0
    guard top > 0 else { return silence }
    var scale = peak / top
    if let strength {
      let mean = sound.wave.reduce(0) { $0 + $1 * $1 } / Double(count)
      scale = min(scale, strength * TouchChirp.clamped(volume) / mean.squareRoot())
    }
    return sound.wave.map { Float(min(max($0 * scale, -peak), peak)) }
  }

  /// A sine dying away by e every `decay` seconds, from `start`. With `target`, its pitch moves from
  /// `frequency` towards it, a factor e closer every `settle` seconds.
  mutating func ring(_ frequency: Double, settlingTo target: Double? = nil, settle: Double = 1,
                     decay: Double, amplitude: Double = 1, rise: Double, at start: Double = 0) {
    let end = target ?? frequency
    for i in wave.indices {
      let t = Double(i) / rate - start
      guard t >= 0 else { continue }
      // The glide's phase, integrated exactly so the pitch has no drift.
      let phase = 2 * Double.pi * (end * t + (frequency - end) * settle * (1 - exp(-t / settle)))
      wave[i] += amplitude * Self.onset(t, rise) * exp(-t / decay) * sin(phase)
    }
  }

  /// White noise through a band-pass at `center`, as strong as a sine of `amplitude`, dying away by e
  /// every `decay` seconds from `start`. The noise comes from `seed`, and the filter runs on it a
  /// while first, so it starts settled.
  mutating func hiss(around center: Double, q: Double, decay: Double, amplitude: Double = 1,
                     rise: Double, at start: Double = 0, seed: UInt64) {
    var noise = Noise(seed: seed)
    var filter = BandPass(center: center, q: q, rate: rate)
    for _ in 0 ..< Int(0.002 * rate) { _ = filter(noise.next()) }
    let band = wave.map { _ in filter(noise.next()) }
    let rms = (band.reduce(0) { $0 + $1 * $1 } / Double(band.count)).squareRoot()
    guard rms > 0 else { return }
    let gain = amplitude / (rms * 2.squareRoot())
    for i in wave.indices {
      let t = Double(i) / rate - start
      guard t >= 0 else { continue }
      wave[i] += gain * Self.onset(t, rise) * exp(-t / decay) * band[i]
    }
  }

  /// Brings the last `seconds` down to zero on a raised cosine, so it ends at exactly zero.
  mutating func fadeOut(_ seconds: Double) {
    let last = wave.count - 1
    for i in wave.indices {
      let left = Double(last - i) / rate
      if left < seconds { wave[i] *= 0.5 * (1 - cos(Double.pi * left / seconds)) }
    }
  }

  /// A sine across the whole sound gliding from `low` to `high` evenly in pitch, swelling for the
  /// share `swell` of it and fading through the rest.
  mutating func sweep(from low: Double, to high: Double, swell: Double) {
    let last = wave.count - 1
    let span = Double(last) / rate
    let ratio = high / low
    // The phase of an exponential sweep, integrated exactly so the pitch has no drift.
    let phaseScale = 2 * Double.pi * low * span / log(ratio)
    for i in wave.indices {
      let u = Double(i) / Double(last)
      let envelope = u < swell
        ? 0.5 * (1 - cos(Double.pi * u / swell))
        : 0.5 * (1 - cos(Double.pi * Double(last - i) / Double(last) / (1 - swell)))
      wave[i] = envelope * sin(phaseScale * (pow(ratio, u) - 1))
    }
  }

  /// 0 at the start, up to 1 over `rise` seconds on a raised cosine.
  private static func onset(_ t: Double, _ rise: Double) -> Double {
    t < rise ? 0.5 * (1 - cos(Double.pi * t / rise)) : 1
  }
}

/// SplitMix64: small, fast and the same everywhere, so a seed always gives the same noise.
struct Noise {
  var state: UInt64

  init(seed: UInt64) { state = seed }

  /// Evenly between -1 and 1.
  mutating func next() -> Double {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    z ^= z >> 31
    return Double(z >> 11) / Double(1 << 52) - 1
  }
}

/// A two-pole band-pass with 0 dB at its center (the Audio EQ Cookbook's).
struct BandPass {
  private var b0 = 0.0, a1 = 0.0, a2 = 0.0
  private var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0

  init(center: Double, q: Double, rate: Double) { tune(to: center, q: q, rate: rate) }

  /// Moves the band while the filter runs.
  mutating func tune(to center: Double, q: Double, rate: Double) {
    let w = 2 * Double.pi * min(center, rate * 0.45) / rate
    let alpha = sin(w) / (2 * q)
    let a0 = 1 + alpha
    b0 = alpha / a0
    a1 = -2 * cos(w) / a0
    a2 = (1 - alpha) / a0
  }

  mutating func callAsFunction(_ x: Double) -> Double {
    let y = b0 * (x - x2) - a1 * y1 - a2 * y2
    x2 = x1
    x1 = x
    y2 = y1
    y1 = y
    return y
  }
}
