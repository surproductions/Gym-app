import SwiftUI
import WidgetKit
import XCTest

/// Outside a widget its size can't be set, only read. The widgets' own files are part of these tests, so here they see this
/// one instead of WidgetKit's.
private struct Family: EnvironmentKey { static let defaultValue = WidgetFamily.systemMedium }
extension EnvironmentValues {
    var widgetFamily: WidgetFamily {
        get { self[Family.self] }
        set { self[Family.self] = newValue }
    }
}

/// What the widgets and the Lock Screen say as time goes by without the app being opened, and whether everything fits, in
/// every state and at every size.
@MainActor
final class WidgetTests: XCTestCase {
    private var zone = NSTimeZone.default

    override func setUp() {
        super.setUp()
        zone = NSTimeZone.default
    }

    override func tearDown() {
        NSTimeZone.default = zone
        super.tearDown()
    }

    /// A time in March 2027 (the 7th and the 14th are Sundays), where the phone is.
    private func march(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) throws -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = NSTimeZone.default
        return try XCTUnwrap(cal.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour, minute: minute)))
    }

    private func go(to id: String) throws {
        NSTimeZone.default = try XCTUnwrap(TimeZone(identifier: id))
        XCTAssertEqual(Calendar.current.timeZone.identifier, id)
    }

    /// What the app wrote at `date`: the third workout of the week done, and pull day up next.
    private func snapshot(_ date: Date, _ change: (inout WidgetSnapshot) -> Void = { _ in }) -> WidgetSnapshot {
        var s = WidgetSnapshot(personName: "Alex", currentShort: "Push", currentTitle: "Push + Core", currentColor: 0,
                               status: .full, statusDay: date, nextShort: "Pull", nextTitle: "Pull + Core", nextColor: 1,
                               nextCount: 6, weekDone: 3, weekTarget: 5)
        s.waterOz = 64
        s.waterGoalOz = 100
        s.waterDay = date
        change(&s)
        return s
    }

    private func lift(started: Date, restEnd: Date? = nil, _ change: (inout LiveWorkoutInfo) -> Void = { _ in }) -> LiveWorkoutInfo {
        var info = LiveWorkoutInfo(dayTitle: "Push + Core", colorIndex: 0, startedAt: started, exercise: "Bench press",
                                   setText: "Set 3 of 4 · 135 lb × 8", restEnd: restEnd, done: 1, total: 5)
        change(&info)
        return info
    }

    private func says(_ s: WidgetSnapshot, at date: Date) -> [String] {
        let d = WidgetDisplay(s, at: date)
        return [d.short, d.title, d.statusText, "\(d.weekDone) of \(d.weekTarget)", WidgetWater(s, at: date).label]
    }

    // MARK: As time goes by

    func testTheDaysAfter() throws {
        let s = snapshot(try march(10, 12))
        XCTAssertEqual(says(s, at: try march(10, 23, 59)), ["Push", "Push + Core", "Done today", "3 of 5", "64 oz / 100 oz"])
        XCTAssertEqual(says(s, at: try march(11)), ["Pull", "Pull + Core", "Up next · 6 exercises", "3 of 5", "0 oz / 100 oz"])
        XCTAssertEqual(says(s, at: try march(16)), ["Pull", "Pull + Core", "Up next · 6 exercises", "0 of 5", "0 oz / 100 oz"],
                       "The week after")
        XCTAssertEqual(GymProvider.dates(from: try march(10, 12)), [try march(10, 12), try march(11)])
        // The clocks go forward in the night after the 13th in New York: midnight is still midnight.
        try go(to: "America/New_York")
        XCTAssertEqual(GymProvider.dates(from: try march(13, 22))[1], try march(14))
        XCTAssertEqual(GymProvider.dates(from: try march(14, 22))[1], try march(15))
    }

    private let weekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"].enumerated().map { i, name in
        WidgetSnapshot.Upcoming(short: name, title: name + "'s workout", color: i, count: i + 1)
    }

    /// With "Stick to weekdays" each day has its own workout, without the app being opened in between.
    func testEveryDayItsOwnWorkout() throws {
        // On Wednesday the 10th.
        let s = snapshot(try march(10, 12)) { $0.status = .none; $0.weekdays = weekdays }
        func upNext(_ date: Date) -> [String] { Array(says(s, at: date).prefix(3)) }
        XCTAssertEqual(upNext(try march(10, 13)), ["Pull", "Pull + Core", "Up next · 6 exercises"], "The same day, what the app says")
        XCTAssertEqual(upNext(try march(11)), ["Thu", "Thu's workout", "Up next · 5 exercises"])
        XCTAssertEqual(upNext(try march(14, 23, 59)), ["Sun", "Sun's workout", "Up next · 1 exercise"])
        XCTAssertEqual(upNext(try march(31)), ["Wed", "Wed's workout", "Up next · 4 exercises"], "Three weeks later")
    }

    /// The app's last word from New York is still right somewhere else, before it's opened there.
    func testAfterAFlight() throws {
        try go(to: "America/New_York")
        let s = snapshot(try march(8, 9)) { $0.weekdays = weekdays }
        for city in ["America/Los_Angeles", "Pacific/Honolulu", "Europe/Paris", "Asia/Tokyo"] {
            try go(to: city)
            let wednesday = WidgetDisplay(s, at: try march(10, 10))
            XCTAssertEqual(wednesday.weekDone, 3, "This week's workouts are gone in \(city)")
            XCTAssertEqual(wednesday.short, "Wed", "Another day's workout in \(city)")
        }
    }

    func testAWorkoutLeftOpen() throws {
        let start = try march(10, 18), now = try march(10, 18, 30), restEnd = try march(10, 18, 32)
        let s = snapshot(now) { $0.status = .inProgress; $0.live = lift(started: start, restEnd: restEnd) }
        XCTAssertEqual(WorkoutWidgetProvider.dates(s, from: now), [now, restEnd, try march(11)])
        XCTAssertNotNil(GymEntry(date: try march(10, 23, 59), snap: s).live)
        XCTAssertNil(GymEntry(date: try march(11), snap: s).live, "Yesterday's workout still looks like it's going on")
        // One that goes past midnight is still going, for three hours after it started.
        let lateStart = try march(10, 23, 30)
        let late = snapshot(now) { $0.live = lift(started: lateStart) }
        XCTAssertEqual(WorkoutWidgetProvider.dates(late, from: try march(10, 23, 45)),
                       [try march(10, 23, 45), try march(11), try march(11, 2, 30)])
        XCTAssertNotNil(GymEntry(date: try march(11, 2, 29), snap: late).live)
        XCTAssertNil(GymEntry(date: try march(11, 2, 30), snap: late).live)
        // Nothing going, or nothing written yet.
        XCTAssertEqual(WorkoutWidgetProvider.dates(snapshot(now), from: now), [now, try march(11)])
        XCTAssertEqual(WorkoutWidgetProvider.dates(nil, from: now), [now, try march(11)])
    }

    /// The widgets read what the version before wrote, until the app is opened after an update.
    func testWhatTheVersionBeforeWrote() throws {
        let day = try march(10, 12)
        let seconds = day.timeIntervalSinceReferenceDate
        let old = """
        {"personName":"Me","currentShort":"Push","currentTitle":"Push + Core","currentColor":0,"status":2,"statusDay":\(seconds),
         "nextShort":"Pull","nextTitle":"Pull + Core","nextColor":1,"nextCount":5,"weekDone":2,"weekTarget":4,"weekStart":\(seconds),
         "waterOz":24.5,"waterGoalOz":100,"waterDay":\(seconds),"waterInML":true,
         "live":{"dayTitle":"Push + Core","colorIndex":0,"startedAt":\(seconds),"exercise":"Bench press","setText":"Set 1 of 4","done":0,"total":5}}
        """
        let s = try JSONDecoder().decode(WidgetSnapshot.self, from: Data(old.utf8))
        XCTAssertEqual(says(s, at: day), ["Push", "Push + Core", "Done today", "2 of 4", "725 ml / 2957 ml"])
        XCTAssertEqual(GymEntry(date: day, snap: s).live?.exercise, "Bench press")
        XCTAssertNil(try? JSONDecoder().decode(WidgetSnapshot.self, from: Data(#"{"personName":"Me"}"#.utf8)))
    }

    // MARK: What they look like

    private struct State {
        let name: String
        let snap: WidgetSnapshot?
    }

    private struct Phone {
        let name: String
        let small: CGFloat
        let medium: CGSize
        let rectangle: CGSize
        let circle: CGFloat
        /// The Lock Screen's width for a workout in progress.
        let banner: CGFloat
        let text: DynamicTypeSize
    }

    /// Every widget in every state, on the smallest iPhone, a middle one and the largest one, with bigger and bigger text.
    /// The pictures go into the log when GALLERY_FROM is set (see Tools/probe/widgets.sh).
    func testEveryState() throws {
        let now = Date.now, soon = now.addingTimeInterval(83)
        func state(_ name: String, _ change: (inout WidgetSnapshot) -> Void) -> State { State(name: name, snap: snapshot(now, change)) }
        let longShort = "Full Body Strength", longTitle = "Chest, Shoulders, Triceps and Core"
        let gym: [State] = [
            State(name: "Before the app was opened", snap: nil),
            state("Up next") { $0.status = .none },
            state("In progress") { $0.status = .inProgress },
            state("Done") { _ in },
            state("Partly done, water in ml, past its goal") {
                $0.status = .partial; $0.waterInML = true; $0.waterOz = 122; $0.waterGoalOz = 118; $0.currentShort = "Upper"; $0.currentColor = 3
            },
            state("Long names, 12 exercises, every day") {
                $0.status = .none; $0.nextShort = longShort; $0.nextTitle = longTitle; $0.nextCount = 12; $0.nextColor = 4
                $0.weekDone = 7; $0.weekTarget = 7
            },
            state("Long name, more days than planned") {
                $0.currentShort = longShort; $0.currentTitle = longTitle; $0.weekDone = 6; $0.weekTarget = 4; $0.currentColor = 5
            },
            state("No exercises, none this week, no water") {
                $0.status = .none; $0.nextShort = "Day 6"; $0.nextTitle = "Day 6"; $0.nextCount = 0; $0.weekDone = 0; $0.weekTarget = 1; $0.waterOz = 0
            },
        ]
        let water: [State] = [
            State(name: "Not opened yet", snap: nil),
            state("Empty") { $0.waterOz = 0 },
            state("Partly") { _ in },
            state("Full, ml") { $0.waterInML = true; $0.waterOz = 140; $0.waterGoalOz = 118 },
        ]
        func live(_ name: String, _ info: LiveWorkoutInfo) -> State { state(name) { $0.status = .inProgress; $0.live = info } }
        let started = now.addingTimeInterval(-1475)
        let longLift: (inout LiveWorkoutInfo) -> Void = {
            $0.dayTitle = longTitle; $0.exercise = "Single-arm half-kneeling landmine press"
            $0.setText = "Set 3 of 4 · 137.5 kg assist × 12"; $0.colorIndex = 4; $0.done = 11; $0.total = 12
        }
        let lifts: [State] = [
            State(name: "Not opened yet", snap: nil),
            state("Nothing going") { $0.nextShort = longShort },
            live("Going", lift(started: started)),
            live("Resting", lift(started: started, restEnd: soon)),
            live("Up next", lift(started: started, restEnd: soon) { $0.nextUp = true }),
            live("Rest's up", lift(started: started, restEnd: now.addingTimeInterval(-5))),
            live("Long names, resting", lift(started: started, restEnd: soon) { longLift(&$0); $0.nextUp = true }),
            live("All done", lift(started: started) { $0.exercise = "All exercises done"; $0.setText = "Tap Finish workout in the app"; $0.done = 5 }),
        ]
        var banners: [(String, LiveWorkoutInfo, Bool)] = [
            ("Over an hour", lift(started: now.addingTimeInterval(-4054)), false),
            ("Rest's up, not updated", lift(started: started, restEnd: now.addingTimeInterval(-600)), true),
        ]
        for s in lifts { if let info = s.snap?.live { banners.append((s.name, info, false)) } }
        let phones: [Phone] = [
            Phone(name: "small iPhone", small: 148, medium: CGSize(width: 321, height: 148), rectangle: CGSize(width: 153, height: 68),
                  circle: 68, banner: 359, text: .large),
            Phone(name: "large iPhone, larger text", small: 170, medium: CGSize(width: 364, height: 170), rectangle: CGSize(width: 172, height: 76),
                  circle: 76, banner: 414, text: .xxxLarge),
            Phone(name: "middle iPhone, biggest text", small: 158, medium: CGSize(width: 338, height: 158), rectangle: CGSize(width: 160, height: 72),
                  circle: 72, banner: 377, text: .accessibility5),
        ]
        for phone in phones {
            let small = CGSize(width: phone.small, height: phone.small)
            /// Small and medium side by side, four states a page.
            func pages<V: View>(_ what: String, _ states: [State], _ view: @escaping (GymEntry) -> V) {
                for from in stride(from: 0, to: states.count, by: 4) {
                    let four = Array(states[from..<min(from + 4, states.count)])
                    for s in four {
                        fits(view(GymEntry(date: now, snap: s.snap)), .systemSmall, small, phone, "\(what): \(s.name)")
                        fits(view(GymEntry(date: now, snap: s.snap)), .systemMedium, phone.medium, phone, "\(what): \(s.name)")
                    }
                    shoot("\(what) \(from / 4 + 1), \(phone.name)", VStack(alignment: .leading, spacing: 10) {
                        ForEach(four.indices, id: \.self) { [self] i in
                            caption(four[i].name)
                            HStack(spacing: 10) {
                                tile(view(GymEntry(date: now, snap: four[i].snap)), .systemSmall, small, phone)
                                tile(view(GymEntry(date: now, snap: four[i].snap)), .systemMedium, phone.medium, phone)
                            }
                        }
                    })
                }
            }
            pages("Gym Log", gym) { GymWidgetView(entry: $0) }
            pages("Current lift", lifts) { WorkoutWidgetView(entry: $0) }

            let circle = CGSize(width: phone.circle, height: phone.circle)
            for s in water {
                fits(WaterWidgetView(entry: GymEntry(date: now, snap: s.snap)), .systemSmall, small, phone, "Water: \(s.name)")
                fits(WaterWidgetView(entry: GymEntry(date: now, snap: s.snap)), .accessoryCircular, circle, phone, "Water: \(s.name)")
            }
            for s in lifts {
                fits(WorkoutWidgetView(entry: GymEntry(date: now, snap: s.snap)), .accessoryRectangular, phone.rectangle, phone, "Current lift: \(s.name)")
            }
            shoot("Water and Lock Screen widgets, \(phone.name)", VStack(alignment: .leading, spacing: 10) {
                LazyVGrid(columns: [GridItem(.fixed(phone.small + 100), alignment: .leading), GridItem(.fixed(phone.small + 80), alignment: .leading)], alignment: .leading, spacing: 10) {
                    ForEach(water.indices, id: \.self) { [self] i in
                        VStack(alignment: .leading) {
                            caption(water[i].name)
                            HStack(alignment: .top) {
                                tile(WaterWidgetView(entry: GymEntry(date: now, snap: water[i].snap)), .systemSmall, small, phone)
                                tile(WaterWidgetView(entry: GymEntry(date: now, snap: water[i].snap)), .accessoryCircular, circle, phone)
                            }
                        }
                    }
                    ForEach(lifts.indices, id: \.self) { [self] i in
                        VStack(alignment: .leading) {
                            caption(lifts[i].name)
                            tile(WorkoutWidgetView(entry: GymEntry(date: now, snap: lifts[i].snap)), .accessoryRectangular, phone.rectangle, phone)
                        }
                    }
                }
            })

            for (name, info, stale) in banners {
                let tall = height(of: WorkoutLockScreenView(info: info, stale: stale).dynamicTypeSize(phone.text), width: phone.banner)
                // iOS cuts off what's below 160 points.
                XCTAssertLessThanOrEqual(tall, 160, "Lock Screen, \(name): too tall on a \(phone.name)")
            }
            shoot("Lock Screen, \(phone.name)", VStack(alignment: .leading, spacing: 8) {
                ForEach(banners.indices, id: \.self) { [self] i in
                    caption(banners[i].0)
                    WorkoutLockScreenView(info: banners[i].1, stale: banners[i].2)
                        .dynamicTypeSize(phone.text)
                        .frame(width: phone.banner)
                        .background(Color(red: 0.07, green: 0.08, blue: 0.10), in: RoundedRectangle(cornerRadius: 22))
                }
            })
        }
    }

    private func isAccessory(_ family: WidgetFamily) -> Bool { family == .accessoryCircular || family == .accessoryRectangular }

    private func caption(_ s: String) -> some View { Text(s).font(.system(size: 11)).foregroundStyle(.white) }

    /// A widget the way the phone frames it: its margins and its rounded corners, with anything outside them cut off.
    private func tile<V: View>(_ view: V, _ family: WidgetFamily, _ size: CGSize, _ phone: Phone) -> some View {
        view
            .environment(\.widgetFamily, family)
            .dynamicTypeSize(phone.text)
            .padding(isAccessory(family) ? 0 : 16)
            .frame(width: size.width, height: size.height)
            .background(isAccessory(family) ? Color.white.opacity(0.08) : Color(red: 0.09, green: 0.11, blue: 0.14))
            .clipShape(RoundedRectangle(cornerRadius: isAccessory(family) ? 8 : 22))
            .environment(\.colorScheme, .dark)
    }

    /// The least height a view can do with at a width.
    private func height<V: View>(of view: V, width: CGFloat) -> CGFloat {
        UIHostingController(rootView: view.frame(width: width)).sizeThatFits(in: CGSize(width: width, height: 0)).height
    }

    private func fits<V: View>(_ view: V, _ family: WidgetFamily, _ size: CGSize, _ phone: Phone, _ what: String) {
        let margin: CGFloat = isAccessory(family) ? 0 : 16
        let needs = height(of: view.environment(\.widgetFamily, family).dynamicTypeSize(phone.text), width: size.width - 2 * margin)
        XCTAssertLessThanOrEqual(needs, size.height - 2 * margin + 0.5, "\(what), \(family) on a \(phone.name): cut off")
    }

    private func shoot<V: View>(_ name: String, _ page: V) {
        let bounds = UIScreen.main.bounds, wide: CGFloat = 580, scale = bounds.width / wide
        let host = UIHostingController(rootView: page
            .padding(12)
            .frame(width: wide, height: bounds.height / scale, alignment: .topLeading)
            .background(Color(white: 0.25))
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: bounds.width, height: bounds.height, alignment: .topLeading)
            .ignoresSafeArea())
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: bounds)
        window.frame = bounds
        window.rootViewController = host
        window.makeKeyAndVisible()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        let image = UIGraphicsImageRenderer(bounds: bounds).image { _ in window.drawHierarchy(in: bounds, afterScreenUpdates: true) }
        window.isHidden = true
        window.rootViewController = nil
        if ProcessInfo.processInfo.environment["GALLERY_FROM"] != nil { GalleryLog.add(image, name, quality: 0.75) }
    }
}
