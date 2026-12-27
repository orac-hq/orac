import SwiftUI

/// The page of a camera. Until the phone has seen the face of the person, it has only
/// the name of the camera.
struct CameraView: View {
  let camera: Camera

  var body: some View {
    GeometryReader { window in
      let edges = window.safeAreaInsets
      let size = CGSize(
        width: window.size.width + edges.leading + edges.trailing,
        height: window.size.height + edges.top + edges.bottom)
      let plan = CameraPlan(size, edges: edges, hasKey: camera.alert != nil)
      ZStack(alignment: .topLeading) {
        plan.shape == .low ? Color.black : .brick
        // It stays the same one when somebody turns the phone. So the picture goes on.
        Screen(camera: camera, plan: plan).placed(in: plan.picture)
        HStack(spacing: 0.5 * plan.rem) {
          WayBack(camera: camera, plan: plan)
          if plan.shape == .lying, let alert = camera.alert {
            AlertKey(alert: alert, plan: plan, push: camera.pushAlert)
              .fixedSize(horizontal: true, vertical: false)
          }
        }
        .placed(in: plan.top)
        if let place = plan.key, let alert = camera.alert {
          AlertKey(alert: alert, plan: plan, push: camera.pushAlert).placed(in: place)
        }
        if camera.isLocked && camera.trouble == nil {
          Locked(camera: camera, height: size.height)
        }
      }
      .frame(width: size.width, height: size.height)
      .offset(x: -edges.leading, y: -edges.top)
    }
    .onChange(of: camera.trouble) { if let trouble = $1 { VoiceOver.say(trouble.words) } }
  }
}

extension View {
  fileprivate func placed(in place: CGRect) -> some View {
    frame(width: place.width, height: place.height).offset(x: place.minX, y: place.minY)
  }
}

/// While the phone looks at the face. The sign is so high that Apple's question does
/// not cover it.
private struct Locked: View {
  let camera: Camera
  let height: CGFloat

  var body: some View {
    VStack(spacing: 14) {
      Image(.camera).resizable().frame(width: 76, height: 76).foregroundStyle(Color.lit)
      if let title = camera.title {
        Text(title)
          .font(.display).multilineTextAlignment(.center).foregroundStyle(Color.paper)
      }
      Spacer()
    }
    .padding(.top, 0.2 * height)
    .padding(.horizontal, 24)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.ink)
  }
}

/// The picture, whole and on black. Without one, it has the words for that.
private struct Screen: View {
  let camera: Camera
  let plan: CameraPlan

  var body: some View {
    ZStack {
      Color.black
      if let picture = camera.picture {
        PageView(view: picture.view)
          .id(ObjectIdentifier(picture))
          .opacity(camera.isLive && !camera.isCovered ? 1 : 0)
          .accessibilityElement()
          .accessibilityLabel(camera.title ?? "")
          .accessibilityAddTraits(.isImage)
          .accessibilityHidden(!camera.isLive)
      }
      if let trouble = camera.trouble {
        Text(trouble.words)
          .font(.title(1.5 * plan.rem))
          .multilineTextAlignment(.center)
          .foregroundStyle(Color.paper)
          .frame(maxWidth: 18 * plan.rem)
      } else if !camera.isLive {
        Image(.camera)
          .resizable()
          .frame(width: 3 * plan.rem, height: 3 * plan.rem)
          .foregroundStyle(Color.edge)
          .accessibilityHidden(true)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .clipShape(.rect(cornerRadius: plan.shape == .low ? 0 : 1.25 * plan.rem))
  }
}

private struct WayBack: View {
  let camera: Camera
  let plan: CameraPlan

  private var rem: CGFloat { plan.rem }

  var body: some View {
    Button(action: camera.leave) {
      HStack(spacing: 0.5 * rem) {
        Image(.back).resizable().frame(width: 1.25 * rem, height: 1.25 * rem)
        if plan.shape != .low {
          words
          Spacer(minLength: 0)
        }
      }
      .padding(.horizontal, plan.shape == .low ? 0 : (plan.shape == .narrow ? 0.875 : 0.625) * rem)
    }
    .buttonStyle(Tile(fill: .paper, ink: .ink, corner: 0.875 * rem))
    .keyboardShortcut(.cancelAction)
    .accessibilityLabel(
      [camera.name, camera.room, LikeThePages.wayBack].compactMap(\.self).joined(separator: ", "))
  }

  @ViewBuilder private var words: some View {
    let isNarrow = plan.shape == .narrow
    VStack(alignment: .leading, spacing: 0.125 * rem) {
      if let name = camera.name {
        Text(name)
          .font(.title((isNarrow ? 1.375 : 1.25) * rem))
          .frame(height: (isNarrow ? 1.5 : 1.375) * rem)
      }
      if let room = camera.room {
        Text(room)
          .font(.custom(Font.lines, fixedSize: (isNarrow ? 1 : 1.0625) * rem).weight(.semibold))
          .frame(height: (isNarrow ? 1.125 : 1.25) * rem)
      }
    }
    .lineLimit(1)
    .minimumScaleFactor(0.7)
  }
}

private struct AlertKey: View {
  let alert: Key.State
  let plan: CameraPlan
  let push: () -> Void

  private var rem: CGFloat { plan.rem }
  private var isLying: Bool { plan.shape == .lying }

  var body: some View {
    Button(action: push) {
      HStack(spacing: (isLying ? 0.6 : 0.75) * rem) {
        sign.frame(width: 1.5 * rem, height: 1.5 * rem)
        Text("Alert on motion").font(.title((isLying ? 1.25 : 1.375) * rem)).lineLimit(1)
      }
      .padding(.horizontal, 1.25 * rem)
    }
    .buttonStyle(Tile(fill: look.fill, ink: look.ink, corner: (isLying ? 0.875 : 1.25) * rem))
    .disabled(alert == .noAnswer)
    .accessibilityValue(alert.words)
  }

  /// As a tile on the pages. One that does not answer is faint there.
  private var look: (fill: Color, ink: Color) {
    switch alert {
    case .on: (.lit, .ink)
    case .off, .changing, .failed: (.ink, .paper)
    case .noAnswer:
      (
        .brick.mix(with: .ink, by: LikeThePages.faint.key, in: .device),
        .ink.mix(with: .quiet, by: LikeThePages.faint.words, in: .device)
      )
    }
  }

  @ViewBuilder private var sign: some View {
    switch alert {
    case .on: Image(.tick).resizable()
    case .failed:
      Image(.cross).resizable().background(Color.wrong, in: .rect(cornerRadius: 0.375 * rem))
    case .changing: Lamp().clipShape(.rect(cornerRadius: 0.375 * rem))
    case .off, .noAnswer: EmptyView()
    }
  }
}

/// It says that something is on its way.
private struct Lamp: View {
  var body: some View {
    let time = LikeThePages.lamp
    TimelineView(.periodic(from: .now, by: time)) { now in
      let step = Int(now.date.timeIntervalSinceReferenceDate / time) % 3
      step == 0 ? Color.lit : .edge
    }
  }
}

/// A key with the sizes of the pages.
private struct Tile: ButtonStyle {
  let fill: Color
  let ink: Color
  let corner: CGFloat

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .foregroundStyle(ink)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(fill, in: .rect(cornerRadius: corner))
      .opacity(configuration.isPressed ? 0.6 : 1)
      .sensoryFeedback(.impact(weight: .light), trigger: configuration.isPressed) { $1 }
  }
}
