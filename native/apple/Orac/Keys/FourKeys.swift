import AppIntents
import SwiftUI
import WidgetKit

/// Four keys on the Home Screen. It does not show what is on, because it can show
/// an old picture for hours. So a push does what a push on the tile does.
struct FourKeys: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(kind: "keys", intent: ChooseKeys.self, provider: Provider()) { entry in
      FourKeysView(entry: entry).containerBackground(.ink, for: .widget)
    }
    .configurationDisplayName("Keys")
    .supportedFamilies([.systemMedium])
    .contentMarginsDisabled()
  }

  struct ChooseKeys: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Keys"
    static let isDiscoverable = false

    @Parameter(title: "Keys", size: [.systemMedium: 4]) var keys: [Key]?
  }

  struct Entry: TimelineEntry {
    let date: Date
    var keys: [Key.Now] = []
  }

  private struct Provider: AppIntentTimelineProvider {
    func placeholder(in _: Context) -> Entry { Entry(date: .now) }

    func snapshot(for choice: ChooseKeys, in _: Context) async -> Entry {
      Entry(date: .now, keys: await keys(choice).map { .init(key: $0, state: nil) })
    }

    /// A key says for a while what a push on it has done. Then it is only a name
    /// again.
    func timeline(for choice: ChooseKeys, in _: Context) async -> Timeline<Entry> {
      let keys = await keys(choice)
      let now = Date.now
      let ends = await Pushes().at(now).values.map(\.until)
      var entries: [Entry] = []
      for date in Set([now] + ends).sorted() {
        let pushes = await Pushes().at(date)
        entries.append(
          Entry(
            date: date,
            keys: keys.map { .init(key: $0, state: pushes[$0.id]?.state, isAnswer: true) }))
      }
      return Timeline(entries: entries, policy: .never)
    }

    private func keys(_ choice: ChooseKeys) async -> [Key] {
      if let keys = choice.keys, !keys.isEmpty { return keys }
      return await Keyring().usual(4)
    }
  }
}

private struct FourKeysView: View {
  let entry: FourKeys.Entry
  @Environment(\.widgetRenderingMode) private var mode

  var body: some View {
    if entry.keys.isEmpty {
      Image(.orac).resizable().frame(width: 64, height: 64).clipShape(.rect(cornerRadius: 15))
        .accessibilityLabel("Orac")
    } else {
      VStack(alignment: .leading, spacing: 10) {
        if let room {
          Text(room).font(.title(17)).foregroundStyle(Color.paper).lineLimit(1)
        }
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
          ForEach(rows, id: \.self) { row in
            GridRow { ForEach(row, id: \.self) { key(entry.keys[$0]) } }
          }
        }
      }
      .padding(14)
    }
  }

  /// On a Home Screen with one tint, the system takes only how solid a colour is.
  private func fill(_ key: Key) -> Color {
    mode == .fullColor ? key.shade : .white.opacity(0.2)
  }

  /// The title, when all keys are in one room.
  private var room: String? {
    let rooms = Set(entry.keys.map(\.key.room))
    return rooms.count == 1 ? rooms.first : nil
  }

  private var rows: [[Int]] {
    let places = Array(entry.keys.indices)
    return stride(from: 0, to: places.count, by: 2).map { Array(places[$0...].prefix(2)) }
  }

  private func key(_ now: Key.Now) -> some View {
    Toggle(now.key.name, isOn: false, intent: PushKey(now.key))
      .toggleStyle(
        Pushed(more: now.outcome ?? (room == nil ? now.key.room : nil), fill: fill(now.key))
      )
      .accessibilityRemoveTraits(.isToggle)
      .accessibilityAddTraits(.isButton)
  }
}

/// A key that answers a push at once. The system draws a widget again only when
/// the push has ended, but a switch turns over as soon as a finger comes down. So
/// a key is a switch that is always off, and on is how it looks after a push.
private struct Pushed: ToggleStyle {
  let more: String?
  let fill: Color

  func makeBody(configuration: Configuration) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      configuration.label.font(.title(16)).foregroundStyle(Color.paper)
      if let more = configuration.isOn ? Key.State.changing.words : more {
        Text(more).font(.line(13)).foregroundStyle(Color.quiet)
      }
    }
    .lineLimit(1)
    .minimumScaleFactor(0.8)
    .padding(.horizontal, 14)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    .background(fill, in: .rect(cornerRadius: 14))
  }
}
