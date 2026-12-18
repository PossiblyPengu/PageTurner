import Foundation

/// Night Light: a warm tint and a lowering over the page for reading in the dark, with the warmth and dimmer the reader
/// sets — and a schedule that lights it by the clock, by the times the reader set or following the sun, while the app
/// is open. Pure — what the sliders come to, where the schedule stands, the sun's window and the words they say — so
/// the checks can work it out; `ReaderVeil` draws it, over the page view alone, under every control and sheet, and
/// `SunWatch` asks the phone where it is for following the sun. The narration's screen dimmer (`ScreenDimmer`) goes on
/// working alongside it.
enum NightLight {
    /// The dimmer's reach: the page is lowered by up to this much.
    static let maxDim = 0.6
    /// The most the tint ever stains the page — a soft tint of the theme's leaf green, never a colour of its own.
    static let stain = 0.3

    /// Where the warmth and the dimmer start when Night Light is turned on and neither has been set.
    static let startWarmth = 0.5
    static let startDim = 0.25

    /// The schedule's window when it is first turned on: 10 pm to 7 am, minutes after midnight.
    static let scheduleFrom = 22 * 60
    static let scheduleTo = 7 * 60

    /// The schedule's choices: off; the times the reader sets (`nightLightFrom` to `nightLightTo`); or following
    /// the sun — today's sunset to sunrise at the phone's own place, with the times set standing on a day the sun
    /// has no window.
    enum Schedule: String, CaseIterable, Identifiable, Codable {
        case off, times, sun

        var id: String { rawValue }

        /// What the schedule's row calls it.
        var label: String {
            switch self {
            case .off: return "Off"
            case .times: return "Times"
            case .sun: return "Follow the Sun"
            }
        }
    }

    /// A day's sun at a place: its window from the sunset to the sunrise (minutes after midnight, in the phone's
    /// own clock), or a day the sun never sets or never rises there.
    enum Sun: Equatable, Codable {
        case window(from: Int, to: Int)
        case alwaysUp
        case alwaysDown
    }

    /// A day's sun as the phone keeps it: the day ("yyyy-MM-dd") and the sun it worked out — so following the sun
    /// works offline and the phone is asked for its location no more than once a day.
    struct SunDay: Equatable, Codable {
        let day: String
        let sun: Sun
    }

    /// How tall the quick Light sheet stands, as tall as the rows it shows: the two switches always, the warmth and
    /// dimmer with Night Light on, and the two times with the schedule on. Without the schedule, the heights it stood
    /// before.
    static func sheetHeight(nightLight: Bool, schedule: Bool) -> Double {
        300 + (nightLight ? 140 : 0) + (schedule ? 130 : 0)
    }

    /// Whether the schedule lights the page at `minute` minutes after midnight, from `from` to `to`: a window that
    /// crosses midnight runs to the end of the day and on from the start of the next. Both ends the same is the whole
    /// day. The ends are held to a day first, so a value past it is no window of its own.
    static func scheduled(minute: Int, from: Int, to: Int) -> Bool {
        let f = ((from % 1440) + 1440) % 1440
        let t = ((to % 1440) + 1440) % 1440
        guard f != t else { return true }
        return f < t ? (minute >= f && minute < t) : (minute >= f || minute < t)
    }

    /// The sun on the day of `date` at a place (`latitude` north and `longitude` east, in degrees): its window
    /// from the sunset to the sunrise, in the calendar's own clock (minutes after midnight), or a day the sun
    /// never sets or never rises there. The arithmetic is SunCalc's (Agafonkin's, for the sun's upper limb at
    /// −0.833°), worked from the place's own noon, so it asks the network for nothing and the sun's place is the
    /// same on every phone. A place the numbers cannot be is no sun at all.
    static func sun(latitude: Double, longitude: Double, on date: Date = Date(),
                    calendar: Calendar = .current) -> Sun {
        guard latitude.isFinite, longitude.isFinite, abs(latitude) <= 90 else { return .alwaysDown }
        let rad = Double.pi / 180
        let lw = rad * -longitude
        let phi = rad * latitude
        // the reader's own day, at its noon: the sun's day is theirs, whatever the clock's zone
        let noon = self.date(minute: 12 * 60, on: date, calendar: calendar)
        let d = noon.timeIntervalSince1970 / 86_400 - 0.5 + 2_440_588 - 2_451_545
        let n = (d - 0.0009 - lw / (2 * .pi)).rounded()
        let ds = 0.0009 + lw / (2 * .pi) + n
        let m = rad * (357.5291 + 0.98560028 * ds)
        let l = m + rad * (1.9148 * sin(m) + 0.02 * sin(2 * m) + 0.0003 * sin(3 * m))
            + rad * 102.9372 + .pi
        let dec = asin(sin(rad * 23.4397) * sin(l))
        let jnoon = 2_451_545 + ds + 0.0053 * sin(m) - 0.0069 * sin(2 * l)
        // the sun's upper limb at the horizon, −0.833°: the hour angle it stands at from the place's noon
        let h = rad * -0.833
        let cosW = (sin(h) - sin(phi) * sin(dec)) / (cos(phi) * cos(dec))
        guard cosW.isFinite, cosW >= -1, cosW <= 1 else {
            // the sun stays above the horizon all day, or never reaches it: its place at midnight says which
            return sin(phi) * sin(dec) - cos(phi) * cos(dec) > sin(h) ? .alwaysUp : .alwaysDown
        }
        let w = acos(cosW)
        let jset = 2_451_545 + (0.0009 + (w + lw) / (2 * .pi) + n) + 0.0053 * sin(m) - 0.0069 * sin(2 * l)
        let jrise = jnoon - (jset - jnoon)
        let sunset = Date(timeIntervalSince1970: (jset - 2_440_588 + 0.5) * 86_400)
        let sunrise = Date(timeIntervalSince1970: (jrise - 2_440_588 + 0.5) * 86_400)
        return .window(from: minute(sunset, calendar: calendar), to: minute(sunrise, calendar: calendar))
    }

    /// The sun kept from an earlier look, when the day it was worked out for is `today`: a kept day from before is
    /// looked at again.
    static func kept(_ kept: SunDay?, today: String) -> Sun? {
        guard let kept, kept.day == today else { return nil }
        return kept.sun
    }

    /// The window the schedule lights: the times the reader set, or — following the sun, when the day has a
    /// window — its sunset to sunrise. A day the sun never sets or never rises, or one not found yet, keeps the
    /// times set.
    static func window(for schedule: Schedule, from: Int, to: Int, sun: Sun?) -> (from: Int, to: Int) {
        guard schedule == .sun, let sun, case let .window(f, t) = sun else { return (from, to) }
        return (f, t)
    }

    /// What the schedule says Night Light should be at `minute` now: `true` inside its window and `false` outside
    /// it — or nil when the schedule is off, or stands aside for the day the reader turned the light by hand (the
    /// day it was is `pausedDay`, today `today`, both "yyyy-MM-dd"). Following the sun, the window is its sunset
    /// to its sunrise when the day has one (`sun`), and the times set otherwise.
    static func scheduleNow(_ schedule: Schedule, from: Int, to: Int, sun: Sun? = nil, pausedDay: String?,
                            today: String, minute: Int) -> Bool? {
        guard schedule != .off, pausedDay != today else { return nil }
        let window = window(for: schedule, from: from, to: to, sun: sun)
        return scheduled(minute: minute, from: window.from, to: window.to)
    }

    /// What the schedule says Night Light should be at `minute` now when it keeps the times set — on (`.times`)
    /// or off (`.off`) — as the switch used to say it: `scheduleNow(_:from:to:sun:pausedDay:today:minute:)`.
    static func scheduleNow(on: Bool, from: Int, to: Int, pausedDay: String?, today: String, minute: Int) -> Bool? {
        scheduleNow(on ? .times : .off, from: from, to: to, pausedDay: pausedDay, today: today, minute: minute)
    }

    /// Minutes after midnight it is at `date`, in the calendar's own time zone.
    static func minute(_ date: Date, calendar: Calendar = .current) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// `minutes` after midnight on the day of `date` — for a picker that reads a time of day.
    static func date(minute: Int, on date: Date = Date(), calendar: Calendar = .current) -> Date {
        let start = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .minute, value: min(max(minute, 0), 1439), to: start) ?? date
    }

    /// The day `date` is, as a day is kept ("yyyy-MM-dd", in the calendar's own time zone): the schedule stands
    /// aside for a day the reader turned the light by hand.
    static func day(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// How strongly the leaf green is laid over the page, from the warmth slider (0…1): soft at the most.
    static func tint(warmth: Double) -> Double {
        guard warmth.isFinite else { return 0 }
        return min(max(warmth, 0), 1) * stain
    }

    /// How far the page is lowered from the dimmer, 0…`maxDim`.
    static func shade(dim: Double) -> Double {
        guard dim.isFinite else { return 0 }
        return min(max(dim, 0), maxDim)
    }

    /// Whether the veil has anything to draw at all.
    static func draws(warmth: Double, dim: Double) -> Bool {
        tint(warmth: warmth) > 0 || shade(dim: dim) > 0
    }

    /// What the warmth slider says as it moves: "60% warm".
    static func warmthLabel(_ warmth: Double) -> String {
        "\(percent(warmth))% warm"
    }

    /// What the dimmer says: "50%".
    static func dimLabel(_ dim: Double) -> String {
        "\(percent(dim / maxDim))%"
    }

    /// The warmth to start from when Night Light is turned on: what the reader set, unless it is nothing yet.
    static func startingWarmth(_ warmth: Double) -> Double {
        warmth.isFinite && warmth > 0 ? warmth : startWarmth
    }

    /// The dimmer to start from when Night Light is turned on: what the reader set, unless it is nothing yet.
    static func startingDim(_ dim: Double) -> Double {
        dim.isFinite && dim > 0 ? dim : startDim
    }

    private static func percent(_ fraction: Double) -> Int {
        guard fraction.isFinite else { return 0 }
        return Int((min(max(fraction, 0), 1) * 100).rounded())
    }
}
