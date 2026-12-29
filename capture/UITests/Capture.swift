import UIKit
import XCTest

// TEMPORARY, see capture.yml.

/// What every class here drives the app with. The app is the patched one (patch.py), and what it begins
/// with is written by seed.py. Pictures go to /tmp/shots as <screen>.png, <screen>-dark.png and
/// <screen>-largest.png.
class Base: XCTestCase {
  let app = XCUIApplication(bundleIdentifier: "com.itaihay.tamlil")
  var mode: String { "light" }
  var suffix: String { mode == "light" ? "" : "-\(mode)" }
  var isLargest: Bool { mode == "largest" }
  /// The Library of the last launch.
  private var seed: String?

  // MARK: Reporting

  func file(_ name: String) -> URL { URL(fileURLWithPath: "/tmp/shots/\(name)") }
  func shoot(_ screen: String) {
    try? XCUIScreen.main.screenshot().pngRepresentation.write(to: file("\(screen)\(suffix).png"))
  }
  /// Take a picture and, in the largest text, more of them further down.
  func shootTall(_ screen: String, more: Int = 1) {
    shoot(screen)
    guard isLargest else { return }
    for n in 1...more { scroll(); shoot("\(screen)-more\(n == 1 ? "" : "\(n)")") }
  }
  func note(_ what: String) { print("NOTE \(mode): \(what)") }
  @discardableResult func check(_ ok: Bool, _ what: String) -> Bool {
    print("CHECK \(ok ? "ok  " : "FAIL") \(mode): \(what)")
    if !ok {
      let name = what.prefix(50).map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
      try? XCUIScreen.main.screenshot().pngRepresentation.write(to: file("FAIL-\(name)-\(mode).png"))
      try? app.debugDescription.write(
        to: file("dump-\(name)-\(mode).txt"), atomically: true, encoding: .utf8)
    }
    return ok
  }
  override func record(_ issue: XCTIssue) { print("ISSUE \(mode): \(issue.compactDescription)"); super.record(issue) }

  // MARK: The app

  override func setUp() {
    continueAfterFailure = true
    deadline = Date().addingTimeInterval(430)
  }

  /// After this no other step is begun, for the pictures there are to get out in time.
  var deadline = Date.distantFuture
  /// Do one step and go back to the main page. One that fails leaves the next as it was.
  func step(_ name: String, _ body: () -> Void) {
    guard Date() < deadline else { return note("SKIPPED \(name), out of time") }
    let start = Date()
    home(); body(); home()
    note("\(name) took \(Int(Date().timeIntervalSince(start))) s")
  }

  /// While this is on, a Speaker Detection stands at 43%.
  func hold(_ isOn: Bool) {
    if isOn { try? "on".write(to: file("hold-speakers.txt"), atomically: true, encoding: .utf8) }
    else { try? FileManager.default.removeItem(at: file("hold-speakers.txt")) }
  }

  /// Launch the app with what is in the seed, or with `nil` with what it has.
  func launch(_ seed: String?) {
    self.seed = seed
    for name in ["pick.txt"] {
      try? FileManager.default.removeItem(at: file(name))
    }
    app.launchEnvironment = ["MODEL": "ready"]
    if let seed { app.launchEnvironment["SEED"] = "/tmp/seed/\(seed)" }
    if isLargest {
      app.launchArguments = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    }
    app.launch()
    check(app.navigationBars["Library"].waitForExistence(timeout: 60), "launched with \(seed ?? "what it had")")
    let no = app.alerts.buttons["Not Now"].firstMatch
    if no.exists { note("asked about the summary model"); no.tap() }
    sleep(1)
  }

  /// Start over from here on, if that is needed, with what is there.
  func keepWhatThereIs() { seed = nil }

  /// Hand the app a file as the files picker would.
  func put(_ name: String, in list: String) {
    try? "/tmp/shots/\(name)".write(to: file("\(list).txt"), atomically: true, encoding: .utf8)
  }

  // MARK: Finding

  func wait(_ seconds: Double, for condition: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(seconds)
    repeat {
      if condition() { return true }
      usleep(300_000)
    } while Date() < end
    return false
  }
  func containing(_ text: String) -> NSPredicate { NSPredicate(format: "label CONTAINS %@", text) }
  func text(_ part: String) -> XCUIElement {
    app.descendants(matching: .any).matching(containing(part)).firstMatch
  }
  func bar(_ title: String) -> XCUIElement { app.navigationBars[title] }
  func row(_ name: String) -> XCUIElement { app.collectionViews.cells.containing(containing(name)).firstMatch }
  func says(_ name: String, _ words: String) -> Bool {
    // In the largest text a row further down is not there yet.
    if isLargest, !row(name).exists { _ = find(name) }
    return row(name).descendants(matching: .any).matching(containing(words)).firstMatch.exists
  }

  // MARK: Doing

  func at(_ x: Double, _ y: Double) -> XCUICoordinate {
    app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
  }
  /// Go down by about half a screen, or up, without a fling.
  func scroll(up: Bool = false) {
    at(0.5, up ? 0.35 : 0.75).press(
      forDuration: 0.05, thenDragTo: at(0.5, up ? 0.8 : 0.3), withVelocity: .default,
      thenHoldForDuration: 0.1)
    usleep(500_000)
  }
  func toTop() { for _ in 0..<(isLargest ? 12 : 4) { app.swipeDown(velocity: .fast) }; sleep(1) }

  @discardableResult func tap(_ element: XCUIElement, _ what: String, wait seconds: Double = 5) -> Bool {
    guard element.waitForExistence(timeout: seconds) else { return check(false, "no \(what) to tap") }
    element.tap(); sleep(1)
    return true
  }
  @discardableResult func tapButton(_ name: String) -> Bool { tap(app.buttons[name].firstMatch, name) }
  @discardableResult func tapBar(_ name: String) -> Bool {
    tap(app.navigationBars.buttons[name].firstMatch, "\(name) at the top")
  }
  /// Tap what a menu offers, which may be a button, a switch or a menu item.
  func choose(_ name: String) {
    let kinds = [app.buttons, app.switches, app.menuItems].map { $0[name].firstMatch }
    // In the largest text a menu does not show all it has, and lists the rest above.
    for n in 0..<6 where !wait(2, for: { kinds.contains { $0.exists && $0.isHittable } }) && isLargest {
      let (from, to) = n < 3 ? (0.75, 0.45) : (0.55, 0.9)
      at(0.5, from).press(forDuration: 0.05, thenDragTo: at(0.5, to), withVelocity: .default, thenHoldForDuration: 0.1)
    }
    tap(kinds.first { $0.exists } ?? kinds[0], "\(name) in the menu", wait: 1)
  }
  /// Cancel a question, whose buttons may have to be scrolled to.
  func cancelAlert() {
    let cancel = app.alerts.buttons["Cancel"].firstMatch
    for _ in 0..<4 where !cancel.isHittable {
      at(0.5, 0.85).press(forDuration: 0.05, thenDragTo: at(0.5, 0.5), withVelocity: .default, thenHoldForDuration: 0.1)
    }
    tap(cancel, "Cancel in the question")
  }
  func closeMenu() { at(0.5, 0.25).tap(); sleep(1) }

  /// Scroll to the row, going down from here and then once more from the top, and tap the part of it that
  /// no bar covers.
  @discardableResult func tapRow(_ name: String) -> Bool {
    guard let point = find(name) else { return check(false, "no row \(name)") }
    point.tap()
    return true
  }
  /// Scroll to the row, and return a point of it that no bar covers.
  func find(_ name: String) -> XCUICoordinate? {
    let height = app.windows.firstMatch.frame.height
    let small = app.buttons["Stop Playing"].firstMatch
    let (first, last) = (170.0, small.exists ? small.frame.minY - 12 : height - 80)
    for pass in 0..<2 {
      if pass == 1 { toTop(); toTop() }
      for _ in 0..<(isLargest ? 24 : 10) {
        let found = row(name)
        if found.exists {
          let frame = found.frame
          let (top, bottom) = (max(frame.minY, first), min(frame.maxY, last))
          if bottom - top > min(30, frame.height / 2) {
            return app.coordinate(withNormalizedOffset: .zero)
              .withOffset(CGVector(dx: frame.midX * 0.7, dy: (top + bottom) / 2))
          }
        }
        scroll()
      }
    }
    return nil
  }
  @discardableResult func open(_ name: String) -> Bool {
    guard tapRow(name) else { return false }
    sleep(2)
    return true
  }
  func back() {
    let button = app.navigationBars.buttons["BackButton"].firstMatch
    (button.exists ? button : app.navigationBars.buttons.element(boundBy: 0)).tap(); sleep(1)
  }

  var closeSearch: XCUIElement {
    app.buttons.matching(NSPredicate(format: "label IN {'Close', 'close', 'Cancel'}")).firstMatch
  }
  var isHome: Bool {
    let select = app.navigationBars.buttons["Select"].firstMatch
    return bar("Library").exists && select.exists && select.isHittable
  }
  /// Get back to the main page, whatever is open, or start over with the same Library.
  func home() {
    for _ in 0..<6 {
      if isHome { return }
      let ways = [
        app.alerts.buttons["Cancel"].firstMatch, app.navigationBars.buttons["Cancel"].firstMatch,
        app.navigationBars.buttons["Done"].firstMatch, app.buttons["Close Search"].firstMatch,
        app.navigationBars.buttons["BackButton"].firstMatch, closeSearch,
      ]
      if let way = ways.first(where: { $0.exists && $0.isHittable }) { way.tap() } else { closeMenu() }
      sleep(1)
    }
    if !isHome { note("had to start over"); launch(seed) }
  }

  /// Tap Add and Add File, again if the app was too busy to take it.
  func addFile() {
    tapButton("Add"); choose("Add File")
    guard FileManager.default.fileExists(atPath: file("pick.txt").path) else { return }
    if !wait(5, for: { !FileManager.default.fileExists(atPath: file("pick.txt").path) }) {
      note("Add File had to be tapped twice")
      if !app.buttons["Add File"].firstMatch.exists { tapButton("Add") }
      choose("Add File")
    }
  }
  /// Go to Add File with `name` as what the files picker gives, and wait for the sheet called `title`.
  @discardableResult func pick(_ name: String, expecting title: String = "New Recording") -> Bool {
    put(name, in: "pick")
    addFile()
    let came = bar(title).waitForExistence(timeout: 20)
    sleep(1)
    return came
  }
}

/// One line of a Transcript that is on the page.
struct Line {
  let label: String
  let frame: CGRect

  /// What it says without the time, "דובר 1: כמה זמן".
  var text: String { label.replacingOccurrences(of: #"^[0-9:]+, "#, with: "", options: .regularExpression) }
  /// "דובר 1", or nil without a Speaker. No line of the conversation has a colon in its first 14 letters
  /// but one, which begins with "מצוין".
  var speaker: String? {
    let parts = text.components(separatedBy: ": ")
    guard parts.count > 1, parts[0].count < 15, !parts[0].contains(".") else { return nil }
    return parts[0]
  }
  var words: String {
    guard let speaker else { return text }
    return String(text.dropFirst(speaker.count + 2))
  }
}

/// The screens of Speaker Detection. Each test launches the app anew, with a Library of seed.py.
class Walk: Base {
  // As in seed.py.
  let detecting = "טיול לירושלים", waiting = "מה מביאים לטיול", failed = "שיחה על המסלול"
  let plain = "Weekend plans", labelled = "תכנון הטיול", unsaved = "שיחה ששותפה"
  let cancelDetection = "Cancel Speaker Detection"

  // MARK: The Transcript

  /// The lines there are in the tree, from the top, which are those on the page and a few around it.
  func lines() -> [Line] {
    guard let root = try? app.snapshot() else { return [] }
    var found: [Line] = []
    func look(_ element: XCUIElementSnapshot) {
      if element.label.range(of: #"^[0-9]+:[0-9][0-9], "#, options: .regularExpression) != nil,
        element.elementType == .staticText || element.elementType == .textView || element.elementType == .other
      { found.append(Line(label: element.label, frame: element.frame)) }
      for child in element.children { look(child) }
    }
    look(root)
    return found.sorted { $0.frame.minY < $1.frame.minY }
  }
  /// The first line of which most is below the bar at the top.
  func topLine() -> Line? { lines().first { $0.frame.midY > 125 } }
  /// Every line of the open Transcript in order, going from its top to its end.
  func allLines() -> [Line] {
    toPageTop()
    var all: [Line] = []
    for _ in 0..<14 {
      let new = lines().filter { line in !all.contains { $0.label == line.label } }
      if new.isEmpty, !all.isEmpty { break }
      all += new
      scroll()
    }
    toPageTop()
    return all
  }
  func speakers(of lines: [Line]) -> [String] {
    lines.compactMap(\.speaker).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
  }
  func toPageTop() { for _ in 0..<(isLargest ? 8 : 4) { app.swipeDown(velocity: .fast) }; sleep(1) }
  func toPageEnd() {
    let credit = text("Speakers detected with")
    for _ in 0..<(isLargest ? 25 : 8) where !(credit.exists && credit.isHittable) { app.swipeUp(velocity: .fast) }
    app.swipeUp(velocity: .fast); sleep(1)
  }
  /// Scroll until `element` can be tapped.
  @discardableResult func reveal(_ element: XCUIElement, tries: Int = 10) -> Bool {
    for _ in 0..<tries where !(element.exists && element.isHittable) { scroll() }
    return element.exists && element.isHittable
  }
  func revealAndTap(_ element: XCUIElement, _ what: String) {
    reveal(element); tap(element, what)
  }

  // MARK: The menu and the sheet

  func openTextOptions() { tap(app.buttons["Text Options"].firstMatch, "Text Options") }
  /// What a menu that is open offers as `name`, and not what is called so on the page behind it.
  func offer(_ name: String) -> XCUIElement? {
    for kind in [app.switches, app.menuItems, app.buttons] {
      let all = kind.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex
      if let found = all.last(where: { $0.exists && $0.isHittable }) { return found }
    }
    return nil
  }
  func tapOffer(_ name: String) {
    guard let found = offer(name) else { check(false, "\(name) is in the menu"); return }
    found.tap(); sleep(1)
  }

  var sheet: XCUIElement { app.navigationBars.buttons["Done"].firstMatch }
  func openSpeakers() {
    toPageTop()
    revealAndTap(app.buttons["Speakers"].firstMatch, "Speakers under the heading")
    check(bar("Speakers").waitForExistence(timeout: 5), "the list of Speakers opens")
    sleep(1)
  }
  /// A row of the list of Speakers, whose label begins with what they are called.
  func speakerRow(_ name: String) -> XCUIElement {
    app.collectionViews.cells.containing(
      NSPredicate(format: "label MATCHES %@", "(?s)\\P{L}{0,2}\(name).*")).firstMatch
  }
  func openSpeaker(_ name: String) {
    let found = speakerRow(name)
    reveal(found, tries: 5)
    tap(found, "the row of \(name)")
    check(field.waitForExistence(timeout: 5), "the screen of \(name) opens")
  }
  var field: XCUIElement { app.textFields["Name"].firstMatch }
  var typed: String {
    let value = field.value as? String ?? ""
    return value == "Name" ? "" : value
  }
  /// Put `name` in the field in place of what is there, without confirming it.
  func type(_ name: String) {
    tap(field, "the field for the name")
    for x in [0.03, 0.97, 0.5] where !typed.isEmpty {
      field.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).tap()
      field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 15))
    }
    field.typeText(name); sleep(1)
    check(typed == name, "the field has “\(name)” (it has “\(typed)”)")
  }
  /// Swipe the sheet down until it is gone.
  func swipeSheetAway() {
    for _ in 0..<4 where sheet.exists {
      let bar = app.navigationBars.containing(.button, identifier: "Done").firstMatch
      bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        .press(forDuration: 0.05, thenDragTo: at(0.5, 0.98), withVelocity: .fast, thenHoldForDuration: 0)
      sleep(2)
    }
    check(!sheet.exists, "the sheet is swiped away")
  }
  func openSamePerson() {
    let row = app.descendants(matching: .any).matching(containing("Same person as")).firstMatch
    revealAndTap(row, "Same person as…")
  }

  // MARK: The New Recording sheet, the Library while detecting, and what a page says of it

  func test1States() {
    hold(true)
    launch("states")
    step("library") { library() }
    step("new-recording") { newRecording() }
    step("detecting") { detectingPage() }
    step("waiting") { waitingPage() }
    step("failed") { failedPage() }
    step("more-menu") { moreMenu() }
    if !isLargest { step("about") { about() } }
    step("cancelled") { cancelledPage() }
    hold(false)
    if mode == "light" { step("real engine after waiting") { realAfterWaiting() } }
  }

  func library() {
    check(wait(60) { says(detecting, "Detecting speakers 4") }, "the first row is detecting and says how far")
    check(says(waiting, "Waiting"), "the second row waits")
    check(!says(failed, "Failed"), "a failed Detection is not told in the list")
    toTop(); shootTall("library", more: 2)
  }

  func newRecording() {
    guard check(pick("שיחה בין שלושה.m4a"), "the sheet of Add File opens") else { return }
    let toggle = app.switches["Detect Speakers"].firstMatch
    if isLargest { shoot("new-recording") }
    guard check(reveal(toggle, tries: 3) , "it offers Detect Speakers") else { return }
    check(app.switches["Timestamps"].firstMatch.exists, "it offers Timestamps")
    note("Detect Speakers is \(toggle.value ?? "?") at first")
    // Clear of the button at the bottom, which lies over the rows.
    if isLargest { scroll() }
    turnOn(toggle)
    if isLargest { shoot("new-recording-more"); scroll(); shoot("new-recording-more2") } else { shoot("new-recording") }
    tapBar("Cancel")
  }
  func turnOn(_ toggle: XCUIElement) {
    // In the largest text the element is the whole row, and only the switch in it can be tapped.
    let inner = toggle.switches.firstMatch
    if isLargest, inner.exists, toggle.value as? String != "1" { inner.tap(); sleep(1) }
    for x in isLargest ? [0.5, 0.93] : [0.93, 0.5] where toggle.exists && toggle.value as? String != "1" {
      toggle.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).tap(); sleep(1)
    }
    check(toggle.exists && toggle.value as? String == "1", "Detect Speakers is on")
  }

  func detectingPage() {
    guard open(detecting) else { return }
    let cancel = app.buttons[cancelDetection].firstMatch
    check(reveal(cancel, tries: isLargest ? 4 : 1), "it offers Cancel Speaker Detection")
    toPageTop(); shootTall("detecting", more: 3)
    check(!lines().isEmpty, "the text can be read meanwhile")
    check(speakers(of: lines()).isEmpty, "without labels")
    if !isLargest {
      scroll(); scroll(); shoot("detecting-scrolled")
      check(text("Detecting speakers… ").exists, "the bar says how far it is")
    }
  }

  func waitingPage() {
    guard open(waiting) else { return }
    check(text("Waiting to detect speakers").exists, "it says that it waits")
    shoot("waiting")
  }

  func failedPage() {
    guard open(failed) else { return }
    check(text("Speakers couldn't be detected").exists || text("Speakers couldn’t be detected").exists, "it says so")
    check(reveal(app.buttons["Detect Speakers"].firstMatch, tries: isLargest ? 4 : 1), "it offers to try again")
    toPageTop(); shootTall("failed")
  }

  func moreMenu() {
    guard open(plain) else { return }
    check(!app.buttons["Detect Speakers"].exists, "the page itself does not offer it where it was never asked for")
    tapBar("More")
    check(app.buttons["Detect Speakers"].firstMatch.waitForExistence(timeout: 5), "More offers Detect Speakers")
    shoot("more-menu")
    closeMenu()
  }

  func about() {
    tapBar("More"); choose("About")
    check(bar("About").waitForExistence(timeout: 5), "About opens")
    let last = text("WeSpeaker")
    shoot("about")
    for _ in 0..<4 where !(last.exists && last.isHittable) { scroll() }
    check(last.exists && text("pyannote segmentation").exists, "it credits both speaker models")
    shoot("about-speaker-models")
  }

  func cancelledPage() {
    guard open(detecting) else { return }
    revealAndTap(app.buttons[cancelDetection].firstMatch, cancelDetection)
    check(wait(8) { !app.buttons[cancelDetection].exists && app.buttons["Detect Speakers"].exists },
      "after Cancel there is the button to detect them")
    check(!text("Speakers couldn").exists, "and nothing that says it failed")
    toPageTop(); shootTall("cancelled")
  }

  func realAfterWaiting() {
    let start = Date()
    check(wait(150) { !says(waiting, "Waiting") && !says(waiting, "Detecting") },
      "the one that waited is done, with the real engine")
    note("that took \(Int(Date().timeIntervalSince(start))) s")
    guard open(waiting) else { return }
    let found = speakers(of: allLines())
    check(found.count >= 2, "and has labels: \(found)")
  }

  // MARK: The labelled Transcript, its options, the search

  func test2Labelled() {
    hold(true)
    launch("labelled")
    step("transcript") { transcript() }
    step("text-options") { textOptions() }
    if !isLargest {
      step("search") { search() }
      step("unsaved") { unsavedPage() }
    }
  }

  func transcript() {
    guard open(labelled) else { return }
    shootTall("transcript", more: 2)
    let split = text("ויש איפה לחנות")
    if isLargest { for _ in 0..<20 where !(split.exists && split.isHittable) { scroll() } } else { reveal(split) }
    sleep(1); shoot("transcript-split")
    if !isLargest {
      let all = allLines()
      check(speakers(of: all) == ["דובר 1", "דובר 2", "דובר 3"], "three Speakers by their numbers: \(speakers(of: all))")
      check(all.contains { $0.text == "דובר 3: בערך שעה." }, "a Segment is split where the Speaker changes")
      check(all.allSatisfy { $0.speaker != nil }, "every line of \(all.count) has a Speaker")
    }
    toPageEnd()
    check(text("Speakers detected with").exists, "the models are credited at the end")
    shoot("transcript-end")
  }

  func textOptions() {
    guard open(labelled) else { return }
    if !isLargest { scroll(); scroll(); sleep(1) }
    let before = topLine()
    openTextOptions()
    check(offer("Timestamps") != nil && offer("Speakers") != nil && offer("Name Speakers…") != nil || isLargest,
      "Text Options offers Timestamps, Speakers and Name Speakers…")
    shoot("text-options")
    guard !isLargest else { closeMenu(); return }
    tapOffer("Speakers")
    check(offer("Timestamps") != nil, "the menu stays open after a choice")
    shoot("labels-hidden-menu")
    closeMenu()
    let after = topLine()
    shoot("labels-hidden")
    check(speakers(of: lines()).isEmpty, "the labels are hidden")
    comparePlace(before, after, "hiding")
    openTextOptions(); tapOffer("Speakers"); closeMenu()
    check(!speakers(of: lines()).isEmpty, "the labels are back")
    comparePlace(after, topLine(), "showing them again")
    toPageTop()
    check(app.buttons["Speakers"].firstMatch.exists, "the button Speakers is under the heading")
  }
  /// Whether what was the first line on the page is still on it, near the top.
  func comparePlace(_ before: Line?, _ after: Line?, _ what: String) {
    guard let before, let after else { check(false, "\(what): there are lines to compare"); return }
    note("\(what): the top line was “\(before.words.prefix(30))” at \(Int(before.frame.minY)), "
      + "and is “\(after.words.prefix(30))” at \(Int(after.frame.minY))")
    let start = String(before.words.prefix(12))
    let height = app.windows.firstMatch.frame.height
    let same = lines().first { $0.words.contains(start) || before.words.contains($0.words.prefix(12)) }
    check(same.map { $0.frame.maxY > 100 && $0.frame.minY < height / 2 } == true, "\(what) keeps the page near the same words")
  }

  func search() {
    guard open(labelled) else { return }
    tapBar("Search")
    let search = app.textFields.firstMatch
    guard search.waitForExistence(timeout: 5) else { check(false, "the search opens"); return }
    search.typeText("לשם בערך"); sleep(1)
    check(text("1 of 1").exists, "words that run from one Speaker's line into the next are found")
    shoot("search-typing")
    search.typeText("\n"); sleep(1)
    shoot("search")
    tap(app.buttons["Close Search"].firstMatch, "Close Search")
  }

  func unsavedPage() {
    toTop()
    guard open(unsaved) else { return }
    shoot("unsaved")
    scroll(); shoot("unsaved-scrolled")
    check(!speakers(of: lines()).isEmpty, "an Unsaved Recording has labels")
    let save = app.buttons["Save to Library"].firstMatch
    check(save.exists && save.isHittable && app.buttons["Text Options"].firstMatch.isHittable, "its bar has all buttons")
  }

  // MARK: Naming and merging

  func test6Models() {
    hold(true)
    launch("labelled")
    step("two models") {
      guard open("בשני מודלים") else { return }
      shoot("two-models")
      guard !isLargest else { return }
      tap(app.buttons.matching(containing("Whisper")).firstMatch, "the speech model")
      sleep(1); shoot("two-models-menu")
      tap(app.buttons.matching(containing("Zipformer")).firstMatch, "the other speech model")
      sleep(2); shoot("two-models-other")
      check(speakers(of: allLines()) == ["דובר 1", "דובר 2", "דובר 3"], "the other Transcript has its Speakers")
      back()
    }
    step("two models without speakers") {
      if isLargest { back() }
      guard open("בלי דוברים") else { return }
      shoot("two-models-failed")
    }
  }

  func test3Naming() {
    hold(false)
    launch("labelled")
    // These go on from one another.
    step("name") { nameOne() }
    step("name from the menu") { nameFromMenu() }
    step("merge") { merge() }
    step("separate") { separate() }
    if mode == "light" { step("merge with nobody named") { mergeUnnamed() } }
  }

  // Not called `name`, which is what XCTest calls the test itself.
  func nameOne() {
    guard open(labelled) else { return }
    openSpeakers()
    shootTall("speakers")
    if isLargest { scroll(up: true) }
    openSpeaker("דובר 2")
    shoot("speaker")
    type("דנה")
    note("the keyboard \(app.keyboards.firstMatch.exists ? "is" : "is not") on screen")
    shoot("speaker-typing")
    swipeSheetAway()
    if !isLargest {
      let found = speakers(of: allLines())
      check(found == ["דובר 1", "דנה", "דובר 3"], "swiping the sheet away saves the name: \(found)")
    }
    toPageTop()
    let named = text("דנה: ")
    for _ in 0..<12 where !(named.exists && named.isHittable) { scroll() }
    check(named.exists, "the name is on its lines")
    if isLargest { scroll() }
    shoot("transcript-named")
  }

  func nameFromMenu() {
    guard open(labelled) else { return }
    openTextOptions()
    if isLargest { choose("Name Speakers…") } else { tapOffer("Name Speakers…") }
    let opens = bar("Speakers").waitForExistence(timeout: 5)
    sleep(1)
    check(opens && offer("Timestamps") == nil, "Name Speakers… closes the menu and opens the list")
    shootTall("speakers-named")
    tapBar("Done")
  }

  /// Speaker 1 is יואב and Speaker 2 דנה. Speaker 2 is typed over as רותם, not confirmed, and merged into 1.
  func merge() {
    guard open(labelled) else { return }
    openSpeakers(); openSpeaker("דובר 1"); type("יואב"); tapBar("Done")
    check(wait(5) { !sheet.exists }, "Done closes the sheet")
    openSpeakers(); openSpeaker("דנה"); type("רותם")
    field.typeText("\n"); sleep(1)
    openSamePerson()
    shootTall("same-person")
    if !isLargest { scroll(); shoot("same-person-scrolled") }
    let first = speakerRow("יואב")
    revealAndTap(first, "יואב as the same person"); sleep(1)
    check(text("Also detected as").exists || isLargest, "the screen says Also detected as")
    for _ in 0..<12 where isLargest && !(field.exists && field.isHittable) { scroll(up: true) }
    check(bar("יואב").exists, "it is the screen of יואב by now")
    check(typed == "יואב", "the field has the name that stays: “\(typed)”")
    shootTall("merged", more: 2)
    tapBar("Done"); sleep(1)
    if !isLargest {
      let found = speakers(of: allLines())
      check(found == ["יואב", "דובר 3"], "after the Merge both are יואב, and leaving gave them no old name: \(found)")
    }
    toPageTop(); if !isLargest { scroll(); scroll() } else { for _ in 0..<5 { scroll() } }
    shoot("transcript-merged")
  }

  func separate() {
    guard open(labelled) else { return }
    openSpeakers()
    shoot("speakers-merged")
    openSpeaker("יואב")
    let button = app.buttons.matching(containing("Separate")).firstMatch
    reveal(button); shoot("separate")
    tap(button, "Separate")
    check(wait(5) { !button.exists }, "nobody is merged any more")
    tapBar("Done"); sleep(1)
    guard !isLargest else { return }
    let found = speakers(of: allLines())
    check(found == ["יואב", "רותם", "דובר 3"], "each has the name of before: \(found)")
  }

  /// Speaker 3 is typed a name, not confirmed, and merged into 1 at once.
  func mergeUnnamed() {
    launch("labelled")
    guard open(labelled) else { return }
    openSpeakers(); openSpeaker("דובר 2"); type("נועה")
    openSamePerson()
    revealAndTap(speakerRow("דובר 1"), "דובר 1 as the same person"); sleep(1)
    check(typed == "נועה", "1 has no name, so the one typed for 2 goes for both: “\(typed)”")
    swipeSheetAway()
    let found = speakers(of: allLines())
    check(found == ["נועה", "דובר 3"], "and it is on the lines of both: \(found)")
  }

  // MARK: Voice Samples

  func test4Samples() {
    hold(false)
    launch("labelled")
    step("samples in the list") { samplesInList() }
    step("samples on the screen") { samplesOnScreen() }
    step("samples and the recording") { samplesAndRecording() }
  }

  /// The button that plays a Voice Sample, by what is in its label.
  func play(_ name: String) -> XCUIElement {
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Play' AND label CONTAINS %@", name)).firstMatch
  }
  var stops: XCUIElementQuery { app.buttons.matching(NSPredicate(format: "label == 'Stop'")) }
  /// What the app wrote of the last Voice Sample: when, and how long it is.
  func written(_ name: String) -> (at: Date, length: Double)? {
    let parts = (try? String(contentsOf: file("sample-\(name).txt"), encoding: .utf8))?.split(separator: " ").compactMap { Double($0) }
    guard let parts, parts.count == 2 else { return nil }
    return (Date(timeIntervalSince1970: parts[0]), parts[1])
  }
  func forgetSamples() {
    for name in ["start", "granted", "end"] { try? FileManager.default.removeItem(at: file("sample-\(name).txt")) }
  }
  /// Wait for the Voice Sample that is playing to end by itself.
  func checkEnds(_ button: XCUIElement, _ what: String, isFirst: Bool = false) {
    guard let start = written("start") else { check(false, "\(what): it began"); return }
    let isOver = wait(start.length + 6) { self.stops.count == 0 && button.exists }
    let took = Date().timeIntervalSince(start.at)
    let ended = written("end").map { $0.at.timeIntervalSince(start.at) } ?? -1
    let granted = written("granted").map { $0.at.timeIntervalSince(start.at) } ?? -1
    if isFirst {
      // The first sound since the app was opened, for which the system's audio has to start.
      note("\(what): the first sound of all was granted after \(String(format: "%.1f", granted)) s")
      note("\(what): the sample is \(String(format: "%.1f", start.length)) s, and was over after \(String(format: "%.1f", ended)) s")
      check(isOver, "\(what): the first of all stops by itself, and the button is play again")
      return
    }
    note("\(what): the sample is \(String(format: "%.1f", start.length)) s, the app ended it after \(String(format: "%.1f", ended)) s, the button was seen after \(String(format: "%.1f", took)) s")
    check(isOver && took < start.length + 2 && ended > start.length - 1, "\(what): it stops by itself at its end, and the button is play again")
  }

  func samplesInList() {
    guard open(labelled) else { return }
    forgetSamples()
    openSpeakers()
    let first = play("דובר 1"), third = play("דובר 3")
    if isLargest { reveal(first, tries: 3) }
    guard tap(first, "play in the row of דובר 1") else { return }
    shoot("speakers-playing")
    check(stops.count == 1 && bar("Speakers").exists && !field.exists, "the play button plays and does not open the Speaker")
    checkEnds(first, "in the list", isFirst: true)
    forgetSamples()
    first.tap()
    checkEnds(first, "in the list")
    if !isLargest {
      first.tap()
      _ = wait(3) { self.stops.count == 1 }
      let one = written("start")
      third.tap()
      check(wait(3) { self.stops.count == 1 && first.exists && !third.exists }, "starting another stops the first")
      check(written("start").map { $0.at != one?.at } == true, "and it is another that plays")
      stops.firstMatch.tap()
      check(wait(3) { self.stops.count == 0 && third.exists }, "Stop stops it")
      forgetSamples()
      openSpeaker("דובר 3")
      check(stops.count == 0 && written("start") == nil, "tapping the row opens the Speaker and plays nothing")
      back()
      first.tap()
      let begun = written("start")
      sheet.tap()
      check(wait(4) { self.written("end") != nil }, "closing the sheet stops it")
      if let begun, let end = written("end") {
        let after = end.at.timeIntervalSince(begun.at)
        check(after < begun.length - 0.3, "and before its end: after \(String(format: "%.1f", after)) of \(String(format: "%.1f", begun.length)) s")
      }
    }
  }

  func samplesOnScreen() {
    guard open(labelled) else { return }
    openSpeakers(); openSpeaker("דובר 2")
    shootTall("speaker-samples", more: 2)
    if isLargest { for _ in 0..<2 { scroll(up: true) } }
    check(play("Voice Sample 1").exists, "the screen has Voice Samples")
    note("it has \(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Play Voice Sample'")).count) in view")
    type("דנה")
    let button = play("Voice Sample 1")
    // Between the bar and the keyboard, which a longer way down would put away.
    for _ in 0..<4 where !(button.exists && button.isHittable && button.frame.maxY < app.keyboards.firstMatch.frame.minY) && isLargest {
      at(0.5, 0.55).press(forDuration: 0.05, thenDragTo: at(0.5, 0.3), withVelocity: .default, thenHoldForDuration: 0.1)
    }
    forgetSamples()
    guard tap(button, "play of a Voice Sample") else { return }
    shoot("speaker-samples-playing")
    check(stops.count == 1, "it plays while the name is typed")
    check(app.keyboards.firstMatch.exists, "the keyboard stays")
    if !isLargest { check(typed == "דנה", "and so does what is typed: “\(typed)”") }
    checkEnds(button, "on the screen")
  }

  /// The place of the Recording in seconds, from "1 minute, 3 seconds of 2 minutes, 13 seconds".
  func place() -> Int? {
    let slider = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Position'")).firstMatch
    guard slider.exists, let value = slider.value as? String, let text = value.components(separatedBy: " of ").first
    else { return nil }
    let numbers = text.split { !$0.isNumber }.compactMap { Int($0) }
    return text.contains("minute") ? numbers[0] * 60 + (numbers.count > 1 ? numbers[1] : 0) : numbers.first
  }

  func samplesAndRecording() {
    guard open(labelled) else { return }
    forgetSamples()
    let playing = app.buttons["Pause"].firstMatch
    tap(app.buttons["Play"].firstMatch, "play of the Recording")
    check(playing.waitForExistence(timeout: 5), "the Recording plays")
    sleep(3)
    toPageTop()
    let before = place(), read = Date()
    check(before ?? 0 > 0, "and its time goes on: \(before ?? -1) s")
    openSpeakers()
    let first = play("דובר 1")
    if isLargest { reveal(first, tries: 3) }
    tap(first, "play in the row of דובר 1")
    let began = written("start")?.at ?? Date()
    sleep(1)
    tapBar("Done")
    toPageTop()
    check(app.buttons["Play"].firstMatch.exists && !playing.exists, "a Voice Sample pauses the Recording, which stays paused")
    let after = place()
    sleep(3)
    let later = place()
    let expected = Double(before ?? 0) + began.timeIntervalSince(read)
    note("the time was \(before ?? -1) s, \(String(format: "%.1f", expected)) s when the sample began, \(after ?? -1) s after it and \(later ?? -1) s later")
    check(after != nil && after == later && abs(Double(after ?? 0) - expected) < 3, "and its time stays")
  }
}

final class Light: Walk {
  /// From a file to labels, with nothing held or scripted.
  func test5Real() {
    hold(false)
    launch("labelled")
    step("real detection") {
      guard check(pick("שיחה בין שלושה.m4a"), "the sheet of Add File opens") else { return }
      turnOn(app.switches["Detect Speakers"].firstMatch)
      let start = Date()
      tapButton("Transcribe")
      let name = "שיחה בין שלושה"
      sleep(2); shoot("real-running")
      if isHome { open(name) }
      let isDone = wait(240) { !self.speakers(of: self.lines()).isEmpty || self.text("Speakers couldn").exists }
      check(isDone && !text("Speakers couldn").exists, "the real engine detects Speakers in a new file")
      note("text and Speakers took \(Int(Date().timeIntervalSince(start))) s")
      shoot("real")
      let all = allLines()
      check(speakers(of: all).count == 3, "it hears three: \(speakers(of: all))")
      for line in all { note("REAL \(line.label)") }
      scroll(); scroll(); scroll(); shoot("real-scrolled")
    }
  }
}
final class Dark: Walk { override var mode: String { "dark" } }
final class Largest: Walk { override var mode: String { "largest" } }
