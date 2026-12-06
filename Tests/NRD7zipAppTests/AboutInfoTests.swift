import XCTest
@testable import NRD7zipApp

final class AboutInfoTests: XCTestCase {
    /// 03:00 UTC on New Year's Day is still the previous evening in Bogota (UTC-5).
    func testBuildLineAndCopyrightUseBogotaTime() throws {
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-01-01T03:00:00Z"))
        XCTAssertEqual(AboutInfo.buildLine(for: date), "2025-12-31 22:00 (Bogota time)")
        XCTAssertEqual(AboutInfo.copyright(for: date), "\u{00A9} 2025 Nigel R. Durrant. All rights reserved.")
    }
}
