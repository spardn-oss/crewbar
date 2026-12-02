import CoreLocation
import Foundation

/// The weather outside, for Sonu's outfit and backdrop (config "weather", off by default).
struct WeatherNow: Equatable {
    var tempC: Double
    var windKmh: Double
    var rain: Bool
    var snow: Bool
    var cold: Bool { tempC < 12 }
    var hot: Bool { tempC > 32 }
    var windy: Bool { windKmh >= 25 }

    /// WMO weather codes as open-meteo sends them.
    static func isSnow(code: Int) -> Bool { (71...77).contains(code) || (85...86).contains(code) }
    static func isRain(code: Int) -> Bool { (51...67).contains(code) || (80...82).contains(code) }

    /// open-meteo's `current` block; nil for anything that isn't a sane reading.
    static func parse(_ data: Data) -> WeatherNow? {
        guard let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let c = d["current"] as? [String: Any],
              let temp = (c["temperature_2m"] as? NSNumber)?.doubleValue, temp.isFinite, (-90...60).contains(temp),
              let wind = (c["wind_speed_10m"] as? NSNumber)?.doubleValue, wind.isFinite, (0...400).contains(wind)
        else { return nil }
        let code = (c["weather_code"] as? NSNumber)?.intValue ?? 0
        let precip = (c["precipitation"] as? NSNumber)?.doubleValue ?? 0
        let snow = isSnow(code: code)
        return WeatherNow(tempC: temp, windKmh: wind, rain: !snow && (precip > 0 || isRain(code: code)), snow: snow)
    }
}

/// Finds the Mac once a day (CoreLocation, rounded to 0.1°) and asks open-meteo every hour.
/// Offline or no location: nil, so Sonu shows no weather.
final class WeatherFeed: NSObject, CLLocationManagerDelegate {
    var onUpdate: ((WeatherNow?) -> Void)?
    private let manager = CLLocationManager()
    private var place: (lat: Double, lon: Double, at: Date)?
    private var timer: Timer?

    func start() {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        locate()
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in self?.tick() }
    }

    private func locate() {
        if #available(macOS 11, *), manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        manager.requestLocation()
    }

    private func tick() {
        if let p = place, Date().timeIntervalSince(p.at) < 86_400 { fetch() } else { locate() }
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        guard let c = locs.last?.coordinate else { return }
        place = ((c.latitude * 10).rounded() / 10, (c.longitude * 10).rounded() / 10, Date())
        fetch()
    }

    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        if place != nil { fetch() } else { onUpdate?(nil) }   // keep yesterday's spot; no spot, no weather
    }

    private func fetch() {
        guard let p = place, let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(p.lat)&longitude=\(p.lon)&current=temperature_2m,wind_speed_10m,precipitation,weather_code") else { return }
        URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 20)) { [weak self] data, resp, _ in
            let ok = (resp as? HTTPURLResponse)?.statusCode == 200
            let w = ok ? data.flatMap(WeatherNow.parse) : nil
            DispatchQueue.main.async { self?.onUpdate?(w) }
        }.resume()
    }
}
