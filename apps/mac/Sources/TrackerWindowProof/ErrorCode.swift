import Foundation

extension Error {
  // The description of an error can hold a path; its domain and its code cannot.
  var domainAndCode: String {
    let error = self as NSError
    return "\(error.domain) \(error.code)"
  }
}
