import Foundation

/// Every exercise animation in the app, and which one an exercise's name means.
enum FigLibrary {
    struct Entry {
        let id: String
        /// What it works, main muscle first.
        let muscles: [Muscle]
        let move: FigMove
    }

    static func entry(_ id: String) -> Entry? { all[id] }
    static func move(_ id: String) -> FigMove? { all[id]?.move }

    /// In a sensible order (legs, pressing, pulling, shoulders, arms, core, holds and cardio).
    static let ids: [String] = table.map(\.id)
    private static let all: [String: Entry] = Dictionary(table.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

    private static let table: [Entry] = {
        var out: [Entry] = []
        func add(_ id: String, _ muscles: [Muscle], _ move: FigMove) { out.append(Entry(id: id, muscles: muscles, move: move.named(id))) }

        // Legs
        add("barbell squat", [.quads, .glutes], FigMoves.squat(.bar))
        add("front squat", [.quads, .glutes, .core], FigMoves.squat(.front))
        add("goblet squat", [.quads, .glutes], FigMoves.squat(.goblet))
        add("bodyweight squat", [.quads, .glutes], FigMoves.squat(.body))
        add("hack squat", [.quads, .glutes], FigMoves.hackSquat)
        add("leg press", [.quads, .glutes], FigMoves.legPress)
        add("pistol squat", [.quads, .glutes], FigMoves.pistol(box: false))
        add("box pistol squat", [.quads, .glutes], FigMoves.pistol(box: true))
        add("assisted pistol squat", [.quads, .glutes], FigMoves.pistol(box: false, held: true))
        add("dumbbell lunge", [.quads, .glutes], FigMoves.lunge())
        add("bodyweight lunge", [.quads, .glutes], FigMoves.lunge(.none))
        add("bulgarian split squat", [.quads, .glutes], FigMoves.bulgarianSplitSquat())
        add("bodyweight split squat", [.quads, .glutes], FigMoves.bulgarianSplitSquat(.none))
        add("step-up", [.quads, .glutes], FigMoves.stepUp)
        add("leg extension", [.quads], FigMoves.legExtension)
        add("seated leg curl", [.hamstrings], FigMoves.seatedLegCurl)
        add("lying leg curl", [.hamstrings], FigMoves.lyingLegCurl)
        add("calf raise", [.calves], FigMoves.calfRaise)
        add("hip thrust", [.glutes, .hamstrings], FigMoves.hipThrust(bench: true))
        add("glute bridge", [.glutes, .hamstrings], FigMoves.hipThrust(bench: false))
        add("deadlift", [.hamstrings, .glutes, .back], FigMoves.deadlift)
        add("trap bar deadlift", [.quads, .glutes, .back], FigMoves.trapBarDeadlift)
        add("romanian deadlift", [.hamstrings, .glutes], FigMoves.romanianDeadlift())
        add("dumbbell romanian deadlift", [.hamstrings, .glutes], FigMoves.romanianDeadlift(.dumbbells))
        add("single-leg romanian deadlift", [.hamstrings, .glutes], FigMoves.singleLegDeadlift())
        add("bodyweight single-leg deadlift", [.hamstrings, .glutes], FigMoves.singleLegDeadlift(.none))
        add("good morning", [.hamstrings, .glutes, .back], FigMoves.goodMorning)
        add("cable pull-through", [.glutes, .hamstrings], FigMoves.pullThrough)
        add("sumo deadlift", [.glutes, .quads, .back], FigMoves.sumoDeadlift)
        add("kettlebell swing", [.glutes, .hamstrings, .back], FigMoves.kettlebellSwing)
        add("thruster", [.quads, .glutes, .shoulders], FigMoves.thruster)
        add("side lunge", [.quads, .glutes], FigMoves.sideLunge)
        add("wall sit", [.quads, .glutes], FigMoves.wallSit)
        add("seated calf raise", [.calves], FigMoves.seatedCalfRaise)
        add("nordic curl", [.hamstrings], FigMoves.nordicCurl)
        add("back extension", [.back, .glutes, .hamstrings], FigMoves.backExtension)
        add("glute kickback", [.glutes], FigMoves.gluteKickback)
        add("cable kickback", [.glutes, .hamstrings], FigMoves.cableKickback)
        add("hip abduction", [.glutes], FigMoves.hipMachine(open: true))
        add("hip adduction", [.quads], FigMoves.hipMachine(open: false))

        // Pressing
        add("bench press", [.chest, .triceps, .shoulders], FigMoves.benchPress())
        add("dumbbell bench press", [.chest, .triceps, .shoulders], FigMoves.benchPress(.dumbbells))
        add("close-grip bench press", [.triceps, .chest], FigMoves.benchPress(.barbell, close: true))
        add("incline dumbbell press", [.chest, .shoulders], FigMoves.inclinePress())
        add("incline barbell press", [.chest, .shoulders], FigMoves.inclinePress(.barbell))
        add("incline machine press", [.chest, .shoulders], FigMoves.inclineMachinePress)
        add("machine chest press", [.chest, .triceps, .shoulders], FigMoves.machineChestPress)
        add("floor press", [.chest, .triceps], FigMoves.floorPress)
        add("dumbbell fly", [.chest], FigMoves.chestFly)
        add("cable fly", [.chest], FigMoves.cableFly())
        add("low-to-high cable fly", [.chest, .shoulders], FigMoves.cableFly(low: true))
        add("pec deck", [.chest], FigMoves.pecDeck())
        add("dumbbell pullover", [.back, .chest], FigMoves.pullover)
        add("push-up", [.chest, .triceps], FigMoves.pushUp())
        add("incline push-up", [.chest, .triceps], FigMoves.pushUp(.incline))
        add("decline push-up", [.chest, .shoulders, .triceps], FigMoves.pushUp(.decline))
        add("close-grip push-up", [.triceps, .chest], FigMoves.pushUp(.close))
        add("archer push-up", [.chest, .triceps], FigMoves.archerPushUp)
        add("pseudo-planche push-up", [.shoulders, .chest, .triceps], FigMoves.pushUp(.pseudo))
        add("pike push-up", [.shoulders, .triceps], FigMoves.pikePushUp)
        add("dip", [.triceps, .chest], FigMoves.dips())
        add("slow dip", [.triceps, .chest], FigMoves.dips(slow: true))
        add("assisted dip", [.triceps, .chest], FigMoves.dips(assisted: true))
        add("weighted dip", [.triceps, .chest], FigMoves.dips(weighted: true))
        add("machine dip", [.triceps, .chest], FigMoves.machineDip)
        add("bench dip", [.triceps, .chest], FigMoves.benchDips)
        add("overhead press", [.shoulders, .triceps], FigMoves.overheadPress())
        add("dumbbell shoulder press", [.shoulders, .triceps], FigMoves.overheadPress(.dumbbells))
        add("seated dumbbell press", [.shoulders, .triceps], FigMoves.overheadPress(.dumbbells, seated: true))
        add("seated barbell press", [.shoulders, .triceps], FigMoves.overheadPress(.barbell, seated: true))
        add("machine shoulder press", [.shoulders, .triceps], FigMoves.overheadPress(.none, seated: true, machine: true))
        add("arnold press", [.shoulders, .triceps], FigMoves.overheadPress(.dumbbells, seated: true, arnold: true))
        add("landmine press", [.shoulders, .chest, .triceps], FigMoves.landminePress)

        // Pulling
        add("pull-up", [.back, .biceps], FigMoves.pullUp())
        add("chin-up", [.back, .biceps], FigMoves.pullUp(.chinUp))
        add("slow pull-up", [.back, .biceps], FigMoves.pullUp(.slow))
        add("slow chin-up", [.back, .biceps], FigMoves.pullUp(.slowChin))
        add("assisted pull-up", [.back, .biceps], FigMoves.pullUp(.assisted))
        add("assisted chin-up", [.back, .biceps], FigMoves.pullUp(.assistedChin))
        add("weighted pull-up", [.back, .biceps], FigMoves.pullUp(.weighted))
        add("weighted chin-up", [.back, .biceps], FigMoves.pullUp(.weightedChin))
        add("scapular pull-up", [.back], FigMoves.pullUp(.scapular))
        add("dead hang", [.forearms, .back], FigMoves.pullUp(.hang))
        add("inverted row", [.back, .biceps], FigMoves.invertedRow)
        add("lat pulldown", [.back, .biceps], FigMoves.latPulldown())
        add("underhand lat pulldown", [.back, .biceps], FigMoves.latPulldown(under: true))
        add("single-arm lat pulldown", [.back, .biceps], FigMoves.latPulldown(oneArm: true))
        add("barbell row", [.back, .biceps], FigMoves.bentRow())
        add("bent-over dumbbell row", [.back, .biceps], FigMoves.bentRow(.dumbbells))
        add("one-arm dumbbell row", [.back, .biceps], FigMoves.dumbbellRow)
        add("seated cable row", [.back, .biceps], FigMoves.seatedRow)
        add("machine row", [.back, .biceps], FigMoves.machineRow)
        add("chest-supported row", [.back, .biceps], FigMoves.chestSupportedRow)
        add("t-bar row", [.back, .biceps], FigMoves.tBarRow)
        add("rear delt fly", [.shoulders, .back], FigMoves.rearDeltFly)
        add("reverse pec deck", [.shoulders, .back], FigMoves.pecDeck(reverse: true))
        add("prone y raise", [.shoulders, .back], FigMoves.raiseY)
        add("face pull", [.shoulders, .back], FigMoves.facePull)
        add("band pull-apart", [.shoulders, .back], FigMoves.pullApart)
        add("upright row", [.shoulders, .back], FigMoves.uprightRow)
        add("straight-arm pulldown", [.back], FigMoves.straightArmPulldown)
        add("dumbbell shrug", [.back, .forearms], FigMoves.shrug())
        add("barbell shrug", [.back, .forearms], FigMoves.shrug(.barbell))

        // Shoulders and arms
        add("lateral raise", [.shoulders], FigMoves.lateralRaise())
        add("cable lateral raise", [.shoulders], FigMoves.lateralRaise(cable: true))
        add("lean-away lateral raise", [.shoulders], FigMoves.leanAwayRaise)
        add("machine lateral raise", [.shoulders], FigMoves.machineLateralRaise)
        add("front raise", [.shoulders], FigMoves.frontRaise)
        add("dumbbell curl", [.biceps], FigMoves.curl())
        add("hammer curl", [.biceps, .forearms], FigMoves.curl(.dumbbells, hammer: true))
        add("barbell curl", [.biceps], FigMoves.curl(.barbell))
        add("cable curl", [.biceps], FigMoves.cableCurl)
        add("preacher curl", [.biceps], FigMoves.preacherCurl())
        add("dumbbell preacher curl", [.biceps], FigMoves.preacherCurl(.dumbbells))
        add("spider curl", [.biceps], FigMoves.spiderCurl)
        add("incline dumbbell curl", [.biceps], FigMoves.inclineCurl)
        add("bayesian cable curl", [.biceps], FigMoves.bayesianCurl)
        add("backpack curl", [.biceps], FigMoves.backpackCurl)
        add("concentration curl", [.biceps], FigMoves.concentrationCurl)
        add("reverse curl", [.forearms, .biceps], FigMoves.reverseCurl)
        add("wrist curl", [.forearms], FigMoves.wristCurl)
        add("triceps pushdown", [.triceps], FigMoves.pushdown)
        add("overhead triceps extension", [.triceps], FigMoves.overheadExtension())
        add("single-arm overhead triceps extension", [.triceps], FigMoves.overheadExtension(oneArm: true))
        add("cable overhead triceps extension", [.triceps], FigMoves.overheadExtension(cable: true))
        add("skull crusher", [.triceps], FigMoves.skullCrusher)
        add("triceps kickback", [.triceps], FigMoves.kickback)

        // Core
        add("hanging knee raise", [.core], FigMoves.hangingRaise(.knees))
        add("hanging leg raise", [.core], FigMoves.hangingRaise(.legs))
        add("toes-to-bar", [.core], FigMoves.hangingRaise(.toes))
        add("captain's chair leg raise", [.core], FigMoves.captainsChair)
        add("l-sit", [.core, .quads, .triceps], FigMoves.lSit(.both))
        add("one-leg l-sit", [.core, .quads, .triceps], FigMoves.lSit(.one))
        add("tuck hold", [.core, .triceps], FigMoves.lSit(.tuck))
        add("lying leg raise", [.core], FigMoves.lyingLegRaise)
        add("reverse crunch", [.core], FigMoves.reverseCrunch)
        add("crunch", [.core], FigMoves.crunch)
        add("decline sit-up", [.core], FigMoves.declineSitUp)
        add("cable crunch", [.core], FigMoves.cableCrunch)
        add("ab wheel rollout", [.core], FigMoves.abWheel)
        add("dead bug", [.core], FigMoves.deadBug)
        add("hollow hold", [.core], FigMoves.hollowHold)
        add("dragon flag", [.core], FigMoves.dragonFlag)
        add("plank", [.core], FigMoves.frontPlank)
        add("side plank", [.core], FigMoves.sidePlank)
        add("plank shoulder taps", [.core, .shoulders], FigMoves.shoulderTaps)
        add("pallof press", [.core], FigMoves.pallofPress)
        add("side bend", [.core], FigMoves.sideBend)
        add("cable woodchop", [.core, .shoulders], FigMoves.woodchop)
        add("russian twist", [.core], FigMoves.russianTwist)
        add("bicycle crunch", [.core], FigMoves.bicycleCrunch)
        add("sit-up", [.core], FigMoves.sitUp)
        add("v-up", [.core], FigMoves.vUp)
        add("mountain climber", [.core, .shoulders, .quads], FigMoves.mountainClimber)
        add("bird dog", [.core, .glutes, .back], FigMoves.birdDog)
        add("superman", [.back, .glutes], FigMoves.superman)
        add("handstand push-up", [.shoulders, .triceps], FigMoves.handstandPushUp)
        add("knee push-up", [.chest, .triceps, .shoulders], FigMoves.kneePushUp)
        add("decline bench press", [.chest, .triceps, .shoulders], FigMoves.declineBench())
        add("decline dumbbell press", [.chest, .triceps, .shoulders], FigMoves.declineBench(.dumbbells))
        add("jump squat", [.quads, .glutes, .calves], FigMoves.jumpSquat)
        add("box jump", [.quads, .glutes, .calves], FigMoves.boxJump)
        add("burpee", [.quads, .chest, .core], FigMoves.burpee)
        add("jumping jack", [.calves, .shoulders], FigMoves.jumpingJack)
        add("jump rope", [.calves, .forearms], FigMoves.jumpRope)
        add("high knees", [.quads, .core], FigMoves.highKnees)
        add("bike", [.quads, .glutes, .calves], FigMoves.bike)
        add("rowing machine", [.back, .quads, .glutes], FigMoves.rower)

        // Handstands, carries, holds and cardio
        add("wall handstand", [.shoulders, .core, .triceps], FigMoves.handstand(wall: true))
        add("wall handstand shoulder taps", [.shoulders, .core, .triceps], FigMoves.handstand(wall: true, taps: true))
        add("handstand", [.shoulders, .core, .triceps], FigMoves.handstand(wall: false))
        add("handstand kick-up", [.shoulders, .core, .triceps], FigMoves.kickUp)
        add("pike hold", [.shoulders, .core, .triceps], FigMoves.pikeHold)
        add("farmer's carry", [.forearms, .core], FigMoves.gait(run: false, carry: .two))
        add("suitcase carry", [.core, .forearms], FigMoves.gait(run: false, carry: .one))
        add("trap bar hold", [.forearms, .back], FigMoves.trapBarHold)
        add("plate pinch hold", [.forearms], FigMoves.platePinch)
        add("standing hold", [.forearms], FigMoves.standingHold)
        add("walk", [.quads, .glutes, .hamstrings, .calves], FigMoves.gait(run: false))
        add("run", [.quads, .hamstrings, .glutes, .calves], FigMoves.gait(run: true))
        return out
    }()

    // MARK: Which one an exercise is

    /// The app's own exercises whose name leaves it open ("Barbell or cable row").
    private static let known: [String: String] = [
        "bench": "bench press", "ohp": "overhead press", "incdb": "incline dumbbell press", "pushdown": "triceps pushdown", "hang": "hanging leg raise",
        "pullup": "pull-up", "chin": "chin-up", "row": "barbell row", "facepull": "face pull", "curl": "dumbbell curl", "plank": "plank", "sideplank": "side plank",
        "squat": "barbell squat", "rdl": "romanian deadlift", "lunge": "dumbbell lunge", "abwheel": "ab wheel rollout", "crunch5": "ab wheel rollout", "dips": "dip",
        "dbohp": "dumbbell shoulder press", "seatedpress": "seated dumbbell press", "dbrow": "one-arm dumbbell row", "lateral": "lateral raise", "cablelat": "cable lateral raise",
        "carry": "farmer's carry", "ezcurl": "barbell curl", "cgpush": "close-grip push-up", "inclinecurl": "incline dumbbell curl", "ohext": "overhead triceps extension",
        "legraise5": "hanging leg raise",
    ]

    /// The animation for an exercise: from its name, or from its id when the name leaves it open. Nil when the library
    /// has nothing like it.
    static func id(exercise id: String, name: String) -> String? {
        let key = (id + "|" + name) as NSString
        if let hit = found.object(forKey: key) { return hit.length == 0 ? nil : hit as String }
        let out = look(id, name)
        found.setObject((out ?? "") as NSString, forKey: key)
        return out
    }

    /// Names already looked up ("" for one the library doesn't have): lists ask again every time they're drawn.
    private static let found = NSCache<NSString, NSString>()

    private static func look(_ id: String, _ name: String) -> String? {
        // "Bench press (or DB press)" is a bench press.
        let n = tidy(name)
        if let cut = n.range(of: " (or ") ?? n.range(of: " or "), let first = match(String(n[..<cut.lowerBound]) + " ") { return first }
        return known[id] ?? match(n)
    }

    static func id(named name: String) -> String? { id(exercise: "", name: name) }

    /// The same exercise the way it's set up: without weights, with a machine's help or with weight added.
    static func variant(_ id: String, weightless: Bool = false, helped: Bool = false, loaded: Bool = false) -> String {
        if weightless, let v = ["dumbbell lunge": "bodyweight lunge", "bulgarian split squat": "bodyweight split squat",
                                "single-leg romanian deadlift": "bodyweight single-leg deadlift"][id] { return v }
        guard helped || loaded, ["pull-up", "chin-up", "dip"].contains(id) else { return id }
        return (helped ? "assisted " : "weighted ") + id
    }

    /// Lowercase, plain dashes and quotes, a space at both ends.
    private static func tidy(_ s: String) -> String {
        var n = " " + s.lowercased() + " "
        for (a, b) in [("’", "'"), ("–", "-"), ("—", "-"), ("‑", "-"), ("\n", " "), ("  ", " ")] { n = n.replacingOccurrences(of: a, with: b) }
        return n
    }

    private static func match(_ n: String) -> String? {
        func has(_ words: String...) -> Bool { words.contains { n.contains($0) } }
        let words = Set(n.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
        let db = has("dumbbell") || !words.isDisjoint(with: ["db", "dbs"])
        let bar = has("barbell", "ez-bar", "ez bar", "smith") || !words.isDisjoint(with: ["bb", "ez"])
        let machine = has("machine", "hammer strength")
        let cable = has("cable", "rope")
        let oneArm = has("one-arm", "one arm", "single-arm", "single arm", "1-arm", "1 arm")
        let oneLeg = has("one-leg", "one leg", "single-leg", "single leg", "1-leg", "1 leg")
        let help = n.replacingOccurrences(of: "unassisted", with: "").contains("assisted") || has("gravitron")
        let added = has("weighted", "vest", "belt")
        let slow = has("negative", "eccentric")
        let pushUp = has("push-up", "push up", "pushup", "press-up", "press up")

        // Conditioning
        if has("burpee") { return "burpee" }
        if has("jumping jack", "star jump") { return "jumping jack" }
        if has("box jump", "depth jump") { return "box jump" }
        if has("jump rope", "jumping rope", "skip rope", "skipping", "rope skip", "double under", "single under") { return "jump rope" }
        if has("high knee") { return "high knees" }
        if has("mountain climb") { return "mountain climber" }
        if has("swing") && (has("kettlebell", "russian", "american") || words.contains("kb") || db) { return "kettlebell swing" }
        if has("thruster", "wall ball") { return "thruster" }
        if has("bicycle") { return has("crunch", "kick", "bicycles", "sit") ? "bicycle crunch" : "bike" }
        if !words.isDisjoint(with: ["bike", "biking", "airbike", "cycling", "cycle", "spin", "spinning", "peloton"]) { return "bike" }
        if !words.isDisjoint(with: ["rower", "erg", "ergometer"]) || has("rowing machine", "indoor row", "concept2", "concept 2") { return "rowing machine" }
        if words.contains("rowing") && !bar && !db && !cable && !has("bent", "seated", "chest", "landmine") { return "rowing machine" }

        // Skills on the hands
        if has("wall sit", "wall squat hold") { return "wall sit" }
        if has("handstand") && pushUp || words.contains("hspu") { return "handstand push-up" }
        if has("handstand") { return has("tap") ? "wall handstand shoulder taps" : has("kick") ? "handstand kick-up" : has("wall") ? "wall handstand" : "handstand" }
        if has("kick-up", "kick up") { return "handstand kick-up" }
        if has("pike hold") { return "pike hold" }
        if has("pike") { return "pike push-up" }
        if has("shoulder tap") { return "plank shoulder taps" }
        if has("l-sit", "l sit") && !has("pull", "chin") { return oneLeg ? "one-leg l-sit" : has("tuck") ? "tuck hold" : "l-sit" }
        if has("tuck hold") { return "tuck hold" }
        if has("dead hang", "bar hang") { return "dead hang" }
        if has("scap") && !pushUp { return "scapular pull-up" }

        // Named after a joint or a direction, so before the rules that go by the equipment
        if has("shrug") { return bar || has("trap bar", "trap-bar", "hex") ? "barbell shrug" : "dumbbell shrug" }
        if has("lat prayer") || (has("straight-arm", "straight arm", "stiff-arm", "stiff arm") && has("pull", "push")) { return "straight-arm pulldown" }
        if has("superman", "reverse hyper") { return "superman" }
        if has("back extension", "hyperextension", "hyper extension") || (has("roman chair") && !has("sit", "raise", "crunch")) { return "back extension" }
        if has("bird dog", "bird-dog", "birddog") { return "bird dog" }
        if has("kickback", "kick back", "kick-back", "donkey kick") {
            if has("tricep") || db || !has("glute", "donkey", "leg", "hip", "cable") { return "triceps kickback" }
            return cable || machine ? "cable kickback" : "glute kickback"
        }
        if has("front raise") { return "front raise" }
        if has("nordic", "glute-ham", "glute ham", "ghd raise") || words.contains("ghr") { return "nordic curl" }
        if has("abduct", "outer thigh") { return "hip abduction" }
        if has("adduct", "inner thigh") { return "hip adduction" }
        // Legs
        if has("pistol") { return has("box", "bench", "chair") ? "box pistol squat" : help ? "assisted pistol squat" : "pistol squat" }
        if has("bulgarian", "split squat") { return "bulgarian split squat" }
        if has("step-up", "step up", "stepup") { return "step-up" }
        if has("side lunge", "lateral lunge", "side-lunge", "cossack") { return "side lunge" }
        if has("lunge") { return has("bodyweight", "body weight", "jump") ? "bodyweight lunge" : "dumbbell lunge" }
        if has("leg press") { return "leg press" }
        if has("hack squat") { return "hack squat" }
        if has("goblet") { return "goblet squat" }
        if has("tuck jump") || (has("squat") && has("jump")) { return "jump squat" }
        if has("squat") {
            if has("bodyweight", "body weight", "air squat", "sissy") { return "bodyweight squat" }
            return has("front") ? "front squat" : db || has("kettlebell") ? "goblet squat" : "barbell squat"
        }
        if has("leg curl", "hamstring curl") { return has("seated") && !has("lying") ? "seated leg curl" : "lying leg curl" }
        if has("leg extension", "leg ext", "knee extension", "quad extension") { return "leg extension" }
        if has("calf", "calves") { return has("seated") ? "seated calf raise" : "calf raise" }
        if has("hip thrust") { return "hip thrust" }
        if has("bridge") { return "glute bridge" }
        if has("good morning") { return "good morning" }
        if has("pull-through", "pull through") { return "cable pull-through" }
        if has("romanian", "rdl", "stiff", "straight-leg", "straight leg", "sldl") || (oneLeg && has("deadlift")) {
            return oneLeg ? "single-leg romanian deadlift" : db ? "dumbbell romanian deadlift" : "romanian deadlift"
        }
        if has("trap bar", "trap-bar", "hex bar") { return has("hold", "carry", "walk") ? "trap bar hold" : "trap bar deadlift" }
        if has("sumo") && has("deadlift") { return "sumo deadlift" }
        if has("deadlift", "rack pull") { return db ? "dumbbell romanian deadlift" : "deadlift" }

        // Pressing
        if pushUp {
            if has("incline") { return "incline push-up" }
            if has("decline", "feet on", "feet elevated") { return "decline push-up" }
            if has("diamond", "close", "narrow", "triangle") { return "close-grip push-up" }
            if has("archer") { return "archer push-up" }
            if has("planche") { return "pseudo-planche push-up" }
            return has("knee", "modified") ? "knee push-up" : "push-up"
        }
        if words.contains("dip") || words.contains("dips") {
            if has("bench dip", "chair dip") { return "bench dip" }
            if machine && !help { return "machine dip" }
            return help ? "assisted dip" : added ? "weighted dip" : slow ? "slow dip" : "dip"
        }
        if has("skull", "lying tricep", "french press") { return "skull crusher" }
        if has("floor press") { return "floor press" }
        if has("pullover", "pull-over") { return "dumbbell pullover" }
        if has("landmine") { return has("row") ? "t-bar row" : "landmine press" }
        let reversed = has("reverse", "rear")
        if has("fly", "flies", "crossover", "cross-over", "pec deck", "pec-deck", "pec dec") {
            if reversed { return machine || has("pec") ? "reverse pec deck" : "rear delt fly" }
            if has("low-to-high", "low to high") { return "low-to-high cable fly" }
            if cable || has("cross") { return "cable fly" }
            return machine || has("pec") ? "pec deck" : "dumbbell fly"
        }
        if has("low-to-high", "low to high") { return "low-to-high cable fly" }
        let row = words.contains("row") || words.contains("rows")
        if has("incline") && has("press", "bench", "chest") && !row {
            return machine ? "incline machine press" : bar || (has("bench press") && !db) ? "incline barbell press" : "incline dumbbell press"
        }
        if has("decline") && has("press", "bench", "chest") && !row { return db ? "decline dumbbell press" : "decline bench press" }
        if has("close-grip", "close grip", "narrow") && has("bench", "press") { return "close-grip bench press" }
        if has("chest press") { return db ? "dumbbell bench press" : bar ? "bench press" : "machine chest press" }
        if has("bench press") || (words.contains("bench") && (words.count < 3 || has("press")) && !row) { return db ? "dumbbell bench press" : "bench press" }

        // Pulling
        if has("pulldown", "pull-down", "pull down") {
            return oneArm ? "single-arm lat pulldown" : has("underhand", "reverse", "supinated") ? "underhand lat pulldown" : "lat pulldown"
        }
        let chin = has("chin-up", "chinup", "chin up", "chins")
        if has("australian") || has("inverted", "table row", "bodyweight row", "ring row") { return "inverted row" }
        if chin || has("pull-up", "pullup", "pull up") {
            let under = chin && !has("pull")
            if help { return under ? "assisted chin-up" : "assisted pull-up" }
            if added { return under ? "weighted chin-up" : "weighted pull-up" }
            if slow { return under ? "slow chin-up" : "slow pull-up" }
            return under ? "chin-up" : "pull-up"
        }
        if has("upright row") { return "upright row" }
        if has("face pull", "facepull", "face-pull") { return "face pull" }
        if has("rear delt") { return machine ? "reverse pec deck" : "rear delt fly" }
        if has("pull-apart", "pull apart") { return "band pull-apart" }
        if has("y-t", "y t raise", "y raise", "y-raise", "ytw") { return "prone y raise" }
        if row {
            if has("chest-supported", "chest supported", "incline", "seal row") { return "chest-supported row" }
            if has("t-bar", "t bar", "tbar") { return "t-bar row" }
            if machine { return "machine row" }
            if cable || has("seated") { return "seated cable row" }
            if oneArm || has("single", "meadows", "kroc") || (db && !has("bent")) { return "one-arm dumbbell row" }
            return db ? "bent-over dumbbell row" : "barbell row"
        }

        // Shoulders
        if has("lateral", "lat raise", "side raise") && !has("walk", "shuffle", "hop", "jump", "step") {
            return has("lean") ? "lean-away lateral raise" : cable ? "cable lateral raise" : machine ? "machine lateral raise" : "lateral raise"
        }
        if has("arnold") { return "arnold press" }
        if has("shoulder press", "overhead press", "military", "strict press", "seated press") || words.contains("ohp") || (has("seated") && has("press")) {
            if machine { return "machine shoulder press" }
            if has("seated") { return bar ? "seated barbell press" : "seated dumbbell press" }
            return db || (has("shoulder press") && !bar) ? "dumbbell shoulder press" : "overhead press"
        }

        // Arms
        if has("curl") {
            if has("preacher") { return db ? "dumbbell preacher curl" : "preacher curl" }
            if has("spider") { return "spider curl" }
            if has("incline") { return "incline dumbbell curl" }
            if has("bayesian") { return "bayesian cable curl" }
            if has("backpack", "bag") { return "backpack curl" }
            if has("wrist") { return "wrist curl" }
            if has("reverse", "overhand", "pronated") { return "reverse curl" }
            if has("concentration") { return "concentration curl" }
            if cable { return "cable curl" }
            if has("hammer") { return "hammer curl" }
            return bar ? "barbell curl" : "dumbbell curl"
        }
        if has("pushdown", "push-down", "push down", "pressdown", "press-down") { return "triceps pushdown" }
        if has("tricep") || (has("overhead") && has("extension")) {
            if has("overhead") { return cable ? "cable overhead triceps extension" : oneArm ? "single-arm overhead triceps extension" : "overhead triceps extension" }
            return has("extension") && !cable && !machine ? "overhead triceps extension" : "triceps pushdown"
        }

        if has("push press", "push jerk") { return db ? "dumbbell shoulder press" : "overhead press" }

        // Core
        if has("russian twist") { return "russian twist" }
        if has("woodchop", "wood chop", "wood-chop") { return "cable woodchop" }
        if has("v-up", "v up", "jackknife", "jack knife") { return "v-up" }
        if has("side plank", "side-plank") { return "side plank" }
        if has("plank") { return "plank" }
        if has("dead bug", "deadbug") { return "dead bug" }
        if has("hollow") { return "hollow hold" }
        if has("ab wheel", "rollout", "roll-out", "ab roller") { return "ab wheel rollout" }
        if has("dragon flag") { return "dragon flag" }
        if has("pallof") { return "pallof press" }
        if has("side bend") { return "side bend" }
        if has("toes-to-bar", "toes to bar") { return "toes-to-bar" }
        if has("captain") { return "captain's chair leg raise" }
        if has("lying leg", "leg lift", "flutter kick") { return "lying leg raise" }
        if has("knee raise") { return "hanging knee raise" }
        if has("leg raise") { return "hanging leg raise" }
        if has("crunch", "sit-up", "situp", "sit up") {
            if cable || has("kneeling") { return "cable crunch" }
            if has("reverse") { return "reverse crunch" }
            return has("decline") ? "decline sit-up" : has("crunch") ? "crunch" : "sit-up"
        }

        // Carries, holds and cardio
        if has("suitcase") { return "suitcase carry" }
        if has("carry", "farmer") { return "farmer's carry" }
        if has("pinch") { return "plate pinch hold" }
        if words.contains("hold") || words.contains("holds") { return "standing hold" }
        if !words.isDisjoint(with: ["run", "running", "runs", "jog", "jogging", "sprint", "sprints", "treadmill"]) && !has("walk") { return "run" }
        if has("walk", "hike", "hiking", "stair", "elliptical") && !has("crab", "duck", "bear", "monster", "band", "lateral", "side", "wall", "hand") { return "walk" }
        return nil
    }
}
