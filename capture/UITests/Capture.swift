import UIKit
import XCTest

/// What every class here drives the app with. The app is the patched one (patch.py), and what is in the
/// Library is written by seed.py. Pictures go to /tmp/shots as <nn>-<screen>-<mode>.png.
class Base: XCTestCase {
  let app = XCUIApplication(bundleIdentifier: "com.itaihay.tamlil")
  var mode: String { "light" }
  var isLargest: Bool { mode == "xxxl" }
  /// The Library of the last launch.
  private var seed = "calm"

  // MARK: Reporting

  func file(_ name: String) -> URL { URL(fileURLWithPath: "/tmp/shots/\(name)") }
  func shoot(_ number: Int, _ screen: String) {
    let nn = number < 10 ? "0\(number)" : "\(number)"
    try? XCUIScreen.main.screenshot().pngRepresentation.write(to: file("\(nn)-\(screen)-\(mode).png"))
  }
  /// Take a picture and, in the largest text, a second one further down.
  func shootTall(_ number: Int, _ screen: String) {
    shoot(number, screen)
    if isLargest { scroll(); shoot(number, "\(screen)-more") }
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

  override func setUp() { continueAfterFailure = true }

  func launch(_ seed: String, holdingModel: Bool = false) {
    self.seed = seed
    for name in ["go.txt", "pick.txt", "share.txt"] { try? FileManager.default.removeItem(at: file(name)) }
    app.launchEnvironment = ["SEED": seed == "empty" ? seed : "/tmp/seed/\(seed)"]
    if holdingModel { app.launchEnvironment["HOLD_MODEL"] = "1" }
    if isLargest {
      app.launchArguments = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    }
    app.launch()
    check(app.navigationBars["Library"].waitForExistence(timeout: 60), "launched with \(seed)")
    sleep(2)
  }

  /// Hand the app a file as the files picker ("pick") or the share sheet ("share") would.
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
  func isInBar(_ name: String) -> Bool { bar(name).exists || app.navigationBars.staticTexts[name].exists }
  func row(_ name: String) -> XCUIElement { app.collectionViews.cells.containing(containing(name)).firstMatch }
  func says(_ name: String, _ words: String) -> Bool {
    // In the largest text a row further down is not there yet.
    if isLargest, !row(name).exists { _ = find(name) }
    return row(name).descendants(matching: .any).matching(containing(words)).firstMatch.exists
  }
  func chip(_ name: String) -> XCUIElement { app.scrollViews.buttons[name].firstMatch }
  var searchField: XCUIElement { app.searchFields.firstMatch }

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
  /// Tap the last thing that can be tapped and begins with `name`: what is behind a sheet comes before it.
  @discardableResult func tapLast(_ name: String) -> Bool {
    let all = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", name))
    guard let last = all.allElementsBoundByIndex.last(where: { $0.isHittable }) else { return false }
    last.tap(); sleep(2)
    return true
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

  /// Whether the picture of `element` has a pixel of nearly the colour `hex`.
  func has(_ hex: Int, in element: XCUIElement) -> Bool {
    guard element.exists, let image = element.screenshot().image.cgImage,
      let space = CGColorSpace(name: CGColorSpace.sRGB)
    else { return false }
    let (width, height) = (image.width, image.height)
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    let isDrawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
          bytesPerRow: width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    guard isDrawn else { return false }
    let wanted = [(hex >> 16) & 0xff, (hex >> 8) & 0xff, hex & 0xff]
    return stride(from: 0, to: bytes.count, by: 4).contains { start in
      (0..<3).allSatisfy { abs(Int(bytes[start + $0]) - wanted[$0]) <= 14 }
    }
  }
}

/// Every screen, once. Light, Dark and Largest run the same three tests.
class Walk: Base {
  func test1Empty() {
    launch("empty")
    check(!app.navigationBars.buttons["Select"].exists && !searchField.exists, "the welcome has no Select and no search")
    check(bar("Library").frame.height > 80, "the welcome has a large title")
    shootTall(1, "welcome")
    if isLargest { scroll(); scroll() }
    tap(text("Share to Tamlil"), "the guide to sharing"); shootTall(2, "guide-share"); back()
    if isLargest { scroll(); scroll() }
    tap(text("Use it in Shortcuts"), "the guide to Shortcuts"); shootTall(3, "guide-shortcuts"); back()
  }

  func test2Library() {
    launch("calm", holdingModel: true)
    check(text("Loading the speech model").exists, "a notice says that the model loads")
    shoot(4, "model-loading")
    try? "go".write(to: file("go.txt"), atomically: true, encoding: .utf8)
    check(wait(30) { !text("Loading the speech model").exists }, "that notice goes by itself")
    check(wait(30) { says("ישיבת צוות – תקציב", "42\u{A0}min") }, "an earlier Entry gets its length")
    check(says("ישיבת צוות – תקציב", "בוקר טוב"), "and its opening line")
    if isLargest { toTop() }; sleep(1); shoot(10, "library")
    let ink = mode == "dark" ? 0xcdd6f4 : 0x4c4f69
    check(bar("Library").frame.height > 80, "the Library has a large title")
    check(has(ink, in: app.navigationBars.staticTexts["Library"].firstMatch), "the title is in ink")
    if isLargest { scroll(); scroll(); shoot(11, "library-folders-and-first") }
    scroll(); shoot(12, "library-scrolled")
    note("look at 12: rows should show through the bars at the top and the bottom")
    toTop()

    // Adding (#117, #119)
    tapButton("Add"); shoot(13, "add-menu"); closeMenu(); home()
    check(pick("Board meeting.m4a"), "New Recording sheet"); shootTall(14, "new-recording"); home()
    check(pick("Interview copy.wav", expecting: "Already Saved"), "Already Saved sheet")
    check(app.buttons["Jump to Entry"].exists, "it offers Jump to Entry"); shoot(15, "already-saved"); home()
    put("Broken.wav", in: "pick"); addFile()
    check(text("wasn't added").waitForExistence(timeout: 15), "a notice for a file that is no audio")
    shoot(16, "notice"); tapButton("Dismiss")

    // Tags and Folders (#115, #118)
    tap(chip("Client A"), "the chip Client A"); shoot(17, "picked-tag")
    tapBar("More"); shoot(63, "tag-more-menu"); check(app.buttons["Rename Tag"].firstMatch.exists, "a picked Tag can be renamed without holding it"); closeMenu()
    toTop(); tap(chip("Client A"), "it again")
    open("Archive"); shoot(18, "empty-folder"); home()
    open("Work"); shoot(19, "folder")
    tapBar("More"); shoot(61, "folder-more-menu"); check(app.buttons["Rename Folder"].firstMatch.exists, "an open Folder can be renamed without holding it"); closeMenu(); home()

    if let point = find("Phone call") {
      point.withOffset(CGVector(dx: 100, dy: 0)).press(
        forDuration: 0.05, thenDragTo: point.withOffset(CGVector(dx: -60, dy: 0)), withVelocity: .default,
        thenHoldForDuration: 0.1)
      sleep(1); shoot(58, "swiped-row")
      point.withOffset(CGVector(dx: 0, dy: -90)).press(
        forDuration: 0.05, thenDragTo: point.withOffset(CGVector(dx: 0, dy: -60)))
    }

    launch("calm"); reading(); unfinished(); searching(); selecting()

    home(); tapBar("More"); shoot(59, "more-menu"); choose("About"); sleep(1)
    check(bar("About").exists, "About opens"); shootTall(60, "about"); home()

    sharing()
  }

  /// #120 and #122.
  private func reading() {
    home()
    let name = "ישיבת צוות – תקציב"
    guard open(name) else { return }
    check(!isInBar(name), "the name is not in the bar at the top of the page"); shootTall(20, "reading")
    app.scrollViews.buttons.matching(containing(name)).firstMatch.tap(); sleep(1); shoot(56, "name-menu")
    choose("Rename"); sleep(1); shoot(57, "rename"); cancelAlert()
    for _ in 0..<(isLargest ? 4 : 2) { scroll() }
    check(isInBar(name), "the name is in the bar after scrolling"); shoot(21, "reading-scrolled")
    at(0.5, 0.02).tap(); sleep(2)
    note("a tap on the status bar of a page that does not follow \(isInBar(name) ? "does nothing" : "goes to the top")")
    if !isInBar(name) { for _ in 0..<(isLargest ? 4 : 2) { scroll() } }
    tapButton("Text Options"); shoot(22, "text-options")
    choose("Largest"); closeMenu(); shoot(23, "text-largest")
    tapButton("Text Options"); choose("Standard"); choose("Timestamps"); closeMenu()
    shoot(24, "timestamps-off"); home()

    guard open("פגישה בשבת") else { return }
    tapBar("Search")
    let field = app.textFields.firstMatch
    guard tap(field, "the field of the search") else { return }
    field.typeText("בשבת"); sleep(1)
    check(text("1 of 6").exists, "six Matches are counted"); shoot(25, "transcript-search-typing")
    check(!app.buttons["Copy"].firstMatch.exists, "the search takes the place of the bar")
    tapButton("Next Match"); sleep(1)
    check(text("2 of 6").exists, "the next Match is the second"); shoot(26, "transcript-search")
    tapButton("Close Search"); check(app.buttons["Copy"].firstMatch.waitForExistence(timeout: 5), "the bar comes back")
    home()
  }

  /// #120 for no speech, #121 for the rest.
  private func unfinished() {
    let pages = [
      ("שיחה עם רופא", "Transcription was interrupted", 27, "interrupted"),
      ("Phone call", "Transcription was cancelled", 28, "cancelled"),
      ("Test recording", "No speech found", 29, "no-speech"),
      ("Old memo", "Transcription failed", 30, "failed"),
    ]
    for (name, words, number, screen) in pages where open(name) {
      check(text(words).exists, words)
      let heading = app.scrollViews.buttons.matching(containing(name)).firstMatch.frame
      check(heading.minX >= 16, "\(screen) is not pushed off the edge (\(Int(heading.minX)))"); shootTall(number, screen)
      check(app.buttons["Try Again"].firstMatch.exists == (screen != "no-speech"), "Try Again on \(screen)")
      home()
    }
  }

  /// #117.
  private func searching() {
    home(); toTop()
    guard tap(searchField, "the search field") else { return }
    searchField.typeText("בשבת"); sleep(3); shoot(31, "library-search-typing")
    searchField.typeText("\n"); sleep(1)
    check(text(" matches").exists, "Matches are counted"); shootTall(32, "library-search")
    if open("פגישה בשבת") {
      check(text("1 of 6").exists, "it opens with the search on"); shoot(33, "found-match"); back()
    }
    if tap(searchField, "the search field again") {
      let clear = searchField.buttons.firstMatch
      if clear.exists { clear.tap(); sleep(1) }
      searchField.typeText("אבטיח\n"); sleep(3)
      check(text("Nothing found").exists, "says that nothing was found"); shoot(34, "nothing-found")
    }
    if closeSearch.exists { closeSearch.tap(); sleep(1) }
    check(wait(5) { isHome }, "the main page is there after the search")
  }

  /// #124.
  private func selecting() {
    func select() {
      home(); toTop(); tapBar("Select")
      tapRow("ישיבת צוות – תקציב"); tapRow("שיחה עם רופא"); sleep(1)
    }
    home(); toTop(); tapBar("Select"); sleep(1)
    check(!searchField.exists || !searchField.isHittable, "search is gone while selecting")
    tapBar("Done"); sleep(1)
    check(searchField.waitForExistence(timeout: 5) && searchField.isHittable, "search is back after Done")
    select(); check(bar("2 Selected").exists, "the title counts two"); shoot(50, "select")

    app.buttons["Tags"].firstMatch.tap()
    check(bar("Tags for 2 Recordings").waitForExistence(timeout: 5), "Tags sheet"); sleep(1)
    shootTall(51, "tags-sheet"); tapBar("Done"); sleep(1)
    select(); app.buttons["Move"].firstMatch.tap()
    check(bar("Move 2 Recordings").waitForExistence(timeout: 5), "Move sheet"); sleep(1)
    shoot(52, "move-sheet")
    if isLargest { scroll() }
    if tapLast("Work") { sleep(1); check(app.buttons["Move to Work"].firstMatch.exists, "its button names the Folder"); shoot(53, "move-to-work") }
    tapBar("Cancel"); sleep(1)
    // Still selecting, since nothing was moved.
    app.buttons["Delete"].firstMatch.tap()
    check(app.alerts["Delete 2 Recordings?"].waitForExistence(timeout: 5), "asks before deleting two")
    sleep(1); shoot(54, "delete-several"); cancelAlert()
    toTop(); tapRow("Work"); sleep(1)
    check(bar("3 Selected").exists && !app.buttons["Tags"].firstMatch.isEnabled, "no Tags with a Folder selected")
    app.buttons["Delete"].firstMatch.tap(); sleep(2)
    check(app.alerts.buttons["Delete Everything"].exists, "asks what becomes of what the Folder holds")
    shoot(55, "delete-with-folder"); cancelAlert(); home()
  }

  /// #123.
  private func sharing() {
    home(); put("Long talk.wav", in: "share")
    check(text("Transcribing").waitForExistence(timeout: 30), "a shared Recording is transcribed"); sleep(4)
    shoot(70, "shared-running"); toTop(); shoot(71, "shared-running-top")
    let cancel = ["Cancel Transcription", "Cancel"].map { app.buttons[$0].firstMatch }
    tap(cancel.first { $0.exists } ?? cancel[0], "Cancel Transcription"); sleep(1)
    check(wait(5) { isHome }, "cancelling closes it")

    put("הקלטה חדשה 7.wav", in: "share")
    let save = app.buttons["Save to Library"].firstMatch
    guard check(save.waitForExistence(timeout: 90), "Save to Library is offered") else { return }
    sleep(1); toTop(); check(text("Not saved").exists, "the heading says Not saved"); shootTall(72, "shared-finished")
    tap(save, "Save to Library")
    check(text("Saved to Library").waitForExistence(timeout: 15), "it says Saved to Library")
    check(!text("Not saved").exists, "Not saved is gone"); sleep(1); shoot(73, "shared-saved")
    tapBar("Done"); check(wait(5) { row("הקלטה חדשה 7").exists || (self.isLargest && self.find("הקלטה חדשה 7") != nil) }, "the saved one is in the Library")

    put("Broken.wav", in: "share")
    check(text("format isn't supported").waitForExistence(timeout: 20), "a shared file that is no audio is refused")
    sleep(1); shoot(74, "shared-failed"); home()
  }

  /// #105 and #106.
  func test4Playing() {
    launch("calm")
    let name = "פגישה בשבת"
    guard open(name) else { return }
    check(!app.buttons["Stop Playing"].exists && app.buttons["Follow Along"].firstMatch.exists == false, "no small bar and no Follow Along before anything plays")
    tapButton("Play"); sleep(3)
    check(app.buttons["Pause"].firstMatch.exists, "it plays"); shoot(80, "player-playing")
    let position = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Position'")).firstMatch
    func value() -> String { (position.exists ? position.value as? String : nil) ?? "none" }
    note("Position says \(value())")
    check(app.descendants(matching: .any).matching(NSPredicate(format: "value == 'Being heard'")).firstMatch.exists, "the line being heard says so")
    for _ in 0..<(isLargest ? 5 : 3) { scroll() }
    check(app.buttons["Follow Along"].firstMatch.exists, "Follow Along is offered after scrolling away")
    check(app.buttons["Stop Playing"].firstMatch.exists, "the small bar is there once the player is scrolled away"); shoot(81, "scrolled-away")
    tapButton("Follow Along"); sleep(2)
    check(!app.buttons["Follow Along"].firstMatch.exists, "it follows again"); shoot(82, "following-the-line")

    toTop(); if isLargest { scroll() }
    let lines = app.staticTexts.matching(NSPredicate(format: "label MATCHES '[0-9]:[0-9][0-9], .*'")).allElementsBoundByIndex
    let height = app.windows.firstMatch.frame.height
    if let line = lines.last(where: { $0.frame.minY > 200 && $0.frame.minY < height - 260 }) {
      let label = String(line.label.prefix(4)), frame = line.frame
      let time = isLargest ? CGVector(dx: frame.maxX - 40, dy: frame.minY - 22) : CGVector(dx: frame.maxX + 34, dy: frame.minY + 14)
      app.coordinate(withNormalizedOffset: .zero).withOffset(time).tap(); sleep(2)
      check(wait(5) { app.descendants(matching: .any).matching(NSPredicate(format: "value == 'Being heard' AND label BEGINSWITH %@", label)).firstMatch.exists }, "a tap on the time \(label) plays from there")
      shoot(83, "played-from-a-time")
    } else { check(false, "no line to tap") }
    let held = app.staticTexts.matching(NSPredicate(format: "label MATCHES '[0-9]:[0-9][0-9], .*'")).allElementsBoundByIndex
      .first { $0.frame.minY > 160 && $0.frame.minY < height - 260 }
    if let held {
      app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: held.frame.maxX - 60, dy: held.frame.minY + 16)).press(forDuration: 1.2)
      _ = wait(4) { app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Play from Here'")).firstMatch.exists }
      sleep(1); shoot(84, "play-from-here")
      check(app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Play from Here'")).firstMatch.exists, "a held line offers Play from Here")
      at(0.5, 0.18).tap(); sleep(1)
    }
    tapBar("Search")
    if tap(app.textFields.firstMatch, "the field of the search") {
      app.textFields.firstMatch.typeText("בשבת"); sleep(1); tapButton("Next Match"); sleep(1); shoot(85, "search-while-playing"); tapButton("Close Search")
    }
    home(); check(app.buttons["Stop Playing"].firstMatch.exists, "the small bar is in the Library"); shoot(86, "library-with-bar")
    open("Work"); shoot(87, "folder-with-bar"); home()
    if open("שיחה עם רופא") {
      shoot(88, "another-with-bar"); toTop(); tapButton("Play"); sleep(2)
      check(app.buttons["Pause"].firstMatch.exists && !app.buttons["Stop Playing"].exists, "its own player takes over, and the small bar goes")
      shoot(89, "interrupted-playing"); home()
    }
    put("הקלטה חדשה 7.wav", in: "share")
    guard check(app.buttons["Save to Library"].firstMatch.waitForExistence(timeout: 90), "a shared one is done") else { return }
    sleep(1); toTop(); shoot(64, "shared-with-bar")
    let playing = app.buttons.matching(containing("שיחה עם רופא")).allElementsBoundByIndex.last { $0.isHittable }
    if let playing {
      playing.tap(); sleep(1); shoot(62, "close-shared-question")
      check(app.alerts.firstMatch.exists, "it asks before the shared one is closed"); cancelAlert()
    } else { check(false, "the small bar has the name of what plays") }
    let stop = app.buttons["Stop Playing"].firstMatch
    if stop.exists { stop.tap(); sleep(1); check(!app.buttons["Stop Playing"].exists, "Stop Playing takes the bar away") }
    home()
  }

  func test3Running() {
    // No menu is opened at first: XCTest waits a minute for the first two of a launch.
    launch("busy")
    let (long, waiting) = ("Lecture 4 – Statistics", "Voice memo 14")
    if isLargest { _ = find(long) }
    check(wait(60) { says(long, "%") }, "the first in line is running")
    shoot(46, "library-running-early"); toTop()
    if open(waiting) { check(text("Waiting its turn").exists, "waits its turn"); shootTall(42, "waiting"); home() }
    if isLargest { _ = find(long) }
    check(says(long, "%"), "still running"); shoot(45, "library-running"); toTop()
    if open(long) {
      sleep(3); shoot(40, "running")
      check(isInBar(long), "the bar has the name while the page follows the text")
      at(0.5, 0.02).tap(); sleep(3)
      note("a tap on the status bar while following \(isInBar(long) ? "does not stay" : "stays") at the top")
      for _ in 0..<30 where isInBar(long) { app.swipeDown(velocity: .fast); app.swipeDown(velocity: .fast) }
      toTop(); shootTall(41, "running-top")
      check(app.buttons["Cancel Transcription"].firstMatch.exists, "Cancel Transcription is offered"); home()
    }
    // Before any menu, the first two of which take a minute each. By then the first in line may
    // be done in the largest text, and a shared one is no longer refused.
    if isLargest { launch("busy") }
    put("Long talk.wav", in: "share")
    check(text("wasn't transcribed").waitForExistence(timeout: 15), "a shared one is refused with a notice")
    sleep(1); toTop(); shootTall(44, "notice-refused"); toTop()
    let dismiss = app.buttons["Dismiss"].firstMatch
    if check(dismiss.exists && dismiss.isHittable && dismiss.frame.minY > 0, "the notice can be dismissed") {
      dismiss.tap(); toTop(); sleep(1)
      check(!text("wasn't transcribed").exists, "the notice is gone")
    }
    if isLargest { launch("busy") }
    check(pick("Board meeting.m4a"), "New Recording sheet while others wait")
    if isLargest { scroll() }
    check((text("ahead of this one").exists || text("ahead of").exists), "it says how many are ahead"); shoot(43, "new-recording-ahead"); home()

    launch("folder")
    check(wait(60) { says("Lectures", "1 running") }, "a Folder says that one inside is running")
    check(says("Work", "1 waiting"), "a Folder says that one inside is waiting")
    check(says("אישי", "Needs attention"), "a Folder says that one inside needs attention"); toTop()
    shootTall(48, "library-folders-busy"); open("Lectures"); shoot(49, "folder-running")
  }
}
final class Light: Walk {}
/// With Increase Contrast, light or dark.
final class Contrast: Walk { override var mode: String { "contrast" } }
final class Dark: Walk { override var mode: String { "dark" } }
final class Largest: Walk { override var mode: String { "xxxl" } }

/// What agents could not judge without a simulator.
final class Checks: Base {
  /// The real files picker, five times, with files so small that they are looked at before it has gone.
  func test1FilesPicker() {
    launch("calm")
    var came = 0
    for n in 1...5 {
      home(); addFile(); sleep(4)
      guard findInPicker("Tiny \(n)") else { continue }
      if check(bar("New Recording").waitForExistence(timeout: 8), "real files picker: the sheet appears, time \(n)") {
        came += 1
        if n == 1 { sleep(1); shoot(91, "sheet-after-files-picker") }
        tapBar("Cancel"); sleep(1)
      }
    }
    note("the sheet came \(came) of 5 times after the real files picker")
    home()
    // Again with what stands in for it, and in the other order of things: the Library takes no time at all.
    for n in 6...10 { check(pick("Tiny \(n).wav"), "stand-in: the sheet appears, time \(n - 5)"); home() }
  }

  /// Tap the file in the picker, going to where the app's Documents are if they are not shown.
  private func findInPicker(_ name: String) -> Bool {
    let file = app.cells.matching(containing(name)).firstMatch
    for step in ["", "Browse", "On My iPhone", "Tamlil"] {
      if !step.isEmpty {
        let place = app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", step)).allElementsBoundByIndex
          .last { $0.isHittable }
        // The picture of a folder opens it, and what is under it does not.
        if let place { place.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap(); sleep(3) } else if !tapLast(step) { continue }
      }
      if file.waitForExistence(timeout: 3), file.isHittable {
        if name == "Tiny 1" { shoot(90, "files-picker") }
        file.tap()
        let open = app.buttons["Open"].firstMatch
        if !bar("New Recording").waitForExistence(timeout: 3), open.exists, open.isHittable { open.tap() }
        return true
      }
    }
    // A folder that does not open for a tap: other ways to it, and the search last.
    let folder = app.cells["Tamlil, Container"].firstMatch
    let ways: [(String, () -> Void)] = [
      ("a longer tap", { folder.images.firstMatch.press(forDuration: 0.15) }), ("a double tap", { folder.doubleTap() }),
      ("the search", {
        let search = self.app.searchFields["Search"].firstMatch
        search.tap(); sleep(1); search.typeText(name + "\n"); sleep(4)
      }),
    ]
    for (way, go) in ways where !file.exists {
      guard way == "the search" || folder.exists else { continue }
      go()
      if file.waitForExistence(timeout: 5) { note("picker: \(way) worked") }
    }
    if file.exists {
      if name == "Tiny 1" { shoot(90, "files-picker") }
      file.tap()
      let open = app.buttons["Open"].firstMatch
      if !bar("New Recording").waitForExistence(timeout: 3), open.exists, open.isHittable { open.tap() }
      return true
    }
    return check(false, "real files picker: \(name) not found")
  }

  /// A Transcription that is followed until it ends turns into its Transcript.
  func test2Following() {
    launch("calm")
    guard check(pick("Follow me.wav"), "New Recording sheet") else { return }
    shoot(92, "following-sheet"); tapButton("Transcribe")
    check(wait(20) { row("Follow me").exists }, "it is in the Library")
    guard open("Follow me") else { return }
    let isRunning = text("Transcribing").exists
    note(isRunning ? "opened while running" : "it had finished before the page was open"); shoot(93, "following")
    check(app.buttons["Copy"].firstMatch.waitForExistence(timeout: 120), "the page becomes the finished one")
    shoot(94, "followed-to-the-end")
    check(!text("Transcribing").exists && !app.buttons["Cancel Transcription"].exists, "nothing is left of the running page")
    check(text("בוקר").exists || text("גשם").exists, "its Transcript is there"); sleep(1); shoot(95, "followed-after-a-second")
    if isRunning { check(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '3:'")).firstMatch.exists, "it is open at its end") }
    home()
  }

  /// A shared Recording with no speech can be saved, and one that is there already leads to its Entry.
  func test3Sharing() {
    launch("calm")
    put("Quiet room.wav", in: "share")
    check(text("No speech found").waitForExistence(timeout: 60), "a shared one with no speech")
    let save = app.buttons["Save to Library"].firstMatch
    if check(save.waitForExistence(timeout: 10), "it can be saved") {
      sleep(1); shoot(96, "shared-no-speech"); save.tap()
      check(text("Saved to Library").waitForExistence(timeout: 15), "it was saved")
    }
    tapBar("Done"); check(wait(5) { row("Quiet room").exists }, "and is in the Library")
    put("Quiet room.wav", in: "share")
    let jump = app.buttons["Jump to Entry"].firstMatch
    if check(jump.waitForExistence(timeout: 60), "shared again it offers Jump to Entry") {
      sleep(1); shoot(97, "shared-already-saved"); jump.tap(); usleep(700_000); shoot(98, "jumped")
      check(wait(5) { row("Quiet room").exists }, "Jump to Entry shows it")
    }
  }
}
