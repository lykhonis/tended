extension TimeRange {
  func contains(_ moment: Int64) -> Bool {
    start <= moment && moment < end
  }
}

extension Array {
  /// The last element whose time is at or before the moment. The elements are in the order of their times.
  func last(atOrBefore moment: Int64, by time: (Element) -> Int64) -> Element? {
    var low = startIndex
    var high = endIndex
    while low < high {
      let middle = low + (high - low) / 2
      if time(self[middle]) <= moment { low = middle + 1 } else { high = middle }
    }
    return low == startIndex ? nil : self[low - 1]
  }
}
