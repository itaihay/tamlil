import Foundation
import Testing

@testable import Tamlil

/// Specify that the built app is set up to ask the system for background
/// tasks. Whether it is then given one shows only on a phone.
@Suite struct ContinuedProcessingSchedulerTests {
  /// Guard the declaration, without which the system refuses every request.
  @MainActor @Test func isPermittedByTheAppsInfoPlist() throws {
    let permitted = try #require(
      Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String])

    let schedulers = [ContinuedProcessingScheduler.line, .download, .speechDownload]
    #expect(permitted == schedulers.map(\.identifier))
    for scheduler in schedulers { #expect(scheduler.isRegistered) }
  }
}
