import Foundation
import TrackerSetup

/// A folder or file of an install plan, as a line of a tree.
struct PlanLine: Equatable, Identifiable {
  let path: String
  /// The whole path, or only the last part below a folder that is listed too.
  let name: String
  let depth: Int

  var id: String { path }

  static func lines(for plan: InstallPlan) -> [PlanLine] {
    var depths: [String: Int] = [:]
    return plan.paths.map { path in
      let parent = (path as NSString).deletingLastPathComponent
      let depth = depths[parent].map { $0 + 1 } ?? 0
      depths[path] = depth
      let name = depth == 0 ? (path as NSString).abbreviatingWithTildeInPath : (path as NSString).lastPathComponent
      return PlanLine(path: path, name: name, depth: depth)
    }
  }
}
