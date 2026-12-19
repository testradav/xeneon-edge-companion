import AVFoundation
import CoreAudio
import EdgeCore

/// Plays the chosen `TouchChirp` sounds as a finger lands on the Edge, its page turns and a widget
/// turns over, through the Mac's default output so they follow the system volume and mute.
///
/// All audio work happens on one serial queue: a touch only hands it a block, so neither the HID
/// thread nor the main thread ever waits on audio. The engine exists only while one of the sounds is
/// on. Its output runs while they come and pauses after a quiet minute, because running audio
/// output holds the device and keeps the Mac from sleeping when idle.
final class TouchChirpPlayer: @unchecked Sendable {
  static let shared = TouchChirpPlayer()

  /// Seconds without a sound before the output pauses; the next one starts it again.
  private static let idleDelay = 60.0
  /// Seconds between two sounds played to hear them in Settings.
  private static let previewGap = 0.25

  /// Sounds of a kind that can play at once. Each takes the next voice, so a quick tap never cuts off
  /// the one before it, and none ever waits behind another.
  private struct Voices {
    private(set) var nodes: [AVAudioPlayerNode] = []
    private var upcoming = 0

    init(_ count: Int = 0) { nodes = (0 ..< count).map { _ in AVAudioPlayerNode() } }

    mutating func next() -> AVAudioPlayerNode? {
      guard !nodes.isEmpty else { return nil }
      defer { upcoming = (upcoming + 1) % nodes.count }
      return nodes[upcoming]
    }
  }

  private let queue = DispatchQueue(label: "pro.seol.EdgeCompanion.chirp", qos: .userInteractive)

  // Queue state
  private var chirp = TouchChirp()
  private var engine: AVAudioEngine?
  private var format: AVAudioFormat?
  /// The touches have voices of their own, so however quickly they come they never cut off the longer
  /// sounds of the page and the widgets, nor those them.
  private var touchVoices = Voices()
  private var motionVoices = Voices()
  /// The sounds that are on, ready to play.
  private var buffers: [TouchChirp.Event: AVAudioPCMBuffer] = [:]
  private var isAwake = false
  private var idle: DispatchWorkItem?
  private var preview: DispatchWorkItem?
  private var configObserver: NSObjectProtocol?
  private var isListening = false
  private var rebuildPending = false

  private lazy var outputListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.rebuildSoon() }

  private init() {}

  /// Takes up the user's setting. Any thread.
  func update(_ chirp: TouchChirp) {
    queue.async { [self] in
      guard chirp != self.chirp else { return }
      let wasOn = !self.chirp.events.isEmpty
      self.chirp = chirp
      if chirp.events.isEmpty {
        tearDown()
        stopListening()
        Log.info(.touch, "chirp off")
      } else if !wasOn {
        startListening()
        if build() { wake() }
        Log.info(.touch, "chirp on")
      } else if let format {
        // Another sound or volume, or one more or fewer on: from now on it plays those.
        buffers = makeBuffers(format)
      }
    }
  }

  /// Plays the sound for `event` once, if it is on; nil plays nothing. Any thread; returns at once.
  func play(_ event: TouchChirp.Event?) {
    guard let event else { return }
    queue.async { [self] in playNow(event) }
  }

  /// Plays those of `events` that are on one after another, in place of any still to come from before.
  func preview(_ events: [TouchChirp.Event]) {
    queue.async { [self] in playInTurn(events.filter(chirp.isOn(for:))) }
  }

  // MARK: - Queue

  private func playInTurn(_ events: [TouchChirp.Event]) {
    preview?.cancel()
    preview = nil
    guard let event = events.first else { return }
    playNow(event)
    let length = buffers[event].map { Double($0.frameLength) / $0.format.sampleRate } ?? 0
    let work = DispatchWorkItem { [weak self] in self?.playInTurn(Array(events.dropFirst())) }
    preview = work
    queue.asyncAfter(deadline: .now() + length + Self.previewGap, execute: work)
  }

  private func playNow(_ event: TouchChirp.Event) {
    guard chirp.isOn(for: event), wake(), let engine, let buffer = buffers[event],
          let voice = event == .touch ? touchVoices.next() : motionVoices.next() else { return }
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
          let format = AVAudioFormat(standardFormatWithSampleRate: output.sampleRate, channels: 1) else {
      Log.error(.touch, "chirp: no audio output")
      return false
    }
    touchVoices = Voices(3)
    motionVoices = Voices(4)
    for voice in touchVoices.nodes + motionVoices.nodes {
      engine.attach(voice)
      engine.connect(voice, to: engine.mainMixerNode, format: format)
    }
    engine.prepare()
    configObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
      self?.rebuildSoon()
    }
    self.engine = engine
    self.format = format
    buffers = makeBuffers(format)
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
    stopVoices()
    engine.pause()
  }

  private func tearDown() {
    idle?.cancel()
    idle = nil
    isAwake = false
    if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
    configObserver = nil
    stopVoices()
    engine?.stop()
    engine = nil
    format = nil
    touchVoices = Voices()
    motionVoices = Voices()
    buffers = [:]
  }

  private func stopVoices() { (touchVoices.nodes + motionVoices.nodes).forEach { $0.stop() } }

  /// The output device or its format changed: the engine has stopped itself, or still points at the
  /// old device. Start over on the current default output. Several notices of one change come as one.
  private func rebuildSoon() {
    queue.async { [self] in
      guard !chirp.events.isEmpty, !rebuildPending else { return }
      rebuildPending = true
      queue.asyncAfter(deadline: .now() + 0.2) { [self] in
        rebuildPending = false
        guard !chirp.events.isEmpty else { return }
        let wasAwake = isAwake
        tearDown()
        if build(), wasAwake { wake() }
        Log.info(.touch, "chirp: audio output changed")
      }
    }
  }

  private func makeBuffers(_ format: AVAudioFormat) -> [TouchChirp.Event: AVAudioPCMBuffer] {
    chirp.events.reduce(into: [:]) { $0[$1] = makeBuffer(for: $1, format) }
  }

  private func makeBuffer(for event: TouchChirp.Event, _ format: AVAudioFormat) -> AVAudioPCMBuffer? {
    let samples = chirp.samples(for: event, sampleRate: format.sampleRate)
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
