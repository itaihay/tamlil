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

/// Write out how many Speakers there are.
public func speakerCountText(_ count: Int) -> String {
  count == 1 ? "1 speaker" : "\(count) speakers"
}

/// Say that only `count` Speakers were heard, or return `nil` if that is as many as the person
/// said there are at most, or they left the number to Tamlil.
public func fewerSpeakersText(_ count: Int, limit: Int?) -> String? {
  guard let limit, count < limit else { return nil }
  return "Only \(speakerCountText(count)) \(count == 1 ? "was" : "were") heard."
}

/// Write out how long a Recording is: "3 min", "42 min" or "1 hr 28 min", and "45 sec"
/// for one shorter than a minute.
///
/// It is to the nearest minute, or second, since it is there to tell Recordings apart
/// at a glance. No Recording is said to have no length at all. It is never broken over two
/// lines.
public func lengthText(_ length: TimeInterval) -> String {
  let seconds = Int(length.rounded())
  guard seconds >= 60 else { return "\(max(seconds, 1))\u{A0}sec" }
  let (hours, minutes) = Int((length / 60).rounded()).quotientAndRemainder(dividingBy: 60)
  let parts = [hours > 0 ? "\(hours)\u{A0}hr" : nil, minutes > 0 ? "\(minutes)\u{A0}min" : nil]
  return parts.compactMap(\.self).joined(separator: "\u{A0}")
}

/// What stands between two things known of a Recording, such as its date and its length.
/// Where they take two lines it stays at the end of the first.
public let detailSeparator = "\u{A0}· "

/// Write out what is known of a Recording below its name: when it was added, how long it is
/// and the name of its Folder, as far as each is known and asked for. One text rather than
/// several side by side, so that it wraps when it is large.
public func addedText(
  _ date: Date, length: TimeInterval?, folderName: String? = nil, now: Date = .now,
  calendar: Calendar = .autoupdatingCurrent, locale: Locale = .autoupdatingCurrent
) -> String {
  let parts = [
    dateText(date, now: now, calendar: calendar, locale: locale), length.map(lengthText),
    folderName.map(isolated),
  ]
  return parts.compactMap(\.self).joined(separator: detailSeparator)
}

/// Write out how far a Transcription is, from the `fraction` of the Recording that has been
/// processed: "42%".
///
/// It never says 100%, since what was heard last has still to be made into Segments by then.
public func percentageText(_ fraction: Double) -> String {
  "\(min(Int((fraction * 100).rounded()), 99))%"
}

/// Write out how large a file is: "847 KB", "19.6 MB" or "1.4 GB".
///
/// A unit is a thousand of the one before, as in Files, where the person picked it. The
/// unit is in English like the rest of the interface, whatever the phone is set to.
public func sizeText(_ bytes: Int) -> String {
  let kilobytes = (bytes + 500) / 1_000
  guard kilobytes >= 1_000 else { return "\(max(kilobytes, 1))\u{A0}KB" }
  let tenthsOfMegabytes = (bytes + 50_000) / 100_000
  let isLarge = tenthsOfMegabytes >= 10_000
  let tenths = isLarge ? (bytes + 50_000_000) / 100_000_000 : tenthsOfMegabytes
  let decimal = tenths % 10 == 0 ? "" : ".\(tenths % 10)"
  return "\(tenths / 10)\(decimal)\u{A0}\(isLarge ? "GB" : "MB")"
}

/// Say what becomes of a file that is about to be added, and how many Entries are
/// `ahead` of it in the Line, if any are.
public func keepingText(ahead: Int) -> String {
  ["Tamlil keeps its own copy.", aheadText(ahead)].compactMap(\.self).joined(separator: " ")
}

/// Say how many Entries are `ahead` in the Line of a Recording that is about to be transcribed, or
/// return `nil` if none is.
public func aheadText(_ ahead: Int) -> String? {
  guard ahead > 0 else { return nil }
  return "\(recordingCountText(ahead)) \(ahead == 1 ? "is" : "are") ahead of this one."
}

/// Say that the file called `name` is in the Library already, and `entryName`, under
/// which it is there, if that is another.
public func alreadySavedText(_ name: String, as entryName: String) -> String {
  "\(quoted(name)) is already in the Library"
    + (entryName == name ? "." : ", as \(quoted(entryName)).")
}

/// Write a name that a person gave into an English sentence, in quotation marks.
///
/// It is isolated from what is around it, as `isolated(_:)` does.
public func quoted(_ name: String) -> String { "“\(isolated(name))”" }

/// Keep a name that a person gave apart from the text it is written into, whichever way
/// either is read. Without that a sentence that begins with a Hebrew name would be laid out
/// from right to left, and a name with Hebrew and English in it would be mixed up with its
/// neighbours. The two marks take no room and are not read out.
public func isolated(_ name: String) -> String { "\u{2068}\(name)\u{2069}" }
