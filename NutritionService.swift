import Foundation
import Security
import UIKit

// MARK: - Estimated food items

struct FoodItem: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var grams: Double
    // Per gram, so changing the portion recalculates everything.
    var kcalPerGram: Double
    var proteinPerGram: Double
    var carbsPerGram: Double
    var fatPerGram: Double
    /// "USDA" when the numbers came from FoodData Central, otherwise "Claude".
    var source: String
    /// Search term Claude suggested for the USDA lookup.
    var usdaQuery: String? = nil

    /// From a barcode, with the numbers on its label.
    static let scanned = "Label"
    var isScanned: Bool { source == Self.scanned }

    var calories: Double { kcalPerGram * grams }
    var protein: Double { proteinPerGram * grams }
    var carbs: Double { carbsPerGram * grams }
    var fat: Double { fatPerGram * grams }
}

struct MealEstimate {
    var name: String
    var items: [FoodItem]
    var notes: String
}

enum NutritionError: LocalizedError {
    case noKey
    case http(Int, String)
    case unreadable
    case unclearMeal
    case declined
    case tooLong

    var errorDescription: String? {
        switch self {
        case .noKey:
            return "Add your Claude API key first: tap your profile picture → Settings."
        case .http(401, _):
            return "Claude didn't accept the API key. Check it in Profile → Settings."
        case .http(429, _):
            return "Too many requests right now. Wait a minute and try again."
        case .http(500..., _):
            return "Claude is busy right now. Try again in a minute."
        case .http(let code, let msg):
            return "Claude returned an error (\(code)). \(msg)".trimmingCharacters(in: .whitespaces)
        case .unreadable:
            return "Couldn't read Claude's answer. Try again."
        case .unclearMeal:
            return "Couldn't read Claude's answer. Try again, or add more detail about what's in the meal."
        case .declined:
            return "Claude can't answer this one. Try asking it another way."
        case .tooLong:
            return "Claude ran out of room before it had an answer. Try again."
        }
    }
}

enum BarcodeError: LocalizedError {
    case notFound, noNutrition
    var errorDescription: String? {
        switch self {
        case .notFound: return "That barcode isn't in the Open Food Facts database. Try a photo estimate instead."
        case .noNutrition: return "Found the product, but it has no nutrition info. Try a photo estimate instead."
        }
    }
}

// MARK: - Settings (API key in the Keychain, the rest in UserDefaults)

enum NutritionSettings {
    static let modelKey = "foodModel"
    static let usdaOnKey = "foodUseUSDA"
    static let usdaKeyKey = "foodUSDAKey"

    static let models: [(id: String, label: String)] = [
        ("claude-sonnet-5-5", "Claude Sonnet (most accurate)"),
        ("claude-haiku-5-5", "Claude Haiku (cheapest)"),
    ]

    static var model: String { UserDefaults.standard.string(forKey: modelKey) ?? models[0].id }
    static var useUSDA: Bool { UserDefaults.standard.object(forKey: usdaOnKey) as? Bool ?? true }
    static var usdaKey: String {
        let k = UserDefaults.standard.string(forKey: usdaKeyKey)?.trimmingCharacters(in: .whitespaces) ?? ""
        return k.isEmpty ? "DEMO_KEY" : k
    }
}

enum Keychain {
    private static let service = "com.surproductions.gymlog"

    #if DEBUG
    /// Used in place of the Keychain in tests, whose builds aren't signed and can't use the real one.
    static var inMemory: [String: String]?
    #endif

    static func get(_ account: String) -> String? {
        #if DEBUG
        if let inMemory { return inMemory[account] }
        #endif
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// False when the phone didn't let it be saved; what was there before is still there then.
    @discardableResult
    static func set(_ value: String?, for account: String) -> Bool {
        #if DEBUG
        if inMemory != nil {
            inMemory?[account] = value
            return true
        }
        #endif
        let item: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: service,
                                   kSecAttrAccount as String: account]
        guard let value, !value.isEmpty else {
            return [errSecSuccess, errSecItemNotFound].contains(SecItemDelete(item as CFDictionary))
        }
        let new: [String: Any] = [kSecValueData as String: Data(value.utf8),
                                  kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        if SecItemUpdate(item as CFDictionary, new as CFDictionary) == errSecSuccess { return true }
        return SecItemAdd(item.merging(new) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    static let claudeAccount = "claude-api-key"

    /// The saved Claude key, nil when there's none.
    static var claudeKey: String? {
        #if DEBUG
        if FakeServers.isOn { return "a key for tests" }
        #endif
        let key = get(claudeAccount) ?? ""
        return key.isEmpty ? nil : key
    }
}

// MARK: - Claude + USDA

enum NutritionService {
    /// How much Claude thinks before it answers: a little for short texts, more where numbers have to be right.
    enum Effort: String { case low, medium }

    /// Room for that thinking. It counts toward the length limit of a reply, so without this a long thought left the answer
    /// cut off, or no answer at all.
    private static let roomToThink = 8000

    /// One Messages API call with the saved key; returns the text of Claude's reply. `maxTokens` is how long the answer
    /// itself can get.
    static func askClaude(content: [[String: Any]], maxTokens: Int, effort: Effort = .medium, noteIfCut: Bool = false) async throws -> String {
        try await send(messages: [["role": "user", "content": content]], system: nil, maxTokens: maxTokens, effort: effort, noteIfCut: noteIfCut)
    }

    /// A back-and-forth conversation (roles "user" / "assistant", oldest first).
    static func chat(system: String, turns: [(role: String, text: String)], maxTokens: Int) async throws -> String {
        let messages: [[String: Any]] = turns.map { ["role": $0.role, "content": $0.text] }
        return try await send(messages: messages, system: system, maxTokens: maxTokens, effort: .medium, noteIfCut: true)
    }

    private static func send(messages: [[String: Any]], system: String?, maxTokens: Int, effort: Effort, noteIfCut: Bool) async throws -> String {
        guard let key = Keychain.claudeKey else { throw NutritionError.noKey }
        var body: [String: Any] = [
            "model": NutritionSettings.model,
            "max_tokens": maxTokens + roomToThink,
            "output_config": ["effort": effort.rawValue],
            "messages": messages,
        ]
        if let system { body["system"] = system }
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        req.httpMethod = "POST"
        // Nothing comes back until the whole answer is there.
        req.timeoutInterval = 180
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            let msg = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])
                .flatMap { $0["error"] as? [String: Any] }?["message"] as? String ?? ""
            throw NutritionError.http(code, msg)
        }
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let blocks = json["content"] as? [[String: Any]] else { throw NutritionError.unreadable }
        let stop = json["stop_reason"] as? String
        // What it wrote before it stopped isn't an answer.
        if stop == "refusal" { throw NutritionError.declined }
        // Its thinking comes in blocks of its own.
        let text = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
        guard text.contains(where: { !$0.isWhitespace }) else { throw stop == "max_tokens" ? NutritionError.tooLong : .unreadable }
        if noteIfCut, stop == "max_tokens" {
            return text + "\n\n_(Claude ran out of room here. Try again.)_"
        }
        return text
    }

    /// Longest side of a meal photo in pixels: enough to judge portions, small enough to send several.
    static let photoSide: CGFloat = 1568

    /// What Claude gets to see for a meal: every photo, then the question.
    static func mealContent(images: [UIImage], description: String, scanned: [String] = []) -> [[String: Any]] {
        var content: [[String: Any]] = []
        for image in images {
            guard let jpeg = resized(image, maxSide: photoSide).jpegData(compressionQuality: 0.7) else { continue }
            content.append(["type": "image",
                            "source": ["type": "base64", "media_type": "image/jpeg",
                                       "data": jpeg.base64EncodedString()]])
        }
        content.append(["type": "text", "text": prompt(description, photos: content.count, scanned: scanned)])
        return content
    }

    /// Sends the photos (if any) and description to Claude, then refines each item with USDA data when possible.
    /// `scanned` are the foods already added from their barcodes.
    static func estimate(images: [UIImage], description: String, scanned: [String] = []) async throws -> MealEstimate {
        let content = mealContent(images: images, description: description, scanned: scanned)
        // Several photos can mean several dishes, so there's room for a longer list.
        let text = try await askClaude(content: content, maxTokens: images.count > 1 ? 3000 : 1500)
        // With everything on the photo scanned already, an empty list is a fine answer.
        var estimate = try parse(text, emptyIsFine: !scanned.isEmpty)

        if NutritionSettings.useUSDA {
            await withTaskGroup(of: (Int, FoodItem?).self) { group in
                for (i, item) in estimate.items.enumerated() {
                    group.addTask { (i, await usdaRefine(item)) }
                }
                for await (i, refined) in group {
                    if let refined { estimate.items[i] = refined }
                }
            }
        }
        return estimate
    }

    private static func prompt(_ description: String, photos: Int, scanned: [String]) -> String {
        let already = scanned.isEmpty ? "" : """

        Already logged from their labels, so leave them out of your list even if you see them: \(scanned.joined(separator: "; ")).
        """
        let several = photos < 2 ? "" : """

        There are \(photos) photos, all of this one meal. They may show different dishes, or the same food from another side or closer up. \
        Count each food once, however many photos it is in.
        """
        return """
        You are a nutrition estimator for a gym app. Estimate the nutrition of this meal.
        \(description.isEmpty ? "The user gave no description; work from the photo\(photos > 1 ? "s" : "")." : "The user says it contains: \(description)")\(several)\(already)
        Estimate realistic portion sizes in grams from the photo and description. Include oils, sauces and drinks if mentioned or visible.
        Reply with ONLY a JSON object, no other text, in exactly this shape:
        {"meal_name": "short name", "items": [{"name": "cooked white rice", "grams": 200, "calories": 260, "protein_g": 5.4, "carbs_g": 57, "fat_g": 0.6, "usda_query": "rice white cooked"}], "notes": "one short sentence about assumptions"}
        "usda_query" is a short generic search term for the USDA FoodData Central database (raw/cooked state included), or "" for branded or mixed restaurant items.
        """
    }

    /// The JSON in a reply, without any words around it. nil when there's none (or it was cut off before the end).
    static func json(in text: String) -> Data? {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end else { return nil }
        return Data(text[start...end].utf8)
    }

    static func parse(_ text: String, emptyIsFine: Bool = false) throws -> MealEstimate {
        guard let data = json(in: text),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawItems = obj["items"] as? [[String: Any]], emptyIsFine || !rawItems.isEmpty else { throw NutritionError.unclearMeal }

        // An amount from the reply: "5.4 g" counts as 5.4, and it's never below 0 or more than anyone has on a plate.
        func num(_ v: Any?) -> Double {
            let written = (v as? String).map { s in String(s.drop { !$0.isNumber }.prefix { $0.isNumber || $0 == "." || $0 == "," }) }
            let n = (v as? NSNumber)?.doubleValue ?? written.flatMap { Typed.number($0, decimal: ".") } ?? 0
            return min(10_000, max(0, n))
        }
        let items: [FoodItem] = rawItems.compactMap { r in
            let grams = max(1, num(r["grams"]))
            guard let name = r["name"] as? String else { return nil }
            var item = FoodItem(name: name, grams: grams,
                                kcalPerGram: num(r["calories"]) / grams,
                                proteinPerGram: num(r["protein_g"]) / grams,
                                carbsPerGram: num(r["carbs_g"]) / grams,
                                fatPerGram: num(r["fat_g"]) / grams,
                                source: "Claude")
            item.usdaQuery = r["usda_query"] as? String ?? ""
            return item
        }
        guard emptyIsFine || !items.isEmpty else { throw NutritionError.unclearMeal }
        return MealEstimate(name: obj["meal_name"] as? String ?? "Meal", items: items, notes: obj["notes"] as? String ?? "")
    }

    /// Looks the item up in USDA FoodData Central (per-100 g values) and swaps in those numbers when found.
    private static func usdaRefine(_ item: FoodItem) async -> FoodItem? {
        let query = (item.usdaQuery ?? "").trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return nil }
        var c = URLComponents(string: "https://api.nal.usda.gov/fdc/v1/foods/search")!
        c.queryItems = [URLQueryItem(name: "api_key", value: NutritionSettings.usdaKey),
                        URLQueryItem(name: "query", value: query),
                        URLQueryItem(name: "dataType", value: "Foundation,SR Legacy"),
                        URLQueryItem(name: "pageSize", value: "1")]
        // Claude's own numbers are there already, so a slow database doesn't hold them up for long.
        guard let url = c.url,
              let result = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 12)),
              (result.1 as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: result.0) as? [String: Any],
              let food = (json["foods"] as? [[String: Any]])?.first,
              let nutrients = food["foodNutrients"] as? [[String: Any]] else { return nil }

        func per100(_ number: String) -> Double? {
            nutrients.first { ($0["nutrientNumber"] as? String) == number }
                .flatMap { ($0["value"] as? NSNumber)?.doubleValue }
        }
        guard let kcal = per100("208"), kcal > 0 else { return nil }
        // Ignore a match that disagrees wildly with Claude (probably the wrong food).
        let claudeKcal100 = item.kcalPerGram * 100
        if claudeKcal100 > 0, kcal > claudeKcal100 * 2.5 || kcal < claudeKcal100 / 2.5 { return nil }

        var out = item
        out.kcalPerGram = kcal / 100
        out.proteinPerGram = (per100("203") ?? item.proteinPerGram * 100) / 100
        out.carbsPerGram = (per100("205") ?? item.carbsPerGram * 100) / 100
        out.fatPerGram = (per100("204") ?? item.fatPerGram * 100) / 100
        out.source = "USDA"
        return out
    }

    /// Looks up a packaged food by barcode in Open Food Facts (free, no key). Uses the label's serving size.
    static func lookupBarcode(_ code: String) async throws -> FoodItem {
        let digits = code.filter(\.isNumber)
        guard !digits.isEmpty,
              let url = URL(string: "https://world.openfoodfacts.org/api/v2/product/\(digits).json?fields=product_name,brands,nutriments,serving_quantity,serving_size")
        else { throw BarcodeError.notFound }
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        req.setValue("GymLog/1.4 (iOS app)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              (json["status"] as? NSNumber)?.intValue == 1,
              let product = json["product"] as? [String: Any],
              let n = product["nutriments"] as? [String: Any] else { throw BarcodeError.notFound }

        // Anyone can fill in this database, so not below 0 and not more than anything has (oil: 900 kcal, 3,800 kJ).
        func num(_ key: String) -> Double? {
            let v = (n[key] as? NSNumber)?.doubleValue ?? (n[key] as? String).flatMap(Double.init)
            return v.map { min(4000, max(0, $0)) }
        }
        var kcal100 = num("energy-kcal_100g")
        if kcal100 == nil, let kj = num("energy_100g") { kcal100 = kj / 4.184 }
        guard let kcal = kcal100 else { throw BarcodeError.noNutrition }

        let rawName = (product["product_name"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        let brand = (product["brands"] as? String)?.split(separator: ",").first.map(String.init) ?? ""
        let name = [brand, rawName].filter { !$0.isEmpty }.joined(separator: " ")
        // Some products list a serving of 0.
        let listed = (product["serving_quantity"] as? NSNumber)?.doubleValue ?? Double(product["serving_quantity"] as? String ?? "") ?? 0
        let serving = listed > 0 ? min(5000, max(1, listed)) : 100
        return FoodItem(name: name.isEmpty ? "Scanned item" : name, grams: serving,
                        kcalPerGram: kcal / 100,
                        proteinPerGram: (num("proteins_100g") ?? 0) / 100,
                        carbsPerGram: (num("carbohydrates_100g") ?? 0) / 100,
                        fatPerGram: (num("fat_100g") ?? 0) / 100,
                        source: FoodItem.scanned)
    }

    static func resized(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let side = max(image.size.width, image.size.height)
        guard side > maxSide else { return image }
        let scale = maxSide / side
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        // One pixel per point. Otherwise the screen's scale comes on top and the picture is three times as large.
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }
}
