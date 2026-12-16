import CoreLocation

/// Poloha pro Atlase: posílá se s každou větou, ať ví, kde Ondra je (parkoviště, počasí, "co je tady poblíž").
/// Běží jen když Atlas poslouchá.
@MainActor
final class LocationService: NSObject, CLLocationManagerDelegate {
    static let shared = LocationService()

    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private(set) var location: CLLocation?
    private(set) var address = ""
    private var geocodedAt: CLLocation?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = 50
        manager.pausesLocationUpdatesAutomatically = false
    }

    func start() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = false
            manager.startUpdatingLocation()
        default:
            break
        }
    }

    func stop() {
        manager.stopUpdatingLocation()
    }

    /// Kousek URL dotazu: &lat=..&lon=..&adresa=..
    var query: String {
        guard let l = location, -l.timestamp.timeIntervalSinceNow < 600 else { return "" }
        var q = String(format: "&lat=%.5f&lon=%.5f", l.coordinate.latitude, l.coordinate.longitude)
        if !address.isEmpty, let a = address.addingPercentEncoding(withAllowedCharacters: .alphanumerics) {
            q += "&adresa=\(a)"
        }
        if l.speed > 1 { q += String(format: "&rychlost=%.0f", l.speed * 3.6) }
        return q
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            if AtlasEngine.shared.phase != .off { self.start() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        Task { @MainActor in
            self.location = last
            if let g = self.geocodedAt, g.distance(from: last) < 150 { return }
            self.geocodedAt = last
            if let p = try? await self.geocoder.reverseGeocodeLocation(last).first {
                self.address = [p.thoroughfare.map { t in [t, p.subThoroughfare].compactMap { $0 }.joined(separator: " ") },
                                p.locality, p.subLocality].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
