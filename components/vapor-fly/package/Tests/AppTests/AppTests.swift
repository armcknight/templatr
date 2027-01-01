@testable import App
import XCTVapor

final class AppTests: XCTestCase {
    func testTheHealthCheckAnswersWithTheCommit() async throws {
        let app = try await Application.make(.testing)
        do {
            try await configure(app)
            try await app.test(.GET, healthCheckPath) { response async in
                XCTAssertEqual(response.status, .ok)
                XCTAssertTrue(response.body.string.contains("gitSHA"))
            }
        } catch {
            try? await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }
}
