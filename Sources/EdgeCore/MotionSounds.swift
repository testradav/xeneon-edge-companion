import Foundation

// The sounds of things moving on the dashboard: its page turning, and a widget turning over to its
// options and back. Like the touch sounds in TouchChirp.swift they are made here sample by sample, but
// they swell and fade with the motion they go with instead of striking.

extension TouchChirp {
  /// What can make a sound, in the order Settings plays them.
  public enum Event: CaseIterable, Sendable {
    case touch, nextPage, previousPage, openOptions, closeOptions
  }

  public func isOn(for event: Event) -> Bool {
    switch event {
    case .touch: isOn
    case .nextPage, .previousPage: pageIsOn
    case .openOptions, .closeOptions: optionsIsOn
    }
  }

  /// The sounds that are on.
  public var events: [Event] { Event.allCases.filter(isOn(for:)) }
}

extension TouchChirp.Event {
  /// The sound of going from page `current` to `target` of `count`. None past the first or last page,
  /// where nothing turns.
  public static func turningPage(from current: Int, to target: Int, of count: Int) -> Self? {
    let next = min(max(target, 0), count - 1)
    guard count > 0, next != current else { return nil }
    return next > current ? .nextPage : .previousPage
  }

  /// The sound of the open options going from those of widget `open` to those of `next`, where nil is
  /// none open. Opening one widget's over another's is one opening, not a closing too.
  public static func turningWidget(from open: UUID?, to next: UUID?) -> Self? {
    guard next != open else { return nil }
    return next == nil ? .closeOptions : .openOptions
  }
}

extension TouchChirp {
  /// The sounds for the dashboard's page turning. Each rises for the next page and falls for the
  /// previous one.
  public enum PageStyle: String, Codable, CaseIterable, Sendable {
    /// A soft swish of air, the default.
    case swish
    /// A smooth low glide.
    case slide
    /// The rustle of a page.
    case paper

    /// A missing or unknown style, such as one from a later version, is the default.
    public init(from decoder: Decoder) throws {
      let raw = try? decoder.singleValueContainer().decode(String.self)
      self = raw.flatMap(Self.init(rawValue:)) ?? .swish
    }
  }

  /// The pairs of sounds for a widget turning over to its options and back. Each rises to open and
  /// falls, a little softer, to close.
  public enum OptionsStyle: String, Codable, CaseIterable, Sendable {
    /// A large sheet of paper turning, as the widget does on screen; the default.
    case page
    /// A long breath of air.
    case swoosh
    /// Two soft notes.
    case notes

    /// A missing or unknown style, such as one from a later version, is the default.
    public init(from decoder: Decoder) throws {
      let raw = try? decoder.singleValueContainer().decode(String.self)
      self = raw.flatMap(Self.init(rawValue:)) ?? .page
    }
  }
}

extension TouchChirp.PageStyle {
  /// Seconds from the first sample to the last. A page takes 0.28 s to slide over.
  public var duration: Double {
    switch self {
    case .swish: 0.26
    case .slide: 0.22
    case .paper: 0.3
    }
  }

  /// The root mean square at full volume, set so each comes out about as loud as the tap. Lasting ten
  /// times as long, they need far less than its peak.
  var strength: Double {
    switch self {
    case .swish: 0.028
    case .slide: 0.054
    case .paper: 0.026
    }
  }

  /// One sound, mono, at `sampleRate`, starting and ending at exactly zero. It is as strong as
  /// `strength` × `volume` (0 to 1), no sample louder than `TouchChirp.fullPeak` × `volume`, and the
  /// same arguments always give the same samples.
  public func samples(forward: Bool, sampleRate: Double, volume: Double) -> [Float] {
    Sound.samples(duration: duration, strength: strength, sampleRate: sampleRate, volume: volume) { make(&$0, forward: forward) }
  }

  /// All are loudest as the page moves fastest, halfway over.
  private func make(_ s: inout Sound, forward: Bool) {
    func glide(_ low: Double, _ high: Double) -> Sound.Glide { forward ? .init(low, high) : .init(high, low) }
    switch self {
    case .swish:
      s.rush(glide(900, 3_200), q: 1.1, seed: 0x5A1) { Sound.swell($0, peak: 0.45) }
    case .slide:
      // The glide, rounded out by its octave, over a little air.
      s.glide(glide(340, 620)) { Sound.swell($0, peak: 0.4) }
      s.glide(glide(680, 1_240), amplitude: 0.15) { Sound.swell($0, peak: 0.4) }
      s.rush(glide(1_000, 1_800), q: 1, amplitude: 0.12, seed: 0x51D) { Sound.swell($0, peak: 0.45) }
    case .paper:
      // Many small crackles as the sheet bends, over the air it moves.
      s.rustle(glide(1_900, 5_800), q: 1.1, crackles: 46, decay: 0.0035, seed: 0x9A9E) { Sound.swell($0, peak: 0.45) }
      s.rush(glide(800, 2_400), q: 1, amplitude: 0.3, seed: 0x9A9F) { Sound.swell($0, peak: 0.5) }
    }
  }
}

extension TouchChirp.OptionsStyle {
  /// Seconds from the first sample to the last, the same both ways. A widget takes 0.7 s to turn over,
  /// the first and last moments of it hardly moving.
  public var duration: Double {
    switch self {
    case .page: 0.6
    case .swoosh: 0.48
    case .notes: 0.42
    }
  }

  /// As for the page sounds; closing is a little softer than opening.
  func strength(opening: Bool) -> Double {
    let strength = switch self {
    case .page: 0.024
    case .swoosh: 0.03
    case .notes: 0.036
    }
    return opening ? strength : strength * 0.8
  }

  /// One sound, as for the page sounds.
  public func samples(opening: Bool, sampleRate: Double, volume: Double) -> [Float] {
    Sound.samples(duration: duration, strength: strength(opening: opening), sampleRate: sampleRate, volume: volume) { make(&$0, opening: opening) }
  }

  private func make(_ s: inout Sound, opening: Bool) {
    func glide(_ low: Double, _ high: Double) -> Sound.Glide { opening ? .init(low, high) : .init(high, low) }
    /// Loudest at `peak` of the way through to open, and as far from the end to close.
    func swell(_ peak: Double) -> (Double) -> Double { { Sound.swell($0, peak: opening ? peak : 1 - peak) } }
    switch self {
    case .page:
      // The sheet bending, deeper and slower than the dashboard's page, over the air under it…
      s.rustle(glide(900, 3_800), q: 1.1, crackles: 60, decay: 0.006, seed: 0x0B0E, level: swell(0.42))
      s.rush(glide(380, 1_600), q: 1, amplitude: 0.45, seed: 0x0B0F, level: swell(0.45))
      // …and, turned back, it lies down.
      if !opening { s.hiss(around: 700, q: 0.8, decay: 0.018, amplitude: 0.5, rise: 0.004, at: 0.5, seed: 0x0B10) }
      s.fadeOut(0.04)
    case .swoosh:
      s.rush(glide(300, 1_700), q: 1.8, seed: 0x500, level: swell(0.55))
    case .notes:
      // C5 and G5, the second close behind the first.
      let notes = opening ? (523.25, 783.99) : (783.99, 523.25)
      s.note(notes.0, decay: 0.07, at: 0)
      s.note(notes.1, decay: 0.09, at: 0.13)
      s.fadeOut(0.08)
    }
  }
}

extension Sound {
  /// A pitch or the middle of a band moving from one frequency to another, evenly to the ear.
  struct Glide {
    let start: Double, end: Double
    init(_ start: Double, _ end: Double) { (self.start, self.end) = (start, end) }

    /// The frequency `u` of the way through, 0 to 1, easing in and out as the motion does.
    func callAsFunction(_ u: Double) -> Double { start * pow(end / start, u * u * (3 - 2 * u)) }
  }

  /// 0 at both ends and 1 at `peak`, on raised cosines, for `u` from 0 to 1.
  static func swell(_ u: Double, peak: Double) -> Double {
    0.5 * (1 - cos(Double.pi * (u < peak ? u / peak : (1 - u) / (1 - peak))))
  }

  /// A sine along `glide` across the whole sound, as loud as `level` says for each moment from 0 to 1.
  mutating func glide(_ glide: Glide, amplitude: Double = 1, level: (Double) -> Double) {
    let last = Double(wave.count - 1)
    var phase = 0.0
    for i in wave.indices {
      let u = Double(i) / last
      wave[i] += amplitude * level(u) * sin(phase)
      phase += 2 * Double.pi * glide(u) / rate
    }
  }

  /// Air rushing past: noise in a band that moves along `glide`, as loud as `level` says for each
  /// moment from 0 to 1, where 1 is as strong as a sine of `amplitude`.
  mutating func rush(_ glide: Glide, q: Double, amplitude: Double = 1, seed: UInt64, level: (Double) -> Double) {
    let last = Double(wave.count - 1)
    let band = movingBand(glide, q: q, seed: seed)
    for i in wave.indices { wave[i] += amplitude * level(Double(i) / last) * band[i] }
  }

  /// Paper: the same moving band of noise, broken up into `crackles` at random moments, each dying away
  /// by e in about `decay` seconds. `level` says how strong they are for each moment from 0 to 1.
  mutating func rustle(_ glide: Glide, q: Double, crackles: Int, decay: Double, amplitude: Double = 1,
                       seed: UInt64, level: (Double) -> Double) {
    // Placed in seconds, not samples, so the paper crackles alike at every sample rate.
    var random = Noise(seed: seed)
    func chance() -> Double { (random.next() + 1) / 2 }
    let last = Double(wave.count - 1)
    var gate = [Double](repeating: 0, count: wave.count)
    for k in 0 ..< crackles {
      // One in each equal stretch of the sound, so there are no long gaps.
      let u = (Double(k) + chance()) / Double(crackles)
      let strength = level(u) * (0.25 + 0.75 * pow(chance(), 2))
      let fade = decay * (0.5 + chance())
      let first = Int((u * last).rounded(.up))
      for i in first ..< min(first + Int(6 * fade * rate), gate.count) {
        let t = Double(i - first) / rate
        gate[i] += strength * min(t / 0.0006, 1) * exp(-t / fade)
      }
    }
    let band = movingBand(glide, q: q, seed: seed &+ 1)
    // A last crackle can ring past `level`'s end, so the whole swells too and still ends at zero.
    for i in wave.indices { wave[i] += amplitude * gate[i] * Self.swell(Double(i) / last, peak: 0.5).squareRoot() * band[i] }
  }

  /// A soft note with a little of its octave, struck gently.
  mutating func note(_ frequency: Double, decay: Double, at start: Double) {
    ring(frequency, decay: decay, rise: 0.008, at: start)
    ring(frequency * 2, decay: decay * 0.5, amplitude: 0.18, rise: 0.008, at: start)
  }

  /// White noise through two band-passes in a row, which leave less hiss above the band than one, their
  /// middle moving along `glide`. It is as strong as a sine of 1 wherever the band is, on average.
  private func movingBand(_ glide: Glide, q: Double, seed: UInt64) -> [Double] {
    var noise = Noise(seed: seed)
    var first = BandPass(center: glide(0), q: q, rate: rate), second = first
    for _ in 0 ..< Int(0.005 * rate) { _ = second(first(noise.next())) }
    let last = Double(wave.count - 1)
    var band = wave.indices.map { i in
      let center = glide(Double(i) / last)
      first.tune(to: center, q: q, rate: rate)
      second.tune(to: center, q: q, rate: rate)
      // A band as wide for its pitch lets more noise through the higher it is.
      return second(first(noise.next())) / center.squareRoot()
    }
    let rms = (band.reduce(0) { $0 + $1 * $1 } / Double(band.count)).squareRoot()
    guard rms > 0 else { return band }
    for i in band.indices { band[i] /= rms * 2.squareRoot() }
    return band
  }
}
