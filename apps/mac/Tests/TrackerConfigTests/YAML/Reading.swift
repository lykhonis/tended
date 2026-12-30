import Foundation
import TrackerConfig
import TrackerCore
import TrackerTestSupport

struct UnexpectedIssues: Error {
  let issues: [ConfigIssue]
}

func read(_ text: String) -> TreeResult {
  YAMLConfigCodec.read(Data(text.utf8))
}

func readFixture(_ name: String) throws -> TreeResult {
  YAMLConfigCodec.read(try Data(contentsOf: Fixtures.url("config/\(name)")))
}

func issues(_ result: TreeResult) -> [ConfigIssue] {
  switch result {
  case .tree: []
  case .issues(let issues): issues
  }
}

func tree(_ result: TreeResult) throws -> ConfigTree {
  switch result {
  case .tree(let tree): return tree
  case .issues(let issues): throw UnexpectedIssues(issues: issues)
  }
}

/// The document, by the reading of the text and then by the rules.
func document(_ result: TreeResult) throws -> ConfigDocument {
  switch Config.read(try tree(result), current: Config.empty) {
  case .document(let document): return document
  case .issues(let issues): throw UnexpectedIssues(issues: issues)
  }
}

/// The issues of the reading of the text, or those of the rules when it gives a tree.
func allIssues(_ result: TreeResult, current: ConfigDocument = Config.empty) -> [ConfigIssue] {
  switch result {
  case .issues(let issues): issues
  case .tree(let tree):
    switch Config.read(tree, current: current) {
    case .document: []
    case .issues(let issues): issues
    }
  }
}

func mark(_ line: Int, _ column: Int) -> SourceMark {
  SourceMark(line: line, column: column)
}
