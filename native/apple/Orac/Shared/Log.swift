import Foundation

extension Error {
  /// What the log shows of an error that can have something of a person's home in its
  /// words, eg the name of a room or an address: where it comes from, and its number.
  var forTheLog: String {
    let error = self as NSError
    return "\(error.domain) \(error.code)"
  }
}
