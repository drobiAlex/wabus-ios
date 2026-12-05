import CoreLocation
import Observation

/// Height of the persistent bottom sheet in its collapsed detent.
/// Shared by the sheet's `.presentationDetents` and the map's bottom safe-area padding.
enum SheetLayout {
    static let collapsedHeight: CGFloat = 90
}

/// Thin @Observable wrapper around `CLLocationManager`.
/// Never prompts on its own; call `requestWhenInUse()` from a user action.
@Observable
@MainActor
final class LocationManager: NSObject, CLLocationManagerDelegate {
    private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined
    private(set) var coordinate: CLLocationCoordinate2D?

    @ObservationIgnored private let manager = CLLocationManager()

    var isAuthorized: Bool {
        authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways
    }

    override init() {
        super.init()
        authorizationStatus = manager.authorizationStatus
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        startIfAuthorized()
    }

    func requestWhenInUse() {
        manager.requestWhenInUseAuthorization()
    }

    private func startIfAuthorized() {
        guard isAuthorized else { return }
        coordinate = manager.location?.coordinate
        manager.startUpdatingLocation()
    }

    // MARK: - CLLocationManagerDelegate (nonisolated; hop to the main actor)

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            self.startIfAuthorized()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let coordinate = locations.last?.coordinate else { return }
        Task { @MainActor in
            self.coordinate = coordinate
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Ignored: the button simply keeps the last known coordinate.
    }
}
