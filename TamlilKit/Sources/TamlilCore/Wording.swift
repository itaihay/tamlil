import Foundation

/// Write out when something was added: "Today, 11:14", "Yesterday, 17:30", "Dec 21",
/// or "Dec 21, 2025" once that is not this year.
///
/// The time and the order of day and month are as the phone is set. `now` decides
/// what today is, so a screen that stays open past midnight has to ask again.
public func dateText(
  _ date: Date, now: Date = .now, calendar: Calendar = .autoupdatingCurrent,
  locale: Locale = .autoupdatingCurrent
) -> String {
  let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
  let isToday = calendar.isDate(date, inSameDayAs: now)
  let yesterday = calendar.date(byAdding: .day, value: -1, to: now)
  if isToday || yesterday.map({ calendar.isDate(date, inSameDayAs: $0) }) == true {
    return (isToday ? "Today, " : "Yesterday, ") + date.formatted(style.hour().minute())
  }
  let day = style.day().month(.abbreviated)
  let isThisYear = calendar.isDate(date, equalTo: now, toGranularity: .year)
  return date.formatted(isThisYear ? day : day.year())
}

/// Write out how many Entries there are, by the word a person has for them.
public func recordingCountText(_ count: Int) -> String {
  count == 1 ? "1 recording" : "\(count) recordings"
}

/// Write out how long a Recording is: "3 min", "42 min" or "1 hr 28 min", and "45 sec"
/// for one shorter than a minute.
///
/// It is to the nearest minute, or second, since it is there to tell Recordings apart
/// at a glance. No Recording is said to have no length at all.
public func lengthText(_ length: TimeInterval) -> String {
  let seconds = Int(length.rounded())
  guard seconds >= 60 else { return "\(max(seconds, 1)) sec" }
  let (hours, minutes) = Int((length / 60).rounded()).quotientAndRemainder(dividingBy: 60)
  let parts = [hours > 0 ? "\(hours) hr" : nil, minutes > 0 ? "\(minutes) min" : nil]
  return parts.compactMap(\.self).joined(separator: " ")
}
