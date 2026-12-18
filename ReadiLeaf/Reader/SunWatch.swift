import CoreLocation
import Foundation
import Observation

/// The sun at the phone's own place, for Night Light following the sun: asks the phone where it is once the schedule
/// follows the sun, works out today's sunset and sunrise from it (`NightLight.sun(latitude:longitude:on:)`), and keeps
/// the day's sun so the light works offline and the phone is asked for its location no more than once a day. Says why
/// there is no sun too — the location refused, the phone unable to say where it is, or a day the sun never sets or
/// never rises there — and the schedule keeps the two times the reader set.
@MainActor
@Observable
final class SunWatch: NSObject, CLLocationManagerDelegate {
    /// What following the sun has come to today, as the schedule rows say it.
    enum State: Equatable {
        /// Not looked at yet: the rows are about to ask.
        case waiting
        /// Looking for the phone's place.
        case finding
        /// Today's sun: its window (sunset to sunrise), or a day the sun never sets or never rises.
        case sun(NightLight.Sun)
        /// The reader refused the location, or it is off for ReadiLeaf.
        case refused
        /// The phone cannot say where it is now.
        case lost
    }

    /// Posted when what following the sun knows changes: the reader looks at its light again.
    nonisolated static let changed = Notification.Name("io.github.possiblypengu.readileaf.sun-changed")
    /// Where the day's sun is kept: the day and the sun it worked out (`NightLight.SunDay`).
    private nonisolated static let key = "night-light-sun"

    static let shared = SunWatch()

    private(set) var state: State = .waiting
    /// The day ("yyyy-MM-dd") the state was worked out for: another day, it is looked at again.
    private var day: String?
    private let manager = CLLocationManager()
    private let defaults = UserDefaults.standard

    private override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    /// Today's sun at the phone's own place when it has been found: the window, or a day the sun never sets or
    /// never rises. Nil while it is looking, or when the phone has no place (the times set stand then).
    var sun: NightLight.Sun? {
        if case let .sun(sun) = state { return sun }
        return nil
    }

    /// Looks at today's sun. It is looked at once a day: the day's sun kept from earlier stands, and a day given up
    /// on — refused, lost, a day without a window — stands too, so the phone is asked for its location no more than
    /// once a day. Another day, or a location let on for ReadiLeaf since it was refused, looks again; a place is
    /// asked for once. Does nothing while a place is being looked for.
    func look() {
        let today = NightLight.day(Date())
        if state == .finding { return }
        if day != today {
            day = nil
            state = .waiting
        }
        switch state {
        case .sun, .lost, .finding:
            return
        case .refused:
            // the reader may have let ReadiLeaf use their location again since: its answer is free to read, no prompt
            guard authorized else { return }
        case .waiting:
            kept(today)
            if case .sun = state { return }
        }
        switch manager.authorizationStatus {
        case .notDetermined:
            begin()
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            begin()
            manager.requestLocation()
        case .denied, .restricted:
            stop(.refused, on: today)
        @unknown default:
            stop(.refused, on: today)
        }
    }

    /// The day's sun kept earlier, when it is today's: the light works offline, and the place is not looked for again.
    private func kept(_ today: String) {
        guard let data = defaults.data(forKey: Self.key),
              let record = try? JSONDecoder().decode(NightLight.SunDay.self, from: data),
              let sun = NightLight.kept(record, today: today) else { return }
        state = .sun(sun)
        day = today
        notify()
    }

    /// Where the phone lets ReadiLeaf see its place.
    private var authorized: Bool {
        let status = manager.authorizationStatus
        return status == .authorizedWhenInUse || status == .authorizedAlways
    }

    /// A place is being looked for: the schedule rows say so.
    private func begin() {
        state = .finding
        notify()
    }

    /// A place has come: today's sun is worked out from it, kept with its day, and the reader looks at its light.
    private func found(latitude: Double, longitude: Double) {
        guard state == .finding else { return }
        let now = Date()
        let today = NightLight.day(now)
        let sun = NightLight.sun(latitude: latitude, longitude: longitude, on: now)
        if let data = try? JSONEncoder().encode(NightLight.SunDay(day: today, sun: sun)) {
            defaults.set(data, forKey: Self.key)
        }
        state = .sun(sun)
        day = today
        notify()
    }

    /// There is no sun to be had today — refused, or the phone cannot say where it is — kept for the day, so it is
    /// not asked for again today.
    private func stop(_ state: State, on today: String) {
        self.state = state
        day = today
        notify()
    }

    private func notify() {
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.authorizationDidChange() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let place = locations.last else { return }
        let latitude = place.coordinate.latitude, longitude = place.coordinate.longitude
        Task { @MainActor in self.found(latitude: latitude, longitude: longitude) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let denied = (error as? CLError)?.code == .denied
        Task { @MainActor in self.failed(denied: denied) }
    }

    /// The reader answered the location's ask, or let ReadiLeaf use it again in Settings.
    private func authorizationDidChange() {
        let status = manager.authorizationStatus
        switch state {
        case .finding:
            switch status {
            case .authorizedWhenInUse, .authorizedAlways:
                manager.requestLocation()
            case .denied, .restricted:
                stop(.refused, on: NightLight.day(Date()))
            case .notDetermined:
                break   // the prompt is still up
            @unknown default:
                stop(.refused, on: NightLight.day(Date()))
            }
        case .refused:
            // let on for ReadiLeaf again in Settings: today's sun is looked at once more
            guard status == .authorizedWhenInUse || status == .authorizedAlways else { return }
            begin()
            manager.requestLocation()
        case .waiting, .sun, .lost:
            break
        }
    }

    /// A place could not be had: the location was refused (or is off for ReadiLeaf), or the phone cannot say where
    /// it is now.
    private func failed(denied: Bool) {
        guard state == .finding else { return }
        stop(denied ? .refused : .lost, on: NightLight.day(Date()))
    }
}
