import Foundation

/// The hours of one client on one day. The day is rounded once and then spread over its lines.
struct DayHours {
  /// In the order of the times. Together they are the rounded attention of the day.
  let attention: [Decimal]
  /// Together with those of attention they are the rounded day.
  let agent: [Decimal]

  init(_ times: ProjectTimes, _ rounding: Rounding) {
    let attended = times.attention.reduce(0, +)
    let day = Self.hundredths(rounding.rounded(attended + times.agent.reduce(0, +)))
    // Never more than the day, because a longer time is never rounded to less.
    let ofAttention = Self.hundredths(rounding.rounded(attended))
    attention = LargestRemainder.spread(ofAttention, over: times.attention).map(Self.hours)
    agent = LargestRemainder.spread(day - ofAttention, over: times.agent).map(Self.hours)
  }

  private static func hundredths(_ milliseconds: Int64) -> Int64 {
    NSDecimalNumber(decimal: Rounding.hours(milliseconds) * 100).int64Value
  }

  private static func hours(_ hundredths: Int64) -> Decimal { Decimal(hundredths) / 100 }
}
