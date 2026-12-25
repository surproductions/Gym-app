import UIKit
import XCTest
@testable import GymLog

/// Everything the app asks Claude and the food databases, answered by a stand-in: good answers, cut-off ones, refusals,
/// errors and nonsense. The real ones can't be asked in a test: that takes someone's key and money.
final class ClaudeTests: XCTestCase {

    override func tearDown() { FakeServers.answer = nil }

    /// What a question gets when Claude replies with this: the answer, or what the app tells the person.
    private func ask(_ reply: FakeServers.Reply, noteIfCut: Bool = false) async -> (text: String?, message: String?) {
        FakeServers.answer = { _, _ in reply }
        do {
            return (try await NutritionService.askClaude(content: [["type": "text", "text": "Hi"]], maxTokens: 400, noteIfCut: noteIfCut), nil)
        } catch {
            return (nil, error.localizedDescription)
        }
    }

    // MARK: The question

    /// Thinking counts toward the length limit, so a request needs room for it on top of the answer; and it has to be one
    /// the models on offer accept (no sampling settings, no thinking budget).
    func testEveryRequestLeavesRoomToThink() async throws {
        var seen: [(request: URLRequest, json: [String: Any])] = []
        FakeServers.answer = { request, json in
            if request.url?.host == "api.anthropic.com" { seen.append((request, json)) }
            return .text(FakeServers.sample(for: FakeServers.question(in: json)))
        }
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 2400, height: 1800)).image { c in
            UIColor.orange.setFill()
            c.fill(CGRect(x: 0, y: 0, width: 2400, height: 1800))
        }
        _ = try await NutritionService.estimate(images: [photo, photo], description: "chicken and rice")
        _ = try await NutritionService.estimate(images: [], description: "chicken and rice")
        _ = try await NutritionService.chat(system: "You are a coach.", turns: [("user", "Hi"), ("assistant", "Hello"), ("user", "What now?")], maxTokens: 4000)
        _ = try await PlanAdvisor.suggest(PlanContext(workoutsLast4Weeks: 9, avgMinutes: 50, trainingDaysSet: 4, missedLast4Weeks: 2))
        _ = try await AIAnimator.generate(for: .custom(name: "Kneeling banded squat test"))
        XCTAssertEqual(seen.count, 5)
        for (request, json) in seen {
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), Keychain.claudeKey)
            XCTAssertNotNil(request.value(forHTTPHeaderField: "anthropic-version"))
            XCTAssertEqual(request.value(forHTTPHeaderField: "content-type"), "application/json")
            XCTAssertTrue(NutritionSettings.models.contains { $0.id == json["model"] as? String })
            XCTAssertGreaterThanOrEqual(json["max_tokens"] as? Int ?? 0, 8000, "No room to think before the answer")
            XCTAssertTrue(["low", "medium"].contains((json["output_config"] as? [String: Any])?["effort"] as? String ?? ""))
            for old in ["temperature", "top_p", "top_k", "thinking"] { XCTAssertNil(json[old], "\(old) isn't accepted by every model") }
            let messages = try XCTUnwrap(json["messages"] as? [[String: Any]])
            XCTAssertEqual(messages.first?["role"] as? String, "user")
            XCTAssertEqual(messages.last?["role"] as? String, "user")
        }
        // The photos come before the question, each small enough.
        let meal = try XCTUnwrap((seen[0].json["messages"] as? [[String: Any]])?.first?["content"] as? [[String: Any]])
        XCTAssertEqual(meal.map { $0["type"] as? String }, ["image", "image", "text"])
        let data = try XCTUnwrap((meal[0]["source"] as? [String: Any])?["data"] as? String)
        let sent = try XCTUnwrap(Data(base64Encoded: data).flatMap(UIImage.init(data:)))
        XCTAssertEqual(max(sent.size.width, sent.size.height) * sent.scale, NutritionService.photoSide, accuracy: 1)
    }

    // MARK: The answer

    func testOnlyTheAnswerIsRead() async {
        let good = await ask(.text("Eat more rice."))
        XCTAssertEqual(good.text, "Eat more rice.")
        let cut = await ask(.text("Eat more", stop: "max_tokens"), noteIfCut: true)
        XCTAssertTrue(cut.text?.hasPrefix("Eat more\n\n") ?? false, "It should say that the answer was cut off")
    }

    /// No words is never an answer: an empty message in the coach's chat made Claude refuse every question after it, and
    /// empty form tips were kept for good.
    func testAnEmptyAnswerIsAnError() async {
        let thoughtTooLong = await ask(.text("", stop: "max_tokens"), noteIfCut: true)
        XCTAssertNil(thoughtTooLong.text)
        XCTAssertEqual(thoughtTooLong.message, NutritionError.tooLong.errorDescription)
        for reply in [FakeServers.Reply.text(""), .text(" \n "), .json(["content": [Any]()]), .json(["something": "else"]), .json([:])] {
            let r = await ask(reply)
            XCTAssertNil(r.text)
            XCTAssertEqual(r.message, NutritionError.unreadable.errorDescription)
        }
        for text in ["", "I can start with"] {
            let r = await ask(.text(text, stop: "refusal"))
            XCTAssertNil(r.text)
            XCTAssertEqual(r.message, NutritionError.declined.errorDescription)
        }
    }

    func testAnEmptyMessageSavedBeforeIsLeftOut() {
        let id = UUID()
        defer { UserDefaults.standard.removeObject(forKey: "coach-\(id.uuidString)") }
        CoachStore.save([CoachMessage(fromUser: true, text: "Hi"), CoachMessage(fromUser: false, text: ""),
                         CoachMessage(fromUser: true, text: "Still there?")], for: id)
        XCTAssertEqual(CoachStore.load(id).map(\.text), ["Hi", "Still there?"])
    }

    func testErrorsSayWhatToDo() async {
        let html = Data("<html><body>Bad gateway</body></html>".utf8)
        let cases: [(FakeServers.Reply, String)] = [
            (.error(401, "authentication_error", "invalid x-api-key"), "didn't accept the API key"),
            (.error(429, "rate_limit_error", "This request would exceed your rate limit"), "Wait a minute"),
            (.error(400, "invalid_request_error", "Your credit balance is too low."), "Your credit balance is too low."),
            (.error(402, "billing_error", "There's a problem with your payment."), "There's a problem with your payment."),
            (.error(404, "not_found_error", "model: nothing"), "model: nothing"),
            (.error(413, "request_too_large", "Request is too large."), "Request is too large."),
            (.error(500, "api_error", "Internal server error"), "busy right now"),
            (.error(529, "overloaded_error", "Overloaded"), "busy right now"),
            (FakeServers.Reply(status: 502, body: html), "busy right now"),
            (FakeServers.Reply(status: 200, body: html), "Couldn't read"),
            (FakeServers.Reply(status: 200), "Couldn't read"),
        ]
        for (reply, words) in cases {
            let r = await ask(reply)
            XCTAssertNil(r.text)
            XCTAssertTrue(r.message?.contains(words) ?? false, "\(reply.status): \(r.message ?? "no message")")
        }
        let bare = await ask(FakeServers.Reply(status: 403))
        XCTAssertEqual(bare.message, "Claude returned an error (403).")
        for failure in [URLError.Code.notConnectedToInternet, .timedOut, .networkConnectionLost, .secureConnectionFailed] {
            let r = await ask(FakeServers.Reply(failure: failure))
            XCTAssertNil(r.text)
            XCTAssertFalse(r.message?.isEmpty ?? true)
        }
    }

    // MARK: Meals

    /// The numbers per 100 g from the food database replace Claude's, unless they're for another food entirely.
    func testAMealWithTheFoodDatabase() async throws {
        let on = UserDefaults.standard.object(forKey: NutritionSettings.usdaOnKey)
        defer { UserDefaults.standard.set(on, forKey: NutritionSettings.usdaOnKey) }
        UserDefaults.standard.set(true, forKey: NutritionSettings.usdaOnKey)
        func food(_ kcal: Double) -> [String: Any] {
            ["foods": [["description": "Food", "foodNutrients": [["nutrientNumber": "208", "value": kcal], ["nutrientNumber": "203", "value": 25.0]]]]]
        }
        FakeServers.answer = { request, json in
            guard request.url?.host != "api.anthropic.com" else { return .text(FakeServers.sample(for: FakeServers.question(in: json))) }
            return .json(food(request.url?.query?.contains("chicken") ?? false ? 200 : 890))
        }
        let meal = try await NutritionService.estimate(images: [], description: "chicken and rice")
        XCTAssertEqual(meal.name, "Chicken and rice bowl")
        XCTAssertEqual(meal.items.map(\.name), ["Chicken thigh", "White rice"])
        XCTAssertEqual(meal.items.map(\.source), ["USDA", "Claude"])
        XCTAssertEqual(meal.items[0].calories, 400, accuracy: 0.01)
        XCTAssertEqual(meal.items[0].protein, 50, accuracy: 0.01)
        XCTAssertEqual(meal.items[0].fat, 24, accuracy: 0.01, "What the database doesn't have stays Claude's")
        XCTAssertEqual(meal.items[1].calories, 390, accuracy: 0.01)

        // A database that's down leaves Claude's numbers.
        for broken in [FakeServers.Reply(status: 500), FakeServers.Reply(failure: .timedOut), .json([:]), .json(["foods": [Any]()])] {
            FakeServers.answer = { request, json in
                request.url?.host == "api.anthropic.com" ? .text(FakeServers.sample(for: FakeServers.question(in: json))) : broken
            }
            let meal = try await NutritionService.estimate(images: [], description: "chicken and rice")
            XCTAssertEqual(meal.items.map(\.source), ["Claude", "Claude"])
            XCTAssertEqual(meal.items[0].calories, 420, accuracy: 0.01)
        }
    }

    /// A reply cut off anywhere, or with letters changed, is either a meal with real numbers or an error. Never a crash.
    func testDamagedMealAnswers() throws {
        let good = FakeServers.sample(for: "nutrition estimator")
        XCTAssertEqual(try NutritionService.parse(good).items.count, 2)
        var answers = good.indices.map { String(good[..<$0]) }
        var dice = SeededDice(seed: 7)
        let odd = Array("{}[]\",:0123456789.-eE+nul\\ü🍚\u{0}")
        for _ in 0..<3000 {
            var letters = Array(good)
            for _ in 0..<Int.random(in: 1...6, using: &dice) {
                letters[Int.random(in: 0..<letters.count, using: &dice)] = odd.randomElement(using: &dice)!
            }
            answers.append(String(letters))
        }
        var read = 0
        for text in answers {
            guard let meal = try? NutritionService.parse(text) else { continue }
            read += 1
            for item in meal.items {
                for n in [item.grams, item.calories, item.protein, item.carbs, item.fat] {
                    XCTAssertTrue(n.isFinite && n >= 0 && n <= 10_000, "\(n) in \(text)")
                }
                _ = "\(Int(item.calories)) \(Int(item.grams))"
            }
        }
        XCTAssertGreaterThan(read, 100)
        print("STEP Damaged meal answers: \(answers.count) read, \(read) of them still a meal")
    }

    func testOddMealNumbers() throws {
        func item(_ grams: String, _ kcal: String) throws -> FoodItem {
            let text = "{\"items\": [{\"name\": \"Rice\", \"grams\": \(grams), \"calories\": \(kcal)}]}"
            return try XCTUnwrap(NutritionService.parse(text).items.first)
        }
        XCTAssertEqual(try item("\"200 g\"", "\"about 260 kcal\"").calories, 260, accuracy: 0.01)
        XCTAssertEqual(try item("\"1,200\"", "\"1,560.5\"").grams, 1200, accuracy: 0.01)
        XCTAssertEqual(try item("0", "100").grams, 1)
        XCTAssertEqual(try item("-50", "-100").calories, 0)
        XCTAssertEqual(try item("null", "null").calories, 0)
        XCTAssertEqual(try item("1e300", "1e300").grams, 10_000)
        XCTAssertEqual(try item("true", "[1, 2]").calories, 0)
        for bad in ["", "{}", "{\"items\": {}}", "{\"items\": []}", "{\"items\": [1, 2]}", "{\"items\": [{\"grams\": 10}]}", "}{", "no"] {
            XCTAssertThrowsError(try NutritionService.parse(bad), bad)
        }
    }

    // MARK: Barcodes

    func testBarcodes() async throws {
        func look(_ code: String, _ reply: FakeServers.Reply) async throws -> FoodItem {
            FakeServers.answer = { _, _ in reply }
            return try await NutritionService.lookupBarcode(code)
        }
        func product(_ fields: [String: Any]) -> FakeServers.Reply { .json(["status": 1, "product": fields]) }

        let bar = try await look("0123456789", product(["product_name": "Oat bar", "brands": "Acme, Other", "serving_quantity": "40",
            "nutriments": ["energy-kcal_100g": "400", "proteins_100g": 10, "carbohydrates_100g": 60.5, "fat_100g": -3]]))
        XCTAssertEqual(bar.name, "Acme Oat bar")
        XCTAssertEqual(bar.calories, 160, accuracy: 0.01)
        XCTAssertEqual(bar.fat, 0)
        // Only kilojoules, a serving of 0 and no name.
        let nameless = try await look("1", product(["serving_quantity": 0, "nutriments": ["energy_100g": 418.4]]))
        XCTAssertEqual(nameless.name, "Scanned item")
        XCTAssertEqual(nameless.grams, 100)
        XCTAssertEqual(nameless.calories, 100, accuracy: 0.01)

        let missing: [(String, FakeServers.Reply, String)] = [
            ("123", .json(["status": 0]), "isn't in the Open Food Facts"),
            ("123", .json(["status": 1]), "isn't in the Open Food Facts"),
            ("123", FakeServers.Reply(status: 404), "isn't in the Open Food Facts"),
            ("", .json([:]), "isn't in the Open Food Facts"),
            ("https://example.com", .json([:]), "isn't in the Open Food Facts"),
            ("123", product(["product_name": "Water", "nutriments": [String: Any]()]), "no nutrition info"),
        ]
        for (code, reply, words) in missing {
            do {
                let item = try await look(code, reply)
                XCTFail("Found \(item.name) for \(code)")
            } catch {
                XCTAssertTrue(error.localizedDescription.contains(words), error.localizedDescription)
            }
        }
        do {
            _ = try await look("123", FakeServers.Reply(body: Data("<html>".utf8)))
            XCTFail("Read a web page as a product")
        } catch {}
    }

    // MARK: Plans and animations

    func testPlanPicks() async throws {
        let context = PlanContext(workoutsLast4Weeks: 0, avgMinutes: 0, trainingDaysSet: 0, missedLast4Weeks: 0)
        for (text, plan, why) in [("{\"plan\": \"\(PlanLibrary.all[0].id)\", \"why\": \"It fits.\"}", PlanLibrary.all[0].id, "It fits."),
                                  ("Sure! {\"plan\": \"\(PlanLibrary.all[1].id)\"} Good luck.", PlanLibrary.all[1].id, "")] {
            FakeServers.answer = { _, _ in .text(text) }
            let pick = try await PlanAdvisor.suggest(context)
            XCTAssertEqual(pick, PlanSuggestion(planID: plan, why: why))
        }
        for text in ["{\"plan\": \"no such plan\", \"why\": \"\"}", "{\"plan\": 3}", "I'd take the first one.", "{\"plan\": \"ppl"] {
            FakeServers.answer = { _, _ in .text(text) }
            do {
                let pick = try await PlanAdvisor.suggest(context)
                XCTFail("Picked \(pick.planID) from \(text)")
            } catch {
                XCTAssertEqual(error.localizedDescription, NutritionError.unreadable.errorDescription)
            }
        }
    }

    /// An answer that can't be used costs money all the same. The automatic option asked again at every start of the app.
    @MainActor
    func testAFailedAnimationIsRemembered() async throws {
        let ex = Exercise.custom(name: "Failing animation test \(UUID().uuidString.prefix(6))")
        let key = AIMoves.key(ex.name)
        func remembered() -> Bool { (UserDefaults.standard.dictionary(forKey: "aiMovesFailedV1") ?? [:])[key] != nil }
        defer {
            var kept = UserDefaults.standard.dictionary(forKey: "aiMovesFailedV1") ?? [:]
            kept[key] = nil
            UserDefaults.standard.set(kept, forKey: "aiMovesFailedV1")
        }
        // Not asked at all: nothing was paid, so it can go again right away.
        for reply in [FakeServers.Reply(failure: .notConnectedToInternet), .error(401, "authentication_error", "invalid x-api-key"), .error(529, "overloaded_error", "Overloaded")] {
            FakeServers.answer = { _, _ in reply }
            do { try await AIMoves.shared.create(for: ex); XCTFail("That can't have worked") } catch {}
            XCTAssertFalse(remembered())
        }
        FakeServers.answer = { _, _ in .text("I can't draw that.") }
        do { try await AIMoves.shared.create(for: ex); XCTFail("That can't have worked") } catch {}
        XCTAssertTrue(remembered())
        XCTAssertFalse(AIMoves.shared.isWorking(ex.name))
        FakeServers.answer = { _, json in .text(FakeServers.sample(for: FakeServers.question(in: json))) }
        try await AIMoves.shared.create(for: ex)
        XCTAssertFalse(remembered())
        XCTAssertTrue(AIMoves.shared.has(ex.name))
        AIMoves.shared.remove(ex.name)
    }
}

/// The same "random" numbers every time, so a failure can be looked at again.
struct SeededDice: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }
    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}
