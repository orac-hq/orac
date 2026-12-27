import SwiftUI

/// What the page of a camera has from the page of a device, besides the sizes.
enum LikeThePages {
  static let wayBack = "back to the devices"
  /// A key that does not answer is faint. So much is left of its own colour, and so much
  /// of the grey is in its words.
  static let faint = (key: 0.4, words: 0.62)
  /// A lamp that says that something is on its way is lit for so many seconds, and dark
  /// for twice as long.
  static let lamp = 0.4
}

/// Where each part of the page of a camera stands. All sizes are in `rem`, as in
/// `assets/css/app.css`. So this page looks as those of the house do.
struct CameraPlan: Equatable {
  enum Shape {
    /// A phone.
    case narrow
    /// A tablet. When it lies, there is room for the key beside the way back.
    case wide, lying
    /// A phone on its side. The picture is as large as it can be, and the way back
    /// beside it has no words.
    case low
  }

  let shape: Shape
  let rem: CGFloat
  /// The way back. On a tablet that lies, the key of the alert is there too.
  let top: CGRect
  let picture: CGRect
  /// The key of the alert, below the picture.
  let key: CGRect?

  /// `size` is the whole window, and `edges` is what the clock, the camera and the
  /// home bar take of it.
  init(_ size: CGSize, edges: EdgeInsets, hasKey: Bool) {
    let shape = Shape(size)
    let rem = Self.rem(size, below: edges.bottom)
    (self.shape, self.rem) = (shape, rem)
    let gap = 0.5 * rem

    if shape == .low {
      let back = CGRect(x: edges.leading + gap, y: gap, width: 3.25 * rem, height: 3.25 * rem)
      let start = back.maxX + gap
      (top, key) = (back, nil)
      picture = CGRect(
        x: start, y: gap, width: size.width - edges.trailing - gap - start,
        height: size.height - 2 * gap)
      return
    }

    let margin = 0.625 * rem
    let room = size.width - edges.leading - edges.trailing
    let width = min(room, 60 * rem) - 2 * margin
    let left = edges.leading + (room - width) / 2
    let line = CGRect(
      x: left, y: max(margin, edges.top), width: width,
      height: (shape == .narrow ? 3.25 : 4) * rem)
    let start = line.maxY + gap
    let end = size.height - max(margin, edges.bottom)
    let high = 5.5 * rem
    let below = hasKey && shape != .lying
    let last = below ? end - high - margin : end
    top = line
    picture = CGRect(x: left, y: start, width: width, height: last - start)
    key = below ? CGRect(x: left, y: end - high, width: width, height: high) : nil
  }

  /// A window that is not as wide as this has the look of a phone.
  fileprivate static let tablet: CGFloat = 600

  /// The two rules for `html` in that file.
  private static func rem(_ size: CGSize, below: CGFloat) -> CGFloat {
    if size.width < tablet {
      return min(max(11, min(size.width / 24.375, size.height / 40.5)), 19)
    }
    let fits = min(size.width / 40, size.height / 30, (size.height - below) / 29.375)
    return min(max(10, fits), 24)
  }
}

extension CameraPlan.Shape {
  fileprivate init(_ size: CGSize) {
    self =
      if size.height < 500 { .low } else if size.width < CameraPlan.tablet { .narrow } else {
        size.width > size.height ? .lying : .wide
      }
  }
}
