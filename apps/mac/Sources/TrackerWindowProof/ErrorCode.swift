import Foundation

struct DamagedFile: Error {
  let name: String
}

extension Error {
  // The description of an error can hold a path; its domain and its code cannot.
  var domainAndCode: String {
    let error = self as NSError
    return "\(error.domain) \(error.code)"
  }

  var reason: String {
    guard let damaged = self as? DamagedFile else { return domainAndCode }
    return "\(damaged.name), beside the results, is damaged. Delete it and run again"
  }
}
