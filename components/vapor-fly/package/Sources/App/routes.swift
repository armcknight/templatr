import Vapor

/// The health check's answer. gitSHA is the commit the image was built from,
/// which a deploy waits for: do not remove it.
struct Health: Content {
    var status: String
    var gitSHA: String
}

/// The path that Fly's health check and the deploy request.
let healthCheckPath = @HEALTH_PATH@

func routes(_ app: Application) throws {
    // Fly calls it every 30 seconds: it needs no login and no database write.
    app.get(healthCheckPath.pathComponents) { _ in
        Health(status: "ok", gitSHA: Environment.get("GIT_SHA") ?? "unknown")
    }
}
