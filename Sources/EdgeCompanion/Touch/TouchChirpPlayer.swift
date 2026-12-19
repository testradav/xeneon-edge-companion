import AVFoundation
import CoreAudio
import EdgeCore

/// Plays the chosen `TouchChirp` sound each time a finger lands on the Edge, through the Mac's
/// default output so it follows the system volume and mute.
///
/// All audio work happens on one serial queue: a touch only hands it a block, so neither the HID
/// thread nor the main thread ever waits on audio. The engine exists only while the option is on.
/// Its output runs while touches come and pauses after a quiet minute, because running audio
/// output holds the device and keeps the Mac from sleeping when idle.
final class TouchChirpPlayer: @unchecked Sendable {
  static let shared = TouchChirpPlayer()

  /// Seconds without a chirp before the output pauses; the next touch starts it again.
  private static let idleDelay = 60.0
  /// Chirps that can sound at once. Each touch takes the next voice, so a quick tap never cuts off
  /// the chirp before it, and none ever waits behind another.
  private static let voiceCount = 3

  private let queue = DispatchQueue(label: "pro.seol.EdgeCompanion.chirp", qos: .userInteractive)

  // Queue state
  private var chirp = TouchChirp()
  private var engine: AVAudioEngine?
  private var format: AVAudioFormat?
  private var voices: [AVAudioPlayerNode] = []
  private var nextVoice = 0
  private var buffer: AVAudioPCMBuffer?
  private var isAwake = false
  private var idle: DispatchWorkItem?
  private var configObserver: NSObjectProtocol?
  private var isListening = false
  private var rebuildPending = false

  private lazy var outputListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.rebuildSoon() }

  private init() {}

  /// Takes up the user's setting. Any thread.
  func update(_ chirp: TouchChirp) {
    queue.async { [self] in
      guard chirp != self.chirp else { return }
      let wasOn = self.chirp.isOn
      self.chirp = chirp
      if !chirp.isOn {
        tearDown()
        stopListening()
        Log.info(.touch, "chirp off")
      } else if !wasOn {
        startListening()
        if build() { wake() }
        Log.info(.touch, "chirp on")
      } else if let format {
        // Another sound or volume: the next touch plays the new one.
        buffer = makeBuffer(format)
      }
    }
  }

  /// Chirps once, if the option is on. Any thread; returns at once.
  func play() {
    queue.async { [self] in playNow() }
  }

  // MARK: - Queue

  private func playNow() {
    guard chirp.isOn, wake(), let engine, let buffer, !voices.isEmpty else { return }
    let voice = voices[nextVoice]
    nextVoice = (nextVoice + 1) % voices.count
    // Replaces whatever this voice still had, so taps never pile up.
    voice.scheduleBuffer(buffer, at: nil, options: .interrupts)
    // Playing on an engine that has stopped raises; a device change can stop it at any moment.
    if !voice.isPlaying, engine.isRunning { voice.play() }
  }

  /// Makes the engine and its voices for the current default output, prepared but not running.
  private func build() -> Bool {
    let engine = AVAudioEngine()
    let output = engine.outputNode.outputFormat(forBus: 0)
    guard output.sampleRate > 0, output.channelCount > 0,
          let format = AVAudioFormat(standardFormatWithSampleRate: output.sampleRate, channels: 1),
          let buffer = makeBuffer(format) else {
      Log.error(.touch, "chirp: no audio output")
      return false
    }
    let voices = (0 ..< Self.voiceCount).map { _ in AVAudioPlayerNode() }
    for voice in voices {
      engine.attach(voice)
      engine.connect(voice, to: engine.mainMixerNode, format: format)
    }
    engine.prepare()
    configObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
      self?.rebuildSoon()
    }
    self.engine = engine
    self.format = format
    self.voices = voices
    self.buffer = buffer
    nextVoice = 0
    return true
  }

  /// Gets the output running, building the engine first if there is none, and restarts the idle wait.
  @discardableResult
  private func wake() -> Bool {
    if engine == nil, !build() { return false }
    guard let engine else { return false }
    if !engine.isRunning {
      do {
        try engine.start()
      } catch {
        Log.error(.touch, "chirp: can't start the audio output: \(error.localizedDescription)")
        // A fresh engine on the next touch, for whatever output there is then.
        tearDown()
        return false
      }
    }
    isAwake = true
    idle?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.rest() }
    idle = work
    queue.asyncAfter(deadline: .now() + Self.idleDelay, execute: work)
    return true
  }

  /// Stops the output after a quiet spell. The engine stays prepared, so it starts again quickly.
  private func rest() {
    isAwake = false
    idle = nil
    guard let engine, engine.isRunning else { return }
    voices.forEach { $0.stop() }
    engine.pause()
  }

  private func tearDown() {
    idle?.cancel()
    idle = nil
    isAwake = false
    if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
    configObserver = nil
    voices.forEach { $0.stop() }
    engine?.stop()
    engine = nil
    format = nil
    voices = []
    buffer = nil
  }

  /// The output device or its format changed: the engine has stopped itself, or still points at the
  /// old device. Start over on the current default output. Several notices of one change come as one.
  private func rebuildSoon() {
    queue.async { [self] in
      guard chirp.isOn, !rebuildPending else { return }
      rebuildPending = true
      queue.asyncAfter(deadline: .now() + 0.2) { [self] in
        rebuildPending = false
        guard chirp.isOn else { return }
        let wasAwake = isAwake
        tearDown()
        if build(), wasAwake { wake() }
        Log.info(.touch, "chirp: audio output changed")
      }
    }
  }

  private func makeBuffer(_ format: AVAudioFormat) -> AVAudioPCMBuffer? {
    let samples = chirp.samples(for: .touch, sampleRate: format.sampleRate)
    let frames = AVAudioFrameCount(samples.count)
    guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
          let channel = buffer.floatChannelData?[0] else { return nil }
    samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: samples.count) }
    buffer.frameLength = frames
    return buffer
  }

  // MARK: - Default output

  /// A new engine binds to the default output when it is made, so a change of default rebuilds it.
  private func startListening() {
    guard !isListening else { return }
    var address = Self.defaultOutputAddress
    isListening = AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, outputListener) == noErr
  }

  private func stopListening() {
    guard isListening else { return }
    var address = Self.defaultOutputAddress
    AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, outputListener)
    isListening = false
  }

  private static var defaultOutputAddress: AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                               mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
  }
}
