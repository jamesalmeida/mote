import Foundation

/// Which Convex deployment this build talks to. Debug builds use dev,
/// Release (TestFlight) builds use prod. Never point Debug at prod.
enum ConvexConfig {
    #if DEBUG
    private static let deployment = "valuable-mouse-246"
    #else
    private static let deployment = "tough-giraffe-877"
    #endif

    /// Queries, mutations and actions (WebSocket and `/api/...`).
    static let deploymentURL = URL(string: "https://\(deployment).convex.cloud")!
    /// HTTP actions, i.e. the streaming `/turn` endpoint.
    static let siteURL = URL(string: "https://\(deployment).convex.site")!
}
