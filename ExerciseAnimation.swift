import SwiftUI
import UIKit

// Little animated figures that show how each exercise moves. Everything is drawn in code from a few key poses,
// so the whole library is a few KB (no videos or GIFs). The figure faces right, seen from the side
// (or from the front for raises that move out to the sides).
//
// Coordinates: x 0…120, y −14…100, ground at y 92. Angles in degrees: 0 = pointing down, 90 = forward (+x), 180 = up.

// MARK: - Model

enum LimbSpec {
    /// Reach for a point; the hint (offset from the shoulder/hip) picks which way the elbow/knee bends.
    case ik(CGPoint, CGVector)
    /// Fixed segment angles (upper, lower).
    case fk(Double, Double)
}

enum Gear { case none, barbell, dumbbells, dumbbell, kettle, backBar, hipBar, wheel, handle, band }

struct Pose {
    var hip: CGPoint
    /// Torso angle: 0 upright, 90 lying with head toward +x, −90 head toward −x, 180 upside down.
    var lean: Double
    var na: LimbSpec
    var fa: LimbSpec
    var nl: LimbSpec
    var fl: LimbSpec
    var gear: Gear = .none
    /// How much of each forearm shows (1 = full length). Under 1 when it points toward the viewer, like the bottom
    /// arm of a side plank where only the fist shows under the elbow.
    var nearForearm: CGFloat = 1
    var farForearm: CGFloat = 1
}

struct FrontPose {
    /// Arms out to the sides: 0 = down, 90 = shoulder height.
    var abduct: Double
    /// Extra bend at the elbow (forearm angle relative to upper arm, toward up/in).
    var elbow: Double = 8
    /// Torso side bend.
    var side: Double = 0
    var gear: Gear = .dumbbells
    var oneArm = false
    /// How far the arms point toward the viewer (0 = out in the picture, 1 = straight at the viewer, so they look
    /// short). Lets a front view show hands held out in front, like the start of a band pull-apart or face pull.
    var forward: Double = 0
}

enum Prop {
    case bench(CGFloat, CGFloat, CGFloat)          // x0, x1, top y
    case incline(CGPoint, CGPoint)                 // angled pad
    case pad(CGPoint, CGPoint)                     // short pad (preacher, knee pad, back pad)
    case pullBar(CGPoint)
    case dipBar(CGPoint)
    case box(CGRect)
    case wall(CGFloat)
}

struct Move {
    var frames: [Pose] = []
    var front: [FrontPose] = []
    var props: [Prop] = []
    var cable: CGPoint? = nil
    var landmine: CGPoint? = nil
    /// Seconds for one full rep (or one full cycle).
    var seconds: Double = 2.6
    /// Loop through the frames in order (walking, alternating moves) instead of back and forth.
    var cycle = false
    /// Quick up, slow down (negatives).
    var slowDown = false
    /// The side-view poses are drawn as seen from the front, the body lying in the picture (the side plank). The 3D
    /// figure turns this back into a body lying on its side.
    var frontal = false
    /// How far the benches sit toward the far side of the body in 3D: a one-arm row's bench is under the kneeling
    /// leg and supporting hand, with the standing leg beside it instead of through it.
    var benchSide: CGFloat = 0
}

// MARK: - Library

enum ExerciseMoves {
    static let G: CGFloat = 92

    // Small builders
    static func ik(_ x: CGFloat, _ y: CGFloat, _ hx: CGFloat, _ hy: CGFloat) -> LimbSpec {
        .ik(CGPoint(x: x, y: y), CGVector(dx: hx, dy: hy))
    }
    static func fk(_ a: Double, _ b: Double) -> LimbSpec { .fk(a, b) }

    /// The far arm/leg: same as the near one, nudged back for depth.
    static func far(_ l: LimbSpec) -> LimbSpec {
        switch l {
        case .ik(let p, let h): return .ik(CGPoint(x: p.x - 1.6, y: p.y - 1), h)
        case .fk: return l
        }
    }

    static func P(_ x: CGFloat, _ y: CGFloat, _ lean: Double, arm: LimbSpec, farArm: LimbSpec? = nil,
                  leg: LimbSpec, farLeg: LimbSpec? = nil, gear: Gear = .none) -> Pose {
        Pose(hip: CGPoint(x: x, y: y), lean: lean, na: arm, fa: farArm ?? far(arm), nl: leg, fl: farLeg ?? far(leg), gear: gear)
    }

    static let feet = ik(62, G, 10, 0)
    static let armsDown = fk(2, 4)

    /// Shoulder position for a pose (used to place hands relative to the body).
    static func shoulder(_ x: CGFloat, _ y: CGFloat, _ lean: Double) -> CGPoint {
        let r = lean * .pi / 180
        return CGPoint(x: x + 26 * sin(r), y: y - 26 * cos(r))
    }

    /// A straight body from the feet to the shoulder (push-ups, planks): returns hip and lean.
    static func plank(shoulder s: CGPoint, feet f: CGPoint) -> (CGFloat, CGFloat, Double) {
        let dx = f.x - s.x, dy = f.y - s.y
        let d = max(1, hypot(dx, dy))
        let hx = s.x + dx / d * 26, hy = s.y + dy / d * 26
        let lean = atan2(s.x - hx, -(s.y - hy)) * 180 / .pi
        return (hx, hy, lean)
    }

    static func stand(_ arm: LimbSpec, gear: Gear = .none, lean: Double = 0, hipY: CGFloat = 54) -> Pose {
        P(60, hipY, lean, arm: arm, leg: feet, gear: gear)
    }

    // MARK: Hinges

    static func hinge(deep: Bool, gear: Gear = .barbell, singleLeg: Bool = false) -> Move {
        // Standing tall, the bar rests against the front of the thighs (not inside them).
        let top = P(60, 54, 0, arm: ik(67, 54, -4, 12), leg: feet, gear: gear)
        // A deadlift starts with the hips low and back, shins upright and the bar against them over the middle of the
        // foot (the knees then clear the bar's way up instead of the bar going through them).
        let hx: CGFloat = deep ? 44 : 51, hy: CGFloat = deep ? 68 : 56
        let lean: Double = deep ? 66 : 72
        let s = shoulder(hx, hy, lean)
        let hand = deep ? ik(74, 83.5, -4, 12) : ik(s.x - 2, s.y + 26, -4, 12)
        var bottom = P(hx, hy, lean, arm: hand, leg: ik(62, G, 12, 0), gear: gear)
        if singleLeg {
            bottom.fl = ik(hx - 36, hy + 2, 0, 8)
        }
        return Move(frames: [top, bottom], seconds: 3)
    }

    static let goodMorning: Move = {
        let top = P(60, 54, 0, arm: onBackBar(60, 54, 0), leg: feet, gear: .backBar)
        let bottom = P(53, 56, 75, arm: onBackBar(53, 56, 75), leg: ik(62, G, 10, 0), gear: .backBar)
        return Move(frames: [top, bottom], seconds: 3)
    }()

    static let pullThrough: Move = {
        let top = P(60, 54, 0, arm: ik(60, 58, 0, 12), leg: feet, gear: .handle)
        let s = shoulder(52, 57, 70)
        let bottom = P(52, 57, 70, arm: ik(s.x - 8, s.y + 25, 0, 12), leg: ik(64, G, 10, 0), gear: .handle)
        return Move(frames: [top, bottom], props: [], cable: CGPoint(x: 6, y: 88), seconds: 2.8)
    }()

    static func hipThrust(bench: Bool) -> Move {
        let shoulderY: CGFloat = bench ? 64 : 88
        let down = P(56, bench ? 86 : 90, bench ? -40 : -84, arm: ik(58, bench ? 80 : 86, 0, 8), leg: ik(80, G, 0, -12), gear: .hipBar)
        let up = P(63, shoulderY, -86, arm: ik(64, shoulderY - 6, 0, 8), leg: ik(80, G, 0, -12), gear: .hipBar)
        return Move(frames: [down, up], props: bench ? [.bench(10, 40, 66)] : [], seconds: 2.6)
    }

    static let calfRaise: Move = {
        // Up on the toes: the heels lift and the body rises, the balls of the feet stay on the floor.
        Move(frames: [stand(armsDown, gear: .dumbbells),
                      P(60, 51, 0, arm: armsDown, leg: ik(63, 90, 10, 0), gear: .dumbbells)], seconds: 1.8)
    }()

    // MARK: Squats and lunges

    enum SquatStyle { case backBar, goblet, bodyweight, frontArms }

    static func squat(_ style: SquatStyle, depth: CGFloat = 1) -> Move {
        let hy: CGFloat = 54 + 19 * depth, hx: CGFloat = 60 - 11 * depth
        let lean: Double = style == .goblet ? 22 * Double(depth) : 38 * Double(depth)
        func arms(_ x: CGFloat, _ y: CGFloat, _ l: Double) -> (LimbSpec, Gear) {
            let s = shoulder(x, y, l)
            switch style {
            // Hands on the bar resting on the upper back, elbows pointing down and back, so the bar is held, not
            // floating behind the body.
            case .backBar: return (onBackBar(x, y, l), .backBar)
            case .goblet: return (ik(s.x + 7, s.y + 9, -2, 12), .kettle)
            case .bodyweight, .frontArms: return (ik(s.x + 26, s.y + 2, 4, 6), .none)
            }
        }
        let (a1, g) = arms(60, 54, 6)
        let (a2, _) = arms(hx, hy, lean)
        let legs = ik(64, G, 14, -2)
        return Move(frames: [P(60, 54, 6, arm: a1, leg: legs, gear: g), P(hx, hy, lean, arm: a2, leg: legs, gear: g)], seconds: 2.8)
    }

    /// The near hand gripping a bar that rests across the upper back (back squats, good mornings): just behind
    /// and below the top of the shoulder, elbow down and back. Matches where the bar is drawn.
    static func onBackBar(_ x: CGFloat, _ y: CGFloat, _ lean: Double) -> LimbSpec {
        let s = shoulder(x, y, lean)
        let r = lean * .pi / 180
        // 1 down the torso and 6.5 back from the shoulder joint: close enough to look like a grip on the bar, far
        // enough that the elbow bends a natural ~150°.
        return ik(s.x - CGFloat(sin(r)) - 6.5 * CGFloat(cos(r)), s.y + CGFloat(cos(r)) - 6.5 * CGFloat(sin(r)), -6, 8)
    }

    static func pistol(box: Bool) -> Move {
        let top = P(60, 54, 4, arm: ik(84, 32, 4, 6), leg: ik(62, G, 12, 0), farLeg: ik(66, 84, 6, 0))
        let bottom = P(box ? 50 : 52, box ? 70 : 76, 30, arm: ik(86, 48, 4, 6), leg: ik(62, G, 14, -2), farLeg: ik(88, box ? 72 : 76, 0, -6))
        return Move(frames: [top, bottom], props: box ? [.box(CGRect(x: 30, y: 74, width: 22, height: 18))] : [], seconds: 3)
    }

    static func lunge(bulgarian: Bool, gear: Gear = .dumbbells) -> Move {
        let back = bulgarian ? ik(32, 68, 0, 12) : ik(42, 90, 0, 12)
        let top = P(58, bulgarian ? 55 : 56, 2, arm: armsDown, leg: ik(72, G, 12, 0), farLeg: back, gear: gear)
        let bottom = P(57, bulgarian ? 68 : 72, 6, arm: armsDown, leg: ik(72, G, 14, -2), farLeg: back, gear: gear)
        return Move(frames: [top, bottom], props: bulgarian ? [.bench(14, 34, 70)] : [], seconds: 2.6)
    }

    static let stepUp: Move = {
        let low = P(56, 58, 6, arm: armsDown, leg: ik(72, 74, 12, -2), farLeg: ik(54, G, 10, 0), gear: .dumbbells)
        let high = P(70, 36, 2, arm: armsDown, leg: ik(72, 74, 10, 0), farLeg: ik(70, 70, 10, 0), gear: .dumbbells)
        return Move(frames: [low, high], props: [.box(CGRect(x: 67, y: 74, width: 30, height: 18))], seconds: 2.6)
    }()

    static let legPress: Move = {
        let bent = P(40, 72, -60, arm: fk(30, 40), leg: ik(62, 52, 6, -14))
        let straight = P(40, 72, -60, arm: fk(30, 40), leg: ik(70, 46, 6, -14))
        return Move(frames: [bent, straight], props: [.box(CGRect(x: 22, y: 85, width: 34, height: 7)),
                                                      .incline(CGPoint(x: 14.2, y: 64.5), CGPoint(x: 42.2, y: 82.5)),
                                                      .pad(CGPoint(x: 66.3, y: 37), CGPoint(x: 78.3, y: 51))], seconds: 2.6)
    }()

    static func legCurl(seated: Bool) -> Move {
        if seated {
            let a = P(50, 66, -4, arm: fk(30, 60), leg: fk(90, 90))
            let b = P(50, 66, -4, arm: fk(30, 60), leg: fk(90, -5))
            return Move(frames: [a, b], props: [.bench(36, 66, 68), .pad(CGPoint(x: 40, y: 30), CGPoint(x: 40, y: 66))], seconds: 2.4)
        }
        // Face down, head toward +x: the shin curls up toward the glutes.
        let a = P(54, 66, 90, arm: ik(92, 76, 4, 10), leg: fk(-90, -90))
        let b = P(54, 66, 90, arm: ik(92, 76, 4, 10), leg: fk(-90, -178))
        return Move(frames: [a, b], props: [.bench(28, 100, 70)], seconds: 2.4)
    }

    static let legExtension: Move = {
        let a = P(50, 66, -4, arm: fk(30, 60), leg: fk(90, 4))
        let b = P(50, 66, -4, arm: fk(30, 60), leg: fk(90, 88))
        return Move(frames: [a, b], props: [.bench(36, 68, 68), .pad(CGPoint(x: 40, y: 30), CGPoint(x: 40, y: 66))], seconds: 2.4)
    }()

    // MARK: Presses

    /// Lying on a flat bench: the bench ends at the hips, knees bent about 90° with the feet flat on the floor.
    static let benchLegs = ik(83, G, 6, -14)
    static let flatBench = Prop.bench(22, 74, 68)

    static func benchPress(_ gear: Gear, closeGrip: Bool = false) -> Move {
        let legs = benchLegs
        let top = P(70, 64, -90, arm: ik(45, 38, 2, 14), leg: legs, gear: gear)
        let bottom = P(70, 64, -90, arm: ik(49, 56, closeGrip ? 6 : 2, 14), leg: legs, gear: gear)
        return Move(frames: [top, bottom], props: [flatBench], seconds: 2.6)
    }

    static func inclinePress(_ gear: Gear) -> Move {
        let legs = ik(88, G, 2, -12)
        let top = P(66, 68, -60, arm: ik(47, 29, 2, 14), leg: legs, gear: gear)
        let bottom = P(66, 68, -60, arm: ik(51, 47, 2, 14), leg: legs, gear: gear)
        return Move(frames: [top, bottom], props: [.incline(CGPoint(x: 67.5, y: 76.3), CGPoint(x: 31.5, y: 54.3))], seconds: 2.6)
    }

    static let floorPress: Move = {
        let legs = ik(88, G, 0, -12)
        let top = P(70, 86, -90, arm: ik(45, 60, 2, 12), leg: legs, gear: .dumbbells)
        let bottom = P(70, 86, -90, arm: ik(50, 78, 0, 12), leg: legs, gear: .dumbbells)
        return Move(frames: [top, bottom], seconds: 2.4)
    }()

    static let pullover: Move = {
        let legs = benchLegs
        let back = P(70, 64, -90, arm: ik(20, 62, 0, -6), leg: legs, gear: .kettle)
        let over = P(70, 64, -90, arm: ik(46, 38, 0, -6), leg: legs, gear: .kettle)
        return Move(frames: [back, over], props: [flatBench], seconds: 3)
    }()

    static let machineChestPress: Move = {
        let legs = ik(78, G, 6, -10)
        let a = P(52, 66, -6, arm: ik(66, 40, -8, 8), leg: legs, gear: .handle)
        let b = P(52, 66, -6, arm: ik(76, 40, -8, 8), leg: legs, gear: .handle)
        return Move(frames: [a, b], props: [.bench(36, 56, 68), .pad(CGPoint(x: 44, y: 28), CGPoint(x: 46, y: 66))], seconds: 2.4)
    }()

    static func overheadPress(_ gear: Gear, seated: Bool) -> Move {
        if seated {
            let legs = ik(80, G, 2, -12)
            let low = P(56, 66, -2, arm: ik(62.5, 40, 6, 10), leg: legs, gear: gear)
            // In front of the face on the way up (the back pad leaves no room to lean back).
            let face = P(56, 66, -2, arm: ik(65, 26, 6, 10), leg: legs, gear: gear)
            let high = P(56, 66, -2, arm: ik(57, 14, 6, 6), leg: legs, gear: gear)
            return Move(frames: [low, face, high], props: [.bench(40, 66, 70.5), .pad(CGPoint(x: 46, y: 26), CGPoint(x: 48, y: 70.5))], seconds: 2.6)
        }
        // The bar goes round the face, not through it: lean back a little and press past the chin, then the head
        // comes through under the bar at the top.
        let low = stand(ik(66.5, 31, 6, 12), gear: gear, lean: -4)
        let face = stand(ik(69, 16, 6, 10), gear: gear, lean: -4)
        let high = stand(ik(61, 2, 4, 6), gear: gear)
        return Move(frames: [low, face, high], seconds: 2.6)
    }

    static let landmine: Move = {
        let low = stand(ik(66, 34, 4, 12), gear: .none, lean: 8)
        let high = stand(ik(86, 14, 4, 6), gear: .none, lean: 12)
        return Move(frames: [low, high], landmine: CGPoint(x: 18, y: G), seconds: 2.6)
    }()

    // MARK: Push-ups, planks, dips

    /// Body length from the feet to the shoulders when the body is one straight line.
    static let bodyLine: CGFloat = 26 + 39

    /// Where the shoulders are for a straight body pivoting on the feet, at a given shoulder height.
    static func straightBodyShoulder(feet f: CGPoint, y sy: CGFloat) -> CGPoint {
        let dy = f.y - sy
        return CGPoint(x: f.x + sqrt(max(0, bodyLine * bodyLine - dy * dy)), y: sy)
    }

    /// A straight leg from the hip toward the feet (planks and push-ups never bend the knees).
    static func straightLeg(hip: CGPoint, to f: CGPoint) -> LimbSpec {
        let a = FigureRenderer.angle(f.x - hip.x, f.y - hip.y)
        return fk(a, a)
    }

    /// The body stays one straight line from the feet; the shoulders travel forward as you lower, the hands stay put.
    static func pushUp(hands: CGPoint = CGPoint(x: 80, y: 91), feet f: CGPoint = CGPoint(x: 22, y: 91),
                       top: CGFloat = 63, bottom: CGFloat = 80, hint: CGVector = CGVector(dx: -10, dy: 6),
                       props: [Prop] = []) -> Move {
        func frame(_ sy: CGFloat) -> Pose {
            let (hx, hy, lean) = plank(shoulder: straightBodyShoulder(feet: f, y: sy), feet: f)
            return P(hx, hy, lean, arm: .ik(hands, hint), leg: straightLeg(hip: CGPoint(x: hx, y: hy), to: f))
        }
        return Move(frames: [frame(top), frame(bottom)], props: props, seconds: 2.2)
    }

    static let pikePushUp: Move = {
        let hands = ik(76, 91, -8, 6)
        let up = P(48, 54, 128, arm: hands, leg: ik(34, 91, 6, -4))
        // The head comes down to the floor between the hands, not through it.
        let down = P(50, 55, 142, arm: hands, leg: ik(34, 91, 6, -4))
        return Move(frames: [up, down], seconds: 2.4)
    }()

    static func plankHold(side: Bool = false, taps: Bool = false) -> Move {
        let f = CGPoint(x: 22, y: 91)
        if taps {
            let (hx, hy, lean) = plank(shoulder: straightBodyShoulder(feet: f, y: 63), feet: f)
            let base = P(hx, hy, lean, arm: ik(80, 91, -10, 6), leg: straightLeg(hip: CGPoint(x: hx, y: hy), to: f))
            var tap = base
            tap.na = ik(76, 66, -2, 10)
            var tap2 = base
            tap2.fa = ik(74, 65, -2, 10)
            return Move(frames: [base, tap, base, tap2], seconds: 2.4, cycle: true)
        }
        // Forearm plank: elbows on the floor under the shoulders, body one straight line from the feet.
        if side {
            // Seen from the front, lying on one side: the bottom upper arm goes straight down to the floor with the
            // forearm pointing at the viewer (only the fist shows), the body is one straight diagonal from the
            // stacked feet, and the top hand rests on the hip with the elbow bent up.
            let fist: CGFloat = 0.3
            let s = straightBodyShoulder(feet: f, y: 91 - FigureRenderer.upperArm - FigureRenderer.foreArm * fist)
            let (hx, hy, lean) = plank(shoulder: s, feet: f)
            var a = P(hx, hy, lean, arm: ik(hx + 5, hy - 4, 0, -12), farArm: fk(0, 0),
                      leg: straightLeg(hip: CGPoint(x: hx, y: hy), to: f))
            a.farForearm = fist
            var b = a
            b.hip.y -= 1.2
            return Move(frames: [a, b], seconds: 3.2, frontal: true)
        }
        // Elbow on the floor right under the shoulder, forearm flat.
        let s = straightBodyShoulder(feet: f, y: 75)
        let (hx, hy, lean) = plank(shoulder: s, feet: f)
        let a = P(hx, hy, lean, arm: ik(s.x + 13, 89, 0, 16), leg: straightLeg(hip: CGPoint(x: hx, y: hy), to: f))
        var b = a
        b.hip.y -= 1.2
        return Move(frames: [a, b], seconds: 3.2)
    }

    static func dips(slow: Bool = false) -> Move {
        // Parallel bars at hip height of the top position: arms straight at the top, then the shoulders drop toward
        // the hands; knees bent with the feet behind, off the floor the whole time.
        let bar = CGPoint(x: 62, y: 38)
        let hands = LimbSpec.ik(bar, CGVector(dx: -10, dy: 2))
        let top = P(58, 38, 4, arm: hands, leg: ik(46, 66, 10, 4))
        let bottom = P(56, 52, 12, arm: hands, leg: ik(44, 80, 10, 4))
        return Move(frames: [top, bottom], props: [.dipBar(bar)], seconds: slow ? 3.6 : 2.4, slowDown: slow)
    }

    static let benchDips: Move = {
        let hands = ik(44, 62, -10, 2)
        let up = P(50, 62, -8, arm: hands, leg: ik(72, G, 8, -6))
        let down = P(51, 76, -8, arm: hands, leg: ik(72, G, 8, -6))
        return Move(frames: [up, down], props: [.bench(20, 44, 62)], seconds: 2.4)
    }()

    // MARK: Pulls

    static func pullUp(slow: Bool = false, scap: Bool = false, hangOnly: Bool = false) -> Move {
        // Hands stay locked on the bar. From a straight-arm hang the body rises until the chest meets the bar and the
        // head is above it, elbows driving down in front of the ribs. Knees bend a little with the feet behind.
        let bar = CGPoint(x: 60, y: 1)
        let hands = LimbSpec.ik(bar, CGVector(dx: 3, dy: 12))
        // Knees bent with the feet behind, clearly off the floor (the bar is as high as the frame allows).
        let hang = P(60, 55, -2, arm: hands, leg: ik(50, 78, 8, 0))
        if hangOnly {
            var b = hang
            b.hip.y -= 1
            return Move(frames: [hang, b], props: [.pullBar(bar)], seconds: 3.2)
        }
        if scap {
            let up = P(60, 51, -4, arm: hands, leg: ik(50, 74, 8, 0))
            return Move(frames: [hang, up], props: [.pullBar(bar)], seconds: 2)
        }
        let mid = P(58.8, 41.9, -4, arm: hands, leg: ik(48.8, 65, 8, 0))
        let top = P(57.7, 28.4, -6, arm: hands, leg: ik(47.7, 51.5, 8, 0))
        return Move(frames: [hang, mid, top], props: [.pullBar(bar)], seconds: slow ? 4 : 2.6, slowDown: slow)
    }

    static func latPulldown(oneArm: Bool = false) -> Move {
        let legs = ik(78, G, 4, -10)
        let a = P(54, 68, -12, arm: ik(52, 16, 4, -6), farArm: oneArm ? fk(10, 20) : nil, leg: legs, gear: .handle)
        let b = P(54, 68, -12, arm: ik(55, 40, -4, 14), farArm: oneArm ? fk(10, 20) : nil, leg: legs, gear: .handle)
        return Move(frames: [a, b], props: [.bench(36, 66, 71.5), .pad(CGPoint(x: 62, y: 58), CGPoint(x: 72, y: 58))], cable: CGPoint(x: 54, y: -12), seconds: 2.6)
    }

    static let invertedRow: Move = {
        let edge = CGPoint(x: 76, y: 52)
        let heels = CGPoint(x: 14, y: 91)
        func frame(_ sy: CGFloat) -> Pose {
            let (hx, hy, lean) = plank(shoulder: straightBodyShoulder(feet: heels, y: sy), feet: heels)
            return P(hx, hy, lean, arm: .ik(edge, CGVector(dx: -6, dy: 8)), leg: straightLeg(hip: CGPoint(x: hx, y: hy), to: heels))
        }
        return Move(frames: [frame(78), frame(62)], props: [.bench(54, 100, 50)], seconds: 2.4)
    }()

    static func bentRow(_ gear: Gear = .barbell) -> Move {
        let hx: CGFloat = 52, hy: CGFloat = 58, lean = 62.0
        let s = shoulder(hx, hy, lean)
        let legs = ik(62, G, 10, 0)
        let a = P(hx, hy, lean, arm: ik(s.x, s.y + 26, -6, 8), leg: legs, gear: gear)
        let b = P(hx, hy, lean, arm: ik(s.x - 10, s.y + 13, -12, -2), leg: legs, gear: gear)
        return Move(frames: [a, b], seconds: 2.4)
    }

    static let dbRow: Move = {
        let hx: CGFloat = 48, hy: CGFloat = 56, lean = 80.0
        let s = shoulder(hx, hy, lean)
        let support = ik(s.x - 2, 75.5, -6, 6)
        let knee = ik(29, 76, 0, 8)
        let a = P(hx, hy, lean, arm: ik(s.x, s.y + 26, -6, 8), farArm: support, leg: ik(66, G, 8, 0), farLeg: knee, gear: .dumbbell)
        let b = P(hx, hy, lean, arm: ik(s.x - 12, s.y + 10, -12, -2), farArm: support, leg: ik(66, G, 8, 0), farLeg: knee, gear: .dumbbell)
        return Move(frames: [a, b], props: [.bench(24, 78, 78)], seconds: 2.4, benchSide: 4)
    }()

    static let seatedRow: Move = {
        let legs = ik(88, 84, 2, -10)
        let a = P(52, 76, 10, arm: ik(82, 62, -6, 8), leg: legs, gear: .handle)
        let b = P(52, 76, -10, arm: ik(64, 62, -14, 6), leg: legs, gear: .handle)
        return Move(frames: [a, b], props: [.bench(34, 64, 78), .pad(CGPoint(x: 94, y: 72), CGPoint(x: 94, y: 92))], cable: CGPoint(x: 112, y: 64), seconds: 2.4)
    }()

    /// Seen from the front: arms reach forward, then pull apart to the "goalpost" finish, elbows high and wide
    /// at shoulder height with the hands by the ears (a side view can't show the elbows flaring out).
    static let facePull: Move = {
        Move(front: [FrontPose(abduct: 86, elbow: 4, gear: .handle, forward: 0.9),
                     FrontPose(abduct: 88, elbow: 96, gear: .handle)], seconds: 2.4)
    }()

    /// Chest-supported row: chest down on an incline bench, arms hanging, then the elbows drive back.
    static let chestSupportedRow: Move = {
        let hx: CGFloat = 46, hy: CGFloat = 66, lean = 55.0
        let s = shoulder(hx, hy, lean)
        let legs = ik(34, G, 8, 0)
        let a = P(hx, hy, lean, arm: ik(s.x + 1, s.y + 26, -4, 8), leg: legs, gear: .dumbbells)
        let b = P(hx, hy, lean, arm: ik(s.x - 8, s.y + 12, -12, -2), leg: legs, gear: .dumbbells)
        return Move(frames: [a, b], props: [.incline(CGPoint(x: 51.3, y: 70.7), CGPoint(x: 72, y: 56))], seconds: 2.4)
    }()

    static let rearDelt: Move = {
        let a = P(52, 58, 70, arm: fk(2, 4), leg: ik(62, G, 10, 0), gear: .dumbbells)
        let b = P(52, 58, 70, arm: fk(-70, -72), leg: ik(62, G, 10, 0), gear: .dumbbells)
        return Move(frames: [a, b], seconds: 2.4)
    }()

    static let ytRaise: Move = {
        let a = P(52, 86, 90, arm: fk(96, 96), leg: fk(268, 268))
        let b = P(52, 86, 90, arm: fk(112, 112), leg: fk(268, 268))
        return Move(frames: [a, b], seconds: 2.2)
    }()

    // MARK: Arms

    enum CurlStyle { case standing, preacher, incline, spider, bayesian }

    static func curl(_ gear: Gear, style: CurlStyle = .standing, cable: Bool = false) -> Move {
        switch style {
        case .standing:
            // At the bottom the bar (or dumbbells) hang just in front of the thighs, not inside them.
            return Move(frames: [stand(fk(12, 14), gear: gear), stand(fk(8, 150), gear: gear)],
                        cable: cable ? CGPoint(x: 84, y: 88) : nil, seconds: 2.2)
        case .preacher:
            let a = P(52, 62, 10, arm: fk(42, 48), leg: ik(60, G, 10, 0), gear: gear)
            let b = P(52, 62, 10, arm: fk(42, 160), leg: ik(60, G, 10, 0), gear: gear)
            return Move(frames: [a, b], props: [.bench(38, 57, 66), .pad(CGPoint(x: 62, y: 40), CGPoint(x: 78, y: 58))], seconds: 2.4)
        case .incline:
            let legs = ik(84, G, 2, -12)
            let a = P(60, 68, -40, arm: fk(-14, -12), leg: legs, gear: gear)
            let b = P(60, 68, -40, arm: fk(-14, 128), leg: legs, gear: gear)
            return Move(frames: [a, b], props: [.incline(CGPoint(x: 59.5, y: 77.4), CGPoint(x: 31.5, y: 45.4))], seconds: 2.4)
        case .spider:
            let a = P(46, 66, 48, arm: fk(0, 2), leg: ik(30, G, 6, 0), gear: gear)
            let b = P(46, 66, 48, arm: fk(0, 148), leg: ik(30, G, 6, 0), gear: gear)
            return Move(frames: [a, b], props: [.incline(CGPoint(x: 48.3, y: 71.3), CGPoint(x: 73, y: 43.3))], seconds: 2.4)
        case .bayesian:
            return Move(frames: [stand(fk(-28, -24), gear: .handle, lean: 6), stand(fk(-28, 120), gear: .handle, lean: 6)],
                        cable: CGPoint(x: 6, y: 80), seconds: 2.4)
        }
    }

    static let pushdown: Move = {
        Move(frames: [stand(fk(6, 150), gear: .handle, lean: 8), stand(fk(4, 2), gear: .handle, lean: 8)],
             cable: CGPoint(x: 76, y: -12), seconds: 2.2)
    }()

    static func overheadExtension(cable: Bool, oneArm: Bool = false) -> Move {
        let farA: LimbSpec? = oneArm ? fk(2, 4) : nil
        let a = stand(fk(170, -22), gear: cable ? .handle : .kettle, lean: cable ? 18 : 0)
        // −185 is straight up the long way round, so the forearm swings down behind the head (the natural way).
        let b = stand(fk(170, -185), gear: cable ? .handle : .kettle, lean: cable ? 18 : 0)
        var fa = a, fb = b
        if let farA { fa.fa = farA; fb.fa = farA }
        return Move(frames: [fa, fb], cable: cable ? CGPoint(x: 10, y: 86) : nil, seconds: 2.4)
    }

    static let skullCrusher: Move = {
        let legs = benchLegs
        let a = P(70, 64, -90, arm: fk(188, 186), leg: legs, gear: .barbell)
        let b = P(70, 64, -90, arm: fk(192, 262), leg: legs, gear: .barbell)
        return Move(frames: [a, b], props: [flatBench], seconds: 2.4)
    }()

    // MARK: Core

    static func hanging(knees: Bool, toes: Bool = false, captain: Bool = false) -> Move {
        if captain {
            // Held up off the floor on the forearms (elbows bent 90° on the armrests), back against the pad, legs
            // hanging; the knees come up to hip height.
            let a = P(58, 40, 0, arm: fk(4, 90), leg: fk(4, 2))
            let b = P(58, 40, 0, arm: fk(4, 90), leg: fk(96, 6))
            // The back pad and its post, and an armrest on each side (a rail on two legs, like a dip station).
            return Move(frames: [a, b], props: [.pad(CGPoint(x: 51, y: 6), CGPoint(x: 51, y: 46)),
                                                .pad(CGPoint(x: 49, y: 46), CGPoint(x: 49, y: 92)),
                                                .dipBar(CGPoint(x: 65, y: 30.5))], seconds: 2.4)
        }
        // The bar as high as the frame allows, so straight legs hang clear of the floor.
        let bar = CGPoint(x: 60, y: -12)
        let hands = LimbSpec.ik(bar, CGVector(dx: 8, dy: 4))
        let a = P(60, 40.5, -2, arm: hands, leg: fk(4, 2))
        // Hips swing forward under the bar so the hands stay on it.
        let b = P(toes ? 68 : 60, toes ? 38.5 : 40.5, toes ? -18 : -6, arm: hands, leg: knees ? fk(100, 8) : (toes ? fk(150, 152) : fk(92, 92)))
        return Move(frames: [a, b], props: [.pullBar(bar)], seconds: 2.6)
    }

    static func lSit(tuck: Bool) -> Move {
        let bar = CGPoint(x: 62, y: 52)
        let a = P(58, 52, 0, arm: .ik(bar, CGVector(dx: -6, dy: 4)), leg: tuck ? fk(110, 4) : fk(90, 90))
        var b = a
        b.hip.y -= 0.8
        return Move(frames: [a, b], props: [.dipBar(bar)], seconds: 3)
    }

    static let lyingLegRaise: Move = {
        let a = P(64, 88, -90, arm: fk(88, 88), leg: fk(84, 84))
        let b = P(64, 88, -90, arm: fk(88, 88), leg: fk(176, 176))
        return Move(frames: [a, b], seconds: 2.6)
    }()

    static let reverseCrunch: Move = {
        let a = P(64, 88, -90, arm: fk(88, 88), leg: fk(150, 88))
        let b = P(62, 84, -96, arm: fk(88, 88), leg: fk(205, 120))
        return Move(frames: [a, b], seconds: 2.2)
    }()

    static let deadBug: Move = {
        let base = P(64, 88, -90, arm: fk(180, 180), leg: fk(180, 90))
        var a = base
        a.na = fk(258, 258)
        a.fl = fk(98, 98)
        var b = base
        b.fa = fk(258, 258)
        b.nl = fk(98, 98)
        return Move(frames: [base, a, base, b], seconds: 4, cycle: true)
    }()

    static let hollowHold: Move = {
        let a = P(62, 87, -82, arm: fk(250, 250), leg: fk(100, 100))
        var b = a
        b.hip.y -= 0.8
        return Move(frames: [a, b], seconds: 3)
    }()

    static let crunch: Move = {
        let legs = ik(84, 92, 0, -14)
        // Hands behind the head: elbows up and out, forearms folding back to the head.
        let a = P(62, 88, -90, arm: fk(250, 29), leg: legs)
        let b = P(62, 88, -52, arm: fk(250, 29), leg: legs)
        return Move(frames: [a, b], seconds: 2.2)
    }()

    static let cableCrunch: Move = {
        let legs = ik(38, G, 0, 24)
        let a = P(60, 66, 14, arm: fk(170, 330), leg: legs, gear: .handle)
        let b = P(60, 66, 78, arm: fk(115, 245), leg: legs, gear: .handle)
        return Move(frames: [a, b], cable: CGPoint(x: 80, y: -12), seconds: 2.4)
    }()

    static let abWheel: Move = {
        // Kneeling: knees planted, hands on the wheel the whole way out and back.
        let legs = ik(21, 90, 0, 10)
        let a = P(40, 70, 58, arm: ik(63, 83, 4, 8), leg: legs, gear: .wheel)
        let b = P(52, 74.6, 82, arm: ik(101.5, 85, 4, 8), leg: legs, gear: .wheel)
        return Move(frames: [a, b], seconds: 3)
    }()

    /// Low-to-high cable fly: standing, cables from low behind; the arms sweep from by the hips up and forward to
    /// chest height with soft elbows.
    static let cableFly: Move = {
        let a = stand(fk(-14, -6), gear: .handle, lean: 6)
        let b = stand(fk(100, 110), gear: .handle, lean: 6)
        return Move(frames: [a, b], cable: CGPoint(x: 8, y: 86), seconds: 2.4)
    }()

    /// Decline sit-up: on a decline bench with the feet hooked at the high end; lie back head-low, then curl up.
    static let declineSitUp: Move = {
        let legs = ik(84, 58, 0, -12)
        let a = P(64, 70, -110, arm: fk(250, 29), leg: legs)
        let b = P(64, 70, -40, arm: fk(250, 29), leg: legs)
        return Move(frames: [a, b], props: [.incline(CGPoint(x: 36, y: 86), CGPoint(x: 80, y: 68)),
                                            .pad(CGPoint(x: 84, y: 61), CGPoint(x: 92, y: 61))], seconds: 2.4)
    }()

    static let pallof: Move = {
        Move(frames: [stand(ik(66, 40, -8, 8), gear: .handle), stand(ik(86, 40, -8, 8), gear: .handle)],
             cable: CGPoint(x: 4, y: 40), seconds: 2.4)
    }()

    // MARK: Carries and cardio

    static func gait(run: Bool, carry: Gear? = nil) -> Move {
        let lift: CGFloat = run ? 14 : 6
        let stride: CGFloat = run ? 14 : 10
        let lean: Double = run ? 12 : 2
        let hipY: CGFloat = run ? 56 : 55
        func arms(_ swing: Double) -> (LimbSpec, LimbSpec) {
            if let _ = carry { return (fk(swing * 0.15, swing * 0.15), fk(-swing * 0.15, -swing * 0.15)) }
            return run ? (fk(swing, swing + 95), fk(-swing, -swing + 95)) : (fk(swing, swing + 10), fk(-swing, -swing + 10))
        }
        let s: Double = run ? 40 : 22
        let (a1n, a1f) = arms(-s), (a2n, a2f) = arms(0), (a3n, a3f) = arms(s)
        let c1 = P(60, hipY, lean, arm: a1n, farArm: a1f, leg: ik(60 + stride, G, 10, 0), farLeg: ik(60 - stride, G, 10, 0), gear: carry ?? .none)
        let p1 = P(60, hipY - 1.5, lean, arm: a2n, farArm: a2f, leg: ik(61, G, 10, 0), farLeg: ik(54, G - lift, 10, 0), gear: carry ?? .none)
        let c2 = P(60, hipY, lean, arm: a3n, farArm: a3f, leg: ik(60 - stride, G, 10, 0), farLeg: ik(60 + stride, G, 10, 0), gear: carry ?? .none)
        let p2 = P(60, hipY - 1.5, lean, arm: a2n, farArm: a2f, leg: ik(54, G - lift, 10, 0), farLeg: ik(61, G, 10, 0), gear: carry ?? .none)
        return Move(frames: [c1, p1, c2, p2], seconds: run ? 0.9 : 1.4, cycle: true)
    }

    static let holdStill: Move = {
        Move(frames: [stand(armsDown, gear: .dumbbells), stand(armsDown, gear: .dumbbells, hipY: 53.4)], seconds: 3)
    }()

    // MARK: Handstands

    static func handstand(wall: Bool, taps: Bool = false) -> Move {
        let hands = ik(56, 91, 6, 0)
        let a = P(55, 39, 180, arm: hands, leg: ik(wall ? 52 : 55, 1, -4, 0))
        var b = a
        if taps {
            b.na = ik(51, 71, 6, 4)
        } else {
            b.hip.x += wall ? 0 : 1.2
            b.hip.y -= 0.6
        }
        return Move(frames: [a, b], props: wall ? [.wall(44)] : [], seconds: taps ? 1.6 : 3)
    }

    static let pikeHold: Move = {
        let a = P(70, 44, 166, arm: ik(78, 91, 6, 0), leg: ik(44, 66, 4, -8))
        var b = a
        b.hip.y -= 1
        return Move(frames: [a, b], props: [.box(CGRect(x: 28, y: 66, width: 22, height: 26))], seconds: 3)
    }()

    static let kickUp: Move = {
        // Hands stay planted; from a pike with the feet on the floor, one leg kicks and the hips stack over the hands.
        let pike = P(40, 56, 129, arm: ik(82, 91, 6, 0), leg: ik(23, 91, 4, -8), farLeg: ik(20, 60, 0, -8))
        let up = P(80, 40, 180, arm: ik(82, 91, 6, 0), leg: ik(78, 2, -4, 0))
        return Move(frames: [pike, up], seconds: 2.6)
    }()

    // MARK: Front view

    static func lateral(_ gear: Gear = .dumbbells, upright: Bool = false, oneArm: Bool = false) -> Move {
        if upright {
            return Move(front: [FrontPose(abduct: 14, elbow: 0, gear: .barbell), FrontPose(abduct: 82, elbow: 120, gear: .barbell)], seconds: 2.4)
        }
        return Move(front: [FrontPose(abduct: 8, gear: gear, oneArm: oneArm), FrontPose(abduct: 86, gear: gear, oneArm: oneArm)], seconds: 2.4)
    }

    static let pullApart: Move = {
        // Arms straight out in front at shoulder height (pointing at the viewer), then pulled apart wide.
        Move(front: [FrontPose(abduct: 90, elbow: 0, gear: .band, forward: 0.92),
                     FrontPose(abduct: 90, elbow: 0, gear: .band, forward: 0)], seconds: 2)
    }()

    static let sideBend: Move = {
        Move(front: [FrontPose(abduct: 4, elbow: 0, side: -4, gear: .dumbbell, oneArm: true),
                     FrontPose(abduct: 4, elbow: 0, side: 18, gear: .dumbbell, oneArm: true)], seconds: 2.4)
    }()

    // MARK: Matching exercises to moves

    static func move(for ex: Exercise) -> Move {
        // One made with AI (by request or automatically for a new exercise) comes first.
        if let m = AIMoves.shared.move(named: ex.name) { return m }
        if let m = byID(ex.id) { return m }
        if let m = builtIn(named: ex.name) { return m }
        switch ex.muscleGroups.first ?? .core {
        case .chest: return benchPress(.barbell)
        case .back: return bentRow()
        case .shoulders: return overheadPress(.dumbbells, seated: false)
        case .biceps: return curl(.dumbbells)
        case .triceps: return pushdown
        case .quads, .glutes: return squat(.bodyweight)
        case .hamstrings: return hinge(deep: false)
        case .core: return plankHold()
        default: return holdStill
        }
    }

    static func byID(_ id: String) -> Move? {
        switch id {
        case "bench": return benchPress(.barbell)
        case "ohp": return overheadPress(.barbell, seated: false)
        case "incdb": return inclinePress(.dumbbells)
        case "pushdown": return pushdown
        case "hang", "legraise5": return hanging(knees: false)
        case "pullup": return pullUp()
        case "chin": return pullUp()
        case "row": return bentRow()
        case "facepull": return facePull
        case "curl": return curl(.dumbbells)
        case "plank": return plankHold()
        case "sideplank": return plankHold(side: true)
        case "squat": return squat(.backBar)
        case "rdl": return hinge(deep: false)
        case "lunge": return lunge(bulgarian: false)
        case "abwheel", "crunch5": return abWheel
        case "dips": return dips()
        case "dbohp": return overheadPress(.dumbbells, seated: false)
        case "seatedpress": return overheadPress(.dumbbells, seated: true)
        case "dbrow": return dbRow
        case "lateral": return lateral()
        case "cablelat": return lateral(.handle, oneArm: true)
        case "carry": return gait(run: false, carry: .dumbbells)
        case "ezcurl": return curl(.barbell)
        case "cgpush": return pushUp(hint: CGVector(dx: -12, dy: 2))
        case "inclinecurl": return curl(.dumbbells, style: .incline)
        case "ohext": return overheadExtension(cable: false)
        default: return nil
        }
    }

    /// Picks a move from the exercise name (works for swaps, travel, calisthenics and your own exercises).
    static func move(named raw: String) -> Move? {
        AIMoves.shared.move(named: raw) ?? builtIn(named: raw)
    }

    /// True when the library has a move made for this exercise (not just the general one for its muscle group).
    static func hasOwnMove(_ ex: Exercise) -> Bool {
        byID(ex.id) != nil || builtIn(named: ex.name) != nil
    }

    /// The built-in library's match for a name, from keywords.
    static func builtIn(named raw: String) -> Move? {
        let n = raw.lowercased()
        func has(_ words: String...) -> Bool { words.contains { n.contains($0) } }
        let db = has("dumbbell", " db", "db ")

        // Handstands and calisthenics skills
        if has("handstand") { return handstand(wall: has("wall", "chest-to-wall"), taps: has("tap")) }
        if has("kick-up", "kick up") { return kickUp }
        if has("pike hold") { return pikeHold }
        if has("pike") { return pikePushUp }
        if has("shoulder tap") { return plankHold(taps: true) }
        if has("l-sit", "l sit") { return lSit(tuck: false) }
        if has("tuck hold") { return lSit(tuck: true) }
        if has("dead hang") { return pullUp(hangOnly: true) }
        if has("scapular") { return pullUp(scap: true) }

        // Legs
        if has("pistol") { return pistol(box: has("box")) }
        if has("bulgarian", "split squat") { return lunge(bulgarian: true) }
        if has("step-up", "step up") { return stepUp }
        if has("lunge") { return lunge(bulgarian: false, gear: has("bodyweight") ? .none : .dumbbells) }
        if has("leg press") { return legPress }
        if has("goblet") { return squat(.goblet) }
        if has("squat") { return squat(has("bodyweight", "air") ? .bodyweight : (has("goblet") ? .goblet : .backBar)) }
        if has("leg curl") { return legCurl(seated: has("seated")) }
        if has("leg extension") { return legExtension }
        if has("calf") { return calfRaise }
        if has("hip thrust") { return hipThrust(bench: true) }
        if has("glute bridge", "bridge") { return hipThrust(bench: false) }
        if has("good morning") { return goodMorning }
        if has("pull-through", "pull through") { return pullThrough }
        if has("single-leg", "single leg") && has("rdl", "romanian", "deadlift") { return hinge(deep: false, gear: .dumbbells, singleLeg: true) }
        if has("romanian", "rdl", "stiff") { return hinge(deep: false, gear: db ? .dumbbells : .barbell) }
        if has("deadlift") || (has("trap bar") && !has("hold")) { return hinge(deep: true) }

        // Pressing
        if has("push-up", "push up", "pushup") {
            if has("incline") { return pushUp(hands: CGPoint(x: 80, y: 70), top: 44, bottom: 62, props: [.bench(70, 100, 70)]) }
            if has("decline") { return pushUp(feet: CGPoint(x: 22, y: 70), top: 66, bottom: 82, props: [.box(CGRect(x: 10, y: 72, width: 22, height: 20))]) }
            if has("diamond", "close") { return pushUp(hint: CGVector(dx: -12, dy: 2)) }
            if has("pseudo", "planche") { return pushUp(hands: CGPoint(x: 72, y: 91), top: 65, bottom: 80) }
            return pushUp()
        }
        if has("bench dip", "chair dip") { return benchDips }
        if has("dip") { return dips(slow: has("negative")) }
        if has("skull") { return skullCrusher }
        if has("floor press") { return floorPress }
        if has("pullover") { return pullover }
        if has("landmine") { return landmine }
        if has("incline") && has("press", "bench", "fly") { return inclinePress(has("barbell") ? .barbell : (has("machine") ? .handle : .dumbbells)) }
        if has("close-grip bench", "close grip bench") { return benchPress(.barbell, closeGrip: true) }
        if has("chest press") { return machineChestPress }
        if has("cable fly", "crossover", "low-to-high", "low to high") && !has("reverse") { return cableFly }
        if has("bench press", "chest fly", "pec deck") && !has("reverse") {
            return benchPress(has("barbell") ? .barbell : (db || has("fly") ? .dumbbells : .barbell))
        }

        // Pulling
        if has("pulldown", "pull-down") { return latPulldown(oneArm: has("single", "one-arm", "one arm")) }
        if has("pull-up", "pullup", "pull up", "chin") { return pullUp(slow: has("negative")) }
        if has("inverted", "table row") { return invertedRow }
        if has("upright row") { return lateral(upright: true) }
        if has("face pull") { return facePull }
        if has("rear delt", "reverse pec", "reverse fly") { return rearDelt }
        if has("pull-apart", "pull apart") { return pullApart }
        if has("y-t", "y t raise") { return ytRaise }
        if has("row") {
            if has("chest-supported", "chest supported") { return chestSupportedRow }
            if has("seated", "cable", "machine") { return seatedRow }
            if has("one-arm", "single", "meadows") || (db && !has("chest")) { return dbRow }
            return bentRow(db ? .dumbbells : .barbell)
        }

        // Shoulders
        if has("lateral") { return lateral(has("cable", "machine") ? .handle : .dumbbells, oneArm: has("cable", "single")) }
        if has("arnold", "seated") && has("press") { return overheadPress(db || has("arnold") ? .dumbbells : .barbell, seated: true) }
        if has("machine shoulder") { return overheadPress(.handle, seated: true) }
        if has("shoulder press", "overhead press", "military", "ohp") { return overheadPress(db ? .dumbbells : .barbell, seated: false) }

        // Arms
        if has("curl") {
            if has("preacher") { return curl(has("dumbbell") ? .dumbbells : .barbell, style: .preacher) }
            if has("spider") { return curl(.dumbbells, style: .spider) }
            if has("incline") { return curl(.dumbbells, style: .incline) }
            if has("bayesian") { return curl(.handle, style: .bayesian) }
            if has("cable") { return curl(.handle, cable: true) }
            if has("ez", "barbell") { return curl(.barbell) }
            return curl(.dumbbells)
        }
        if has("pushdown", "push-down") { return pushdown }
        if has("overhead") && has("extension", "triceps") { return overheadExtension(cable: has("cable"), oneArm: has("single", "one-arm")) }
        if has("extension") && has("triceps") { return overheadExtension(cable: false) }

        // Core
        if has("side plank") { return plankHold(side: true) }
        if has("plank") { return plankHold() }
        if has("dead bug") { return deadBug }
        if has("hollow") { return hollowHold }
        if has("ab wheel", "rollout", "roll-out") { return abWheel }
        if has("cable crunch") { return cableCrunch }
        if has("reverse crunch") { return reverseCrunch }
        if has("decline") && has("sit-up", "situp", "crunch") { return declineSitUp }
        if has("crunch", "sit-up", "situp") { return crunch }
        if has("dragon flag") { return lyingLegRaise }
        if has("pallof") { return pallof }
        if has("side bend") { return sideBend }
        if has("toes-to-bar", "toes to bar") { return hanging(knees: false, toes: true) }
        if has("captain") { return hanging(knees: true, captain: true) }
        if has("lying leg raise") { return lyingLegRaise }
        if has("knee raise") { return hanging(knees: true) }
        if has("leg raise") { return hanging(knees: false) }

        // Carries, holds, cardio
        if has("suitcase") { return gait(run: false, carry: .dumbbell) }
        if has("carry") { return gait(run: false, carry: .dumbbells) }
        if has("hold", "pinch") { return holdStill }
        if has("run", "jog", "sprint") { return gait(run: true) }
        if has("walk", "hike", "bike", "cycle") { return gait(run: false) }
        return nil
    }
}

// MARK: - Drawing

enum FigureRenderer {
    static let upperArm: CGFloat = 14, foreArm: CGFloat = 13, thigh: CGFloat = 19.5, shin: CGFloat = 19.5
    static let torso: CGFloat = 26

    static func dir(_ deg: Double) -> CGVector {
        let r = deg * .pi / 180
        return CGVector(dx: sin(r), dy: cos(r))
    }

    static func add(_ p: CGPoint, _ v: CGVector, _ s: CGFloat) -> CGPoint { CGPoint(x: p.x + v.dx * s, y: p.y + v.dy * s) }

    /// Which joint a limb bends at, for natural movement.
    enum Joint { case elbow, knee }

    /// Angle of a vector in the figure's degrees (0 down, 90 forward, 180 up).
    static func angle(_ dx: CGFloat, _ dy: CGFloat) -> Double { atan2(Double(dx), Double(dy)) * 180 / .pi }

    /// Wraps an angle into −180…180.
    static func wrap(_ a: Double) -> Double {
        var x = a.truncatingRemainder(dividingBy: 360)
        if x > 180 { x -= 360 }
        if x <= -180 { x += 360 }
        return x
    }

    /// How far the joint is bent: the lower segment's angle minus the upper one's. Elbows fold the forearm
    /// forward and up (positive), knees fold the shin back (negative); neither bends the other way.
    static func bendAngle(root: CGPoint, joint: CGPoint, end: CGPoint) -> Double {
        wrap(angle(end.x - joint.x, end.y - joint.y) - angle(joint.x - root.x, joint.y - root.y))
    }

    /// The range a real elbow or knee can bend through (a few degrees of slack for straight limbs).
    static func allowed(_ j: Joint) -> ClosedRange<Double> { j == .elbow ? -8...165 : -165...8 }

    /// How far outside the natural range a bend is (0 = fine).
    static func violation(_ bend: Double, _ j: Joint) -> Double {
        let r = allowed(j)
        return bend < r.lowerBound ? r.lowerBound - bend : (bend > r.upperBound ? bend - r.upperBound : 0)
    }

    static func solve(_ spec: LimbSpec, root: CGPoint, l1: CGFloat, l2: CGFloat, joint: Joint? = nil) -> (CGPoint, CGPoint) {
        switch spec {
        case .fk(let a, let b):
            let j = add(root, dir(a), l1)
            return (j, add(j, dir(b), l2))
        case .ik(let target, let hint):
            var dx = target.x - root.x, dy = target.y - root.y
            var d = hypot(dx, dy)
            if d < 0.001 { dx = 0; dy = 1; d = 1 }
            let ux = dx / d, uy = dy / d
            let dist = min(max(d, abs(l1 - l2) + 0.01), (l1 + l2) * 0.999)
            let end = CGPoint(x: root.x + ux * dist, y: root.y + uy * dist)
            let cosA = min(1, max(-1, (l1 * l1 + dist * dist - l2 * l2) / (2 * l1 * dist)))
            let a = acos(cosA)
            let px = -uy, py = ux
            let j1 = CGPoint(x: root.x + l1 * (ux * cos(a) + px * sin(a)), y: root.y + l1 * (uy * cos(a) + py * sin(a)))
            let j2 = CGPoint(x: root.x + l1 * (ux * cos(a) - px * sin(a)), y: root.y + l1 * (uy * cos(a) - py * sin(a)))
            let h = CGPoint(x: root.x + hint.dx, y: root.y + hint.dy)
            let byHint = hypot(j1.x - h.x, j1.y - h.y) <= hypot(j2.x - h.x, j2.y - h.y) ? j1 : j2
            // Anatomy first: an elbow or knee only bends one way.
            guard let joint else { return (byHint, end) }
            let b1 = bendAngle(root: root, joint: j1, end: end), b2 = bendAngle(root: root, joint: j2, end: end)
            let v1 = violation(b1, joint), v2 = violation(b2, joint)
            if v1 == 0 && v2 == 0 {
                // A nearly straight limb, either way fine: bend it the natural way (an elbow flexes forward, a knee
                // folds back). Letting the hint choose here flicked the elbow from one side to the other mid-move.
                if joint == .elbow { return (b1 >= b2 ? j1 : j2, end) }
                return (b1 <= b2 ? j1 : j2, end)
            }
            return (v1 <= v2 ? j1 : j2, end)
        }
    }

    // Interpolation
    static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: Double) -> CGFloat { a + (b - a) * CGFloat(t) }
    static func lerp(_ a: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint { CGPoint(x: lerp(a.x, b.x, t), y: lerp(a.y, b.y, t)) }
    static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
    static func lerp(_ a: LimbSpec, _ b: LimbSpec, _ t: Double) -> LimbSpec {
        switch (a, b) {
        case (.ik(let p1, let h1), .ik(let p2, let h2)):
            return .ik(lerp(p1, p2, t), CGVector(dx: lerp(h1.dx, h2.dx, t), dy: lerp(h1.dy, h2.dy, t)))
        case (.fk(let a1, let b1), .fk(let a2, let b2)):
            return .fk(lerp(a1, a2, t), lerp(b1, b2, t))
        default:
            return t < 0.5 ? a : b
        }
    }
    static func lerp(_ a: Pose, _ b: Pose, _ t: Double) -> Pose {
        Pose(hip: lerp(a.hip, b.hip, t), lean: lerp(a.lean, b.lean, t), na: lerp(a.na, b.na, t), fa: lerp(a.fa, b.fa, t),
             nl: lerp(a.nl, b.nl, t), fl: lerp(a.fl, b.fl, t), gear: a.gear,
             nearForearm: lerp(a.nearForearm, b.nearForearm, t), farForearm: lerp(a.farForearm, b.farForearm, t))
    }
    static func lerp(_ a: FrontPose, _ b: FrontPose, _ t: Double) -> FrontPose {
        FrontPose(abduct: lerp(a.abduct, b.abduct, t), elbow: lerp(a.elbow, b.elbow, t), side: lerp(a.side, b.side, t), gear: a.gear,
                  oneArm: a.oneArm, forward: lerp(a.forward, b.forward, t))
    }

    /// Which two frames to blend at this moment, and how far between them.
    static func progress(count n: Int, move m: Move, time: Double) -> (Int, Int, Double) {
        guard n > 1 else { return (0, 0, 0) }
        let phase = time.truncatingRemainder(dividingBy: m.seconds) / m.seconds
        func ease(_ f: Double) -> Double { f * f * (3 - 2 * f) }
        if m.cycle {
            let x = phase * Double(n)
            let i = Int(x) % n
            return (i, (i + 1) % n, ease(x - floor(x)))
        }
        var p = m.slowDown ? (phase < 0.3 ? phase / 0.3 : 1 - (phase - 0.3) / 0.7) : (phase < 0.5 ? phase * 2 : 2 - phase * 2)
        p = min(1, max(0, (p - 0.08) / 0.84))           // short pause at each end
        let segs = n - 1
        let x = p * Double(segs)
        let i = min(Int(x), segs - 1)
        return (i, i + 1, ease(x - Double(i)))
    }

    // Colors
    // Soft tones that follow light and dark mode (ink on light backgrounds, near-white on dark), no heavy outlines.
    static let outline = Color.primary.opacity(0.10)
    // A white "clay mannequin" (shaded like 3D tubes) and charcoal equipment, as in the reference.
    static let nearBody = tone(light: 0xF1F2F5, dark: 0xECEEF2)
    static let torsoColor = tone(light: 0xE6E8EC, dark: 0xDEE1E6)
    static let farBody = tone(light: 0xC4C8CF, dark: 0x9AA0A9)
    static let propColor = tone(light: 0x3A3F47, dark: 0x6A707A)

    /// An opaque color with a light-mode and a dark-mode value.
    static func tone(light: UInt32, dark: UInt32) -> Color {
        func ui(_ h: UInt32) -> UIColor {
            UIColor(red: CGFloat((h >> 16) & 0xFF) / 255, green: CGFloat((h >> 8) & 0xFF) / 255, blue: CGFloat(h & 0xFF) / 255, alpha: 1)
        }
        let l = ui(light), d = ui(dark)
        return Color(UIColor { $0.userInterfaceStyle == .dark ? d : l })
    }

    static func limb(_ ctx: GraphicsContext, _ pts: [CGPoint], width: CGFloat, color: Color) {
        func path(_ dx: CGFloat, _ dy: CGFloat) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: pts[0].x + dx, y: pts[0].y + dy))
            for q in pts.dropFirst() { p.addLine(to: CGPoint(x: q.x + dx, y: q.y + dy)) }
            return p
        }
        let round = { (w: CGFloat) in StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round) }
        ctx.stroke(path(0.6, 1.0), with: .color(.black.opacity(0.10)), style: round(width + 0.6))   // contact shadow
        ctx.stroke(path(0, 0), with: .color(color), style: round(width))                             // body
        ctx.stroke(path(width * 0.2, width * 0.24), with: .color(.black.opacity(0.09)), style: round(width * 0.55))   // shade
        ctx.stroke(path(-width * 0.2, -width * 0.24), with: .color(.white.opacity(0.75)), style: round(width * 0.34))  // highlight
    }

    /// One body segment chain drawn the way a real limb looks: thick at the root, narrowing to the end, with rounded
    /// joints (a thigh tapering to the knee and the calf to the ankle, the upper arm to the elbow and wrist).
    static func taperedLimb(_ ctx: GraphicsContext, _ pts: [CGPoint], widths w: [CGFloat], color: Color) {
        guard pts.count >= 2, w.count == pts.count else { return }
        func pieces(_ dx: CGFloat, _ dy: CGFloat) -> [Path] {
            var out: [Path] = []
            for i in 0..<(pts.count - 1) {
                let a = pts[i], b = pts[i + 1]
                let vx = b.x - a.x, vy = b.y - a.y
                let len = max(0.001, hypot(vx, vy))
                let nx = -vy / len, ny = vx / len
                let ra = w[i] / 2, rb = w[i + 1] / 2
                var p = Path()
                p.move(to: CGPoint(x: a.x + nx * ra + dx, y: a.y + ny * ra + dy))
                p.addLine(to: CGPoint(x: b.x + nx * rb + dx, y: b.y + ny * rb + dy))
                p.addLine(to: CGPoint(x: b.x - nx * rb + dx, y: b.y - ny * rb + dy))
                p.addLine(to: CGPoint(x: a.x - nx * ra + dx, y: a.y - ny * ra + dy))
                p.closeSubpath()
                out.append(p)
            }
            for (i, q) in pts.enumerated() {
                let r = w[i] / 2
                out.append(Path(ellipseIn: CGRect(x: q.x - r + dx, y: q.y - r + dy, width: r * 2, height: r * 2)))
            }
            return out
        }
        // Contact shadow, then the body pieces (opaque, so overlaps at the joints don't show).
        for piece in pieces(0.6, 1.0) { ctx.fill(piece, with: .color(.black.opacity(0.05))) }
        for piece in pieces(0, 0) { ctx.fill(piece, with: .color(color)) }
        // Soft roundness: shade on one side, a highlight on the other, following the limb.
        let thin = w.min() ?? 4
        func offset(_ k: CGFloat) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: pts[0].x + thin * k * 0.8, y: pts[0].y + thin * k))
            for q in pts.dropFirst() { p.addLine(to: CGPoint(x: q.x + thin * k * 0.8, y: q.y + thin * k)) }
            return p
        }
        let round = { (lw: CGFloat) in StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round) }
        ctx.stroke(offset(0.22), with: .color(.black.opacity(0.08)), style: round(thin * 0.6))
        ctx.stroke(offset(-0.24), with: .color(.white.opacity(0.7)), style: round(thin * 0.32))
    }

    /// A fist at the end of the arm.
    static func fist(_ ctx: GraphicsContext, _ c: CGPoint, _ r: CGFloat, _ color: Color) {
        let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
        ctx.fill(Path(ellipseIn: rect.offsetBy(dx: 0.4, dy: 0.6)), with: .color(.black.opacity(0.08)))
        ctx.fill(Path(ellipseIn: rect), with: .color(color))
        ctx.stroke(Path(ellipseIn: rect), with: .color(outline), lineWidth: 0.5)
    }

    /// A foot from the ankle, at a right angle to the shin, toes pointing the way the knee points (that's where real
    /// toes point: forward in a squat, away from the head with feet planted on a bench press). A straight leg uses
    /// the way the body faces instead (forward standing, into the floor in a plank).
    static func foot(_ ctx: GraphicsContext, hip: CGPoint, knee: CGPoint, ankle: CGPoint, facing: CGVector,
                     width: CGFloat, color: Color) {
        let sx = ankle.x - knee.x, sy = ankle.y - knee.y
        let sl = max(0.001, hypot(sx, sy))
        let ux = sx / sl, uy = sy / sl
        // How far the knee sits off the hip-to-ankle line, and to which side.
        let lx = ankle.x - hip.x, ly = ankle.y - hip.y
        let ll = max(0.001, hypot(lx, ly))
        let t = ((knee.x - hip.x) * lx + (knee.y - hip.y) * ly) / (ll * ll)
        let kx = knee.x - (hip.x + lx * t), ky = knee.y - (hip.y + ly * t)
        let bent = hypot(kx, ky) > 1.5
        let hint = bent ? CGVector(dx: kx, dy: ky) : facing
        let along = hint.dx * ux + hint.dy * uy
        var tx = hint.dx - along * ux
        var ty = hint.dy - along * uy
        let tl = hypot(tx, ty)
        if tl < 0.2 { tx = -uy; ty = ux } else { tx /= tl; ty /= tl }
        var heel = CGPoint(x: ankle.x - tx * 1.4 + ux * 1.2, y: ankle.y - ty * 1.4 + uy * 1.2)
        var toe = CGPoint(x: ankle.x + tx * 5.6 + ux * 1.6, y: ankle.y + ty * 5.6 + uy * 1.6)
        // Standing (shin upright, ankle near the floor): the toes rest on the floor, so lifted heels tip the foot
        // down (calf raises, the back foot of a lunge) instead of the foot floating.
        if abs(uy) > 0.7 && ankle.y > 82 {
            let dy = min(1, max(-0.2, (91.2 - ankle.y) / 5.6))
            let dx = (tx >= 0 ? 1 : -1) * sqrt(max(0, 1 - dy * dy))
            toe = CGPoint(x: ankle.x + dx * 5.6, y: ankle.y + dy * 5.6)
            heel = CGPoint(x: ankle.x - dx * 1.4, y: min(ankle.y + 0.6, 91.2))
        }
        let round = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
        var p = Path()
        p.move(to: heel)
        p.addLine(to: toe)
        ctx.stroke(p.offsetBy(dx: 0.5, dy: 0.8), with: .color(.black.opacity(0.09)), style: round)
        ctx.stroke(p, with: .color(color), style: round)
    }

    /// Head on a neck: slightly taller than wide, tilted with the body, with an ear toward the back so it's clear
    /// which way the figure faces.
    static func headAndNeck(_ ctx: GraphicsContext, shoulder: CGPoint, up: CGVector, facing: CGVector, showEar: Bool = true) {
        line(ctx, add(shoulder, up, 1.5), add(shoulder, up, 6), 4.6, torsoColor)
        let center = add(add(shoulder, up, 11), facing, 0.6)
        let angle = atan2(up.dx, -up.dy)
        let head = Path(ellipseIn: CGRect(x: -5.8, y: -6.6, width: 11.6, height: 13.2))
            .applying(CGAffineTransform(rotationAngle: angle))
            .applying(CGAffineTransform(translationX: center.x, y: center.y))
        ctx.fill(head.offsetBy(dx: 0.5, dy: 0.8), with: .color(.black.opacity(0.08)))
        ctx.fill(head, with: .radialGradient(Gradient(colors: [.white, nearBody, farBody]),
                                             center: CGPoint(x: center.x - 2.2, y: center.y - 2.6),
                                             startRadius: 0, endRadius: 10))
        ctx.stroke(head, with: .color(outline), lineWidth: 0.8)
        if showEar {
            let ear = add(add(center, facing, -1.6), up, -0.4)
            ctx.fill(Path(ellipseIn: CGRect(x: ear.x - 1.3, y: ear.y - 1.6, width: 2.6, height: 3.2)),
                     with: .color(farBody.opacity(0.7)))
        }
    }

    static func disc(_ ctx: GraphicsContext, _ c: CGPoint, _ r: CGFloat, _ color: Color, hub: Bool = true) {
        let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
        ctx.fill(Path(ellipseIn: rect), with: .radialGradient(Gradient(colors: [color.opacity(0.75), color]),
                                                              center: CGPoint(x: c.x - r * 0.3, y: c.y - r * 0.3),
                                                              startRadius: 0, endRadius: r * 1.4))
        if hub {
            let h = r * 0.3
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - h, y: c.y - h, width: h * 2, height: h * 2)), with: .color(.white.opacity(0.55)))
        }
    }

    static func line(_ ctx: GraphicsContext, _ a: CGPoint, _ b: CGPoint, _ w: CGFloat, _ color: Color) {
        var p = Path()
        p.move(to: a)
        p.addLine(to: b)
        ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: w, lineCap: .round))
    }

    /// A cable machine: an upright, a weight stack, a foot, and an arm out to the pulley.
    static func drawCableTower(_ ctx: GraphicsContext, anchor: CGPoint) {
        let right = anchor.x > 60
        let post = right ? min(anchor.x + 5, 116) : max(anchor.x - 5, 4)
        let stackX = right ? post - 1 : post - 7
        let metal = propColor
        line(ctx, CGPoint(x: post - 10, y: 92), CGPoint(x: post + 10, y: 92), 3, metal)          // foot
        line(ctx, CGPoint(x: post, y: 92), CGPoint(x: post, y: -10), 3.4, metal)                 // upright
        line(ctx, CGPoint(x: post - 0.8, y: 90), CGPoint(x: post - 0.8, y: -8), 0.8, .white.opacity(0.22))
        if anchor.y < 30 { line(ctx, CGPoint(x: post, y: -10), CGPoint(x: anchor.x, y: -10), 2.6, metal) }
        for i in 0..<7 {                                                                            // weight stack
            let y = 52 + CGFloat(i) * 4.4
            ctx.fill(Path(roundedRect: CGRect(x: stackX, y: y, width: 8, height: 3.6), cornerRadius: 0.8),
                     with: .color(metal))
            ctx.fill(Path(CGRect(x: stackX, y: y, width: 8, height: 0.7)), with: .color(.white.opacity(0.18)))
        }
        line(ctx, CGPoint(x: stackX + 4, y: -8), CGPoint(x: stackX + 4, y: 52), 0.6, Color(white: 0.3).opacity(0.7))
    }

    static func drawProps(_ ctx: GraphicsContext, _ props: [Prop]) {
        for prop in props {
            switch prop {
            case .bench(let x0, let x1, let y):
                line(ctx, CGPoint(x: x0 + 4, y: y + 3), CGPoint(x: x0 + 4, y: 92), 2, propColor)
                line(ctx, CGPoint(x: x1 - 4, y: y + 3), CGPoint(x: x1 - 4, y: 92), 2, propColor)
                ctx.fill(Path(roundedRect: CGRect(x: x0, y: y, width: x1 - x0, height: 4.5), cornerRadius: 2), with: .color(propColor))
            case .incline(let a, let b):
                line(ctx, CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), CGPoint(x: (a.x + b.x) / 2, y: 92), 2, propColor)
                line(ctx, a, b, 4.5, propColor)
            case .pad(let a, let b):
                line(ctx, a, b, 4.5, propColor)
            case .pullBar(let p):
                line(ctx, CGPoint(x: p.x + 30, y: p.y), CGPoint(x: p.x + 30, y: 92), 2, propColor.opacity(0.6))
                line(ctx, CGPoint(x: p.x, y: p.y), CGPoint(x: p.x + 30, y: p.y), 2, propColor.opacity(0.6))
                disc(ctx, p, 2.6, Color(white: 0.6), hub: false)
            case .dipBar(let p):
                // Parallel bars run front to back, so from the side they show as a rail with a post at each end.
                line(ctx, CGPoint(x: p.x - 14, y: p.y), CGPoint(x: p.x - 14, y: 92), 2.2, propColor)
                line(ctx, CGPoint(x: p.x + 14, y: p.y), CGPoint(x: p.x + 14, y: 92), 2.2, propColor)
                line(ctx, CGPoint(x: p.x - 18, y: p.y), CGPoint(x: p.x + 18, y: p.y), 2.6, propColor)
            case .box(let r):
                ctx.fill(Path(roundedRect: r, cornerRadius: 2), with: .color(propColor.opacity(0.8)))
            case .wall(let x):
                line(ctx, CGPoint(x: x, y: -14), CGPoint(x: x, y: 92), 3, propColor)
            }
        }
    }

    // Muscles worked: colored bands on the body segments. In this rig the side to the right of a segment's
    // direction is its front (torso drawn shoulder → hip, limbs root → joint), so chest/biceps/quads go on +shift
    // and back/triceps/hamstrings/glutes on −shift.

    /// A band along part (t0…t1) of the segment a → b, moved sideways by `shift`.
    static func band(_ ctx: GraphicsContext, _ a: CGPoint, _ b: CGPoint, _ t0: CGFloat, _ t1: CGFloat,
                     shift: CGFloat, width: CGFloat, color: Color) {
        let dx = b.x - a.x, dy = b.y - a.y
        let len = max(0.001, hypot(dx, dy))
        let nx = dy / len, ny = -dx / len
        let p0 = CGPoint(x: a.x + dx * t0 + nx * shift, y: a.y + dy * t0 + ny * shift)
        let p1 = CGPoint(x: a.x + dx * t1 + nx * shift, y: a.y + dy * t1 + ny * shift)
        line(ctx, p0, p1, width * 2.1, color.opacity(0.22))   // glow
        line(ctx, p0, p1, width, color)
        line(ctx, CGPoint(x: p0.x - 0.4, y: p0.y - 0.5), CGPoint(x: p1.x - 0.4, y: p1.y - 0.5), width * 0.35,
             .white.opacity(0.28))                              // gloss
    }

    static func torsoMuscles(_ ctx: GraphicsContext, _ hl: MuscleHighlight, shoulder: CGPoint, hip: CGPoint) {
        if let c = hl.tint(.back) { band(ctx, shoulder, hip, 0.06, 0.66, shift: -2.6, width: 5, color: c) }
        if let c = hl.tint(.core) { band(ctx, shoulder, hip, 0.6, 0.94, shift: 2.4, width: 4.4, color: c) }
        // The chest runs a little further down so it still shows past the arm in presses and push-ups.
        if let c = hl.tint(.chest) { band(ctx, shoulder, hip, 0.05, 0.58, shift: 2.5, width: 5.4, color: c) }
    }

    static func legMuscles(_ ctx: GraphicsContext, _ hl: MuscleHighlight, hip: CGPoint, knee: CGPoint, far: Bool) {
        let w: CGFloat = far ? 3.2 : 3.8, s: CGFloat = far ? 1.4 : 1.7
        if let c = hl.tint(.quads, far: far) { band(ctx, hip, knee, 0.18, 0.86, shift: s, width: w, color: c) }
        if let c = hl.tint(.hamstrings, far: far) { band(ctx, hip, knee, 0.2, 0.86, shift: -s, width: w, color: c) }
        if let c = hl.tint(.glutes, far: far) {
            band(ctx, hip, knee, -0.04, 0.24, shift: far ? -1.6 : -2.0, width: far ? 4 : 4.8, color: c)
        }
    }

    /// `centered` for the front view, where the arm faces the viewer.
    static func armMuscles(_ ctx: GraphicsContext, _ hl: MuscleHighlight, shoulder: CGPoint, elbow: CGPoint, hand: CGPoint,
                           far: Bool, centered: Bool = false) {
        let w: CGFloat = far ? 2.6 : 3.1
        let s: CGFloat = centered ? 0 : (far ? 1.1 : 1.35)
        if let c = hl.tint(.biceps, far: far) { band(ctx, shoulder, elbow, 0.28, 0.88, shift: s, width: w, color: c) }
        if let c = hl.tint(.triceps, far: far) {
            band(ctx, shoulder, elbow, 0.22, 0.88, shift: -s, width: centered ? 2.2 : w, color: c)
        }
        if let c = hl.tint(.forearms, far: far) { band(ctx, elbow, hand, 0.12, 0.7, shift: 0, width: far ? 2.6 : 3.2, color: c) }
        if let c = hl.tint(.shoulders, far: far) {
            let d = CGPoint(x: shoulder.x + (elbow.x - shoulder.x) * 0.16, y: shoulder.y + (elbow.y - shoulder.y) * 0.16)
            let r: CGFloat = far ? 2.8 : 3.4
            ctx.fill(Path(ellipseIn: CGRect(x: d.x - r, y: d.y - r, width: r * 2, height: r * 2)), with: .color(c))
        }
    }

    static func draw(_ m: Move, time: Double, ctx raw: GraphicsContext, size: CGSize, accent: Color,
                     muscles hl: MuscleHighlight? = nil) {
        var ctx = raw
        let s = min(size.width / 120, size.height / 114)
        ctx.translateBy(x: (size.width - 120 * s) / 2, y: (size.height - 114 * s) / 2 + 14 * s)
        ctx.scaleBy(x: s, y: s)

        // Ground and shadow
        line(ctx, CGPoint(x: 14, y: 92.5), CGPoint(x: 106, y: 92.5), 0.8, Color.secondary.opacity(0.18))
        ctx.fill(Path(ellipseIn: CGRect(x: 30, y: 89.5, width: 60, height: 6)),
                 with: .radialGradient(Gradient(colors: [Color.primary.opacity(0.16), Color.primary.opacity(0)]),
                                       center: CGPoint(x: 60, y: 92.5), startRadius: 0, endRadius: 30))
        drawProps(ctx, m.props)

        if !m.front.isEmpty {
            let (i, j, t) = progress(count: m.front.count, move: m, time: time)
            drawFront(ctx, lerp(m.front[i], m.front[j], t), accent: accent, muscles: hl)
            return
        }
        guard !m.frames.isEmpty else { return }
        let (i, j, t) = progress(count: m.frames.count, move: m, time: time)
        let pose = lerp(m.frames[i], m.frames[j], t)

        let hip = pose.hip
        let r = pose.lean * .pi / 180
        let up = CGVector(dx: sin(r), dy: -cos(r))
        let shoulder = add(hip, up, torso)
        let head = add(shoulder, up, 10.5)
        let depth = CGVector(dx: -1.4, dy: -0.9)
        let fShoulder = add(shoulder, depth, 1), fHip = add(hip, depth, 1)

        let (fe, fh) = solve(pose.fa, root: fShoulder, l1: upperArm, l2: foreArm * pose.farForearm, joint: .elbow)
        let (fk_, ff) = solve(pose.fl, root: fHip, l1: thigh, l2: shin, joint: .knee)
        let (ne, nh) = solve(pose.na, root: shoulder, l1: upperArm, l2: foreArm * pose.nearForearm, joint: .elbow)
        let (nk, nf) = solve(pose.nl, root: hip, l1: thigh, l2: shin, joint: .knee)

        // Cables and landmine behind the body
        if let anchor = m.cable {
            drawCableTower(ctx, anchor: anchor)
            line(ctx, anchor, nh, 0.8, Color(white: 0.25).opacity(0.85))
            disc(ctx, anchor, 2.8, propColor)
        }
        if let pivot = m.landmine {
            let dx = nh.x - pivot.x, dy = nh.y - pivot.y
            let end = CGPoint(x: nh.x + dx * 0.12, y: nh.y + dy * 0.12)
            line(ctx, pivot, end, 2.2, Color(white: 0.55))
            disc(ctx, CGPoint(x: pivot.x + dx * 0.78, y: pivot.y + dy * 0.78), 6.5, accent)
        }

        // Which way the body faces: the toes and face point this way.
        let facing = CGVector(dx: cos(r), dy: sin(r))

        // Far side
        if pose.gear == .dumbbells { disc(ctx, fh, 3.8, accent.opacity(0.65)) }
        foot(ctx, hip: fHip, knee: fk_, ankle: ff, facing: facing, width: 3.2, color: farBody)
        taperedLimb(ctx, [fHip, fk_, ff], widths: [7.6, 5.6, 4.2], color: farBody)
        taperedLimb(ctx, [fShoulder, fe, fh], widths: [5.6, 4.4, 3.6], color: farBody)
        fist(ctx, fh, 2.2, farBody)
        if let hl {
            legMuscles(ctx, hl, hip: fHip, knee: fk_, far: true)
            armMuscles(ctx, hl, shoulder: fShoulder, elbow: fe, hand: fh, far: true)
        }

        // Torso: hips, a narrower waist, a fuller chest pushed slightly forward, then the shoulders; head on a neck.
        let waist = add(hip, up, torso * 0.38)
        let chest = add(add(hip, up, torso * 0.74), facing, 0.9)
        _ = head
        headAndNeck(ctx, shoulder: shoulder, up: up, facing: facing)
        taperedLimb(ctx, [hip, waist, chest, shoulder], widths: [10.4, 9.2, 12.6, 10.4], color: torsoColor)
        if let hl { torsoMuscles(ctx, hl, shoulder: shoulder, hip: hip) }

        // Gear held against the body
        switch pose.gear {
        // Across the upper back, just behind the neck at shoulder height: snug against the body.
        case .backBar: disc(ctx, add(add(shoulder, up, 0.5), CGVector(dx: -cos(r), dy: -sin(r)), 4.5), 8, accent)
        case .hipBar: disc(ctx, CGPoint(x: hip.x + 1, y: hip.y - 6), 8.5, accent)
        default: break
        }

        // Near side
        foot(ctx, hip: hip, knee: nk, ankle: nf, facing: facing, width: 3.6, color: nearBody)
        taperedLimb(ctx, [hip, nk, nf], widths: [8.6, 6.2, 4.6], color: nearBody)
        if let hl { legMuscles(ctx, hl, hip: hip, knee: nk, far: false) }
        taperedLimb(ctx, [shoulder, ne, nh], widths: [6.4, 5.0, 4.0], color: nearBody)
        if let hl { armMuscles(ctx, hl, shoulder: shoulder, elbow: ne, hand: nh, far: false) }
        fist(ctx, nh, 2.5, nearBody)

        switch pose.gear {
        case .barbell: disc(ctx, nh, 8.5, accent)
        case .dumbbells, .dumbbell: disc(ctx, nh, 4.2, accent)
        case .kettle: disc(ctx, CGPoint(x: nh.x, y: nh.y + 2), 5.2, accent)
        case .wheel:
            disc(ctx, CGPoint(x: nh.x, y: 86.5), 5.5, accent)
        case .handle:
            ctx.fill(Path(roundedRect: CGRect(x: nh.x - 3, y: nh.y - 1.4, width: 6, height: 2.8), cornerRadius: 1.2), with: .color(accent))
        default: break
        }
    }

    static func drawFront(_ ctx: GraphicsContext, _ p: FrontPose, accent: Color, muscles hl: MuscleHighlight? = nil) {
        let hipC = CGPoint(x: 60, y: 54)
        let r = p.side * .pi / 180
        let up = CGVector(dx: sin(r), dy: -cos(r))
        let side = CGVector(dx: cos(r), dy: sin(r))
        let top = add(hipC, up, torso)
        let head = add(top, up, 10.5)
        let ls = add(top, side, -8), rs = add(top, side, 8)
        let lh = add(hipC, side, -4.5), rh = add(hipC, side, 4.5)

        // Feet first (toes toward the viewer, turned out a little), then the legs over them.
        for (x, turn) in [(CGFloat(52.4), CGFloat(-1)), (CGFloat(67.6), CGFloat(1))] {
            let footRect = CGRect(x: x - 3.4 + turn * 0.6, y: 89.6, width: 6.8, height: 3.6)
            ctx.fill(Path(ellipseIn: footRect.offsetBy(dx: 0.4, dy: 0.6)), with: .color(.black.opacity(0.08)))
            ctx.fill(Path(ellipseIn: footRect), with: .color(nearBody))
        }
        taperedLimb(ctx, [lh, CGPoint(x: 54, y: 73), CGPoint(x: 53, y: 90)], widths: [8.6, 6.2, 4.6], color: nearBody)
        taperedLimb(ctx, [rh, CGPoint(x: 66, y: 73), CGPoint(x: 67, y: 90)], widths: [8.6, 6.2, 4.6], color: nearBody)
        if let hl, let c = hl.tint(.quads) {
            band(ctx, lh, CGPoint(x: 54, y: 73), 0.15, 0.85, shift: 0, width: 3.8, color: c)
            band(ctx, rh, CGPoint(x: 66, y: 73), 0.15, 0.85, shift: 0, width: 3.8, color: c)
        }
        // Torso: broad shoulders, the chest, a narrower waist, then the hips.
        let lChest = add(add(top, side, -8.6), up, -6), rChest = add(add(top, side, 8.6), up, -6)
        let lWaist = add(add(hipC, side, -5.6), up, 9), rWaist = add(add(hipC, side, 5.6), up, 9)
        var body = Path()
        body.move(to: add(ls, up, 1))
        body.addQuadCurve(to: add(rs, up, 1), control: add(top, up, 3))
        body.addLine(to: rChest)
        body.addQuadCurve(to: rWaist, control: add(add(hipC, side, 7.2), up, 15))
        body.addLine(to: add(rh, side, 1.4))
        body.addLine(to: add(lh, side, -1.4))
        body.addLine(to: lWaist)
        body.addQuadCurve(to: lChest, control: add(add(hipC, side, -7.2), up, 15))
        body.closeSubpath()
        ctx.fill(body, with: .color(torsoColor))
        ctx.stroke(body, with: .color(outline), style: StrokeStyle(lineWidth: 1, lineJoin: .round))
        if let hl {
            if let c = hl.tint(.back) {   // lats show at the sides from the front
                line(ctx, add(add(top, side, -6.2), up, -3), add(add(hipC, side, -4.4), up, 8), 2.4, c)
                line(ctx, add(add(top, side, 6.2), up, -3), add(add(hipC, side, 4.4), up, 8), 2.4, c)
            }
            if let c = hl.tint(.chest) {
                line(ctx, add(add(top, side, -4.5), up, -4.5), add(add(top, side, 4.5), up, -4.5), 4.5, c)
            }
            if let c = hl.tint(.core) { line(ctx, add(top, up, -11), add(hipC, up, 3), 4.6, c) }
        }
        _ = head
        headAndNeck(ctx, shoulder: top, up: up, facing: CGVector(dx: 0, dy: 0), showEar: false)

        @discardableResult
        func arm(_ root: CGPoint, _ sign: CGFloat, moving: Bool) -> CGPoint {
            let a = (moving ? p.abduct : 4) * .pi / 180
            // Arms pointing at the viewer look shorter.
            let shorten = CGFloat(1 - 0.82 * (moving ? p.forward : 0))
            let upper = CGVector(dx: sign * sin(a), dy: cos(a))
            let elbow = add(root, upper, upperArm * shorten)
            let b = ((moving ? p.abduct + p.elbow : 6)) * .pi / 180
            let fore = CGVector(dx: sign * sin(b), dy: cos(b))
            let hand = add(elbow, fore, foreArm * shorten)
            taperedLimb(ctx, [root, elbow, hand], widths: [6.4, 5.0, 4.0], color: nearBody)
            if let hl { armMuscles(ctx, hl, shoulder: root, elbow: elbow, hand: hand, far: false, centered: true) }
            fist(ctx, hand, 2.5, nearBody)
            switch p.gear {
            case .dumbbells: disc(ctx, hand, 4.2, accent)
            case .dumbbell: if moving { disc(ctx, hand, 4.2, accent) }
            case .handle: if moving { ctx.fill(Path(roundedRect: CGRect(x: hand.x - 3, y: hand.y - 1.4, width: 6, height: 2.8), cornerRadius: 1.2), with: .color(accent)) }
            default: break
            }
            return hand
        }
        if p.gear == .barbell {
            // upright row: one bar between both hands
            let a = p.abduct * .pi / 180, b = (p.abduct + p.elbow) * .pi / 180
            let le = add(ls, CGVector(dx: -sin(a), dy: cos(a)), upperArm), re = add(rs, CGVector(dx: sin(a), dy: cos(a)), upperArm)
            let lhd = add(le, CGVector(dx: -sin(b), dy: cos(b)), foreArm), rhd = add(re, CGVector(dx: sin(b), dy: cos(b)), foreArm)
            taperedLimb(ctx, [ls, le, lhd], widths: [6.4, 5.0, 4.0], color: nearBody)
            taperedLimb(ctx, [rs, re, rhd], widths: [6.4, 5.0, 4.0], color: nearBody)
            if let hl {
                armMuscles(ctx, hl, shoulder: ls, elbow: le, hand: lhd, far: false, centered: true)
                armMuscles(ctx, hl, shoulder: rs, elbow: re, hand: rhd, far: false, centered: true)
            }
            line(ctx, CGPoint(x: lhd.x - 14, y: (lhd.y + rhd.y) / 2), CGPoint(x: rhd.x + 14, y: (lhd.y + rhd.y) / 2), 2, Color(white: 0.6))
            disc(ctx, CGPoint(x: lhd.x - 14, y: (lhd.y + rhd.y) / 2), 5, accent, hub: false)
            disc(ctx, CGPoint(x: rhd.x + 14, y: (lhd.y + rhd.y) / 2), 5, accent, hub: false)
        } else {
            // A one-arm cable raise: the cable runs across the body from a low pulley on the other side.
            if p.gear == .handle && p.oneArm {
                drawCableTower(ctx, anchor: CGPoint(x: 14, y: 86))
            }
            let left = arm(ls, -1, moving: !p.oneArm)
            let right = arm(rs, 1, moving: true)
            if p.gear == .handle && p.oneArm {
                line(ctx, CGPoint(x: 14, y: 86), right, 0.8, Color(white: 0.25).opacity(0.85))
            }
            if p.gear == .band {
                // The band stretched between the hands, sagging a little until it's pulled tight.
                var band = Path()
                band.move(to: left)
                band.addQuadCurve(to: right, control: CGPoint(x: (left.x + right.x) / 2, y: max(left.y, right.y) + 3))
                ctx.stroke(band, with: .color(accent), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            }
        }
    }
}

// MARK: - Muscles worked

/// Which muscles light up on the figure: the main one bright, the others softer.
struct MuscleHighlight {
    var main: Muscle?
    var others: Set<Muscle>

    init(_ muscles: [Muscle]) {
        main = muscles.first
        others = Set(muscles.dropFirst())
    }

    /// Warm red that reads on light and dark backgrounds.
    static let color = Color(red: 1.0, green: 0.33, blue: 0.24)

    /// The color for a muscle (dimmer on the far side of the body), or nil when it isn't worked.
    /// Cool blue for the muscles that help.
    static let support = Color(red: 0.30, green: 0.62, blue: 1.0)

    func tint(_ m: Muscle, far: Bool = false) -> Color? {
        if m == main { return Self.color.opacity(far ? 0.6 : 0.95) }
        if others.contains(m) { return Self.support.opacity(far ? 0.45 : 0.8) }
        return nil
    }
}

/// "Chest · Triceps · Shoulders", the main muscle first in the highlight color.
func muscleLine(_ muscles: [Muscle]) -> Text {
    guard let first = muscles.first else { return Text("") }
    let others = muscles.dropFirst().map(\.rawValue)
    let tail: String = others.isEmpty ? "" : " · " + others.joined(separator: " · ")
    let head: Text = Text(first.rawValue).foregroundColor(MuscleHighlight.color).bold()
    return head + Text(tail).foregroundColor(.secondary)
}

/// Chips for the muscles an exercise works, colored like the figure: the main one first and brighter.
struct MuscleChips: View {
    let muscles: [Muscle]

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(Array(muscles.enumerated()), id: \.element) { i, m in
                HStack(spacing: 5) {
                    Circle()
                        .fill(i == 0 ? MuscleHighlight.color : MuscleHighlight.support)
                        .frame(width: 8, height: 8)
                    Text(m.rawValue)
                        .font(.caption.weight(i == 0 ? .bold : .medium))
                    if i == 0 {
                        Text("MAIN")
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundStyle(MuscleHighlight.color)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background((i == 0 ? MuscleHighlight.color : MuscleHighlight.support).opacity(0.13), in: Capsule())
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Works " + muscles.map(\.rawValue).joined(separator: ", "))
    }
}

// MARK: - Views

struct ExerciseFigure: View {
    let move: Move
    /// Frames a second while it plays. 60 keeps the slow turn smooth; small thumbnails that hold still use less.
    var fps: Double = 60
    /// Muscles to light up on the figure, main one first.
    var muscles: [Muscle] = []
    /// Turn slowly around the figure so every angle shows. Off for small thumbnails, which hold a three-quarter view.
    var spin = true
    /// Let a finger turn the figure (drag left or right); the slow turn picks up again a few seconds after letting go.
    var interactive = true
    /// The starting angle (90 is the classic side view).
    var yaw: Double = 58
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(ThemeSettings.key) private var themeID = Theme.classic.id

    /// The slow turn swings to and fro across the move's best angles (Figure3D.swingRange), one swing there and
    /// back every `swingPeriod` seconds. A swing rather than a full turn: seen end-on, a body on a bench or the
    /// floor folds into a jumble of legs and plates.
    static let swingPeriod: Double = 12
    @State private var baseYaw: Double?
    @State private var resumeAt: Date = .distantPast
    @State private var dragFrom: Double?
    @State private var dragYaw: Double?
    /// When this figure appeared, so it always starts from its starting angle.
    @State private var startedAt = Date()

    private func currentYaw(_ now: Date) -> Double {
        if let dragYaw { return dragYaw }
        guard spin, !reduceMotion else { return baseYaw ?? yaw }
        let since = max(0, now.timeIntervalSince(max(resumeAt, startedAt)))
        let w = 2 * Double.pi / Self.swingPeriod
        let range = Figure3D.swingRange(move)
        if let baseYaw {
            // After a drag: a smaller swing around the angle the finger left it at, easing in so it doesn't jump.
            let k = min(1, since / 2)
            return baseYaw + range.amplitude * 0.5 * sin(w * since) * (k * k * (3 - 2 * k))
        }
        let start = asin(max(-1, min(1, (yaw - range.center) / range.amplitude)))
        return range.center + range.amplitude * sin(w * since + start)
    }

    var body: some View {
        let accent = Theme.named(themeID).accent == .primary ? Color.blue : Theme.named(themeID).accent
        let highlight: MuscleHighlight? = muscles.isEmpty ? nil : MuscleHighlight(muscles)
        // While a finger is turning the figure it follows at up to 120 frames a second (ProMotion); otherwise it
        // plays at `fps` (60 for the big figures, so the slow swing is smooth, not steppy).
        TimelineView(.animation(minimumInterval: 1 / (dragYaw != nil ? 120 : fps), paused: reduceMotion && dragYaw == nil)) { tl in
            Canvas { ctx, size in
                let t = reduceMotion ? move.seconds * 0.25 : tl.date.timeIntervalSinceReferenceDate
                Figure3D.draw(move, time: t, yaw: currentYaw(tl.date), ctx: ctx, size: size, accent: accent, muscles: highlight)
            }
        }
        .contentShape(Rectangle())
        .gesture(interactive ? turnGesture : nil)
        .accessibilityHidden(true)
    }

    private var turnGesture: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { g in
                let from = dragFrom ?? currentYaw(Date())
                if dragFrom == nil { dragFrom = from }
                dragYaw = from - Double(g.translation.width) * 0.75
            }
            .onEnded { g in
                let from = dragFrom ?? currentYaw(Date())
                // A flick carries on a little in the same direction.
                let fling = Double(g.predictedEndTranslation.width - g.translation.width) * 0.25
                let end = from - Double(g.translation.width) * 0.75 - fling
                // Hold the angle the finger left it at, then keep turning from there after a pause.
                let pause: TimeInterval = 3
                resumeAt = Date().addingTimeInterval(pause)
                baseYaw = end
                dragFrom = nil
                withAnimation(.easeOut(duration: 0.35)) { dragYaw = nil }
            }
    }
}

/// Small square thumbnail for lists. `working` shows a sparkle while Claude is making its animation.
struct ExerciseThumb: View {
    let move: Move
    var size: CGFloat = 46
    /// Muscles to light up, main one first.
    var muscles: [Muscle] = []
    var working = false
    @AppStorage(ThemeSettings.key) private var themeID = Theme.classic.id

    var body: some View {
        let accent = Theme.named(themeID).accent == .primary ? Color.blue : Theme.named(themeID).accent
        let shape = RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
        ExerciseFigure(move: move, fps: 15, muscles: muscles, spin: false, interactive: false)
            .padding(3)
            .frame(width: size, height: size)
            .opacity(working ? 0.35 : 1)
            .background {
                shape.fill(LinearGradient(colors: [accent.opacity(0.14), accent.opacity(0.04)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay { shape.strokeBorder(accent.opacity(0.12), lineWidth: 0.75) }
            .overlay {
                if working {
                    Image(systemName: "sparkles")
                        .font(.system(size: size * 0.34, weight: .semibold))
                        .foregroundStyle(.tint)
                        .symbolEffect(.pulse)
                        .accessibilityLabel("Making an animation")
                }
            }
            .animation(.easeInOut(duration: 0.3), value: working)
    }
}

extension Exercise {
    var animation: Move { ExerciseMoves.move(for: self) }
}

// MARK: - Natural movement checks

/// Checks a move for things a real body can't do: elbows or knees bending the wrong way or past their range,
/// hands or feet asked to reach farther than the limb is long, and the body sinking through the floor.
enum MoveCheck {
    static func issues(_ m: Move) -> [String] {
        guard m.frames.count >= 1 else { return [] }
        var out: [String] = []
        func note(_ s: String) { if !out.contains(s) { out.append(s) } }
        var poses: [(String, Pose)] = []
        for i in m.frames.indices {
            poses.append(("frame \(i + 1)", m.frames[i]))
            if i + 1 < m.frames.count {
                for t in [0.25, 0.5, 0.75] {
                    poses.append(("between frames \(i + 1) and \(i + 2)", FigureRenderer.lerp(m.frames[i], m.frames[i + 1], t)))
                }
            }
        }
        for (label, pose) in poses {
            let r = pose.lean * .pi / 180
            let up = CGVector(dx: sin(r), dy: -cos(r))
            let shoulder = FigureRenderer.add(pose.hip, up, FigureRenderer.torso)
            let head = FigureRenderer.add(shoulder, up, 10.5)
            let limbs: [(String, LimbSpec, CGPoint, CGFloat, CGFloat, FigureRenderer.Joint)] = [
                ("near elbow", pose.na, shoulder, FigureRenderer.upperArm, FigureRenderer.foreArm * pose.nearForearm, .elbow),
                ("far elbow", pose.fa, shoulder, FigureRenderer.upperArm, FigureRenderer.foreArm * pose.farForearm, .elbow),
                ("near knee", pose.nl, pose.hip, FigureRenderer.thigh, FigureRenderer.shin, .knee),
                ("far knee", pose.fl, pose.hip, FigureRenderer.thigh, FigureRenderer.shin, .knee),
            ]
            for (name, spec, root, l1, l2, joint) in limbs {
                // Only real key poses (a blend between two of them naturally cuts corners), and only a visible gap.
                if label.hasPrefix("frame"), case .ik(let target, _) = spec, hypot(target.x - root.x, target.y - root.y) > l1 + l2 + 3 {
                    note("\(name.replacingOccurrences(of: joint == .elbow ? "elbow" : "knee", with: joint == .elbow ? "hand" : "foot")) can't reach its point in \(label)")
                }
                let (j, end) = FigureRenderer.solve(spec, root: root, l1: l1, l2: l2, joint: joint)
                let bend = FigureRenderer.bendAngle(root: root, joint: j, end: end)
                if FigureRenderer.violation(bend, joint) > 3 {
                    let way = joint == .knee ? (bend > 0 ? "bends backwards" : "folds too far")
                                             : (bend < 0 ? "bends backwards" : "folds too far")
                    note("\(name) \(way) (\(Int(bend.rounded()))°) in \(label)")
                }
                if end.y > 95 || j.y > 95 { note("\(joint == .elbow ? "hand" : "foot") goes through the floor in \(label)") }
            }
            if pose.hip.y > 95 || head.y > 95 { note("body goes through the floor in \(label)") }
        }
        return out
    }
}

extension ExerciseMoves {
    /// Bends any fixed-angle elbow or knee back into its natural range (an AI pose might fold one the wrong way).
    /// Reach-for-a-point limbs are already solved the natural way when drawn.
    static func repaired(_ m: Move) -> Move {
        var m = m
        func fix(_ l: LimbSpec, _ joint: FigureRenderer.Joint) -> LimbSpec {
            guard case .fk(let a, let b) = l else { return l }
            let bend = FigureRenderer.wrap(b - a)
            let range = FigureRenderer.allowed(joint)
            if range.contains(bend) { return l }
            // Folded the wrong way: mirror it into the natural direction, within the joint's range.
            let size = min(abs(bend), joint == .elbow ? range.upperBound : -range.lowerBound)
            return .fk(a, joint == .elbow ? a + size : a - size)
        }
        m.frames = m.frames.map { p in
            var p = p
            p.na = fix(p.na, .elbow); p.fa = fix(p.fa, .elbow)
            p.nl = fix(p.nl, .knee); p.fl = fix(p.fl, .knee)
            return p
        }
        return m
    }
}
