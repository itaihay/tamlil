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

  func launch(_ seed: String, holdingModel: Bool = false, download: String? = nil) {
    self.seed = seed
    for name in ["go.txt", "pick.txt", "share.txt"] { try? FileManager.default.removeItem(at: file(name)) }
    app.launchEnvironment = ["SEED": seed == "empty" ? seed : "/tmp/seed/\(seed)"]
    if let download { app.launchEnvironment["DOWNLOAD"] = download }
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

class Walk: Base {
  func test1Summary() {
    launch("calm")
    let name = "פגישה בשבת"
    guard open(name) else { return }
    check(wait(20) { app.buttons["Summary"].firstMatch.isEnabled }, "a Summary is offered")
    shootTall(1, "button")
    tapButton("Summary")
    check(bar("Summarize Recording?").waitForExistence(timeout: 5), "it asks first"); shoot(2, "question")
    let field = app.textFields.firstMatch.exists ? app.textFields.firstMatch : app.textViews.firstMatch
    tap(field, "the description"); field.typeText("פגישת צוות על כנס הלקוחות"); sleep(1); shoot(3, "question-described")
    tapButton("Summarize")
    check(text("Summarizing").waitForExistence(timeout: 5), "it tells that it summarizes"); shoot(4, "progress")
    tapButton("Cancel Summary")
    check(text("The summary was cancelled").waitForExistence(timeout: 5), "it says that it was cancelled"); shoot(5, "cancelled")
    check((field.value as? String ?? "").contains("כנס"), "the description is still there")
    tapButton("Summarize")
    check(text("זהו").waitForExistence(timeout: 25), "words appear as they are written"); sleep(3); shoot(6, "being-written")
    tapButton("Close"); home()
    for other in ["Interview", "Client call"] {
      if other == "Client call" { open("Work") }
      guard open(other) else { return }
      tapButton("Summary"); tapButton("Summarize"); sleep(1)
      if other == "Client call" { shoot(9, "waiting") }
      tapButton("Close"); home()
    }
    toTop(); shoot(10, "list"); scroll(); shoot(11, "list-scrolled")
    check(text("Summarizing").exists || text("Waiting to be summarized").exists, "the list says so"); toTop()
    guard open(name) else { return }
    tapButton("Summary")
    check(text("תקציר").waitForExistence(timeout: 30), "the finished Summary is shown at once"); shootTall(7, "summary")
    check(app.buttons["Copy"].firstMatch.exists && app.buttons["Share"].firstMatch.exists, "it can be copied and shared")
    tapButton("Copy"); check(UIPasteboard.general.hasStrings, "something was copied")
    tapButton("Summarize Again")
    check(bar("Summarize Again?").waitForExistence(timeout: 5), "it asks before it is made again"); shoot(12, "again")
    app.buttons.matching(identifier: "Summarize Again").allElementsBoundByIndex.last?.tap(); sleep(2); shoot(13, "again-underway")
    check(text("תקציר").exists, "the old one can still be read")
    tapButton("Cancel Summary"); sleep(1); shoot(14, "again-cancelled")
    check(text("תקציר").exists, "and is there after cancelling")
    tapButton("Done"); home()
    guard open("Test recording") else { return }
    sleep(1)
    check(!app.buttons["Summary"].firstMatch.exists, "no Summary without speech"); shoot(8, "no-speech"); home()
    guard open("Phone call") else { return }
    check(!app.buttons["Summary"].firstMatch.exists, "no Summary of a cancelled one"); home()
  }

  /// Search, and Recordings that were shared.
  func test2SearchAndShared() {
    launch("calm")
    let name = "פגישה בשבת"
    guard open(name) else { return }
    tapButton("Summary"); tapButton("Summarize")
    check(text("פאנל").waitForExistence(timeout: 60), "the Summary is written to the end"); sleep(2)
    tapButton("Done"); home()
    tap(searchField, "the search field"); searchField.typeText("קייטרינג"); sleep(2); shoot(20, "found")
    check(text("From the summary").exists, "it says that it is from the Summary")
    guard open(name) else { return }
    check(text("משימות").waitForExistence(timeout: 8), "the Summary opens"); shoot(21, "found-opened")
    tapButton("Done"); home()
    put("ref.wav", in: "share")
    check(app.navigationBars.buttons["Summary"].firstMatch.waitForExistence(timeout: 90), "a shared one offers a Summary")
    sleep(1); shoot(22, "shared")
    tapBar("Summary"); shoot(23, "shared-question"); tapButton("Summarize")
    check(text("פאנל").waitForExistence(timeout: 60), "it is summarized without being saved"); sleep(2); shoot(24, "shared-summary")
    tapButton("Done")
  }

  /// The download of the model, as it goes and as it does not.
  func test3Download() {
    let name = "פגישה בשבת"
    func openSheet() { if open(name) { tapButton("Summary"); sleep(1) } }
    launch("calm", download: "cellular")
    check(app.alerts.firstMatch.waitForExistence(timeout: 8), "it asks before it uses cellular"); shoot(30, "cellular")
    tap(app.alerts.buttons["Wait for Wi-Fi"].firstMatch, "Wait for Wi-Fi"); sleep(1)
    check(!app.alerts.firstMatch.exists, "the question is gone")
    openSheet(); shoot(31, "waiting-for-wifi")
    tapButton("Download Over Cellular"); sleep(3)
    check(text("Downloading").exists, "it downloads after a yes"); shoot(32, "downloading")
    check(bar("Summarize Recording?").waitForExistence(timeout: 90), "the question comes when it is there")
    launch("calm", download: "cellular")
    tap(app.alerts.buttons["Download Now"].firstMatch, "Download Now"); sleep(1)
    check(!app.alerts.firstMatch.exists, "the question is gone after a yes")
    launch("calm", download: "lost"); sleep(3); openSheet()
    check(app.buttons["Try Again"].firstMatch.waitForExistence(timeout: 5), "it offers to try again"); shoot(33, "lost")
    launch("calm", download: "full"); openSheet(); shoot(34, "full")
    check(text("enough free space").exists, "it says that there is no room")
    launch("calm", download: "offline"); openSheet(); shoot(35, "offline")
    launch("calm", download: "real"); openSheet()
    check(bar("Summarize Recording?").waitForExistence(timeout: 60), "it comes from the internet"); shoot(36, "real")
  }
}
final class Light: Walk {}
final class Dark: Walk { override var mode: String { "dark" } }
final class Largest: Walk { override var mode: String { "xxxl" } }
