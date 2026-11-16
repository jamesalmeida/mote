import CoreLocation
import Foundation
import MapKit
import os

/// Where the phone is, when Mote is asked something that depends on it.
///
/// One reading per question, taken while the app is in use. Mote never
/// follows the person and asks for nothing more than "While Using the App".
/// Permission is requested the first time a question needs it, never at launch.
@MainActor
final class LocationFinder: NSObject, CLLocationManagerDelegate {
    static let shared = LocationFinder()

    enum Failure: LocalizedError, Equatable {
        case refused
        case switchedOff
        case notFound

        var errorDescription: String? {
            switch self {
            case .refused:
                "The person has not allowed Mote to use their location. They can allow it in the Settings app, under Mote."
            case .switchedOff:
                "Location Services are switched off on this phone. They can turn them on in the Settings app, under Privacy & Security."
            case .notFound:
                "The phone couldn't work out where it is just now. It may be indoors or have no signal. Try again in a moment."
            }
        }
    }

    /// A reading recent and close enough to answer with, without asking the phone again.
    static let freshFor: TimeInterval = 60
    static let closeEnough: CLLocationAccuracy = 200

    private let manager = CLLocationManager()
    private var permission: CheckedContinuation<Void, Never>?
    private var reading: CheckedContinuation<CLLocation, Error>?
    private let log = Logger(subsystem: "com.gsv.mote", category: "location")

    private override init() {
        super.init()
        manager.delegate = self
        // Enough to say which street; a faster answer than the best available.
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    /// Shows the permission prompt if it hasn't been answered. Throws if the answer is no.
    func prepare() async throws {
        if manager.authorizationStatus == .notDetermined {
            await withCheckedContinuation { waiting in
                permission = waiting
                manager.requestWhenInUseAuthorization()
            }
        }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: return
        default: throw Failure.refused
        }
    }

    /// Where the phone is now, as something the model can read.
    func current() async throws -> [String: Any] {
        try await prepare()
        let location = try await fix()
        let place = await Self.place(at: location)
        return Self.describe(
            location, name: place.name, area: place.area, address: place.address,
            approximate: manager.accuracyAuthorization == .reducedAccuracy
        )
    }

    private func fix() async throws -> CLLocation {
        if let last = manager.location, Self.usable(last, now: .now) { return last }
        // One at a time: a second question while the first is being answered waits for the same reading.
        if reading != nil { throw Failure.notFound }
        return try await withCheckedThrowingContinuation { waiting in
            reading = waiting
            manager.requestLocation()
        }
    }

    // MARK: Rules (pure, so they can be tested)

    /// Whether a reading the phone already has will do.
    nonisolated static func usable(_ location: CLLocation, now: Date) -> Bool {
        location.horizontalAccuracy >= 0
            && location.horizontalAccuracy <= closeEnough
            && now.timeIntervalSince(location.timestamp) <= freshFor
    }

    /// The answer handed to the model. Coordinates are rounded to about a
    /// metre, which is all the reading is good for and all a search needs.
    nonisolated static func describe(
        _ location: CLLocation, name: String?, area: String?, address: String?, approximate: Bool
    ) -> [String: Any] {
        var answer: [String: Any] = [
            "latitude": (location.coordinate.latitude * 100_000).rounded() / 100_000,
            "longitude": (location.coordinate.longitude * 100_000).rounded() / 100_000,
            "accuracyMeters": Int(max(location.horizontalAccuracy, 0).rounded()),
        ]
        if let area, !area.isEmpty { answer["area"] = area }
        if let address, !address.isEmpty { answer["address"] = address }
        // A place name that only repeats the address adds nothing.
        if let name, !name.isEmpty, address?.hasPrefix(name) != true { answer["placeName"] = name }
        if approximate {
            answer["note"] = "They have given Mote their approximate location only, so this is the general area and not the exact spot."
        }
        return answer
    }

    private static func place(at location: CLLocation) async -> (name: String?, area: String?, address: String?) {
        guard let request = MKReverseGeocodingRequest(location: location),
              let item = try? await request.mapItems.first
        else { return (nil, nil, nil) }
        return (item.name, item.addressRepresentations?.cityWithContext, item.address?.fullAddress)
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            // Also called when the delegate is first set, before there is an answer.
            guard status != .notDetermined else { return }
            self.permission?.resume()
            self.permission = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        Task { @MainActor in
            self.reading?.resume(returning: latest)
            self.reading = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let off = (error as? CLError)?.code == .denied
        let detail = String(describing: error)
        Task { @MainActor in
            self.log.error("no location: \(detail, privacy: .public)")
            self.reading?.resume(throwing: off ? Failure.refused : Failure.notFound)
            self.reading = nil
        }
    }
}
