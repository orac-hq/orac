import AVFAudio
import OSLog
import Synchronization

/// Sound as it comes in, until somebody stops it. `DeviceEar` takes that of the
/// microphone, and `nothing` for a lesson.
struct Sound: Sendable {
  /// Whoever gives a piece away never touches it again.
  struct Piece: @unchecked Sendable { let buffer: AVAudioPCMBuffer }

  let pieces: AsyncStream<Piece>
  let stop: @Sendable () -> Void

  static var nothing: Sound { Sound(pieces: AsyncStream { $0.finish() }, stop: {}) }

  /// The first time, the system asks the person.
  static func microphone() async throws -> Sound {
    guard await AVAudioApplication.requestRecordPermission() else { throw Trouble.notAllowed }
    // The answer can come late, when nobody wants to speak any more.
    try Task.checkCancellation()
    let (pieces, out) = AsyncStream.makeStream(of: Piece.self)
    let microphone = Microphone(out)
    return try Sound(pieces: pieces, start: microphone.start, stop: microphone.stop)
  }
}

extension Sound {
  /// A start that fails can have made the music of another app quiet already. So what has
  /// begun ends then too.
  init(
    pieces: AsyncStream<Piece>, start: () throws -> Void, stop: @escaping @Sendable () -> Void
  ) throws {
    do { try start() } catch {
      stop()
      throw error
    }
    self.init(pieces: pieces, stop: stop)
  }
}

/// The sound session of the system. The whole app has one, also with two windows on an iPad.
/// So it stays on until the last microphone ends.
final class SharedSession: Sendable {
  private let open = Mutex<Set<ObjectIdentifier>>([])
  private let turnOff: @Sendable () -> Void

  init(turnOff: @escaping @Sendable () -> Void) { self.turnOff = turnOff }

  /// A start that fails has begun too. It ends with `end`.
  func begin(_ microphone: AnyObject, turnOn: () throws -> Void) throws {
    try open.withLock {
      $0.insert(ObjectIdentifier(microphone))
      try turnOn()
    }
  }

  func end(_ microphone: AnyObject) {
    open.withLock {
      if $0.remove(ObjectIdentifier(microphone)) != nil, $0.isEmpty { turnOff() }
    }
  }
}

/// The microphone of this device. Its queue does one thing after the other.
private final class Microphone: @unchecked Sendable {
  #if os(iOS)
    /// The music goes on that played before. It fails only when nothing did.
    private static let shared = SharedSession {
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
  #endif

  private let engine = AVAudioEngine()
  private let out: AsyncStream<Sound.Piece>.Continuation
  private let queue = DispatchQueue(label: "microphone")
  private var watching: [any NSObjectProtocol] = []
  private var isOver = false

  init(_ out: AsyncStream<Sound.Piece>.Continuation) { self.out = out }

  func start() throws {
    #if os(iOS)
      let session = AVAudioSession.sharedInstance()
      try Self.shared.begin(self) {
        try session.setCategory(.record, mode: .measurement)
        // A push on a key still gives its tick.
        try session.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try session.setActive(true)
      }
      // Something else needs the microphone, eg a call.
      watch(AVAudioSession.interruptionNotification, of: session) { $0.out.finish() }
    #endif
    try queue.sync(execute: open)
    // The engine stops when another microphone takes over, eg that of a headset.
    watch(.AVAudioEngineConfigurationChange, of: engine) { microphone in
      do { try microphone.open() } catch {
        Logger().error("Another microphone did not start: \(error, privacy: .public)")
        microphone.out.finish()
      }
    }
  }

  @Sendable func stop() {
    watching.forEach(NotificationCenter.default.removeObserver)
    queue.sync {
      isOver = true
      engine.inputNode.removeTap(onBus: 0)
      engine.stop()
    }
    out.finish()
    #if os(iOS)
      Self.shared.end(self)
    #endif
  }

  private func open() throws {
    let input = engine.inputNode
    let format = input.outputFormat(forBus: 0)
    // A computer can have no microphone.
    guard format.sampleRate > 0, format.channelCount > 0 else { throw Trouble.other }
    input.removeTap(onBus: 0)
    input.installTap(onBus: 0, bufferSize: 4_096, format: format) { [out] buffer, _ in
      out.yield(Sound.Piece(buffer: buffer))
    }
    engine.prepare()
    try engine.start()
  }

  private func watch(
    _ name: Notification.Name, of object: AnyObject, _ act: @escaping @Sendable (Microphone) -> Void
  ) {
    let token = NotificationCenter.default.addObserver(forName: name, object: object, queue: nil) {
      [weak self, queue] _ in
      queue.async { [weak self] in if let self, !isOver { act(self) } }
    }
    watching.append(token)
  }
}
