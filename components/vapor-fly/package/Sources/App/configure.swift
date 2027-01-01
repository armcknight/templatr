import Vapor

/// Sets the server up: its routes, and later its database and middleware.
func configure(_ app: Application) async throws {
    try routes(app)
}
