import Foundation

/// Which Convex deployment this build talks to. Debug builds use dev,
/// Release (TestFlight) builds use prod. Never point Debug at prod.
enum ConvexConfig {
    #if DEBUG
    static let deploymentURL = URL(string: "https://valuable-mouse-246.convex.cloud")!
    #else
    static let deploymentURL = URL(string: "https://tough-giraffe-877.convex.cloud")!
    #endif
}
