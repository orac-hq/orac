import Foundation

/// Where something leads that a page asks for. The app shows the pages of the house, and
/// nothing else.
enum Lead: Equatable {
  /// To a page of the house. The right house has to answer there first.
  case page
  /// To a part of a page of the house, in a frame.
  case part
  /// Into the app: the link that makes this phone a trusted one.
  case trust(TrustLink)
  /// To the browser, eg to the page where a person signs in to Home Assistant.
  case browser(URL)
  case nowhere

  /// A person has pushed a link or sent a form, or the page asks by itself.
  enum Cause { case link, form, itself }
  enum Frame { case whole, part }

  /// `frame` is `nil` for a new window, and `home` while nobody knows where the house is.
  init(to url: URL?, by cause: Cause, in frame: Frame?, home: Origin?) {
    if cause == .link, let link = url.flatMap(TrustLink.init) {
      self = .trust(link)
    } else if let url, let place = Origin(url) {
      switch frame {
      case .whole? where place == home: self = .page
      case .part? where place == home: self = .part
      default: self = cause == .itself ? .nowhere : .browser(url)
      }
    } else {
      self = .nowhere
    }
  }
}
