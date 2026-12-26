import Foundation

/// The link in the QR code on Orac's page of the trusted phones
/// (`OracWeb.TrustLink`).
struct TrustLink: Equatable {
  let house: House.ID
  /// Where this house answers. Each web page can make such a link, so only an
  /// address at home counts.
  let address: Address?
  /// It goes into the proof that this phone knows it, and never out of the app.
  let code: String

  init?(_ link: URL) {
    // The app for the tests has a longer one. A page of the house can also have a
    // link to a computer that is called `trust`.
    guard link.scheme?.hasPrefix("com.geodica.orac") == true, link.host() == "trust",
      let words = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems
    else { return nil }
    let word = { (name: String) in words.first { $0.name == name }?.value ?? "" }
    (house, code) = (word("house"), word("code"))
    // Orac's page writes a name or a number with its port, and no more. With `https`,
    // a name of Tailscale can also belong to a computer that is not at home.
    let at = word("at")
    let address = at.contains("://") ? nil : Address(typed: at)
    self.address = address?.isAtHome == true ? address : nil
    if house.isEmpty || code.isEmpty { return nil }
  }
}
