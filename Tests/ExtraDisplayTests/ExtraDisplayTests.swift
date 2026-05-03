import XCTest
@testable import ExtraDisplay

final class ExtraDisplayTests: XCTestCase {
    func testResolverReturnsAnAddressString() {
        let resolver = NetworkAddressResolver()
        XCTAssertFalse(resolver.bestAddress().isEmpty)
    }
}
