#if os(macOS)
  import SwiftUI

  /// The keys of one room, for the panel in the menu bar. While a person looks at
  /// them, they show how the room is now.
  @MainActor @Observable
  final class RoomKeys {
    struct Patience {
      /// The time from one look at the house to the next one.
      var betweenLooks = Duration.seconds(1)
      /// As on the pages.
      var beforeDown = Pages.Patience().beforeDown
    }

    /// All rooms that a person can choose from.
    private(set) var rooms: [Key.Room] = []
    /// It is `nil` while the house of the room answers.
    private(set) var silence: Silence?

    /// The room that the person has chosen. It counts also after the next start.
    private var chosen: Key.Room.ID?
    /// The keys that the person has just pushed. Each one counts until the house
    /// has said again how it is.
    private var pushed: [Key.ID: Key.Now] = [:]
    @ObservationIgnored private var silentSince: ContinuousClock.Instant?
    @ObservationIgnored private let memory: UserDefaults
    @ObservationIgnored private let questions: Questions
    @ObservationIgnored private let patience: Patience
    private static let memo = "menu bar"

    init(
      memory: UserDefaults = .common, questions: Questions = .shared,
      patience: Patience = Patience()
    ) {
      (self.memory, self.questions, self.patience) = (memory, questions, patience)
      chosen = memory.recall(Self.memo)
    }

    /// The room that the person has chosen, or the first one with an activity. It
    /// is `nil` as long as the app knows no house.
    var room: Key.Room? { rooms.first { $0.id == chosen } ?? Keyring.usual(rooms) }

    /// How this key is now. A push counts at once.
    func now(_ key: Key.Now) -> Key.Now { pushed[key.key.id] ?? key }

    func choose(_ room: Key.Room) async {
      chosen = room.id
      memory.keep(room.id, as: Self.memo)
      await look()
    }

    /// Asks the house of the room again and again, until the panel closes.
    func watch() async {
      (silentSince, silence) = (nil, nil)
      await look()
      // The person can have opened a house whose rooms nobody has asked for yet.
      _ = await ring.rooms { house in !rooms.contains { $0.id.house == house.id } }
      while !Task.isCancelled {
        await look()
        try? await Task.sleep(for: patience.betweenLooks)
      }
    }

    /// It says if the person has to say yes first. Then the app comes to the
    /// front, and its page asks.
    func push(_ now: Key.Now) async -> Bool {
      // On the way there, the second click of a double click wants the same again.
      let (key, turn) = (now.key, now.key.turn(from: now.state == .on))
      pushed[key.id] = Key.Now(key: key, state: .changing)
      switch await ring.push(key, turn) {
      case .done(let state):
        pushed[key.id] = Key.Now(key: key, state: state, isAnswer: true)
        return false
      case .asks:
        pushed[key.id] = nil
        questions.ask(key, turn)
        return true
      }
    }

    private var ring: Keyring { Keyring(memory: memory, isInSight: true) }

    private func look() async {
      if rooms.isEmpty { rooms = await ring.rooms { _ in false } }
      let (before, answers) = (chosen, pushed.filter(\.value.isAnswer))
      let house = room?.id.house ?? Houses.kept(in: memory).first?.id
      let now = await ring.rooms { $0.id == house }
      guard !Task.isCancelled, chosen == before else { return }
      rooms = now
      for (id, answer) in answers where pushed[id] == answer { pushed[id] = nil }
      tell(isSilent: room?.isRemembered == true)
    }

    private func tell(isSilent: Bool) {
      guard isSilent else {
        (silentSince, silence) = (nil, nil)
        return
      }
      let since = silentSince ?? .now
      silentSince = since
      silence = since.duration(to: .now) < patience.beforeDown ? .reconnecting : .down
    }
  }

  /// The panel below Orac's icon in the menu bar.
  struct MenuBar: View {
    @State private var keys = RoomKeys()
    @Environment(\.openWindow) private var openWindow

    var body: some View {
      Group {
        if let room = keys.room {
          VStack(alignment: .leading, spacing: 10) {
            RoomName(keys: keys, room: room)
            ScrollView { list(room) }
              .scrollBounceBehavior(.basedOnSize)
              .frame(height: RoomKey.height(of: room.keys.count))
              .opacity(keys.silence == nil ? 1 : 0)
              .disabled(keys.silence != nil)
              .accessibilityHidden(keys.silence != nil)
              .overlay { Text(keys.silence?.words ?? "").foregroundStyle(Color.quiet) }
          }
        } else {
          Button(action: open) {
            Image(.orac).resizable().frame(width: 64, height: 64)
              .clipShape(.rect(cornerRadius: 15))
          }
          .buttonStyle(.plain)
          .accessibilityLabel("Orac")
        }
      }
      .font(.title(17))
      .padding(14)
      .frame(width: 292)
      .background(Color.ink)
      .preferredColorScheme(.dark)
      .task { await keys.watch() }
    }

    private func list(_ room: Key.Room) -> some View {
      VStack(spacing: RoomKey.gap) {
        ForEach(room.keys, id: \.key.id) { key in
          let now = keys.now(key)
          Button {
            Task { if await keys.push(now) { open() } }
          } label: {
            RoomKey(now: now)
          }
          .buttonStyle(.plain)
          .disabled(now.state == .noAnswer)
        }
      }
    }

    private func open() { MacApp.comeToTheFront(openWindow) }
  }

  /// The name of the room. A push on it shows the other ones.
  private struct RoomName: View {
    let keys: RoomKeys
    let room: Key.Room

    var body: some View {
      if keys.rooms.count > 1 {
        Menu {
          ForEach(keys.rooms) { other in
            Toggle(
              other.name,
              isOn: .init {
                other.id == room.id
              } set: { _ in
                choose(other)
              })
          }
        } label: {
          HStack(spacing: 6) {
            name
            Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
              .foregroundStyle(Color.quiet)
          }
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
      } else {
        name
      }
    }

    private var name: some View { Text(room.name).foregroundStyle(Color.paper).lineLimit(1) }

    private func choose(_ room: Key.Room) { Task { await keys.choose(room) } }
  }

  /// A key looks as its tile does on the pages: what goes on and off has a switch,
  /// and an activity or an Off has a tick.
  private struct RoomKey: View {
    let now: Key.Now

    static let (height, gap) = (44.0, 6.0)

    /// So many keys below each other. Where they do not all fit, half a key at the
    /// edge says that there are more.
    static func height(of count: Int) -> Double {
      min(Double(count) * (height + gap) - gap, 11.5 * (height + gap) - gap)
    }

    var body: some View {
      HStack(spacing: 8) {
        Text(now.key.name).font(.title(16))
        Spacer(minLength: 0)
        if let words {
          Text(words).font(.line(13)).layoutPriority(1)
        } else if hasSwitch {
          Capsule()
            .fill(isOn ? Color.ink : .edge)
            .frame(width: 36, height: 22)
            .overlay(alignment: isOn ? .trailing : .leading) {
              Circle().fill(isOn ? Color.lit : .paper).padding(3)
            }
        } else if isOn {
          Image(systemName: "checkmark").font(.system(size: 15, weight: .heavy))
        }
      }
      .lineLimit(1)
      .foregroundStyle(now.isLit ? Color.ink : now.state == .noAnswer ? .quiet : .paper)
      .padding(.horizontal, 14)
      .frame(height: Self.height)
      .background(ground, in: .rect(cornerRadius: 14))
      .contentShape(.rect)
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var isOn: Bool { now.state == .on }
    private var hasSwitch: Bool { !now.key.isOff && !now.key.isActivity }

    private var ground: Color {
      if now.isLit { return .lit }
      return isOn ? .edge : .brick
    }

    /// Why the key does not simply say if its thing is on. The panel shows how the
    /// thing is now, so this is never old.
    private var words: String? {
      if now.state == .changing { return Key.Now.moment }
      return Key.Now(key: now.key, state: now.state, isAnswer: true).trouble?.words
    }
  }
#endif
