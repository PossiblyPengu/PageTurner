import Foundation

/// Night Light (`NightLight`): the soft tint's strength and the dimmer's, the words the sliders say, where it starts
/// when the reader turns it on, and its schedule by the clock or following the sun — the window, the sun's window
/// and the day it is kept for, the day it stands aside, the clock that reads it and the height of its sheet.
func nightLightChecks() {
    section("Night Light")
    check("its tint is soft — at most 0.3 of the page",
          NightLight.tint(warmth: 1) == NightLight.stain
              && NightLight.stain > 0 && NightLight.stain <= 0.3)
    check("no warmth is no tint, and half warmth half a tint",
          NightLight.tint(warmth: 0) == 0
              && abs(NightLight.tint(warmth: 0.5) - NightLight.stain / 2) < 1e-9)
    check("a warmth past its ends is held to them, and a number that is none is no tint",
          NightLight.tint(warmth: 2) == NightLight.stain && NightLight.tint(warmth: -1) == 0
              && NightLight.tint(warmth: .nan) == 0 && NightLight.tint(warmth: .infinity) == 0)

    check("the dimmer lowers the page by at most 0.6",
          NightLight.maxDim == 0.6 && NightLight.shade(dim: 0.6) == 0.6 && NightLight.shade(dim: 1) == 0.6)
    check("the dimmer is what it is set to, and nothing less than nothing",
          NightLight.shade(dim: 0.25) == 0.25 && NightLight.shade(dim: -0.2) == 0
              && NightLight.shade(dim: .nan) == 0 && NightLight.shade(dim: .infinity) == 0)

    check("nothing set draws nothing; either one draws something",
          !NightLight.draws(warmth: 0, dim: 0) && NightLight.draws(warmth: 0.5, dim: 0)
              && NightLight.draws(warmth: 0, dim: 0.2))

    check("the slider says how warm it is as it moves",
          NightLight.warmthLabel(0.6) == "60% warm" && NightLight.warmthLabel(0) == "0% warm"
              && NightLight.warmthLabel(1) == "100% warm" && NightLight.warmthLabel(.nan) == "0% warm",
          NightLight.warmthLabel(0.6))
    check("the dimmer says how lowered it is",
          NightLight.dimLabel(0) == "0%" && NightLight.dimLabel(NightLight.maxDim) == "100%"
              && NightLight.dimLabel(0.3) == "50%",
          NightLight.dimLabel(0.3))

    check("turned on with nothing set, it starts warm and lowered",
          NightLight.startingWarmth(0) == NightLight.startWarmth
              && NightLight.startingDim(0) == NightLight.startDim
              && NightLight.startWarmth > 0 && NightLight.startDim > 0)
    check("…and keeps what the reader set",
          NightLight.startingWarmth(0.8) == 0.8 && NightLight.startingDim(0.1) == 0.1
              && NightLight.startingWarmth(.nan) == NightLight.startWarmth)

    section("Night Light's schedule")
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 1, day: day, hour: hour, minute: minute))!
    }
    let from = NightLight.scheduleFrom
    let to = NightLight.scheduleTo

    check("its window starts at 10 pm and ends at 7 am",
          from == 22 * 60 && to == 7 * 60
              && !NightLight.scheduled(minute: from - 1, from: from, to: to)
              && NightLight.scheduled(minute: from, from: from, to: to)
              && !NightLight.scheduled(minute: to, from: from, to: to))
    check("a window across midnight runs to the end of the day, and on from the start of the next",
          NightLight.scheduled(minute: 23 * 60 + 30, from: from, to: to)
              && NightLight.scheduled(minute: 0, from: from, to: to)
              && NightLight.scheduled(minute: 6 * 60 + 59, from: from, to: to)
              && !NightLight.scheduled(minute: 21 * 60 + 59, from: from, to: to)
              && !NightLight.scheduled(minute: 7 * 60, from: from, to: to)
              && !NightLight.scheduled(minute: 12 * 60, from: from, to: to))
    check("a window within a day lights between its ends, the start lit and the end not",
          NightLight.scheduled(minute: 9 * 60, from: 9 * 60, to: 17 * 60)
              && NightLight.scheduled(minute: 12 * 60, from: 9 * 60, to: 17 * 60)
              && !NightLight.scheduled(minute: 8 * 60, from: 9 * 60, to: 17 * 60)
              && !NightLight.scheduled(minute: 17 * 60, from: 9 * 60, to: 17 * 60)
              && !NightLight.scheduled(minute: 17 * 60 + 1, from: 9 * 60, to: 17 * 60))
    check("both ends the same is the whole day",
          NightLight.scheduled(minute: 0, from: 600, to: 600)
              && NightLight.scheduled(minute: 12 * 60, from: 600, to: 600)
              && NightLight.scheduled(minute: 1439, from: 600, to: 600))
    check("an end past a day is held to one",
          NightLight.scheduled(minute: 23 * 60, from: -60, to: 1440 + to)
              && !NightLight.scheduled(minute: 12 * 60, from: -60, to: 1440 + to))

    let today = "2026-01-15"
    check("a schedule that is off says nothing, and one standing aside for the day says nothing",
          NightLight.scheduleNow(on: false, from: from, to: to, pausedDay: nil, today: today, minute: 23 * 60) == nil
              && NightLight.scheduleNow(on: true, from: from, to: to, pausedDay: today, today: today,
                                        minute: 23 * 60) == nil)
    check("a schedule standing aside yesterday goes by the clock again",
          NightLight.scheduleNow(on: true, from: from, to: to, pausedDay: "2026-01-14", today: today,
                                 minute: 23 * 60) == true
              && NightLight.scheduleNow(on: true, from: from, to: to, pausedDay: "2026-01-14", today: today,
                                        minute: 12 * 60) == false)
    check("inside its window the schedule lights the page, and outside it gives the light back",
          NightLight.scheduleNow(on: true, from: from, to: to, pausedDay: nil, today: today, minute: 23 * 60) == true
              && NightLight.scheduleNow(on: true, from: from, to: to, pausedDay: nil, today: today,
                                        minute: 6 * 60 + 30) == true
              && NightLight.scheduleNow(on: true, from: from, to: to, pausedDay: nil, today: today,
                                        minute: 12 * 60) == false)

    check("the clock reads minutes after midnight in its own time zone",
          NightLight.minute(at(15, 22, 30), calendar: calendar) == 22 * 60 + 30
              && NightLight.minute(at(15, 0), calendar: calendar) == 0
              && NightLight.minute(at(15, 23, 59), calendar: calendar) == 1439,
          "\(NightLight.minute(at(15, 22, 30), calendar: calendar))")
    var west = calendar
    west.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    check("…in the calendar's own time zone (22:30 UTC is 14:30 in Los Angeles)",
          NightLight.minute(at(15, 22, 30), calendar: west) == 14 * 60 + 30)

    let noon = at(15, 12)
    check("a time of day on a day is that minute of it",
          NightLight.minute(NightLight.date(minute: 22 * 60, on: noon, calendar: calendar), calendar: calendar) == 22 * 60
              && NightLight.day(NightLight.date(minute: 7 * 60, on: noon, calendar: calendar),
                                calendar: calendar) == "2026-01-15")
    check("a minute past a day is held to its ends",
          NightLight.minute(NightLight.date(minute: -30, on: noon, calendar: calendar), calendar: calendar) == 0
              && NightLight.minute(NightLight.date(minute: 2000, on: noon, calendar: calendar),
                                   calendar: calendar) == 1439)

    check("a day is kept as the calendar's own day (\"yyyy-MM-dd\")",
          NightLight.day(at(15, 23, 59), calendar: calendar) == "2026-01-15"
              && NightLight.day(at(16, 3), calendar: calendar) == "2026-01-16"
              && NightLight.day(at(16, 3), calendar: west) == "2026-01-15",
          NightLight.day(at(16, 3), calendar: west))
    let march = calendar.date(from: DateComponents(year: 2026, month: 3, day: 5, hour: 12))!
    check("…with the month and day padded", NightLight.day(march, calendar: calendar) == "2026-03-05")

    check("the quick Light sheet stands short with nothing out, and taller for its rows",
          NightLight.sheetHeight(nightLight: false, schedule: false) == 300
              && NightLight.sheetHeight(nightLight: true, schedule: false) == 440
              && NightLight.sheetHeight(nightLight: false, schedule: true) == 430
              && NightLight.sheetHeight(nightLight: true, schedule: true) == 570)

    section("Night Light following the sun")
    check("the schedule has three choices: Off, Times and Follow the Sun",
          NightLight.Schedule.allCases == [.off, .times, .sun]
              && NightLight.Schedule.off.label == "Off" && NightLight.Schedule.times.label == "Times"
              && NightLight.Schedule.sun.label == "Follow the Sun"
              && NightLight.Schedule.off.rawValue == "off" && NightLight.Schedule.times.rawValue == "times"
              && NightLight.Schedule.sun.rawValue == "sun")

    var london = Calendar(identifier: .gregorian)
    london.timeZone = TimeZone(identifier: "Europe/London")!
    var sydney = Calendar(identifier: .gregorian)
    sydney.timeZone = TimeZone(identifier: "Australia/Sydney")!
    var singapore = Calendar(identifier: .gregorian)
    singapore.timeZone = TimeZone(identifier: "Asia/Singapore")!
    var oslo = Calendar(identifier: .gregorian)
    oslo.timeZone = TimeZone(identifier: "Europe/Oslo")!
    func atNoon(_ year: Int, _ month: Int, _ day: Int, _ zone: Calendar) -> Date {
        zone.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }
    func window(_ latitude: Double, _ longitude: Double, _ date: Date, _ zone: Calendar) -> (from: Int, to: Int)? {
        guard case let .window(from, to) = NightLight.sun(latitude: latitude, longitude: longitude,
                                                          on: date, calendar: zone) else { return nil }
        return (from, to)
    }

    let summer = window(51.5074, -0.1278, atNoon(2026, 6, 21, london), london)
    let winter = window(51.5074, -0.1278, atNoon(2026, 12, 21, london), london)
    check("a London summer's sun sets near 9:21 pm and rises near 4:43 am",
          summer != nil && abs((summer?.from ?? 0) - (21 * 60 + 21)) <= 2
              && abs((summer?.to ?? 0) - (4 * 60 + 43)) <= 2,
          "\(summer?.from ?? -1) / \(summer?.to ?? -1)")
    check("a London winter's sun sets near 3:53 pm and rises near 8:04 am",
          winter != nil && abs((winter?.from ?? 0) - (15 * 60 + 53)) <= 2
              && abs((winter?.to ?? 0) - (8 * 60 + 4)) <= 2,
          "\(winter?.from ?? -1) / \(winter?.to ?? -1)")
    check("its winter night is longer than its summer night",
          summer != nil && winter != nil
              && (1440 - (winter?.from ?? 0) + (winter?.to ?? 0)) > (1440 - (summer?.from ?? 0) + (summer?.to ?? 0)))
    check("the sun's window lights the page after its sunset and before its sunrise, never at noon",
          summer.map { w in
              NightLight.scheduled(minute: 22 * 60, from: w.from, to: w.to)
                  && NightLight.scheduled(minute: 3 * 60, from: w.from, to: w.to)
                  && !NightLight.scheduled(minute: 12 * 60, from: w.from, to: w.to)
                  && !NightLight.scheduled(minute: 5 * 60, from: w.from, to: w.to)
          } ?? false)
    let southern = window(-33.8688, 151.2093, atNoon(2026, 1, 15, sydney), sydney)
    check("a Sydney summer's sun sets near 8:06 pm and rises near 5:59 am",
          southern != nil && abs((southern?.from ?? 0) - (20 * 60 + 6)) <= 4
              && abs((southern?.to ?? 0) - (5 * 60 + 59)) <= 4,
          "\(southern?.from ?? -1) / \(southern?.to ?? -1)")
    let equator = window(1.3521, 103.8198, atNoon(2026, 3, 20, singapore), singapore)
    check("on the equator the sun's night is near twelve hours",
          equator != nil && abs(1440 - (equator?.from ?? 0) + (equator?.to ?? 0) - 720) <= 15,
          "\(equator?.from ?? -1) / \(equator?.to ?? -1)")
    check("at the top of Norway the sun doesn't set in June and doesn't rise in December",
          NightLight.sun(latitude: 69.6492, longitude: 18.9553, on: atNoon(2026, 6, 21, oslo), calendar: oslo) == .alwaysUp
              && NightLight.sun(latitude: 69.6492, longitude: 18.9553, on: atNoon(2026, 12, 21, oslo),
                                calendar: oslo) == .alwaysDown)
    check("a place the numbers cannot be has no sun to give",
          NightLight.sun(latitude: .nan, longitude: 0, on: atNoon(2026, 6, 21, london), calendar: london) == .alwaysDown
              && NightLight.sun(latitude: 95, longitude: 0, on: atNoon(2026, 6, 21, london),
                                calendar: london) == .alwaysDown)

    let across = (from: 21 * 60 + 21, to: 4 * 60 + 43)
    let bySun = NightLight.window(for: .sun, from: 22 * 60, to: 7 * 60, sun: .window(from: across.from, to: across.to))
    check("following the sun lights by its sunset and sunrise when the day has them",
          bySun.from == across.from && bySun.to == across.to)
    let up = NightLight.window(for: .sun, from: 22 * 60, to: 7 * 60, sun: .alwaysUp)
    let down = NightLight.window(for: .sun, from: 22 * 60, to: 7 * 60, sun: .alwaysDown)
    let none = NightLight.window(for: .sun, from: 22 * 60, to: 7 * 60, sun: nil)
    let clockwork = NightLight.window(for: .times, from: 22 * 60, to: 7 * 60,
                                      sun: .window(from: across.from, to: across.to))
    let off = NightLight.window(for: .off, from: 22 * 60, to: 7 * 60,
                                sun: .window(from: across.from, to: across.to))
    check("…and the times set on a day without one, and for Times and Off alike",
          up.from == 22 * 60 && up.to == 7 * 60
              && down.from == 22 * 60 && down.to == 7 * 60
              && none.from == 22 * 60 && none.to == 7 * 60
              && clockwork.from == 22 * 60 && clockwork.to == 7 * 60
              && off.from == 22 * 60 && off.to == 7 * 60)

    let juneDay = "2026-06-21"
    let sun = NightLight.Sun.window(from: across.from, to: across.to)
    check("a schedule following the sun lights the page inside its window and gives it back outside it",
          NightLight.scheduleNow(.sun, from: 22 * 60, to: 7 * 60, sun: sun, pausedDay: nil, today: juneDay,
                                 minute: 23 * 60) == true
              && NightLight.scheduleNow(.sun, from: 22 * 60, to: 7 * 60, sun: sun, pausedDay: nil, today: juneDay,
                                        minute: 3 * 60) == true
              && NightLight.scheduleNow(.sun, from: 22 * 60, to: 7 * 60, sun: sun, pausedDay: nil, today: juneDay,
                                        minute: 12 * 60) == false)
    check("…still stands aside for the day the light was turned by hand",
          NightLight.scheduleNow(.sun, from: 22 * 60, to: 7 * 60, sun: sun, pausedDay: juneDay, today: juneDay,
                                 minute: 23 * 60) == nil)
    check("…keeps the times set on a day without a window, and one that is off says nothing",
          NightLight.scheduleNow(.sun, from: 22 * 60, to: 7 * 60, sun: nil, pausedDay: nil, today: juneDay,
                                 minute: 23 * 60) == true
              && NightLight.scheduleNow(.sun, from: 22 * 60, to: 7 * 60, sun: .alwaysDown, pausedDay: nil,
                                        today: juneDay, minute: 12 * 60) == false
              && NightLight.scheduleNow(.off, from: 22 * 60, to: 7 * 60, sun: sun, pausedDay: nil, today: juneDay,
                                        minute: 23 * 60) == nil)

    let kept = NightLight.SunDay(day: juneDay, sun: sun)
    let round = (try? JSONEncoder().encode(kept)).flatMap {
        try? JSONDecoder().decode(NightLight.SunDay.self, from: $0)
    }
    check("a day's sun is kept with its day and comes back whole from a file",
          round == kept && NightLight.kept(round, today: juneDay) == sun
              && NightLight.kept(round, today: "2026-06-22") == nil
              && NightLight.kept(nil, today: juneDay) == nil)
    check("a day without a window is kept too, never worked out again that day",
          NightLight.kept(NightLight.SunDay(day: juneDay, sun: .alwaysUp), today: juneDay) == .alwaysUp
              && NightLight.kept(NightLight.SunDay(day: juneDay, sun: .alwaysDown), today: juneDay) == .alwaysDown)
}
