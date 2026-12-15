import Foundation

/// The short chirp that can sound each time a finger lands on the Edge, and the user's setting for it.
public struct TouchChirp: Codable, Equatable, Sendable {
  public var isOn = false
  /// 0 to 1, under the Mac's own output volume.
  public var volume = 0.5

  public init(isOn: Bool = false, volume: Double = 0.5) {
    self.isOn = isOn
    self.volume = Self.clamped(volume)
  }

  private enum CodingKeys: String, CodingKey { case isOn, volume }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    func v<T: Decodable>(_ key: CodingKeys, _ current: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? current }
    isOn = v(.isOn, isOn)
    volume = Self.clamped(v(.volume, volume))
  }

  static func clamped(_ volume: Double) -> Double { volume.isFinite ? min(max(volume, 0), 1) : 0 }
}

extension TouchChirp {
  /// Seconds from the first sample to the last.
  public static let duration = 0.06
  /// The pitch glides up an octave between these, evenly in pitch (exponentially in hertz).
  public static let startFrequency = 2_000.0
  public static let endFrequency = 4_000.0
  /// The loudest sample at full volume, low enough that two overlapping chirps can't clip.
  public static let fullPeak = 0.5
  /// The share of the chirp it takes to swell to full; the rest fades away.
  static let attack = 0.15

  /// One chirp, mono, at `sampleRate`. A raised-cosine swell and fade start and end it at exactly
  /// zero with no slope, so it never clicks; `volume` (0 to 1) scales it.
  public static func samples(sampleRate: Double, volume: Double) -> [Float] {
    guard sampleRate.isFinite, sampleRate > 0 else { return [] }
    let count = Int((sampleRate * duration).rounded())
    guard count > 1 else { return [] }
    let peak = fullPeak * clamped(volume)
    guard peak > 0 else { return [Float](repeating: 0, count: count) }

    let span = Double(count - 1) / sampleRate
    let ratio = endFrequency / startFrequency
    // The phase of an exponential sweep, integrated exactly so the pitch has no drift.
    let phaseScale = 2 * Double.pi * startFrequency * span / log(ratio)
    return (0 ..< count).map { i in
      let u = Double(i) / Double(count - 1)
      let phase = phaseScale * (pow(ratio, u) - 1)
      let envelope = u < attack
        ? 0.5 * (1 - cos(Double.pi * u / attack))
        : 0.5 * (1 + cos(Double.pi * (u - attack) / (1 - attack)))
      return Float(peak * envelope * sin(phase))
    }
  }

  /// Whether a batch of gestures has a finger landing in it. Only that chirps: not drags, scrolls,
  /// momentum, a long press or the lift.
  public static func plays(for actions: [GestureAction]) -> Bool {
    actions.contains { if case .touchBegan = $0 { true } else { false } }
  }
}
