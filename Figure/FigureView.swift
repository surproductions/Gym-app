#if canImport(UIKit)
import Metal
import QuartzCore
import SwiftUI
import UIKit

// Putting the figure on screen: the graphics chip's side, the large figure that plays and turns, and the small
// thumbnails, which are drawn once and then play by themselves without any work.

// MARK: - The graphics chip

/// Draws the figure. One is shared by everything on screen. It's made in the background the first time it's asked for
/// (the app does that at launch); on a device without Metal there is none and the pictures stay empty.
final class FigureArtist {
    let device: MTLDevice
    let body: FigureBody
    private let queue: MTLCommandQueue
    private let skinPaint, gearPaint, ghostDepth, ghostPaint, floorPaint: MTLRenderPipelineState
    private let nearest, peek: MTLDepthStencilState
    private let skinVertices, skinIndices, kin: MTLBuffer
    private let lock = NSLock()
    private var stages: [String: FigureStage] = [:]
    private var recent: [String] = []

    static let samples = 4
    static let pixel = MTLPixelFormat.bgra8Unorm
    /// The picture's colors before they're smoothed, and the depths, never leave the chip on a phone.
    #if targetEnvironment(simulator)
    static let scratch = MTLStorageMode.private
    #else
    static let scratch = MTLStorageMode.memoryless
    #endif

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), device.supportsTextureSampleCount(Self.samples),
              let queue = device.makeCommandQueue(), let body = FigureBody.current else { return nil }
        func buffer(_ d: Data) -> MTLBuffer? { d.withUnsafeBytes { b in b.baseAddress.flatMap { device.makeBuffer(bytes: $0, length: b.count, options: .storageModeShared) } } }
        let family = FigureBody.kin
        guard let sv = buffer(body.vertices), let si = buffer(body.indices),
              let k = device.makeBuffer(bytes: family, length: family.count * MemoryLayout<UInt32>.stride, options: .storageModeShared) else { return nil }
        do {
            let code = try device.makeLibrary(source: FigureShader.source, options: nil)
            func paint(_ shape: String, _ color: String, blends: Bool = false, paints: Bool = true) throws -> MTLRenderPipelineState {
                let d = MTLRenderPipelineDescriptor()
                d.vertexFunction = code.makeFunction(name: shape)
                d.fragmentFunction = code.makeFunction(name: color)
                d.rasterSampleCount = Self.samples
                d.depthAttachmentPixelFormat = .depth32Float
                if let c = d.colorAttachments[0] {
                    c.pixelFormat = Self.pixel
                    if !paints { c.writeMask = [] }
                    if blends {
                        c.isBlendingEnabled = true
                        c.sourceRGBBlendFactor = .one
                        c.sourceAlphaBlendFactor = .one
                        c.destinationRGBBlendFactor = .oneMinusSourceAlpha
                        c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                    }
                }
                return try device.makeRenderPipelineState(descriptor: d)
            }
            func depth(writes: Bool) -> MTLDepthStencilState? {
                let d = MTLDepthStencilDescriptor()
                d.depthCompareFunction = .lessEqual
                d.isDepthWriteEnabled = writes
                return device.makeDepthStencilState(descriptor: d)
            }
            guard let write = depth(writes: true), let read = depth(writes: false) else { return nil }
            skinPaint = try paint("figure_skin", "figure_skin_color")
            gearPaint = try paint("figure_gear", "figure_gear_color")
            ghostDepth = try paint("figure_gear", "figure_gear_color", paints: false)
            ghostPaint = try paint("figure_gear", "figure_gear_color", blends: true)
            floorPaint = try paint("figure_floor", "figure_floor_color", blends: true)
            nearest = write
            peek = read
        } catch {
            NSLog("The figure can't be drawn: \(error)")
            return nil
        }
        self.device = device
        self.queue = queue
        self.body = body
        skinVertices = sv
        skinIndices = si
        kin = k
    }

    // MARK: The shared one

    private static var made: FigureArtist?
    private static var asked = false, settled = false
    private static var waiting: [(FigureArtist) -> Void] = []

    /// Gives the shared artist, at once when it's there already. Main thread.
    static func whenReady(_ use: @escaping (FigureArtist) -> Void) {
        if let made { return use(made) }
        guard !settled else { return }
        waiting.append(use)
        guard !asked else { return }
        asked = true
        DispatchQueue.global(qos: .userInitiated).async {
            let artist = FigureArtist()
            DispatchQueue.main.async {
                made = artist
                settled = true
                let uses = waiting
                waiting = []
                if let artist { uses.forEach { $0(artist) } }
            }
        }
    }

    /// Called at launch, so the first figure is there right away.
    static func warmUp() { whenReady { _ in } }

    // MARK: Exercises

    /// An exercise's equipment, built once and kept while it's one of the last few used. Any thread.
    func stage(_ move: FigMove) -> FigureStage {
        lock.lock()
        let had = stages[move.id]
        lock.unlock()
        if let had, !move.id.isEmpty { return had }
        let new = FigureStage(move, device)
        guard !move.id.isEmpty else { return new }
        lock.lock()
        defer { lock.unlock() }
        if stages[move.id] == nil { recent.append(move.id) }
        stages[move.id] = new
        if recent.count > 24 { stages[recent.removeFirst()] = nil }
        return new
    }

    // MARK: Drawing

    struct Surfaces {
        let color, depth: MTLTexture
        var width: Int { color.width }
        var height: Int { color.height }
    }

    func surfaces(width: Int, height: Int) -> Surfaces? {
        func texture(_ f: MTLPixelFormat) -> MTLTexture? {
            let d = MTLTextureDescriptor()
            d.textureType = .type2DMultisample
            d.pixelFormat = f
            d.width = width
            d.height = height
            d.sampleCount = Self.samples
            d.usage = .renderTarget
            d.storageMode = Self.scratch
            return device.makeTexture(descriptor: d)
        }
        guard width > 0, height > 0, let c = texture(Self.pixel), let d = texture(.depth32Float) else { return nil }
        return Surfaces(color: c, depth: d)
    }

    private func pass(_ s: Surfaces, into target: MTLTexture) -> MTLRenderPassDescriptor {
        let p = MTLRenderPassDescriptor()
        if let c = p.colorAttachments[0] {
            c.texture = s.color
            c.resolveTexture = target
            c.loadAction = .clear
            c.storeAction = .multisampleResolve
            c.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        }
        p.depthAttachment.texture = s.depth
        p.depthAttachment.loadAction = .clear
        p.depthAttachment.storeAction = .dontCare
        p.depthAttachment.clearDepth = 1
        return p
    }

    /// One frame of a large figure.
    func draw(_ stage: FigureStage, _ scene: FigScene, on layer: CAMetalLayer, _ s: Surfaces) -> Bool {
        guard let drawable = layer.nextDrawable(), drawable.texture.width == s.width, drawable.texture.height == s.height,
              let buffer = queue.makeCommandBuffer(), let e = buffer.makeRenderCommandEncoder(descriptor: pass(s, into: drawable.texture)) else { return false }
        encode(stage, scene, e)
        e.endEncoding()
        buffer.present(drawable)
        buffer.commit()
        return true
    }

    /// Several pictures side by side on one sheet, `columns` to a row. Waits for the chip: not for the main thread.
    ///
    /// Each is drawn by itself and then put in its place. Two dozen bodies at once are more triangles than a phone's chip
    /// can hold, and with nowhere to put the half-finished picture (`scratch`) it would give up on all of them.
    func sheet(_ stage: FigureStage, _ scenes: [FigScene], width: Int, height: Int, columns: Int) -> CGImage? {
        let rows = (scenes.count + columns - 1) / columns
        let w = width * columns, h = height * rows
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.pixel, width: max(1, width), height: max(1, height), mipmapped: false)
        d.usage = .renderTarget
        d.storageMode = .private
        let stride = (w * 4 + 255) / 256 * 256
        guard !scenes.isEmpty, let s = surfaces(width: width, height: height), let target = device.makeTexture(descriptor: d),
              let out = device.makeBuffer(length: stride * (h + 1), options: .storageModeShared), let buffer = queue.makeCommandBuffer() else { return nil }
        for (i, scene) in scenes.enumerated() {
            guard let e = buffer.makeRenderCommandEncoder(descriptor: pass(s, into: target)) else { return nil }
            encode(stage, scene, e)
            e.endEncoding()
            guard let copy = buffer.makeBlitCommandEncoder() else { return nil }
            copy.copy(from: target, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0), sourceSize: MTLSize(width: width, height: height, depth: 1),
                      to: out, destinationOffset: i / columns * height * stride + i % columns * width * 4, destinationBytesPerRow: stride, destinationBytesPerImage: stride * height)
            copy.endEncoding()
        }
        buffer.commit()
        buffer.waitUntilCompleted()
        guard buffer.status == .completed, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let data = CGDataProvider(data: Data(bytes: out.contents(), count: stride * h) as CFData) else { return nil }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: stride, space: space, bitmapInfo: info,
                       provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private func encode(_ stage: FigureStage, _ scene: FigScene, _ e: MTLRenderCommandEncoder) {
        e.setDepthStencilState(nearest)
        scene.uniforms.withUnsafeBytes { b in
            guard let p = b.baseAddress else { return }
            e.setVertexBytes(p, length: b.count, index: 1)
            e.setFragmentBytes(p, length: b.count, index: 1)
        }
        // The body.
        e.setRenderPipelineState(skinPaint)
        e.setVertexBuffer(skinVertices, offset: 0, index: 0)
        scene.bones.withUnsafeBytes { b in if let p = b.baseAddress { e.setVertexBytes(p, length: b.count, index: 2) } }
        e.setVertexBuffer(kin, offset: 0, index: 3)
        e.drawIndexedPrimitives(type: .triangle, indexCount: body.indexCount, indexType: .uint16, indexBuffer: skinIndices, indexBufferOffset: 0)

        // The equipment. A plate that hides the body comes last, see-through.
        var seeThrough: [Int] = []
        func gear(_ r: Range<Int>) {
            guard !r.isEmpty, let i = stage.indices else { return }
            e.drawIndexedPrimitives(type: .triangle, indexCount: r.count, indexType: .uint32, indexBuffer: i, indexBufferOffset: r.lowerBound * 4)
        }
        func holdGear() {
            e.setVertexBuffer(stage.vertices, offset: 0, index: 0)
            scene.parts.withUnsafeBytes { b in
                guard let p = b.baseAddress else { return }
                if b.count <= 4096 {
                    e.setVertexBytes(p, length: b.count, index: 2)
                } else {
                    e.setVertexBuffer(device.makeBuffer(bytes: p, length: b.count, options: .storageModeShared), offset: 0, index: 2)
                }
            }
        }
        if stage.vertices != nil {
            holdGear()
            e.setRenderPipelineState(gearPaint)
            var whole: Float = 1
            e.setFragmentBytes(&whole, length: 4, index: 3)
            gear(stage.solid)
            for s in 0..<2 where !stage.plates[s].isEmpty {
                if scene.plateFade[s] < 0.99 { seeThrough.append(s) } else { gear(stage.plates[s]) }
            }
        }

        // The shadow on the floor.
        e.setRenderPipelineState(floorPaint)
        e.setDepthStencilState(peek)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)

        for s in seeThrough {
            // First only how far away it is, so just its nearest side gets painted.
            e.setRenderPipelineState(ghostDepth)
            e.setDepthStencilState(nearest)
            e.setDepthBias(2, slopeScale: 2, clamp: 0)
            gear(stage.plates[s])
            e.setDepthBias(0, slopeScale: 0, clamp: 0)
            e.setRenderPipelineState(ghostPaint)
            e.setDepthStencilState(peek)
            var fade = scene.plateFade[s]
            e.setFragmentBytes(&fade, length: 4, index: 3)
            gear(stage.plates[s])
        }
    }
}

/// One exercise's equipment, ready to draw.
final class FigureStage {
    let move: FigMove
    let gear: FigGear
    let vertices, indices: MTLBuffer?
    /// Which triangles are the weight plates at the ends of a bar, and which are everything else.
    let solid: Range<Int>
    let plates: [Range<Int>]

    init(_ move: FigMove, _ device: MTLDevice) {
        self.move = move
        let g = FigGear()
        move.gear(g)
        gear = g
        var plate = [Bool](repeating: false, count: g.indices.count)
        for side in g.plates { for r in side { for i in r { plate[i] = true } } }
        var order: [UInt32] = []
        order.reserveCapacity(g.indices.count)
        for i in g.indices.indices where !plate[i] { order.append(g.indices[i]) }
        solid = 0..<order.count
        var ranges: [Range<Int>] = []
        for side in g.plates {
            let from = order.count
            for r in side { order += g.indices[r] }
            ranges.append(from..<order.count)
        }
        plates = ranges
        if g.vertices.isEmpty || order.isEmpty {
            vertices = nil
            indices = nil
        } else {
            vertices = device.makeBuffer(bytes: g.vertices, length: g.vertices.count * MemoryLayout<FigGear.Vertex>.stride, options: .storageModeShared)
            indices = device.makeBuffer(bytes: order, length: order.count * 4, options: .storageModeShared)
        }
    }
}

// MARK: - How it looks

/// Colors and highlighted muscles for one figure.
struct FigureStyle: Equatable {
    var muscles: [Muscle] = []
    var dark = false
    var accent = SIMD3<Float>(0.2, 0.5, 1)

    init(muscles: [Muscle], dark: Bool, accent: Color) {
        self.muscles = muscles
        self.dark = dark
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        let c = UIColor(accent).resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light))
        if c.getRed(&r, green: &g, blue: &b, alpha: &a) {
            self.accent = SIMD3(Float(min(1, max(0, r))), Float(min(1, max(0, g))), Float(min(1, max(0, b))))
        }
    }

    var look: FigLook { FigLook(dark: dark, accent: accent) }
    /// How strongly each muscle on the skin shows as the main one, and as a helping one.
    var paint: (main: [Float], help: [Float]) {
        var main = [Float](repeating: 0, count: FigureBody.muscles), help = main
        for (i, m) in muscles.enumerated() where m.channel < FigureBody.muscles { if i == 0 { main[m.channel] = 1 } else { help[m.channel] = 1 } }
        return (main, help)
    }

    /// Tells two styles apart in the thumbnail store.
    var key: String {
        let a = [accent.x, accent.y, accent.z].map { String(Int($0 * 255)) }.joined(separator: ",")
        return muscles.map { String($0.channel) }.joined(separator: ".") + (dark ? "d" : "l") + a
    }

    /// - Parameter pixels: how many the picture is high.
    func scene(_ stage: FigureStage, _ body: FigureBody, at time: Double, camera: FigCamera, middle: Vec, aspect: Float, pixels: Int) -> FigScene {
        let p = paint
        return FigScene(body, stage.move.state(body, at: time), gear: stage.gear, camera: camera, aspect: aspect, look: look,
                        main: p.main, help: p.help, floor: Vec(middle.x, 260, middle.z), pixels: Float(pixels))
    }
}

// MARK: - The large figure

/// Which side the camera is on: a slow swing by itself, or wherever a finger turned it.
final class FigureTurn {
    private var middle: Float = -42, reach: Float = 22
    private var began: CFTimeInterval = 0
    private var from: Float = 0
    private var held: Float?
    private var left: (at: CFTimeInterval, angle: Float, end: Float)?
    var spins = true

    /// One swing there and back takes this long.
    static let period: Float = 12
    /// How long it waits where the finger left it before it moves again.
    static let pause: Float = 3

    var isHeld: Bool { held != nil }
    var isMoving: Bool { left.map { CACurrentMediaTime() - $0.at < 0.5 } ?? false }

    func aim(at move: FigMove) {
        middle = move.yaw
        reach = move.swing
        began = CACurrentMediaTime()
        left = nil
        held = nil
    }

    func angle(at now: CFTimeInterval) -> Float {
        if let held { return held }
        if let left {
            let since = Float(now - left.at)
            // A flick carries on a little.
            let g = 1 - min(1, max(0, since / 0.45))
            let at = left.end + (left.angle - left.end) * g * g * g
            guard spins, since > Self.pause else { return at }
            // Then a smaller swing around that side, easing in.
            let t = since - Self.pause, k = min(1, t / 2)
            return left.end + reach * 0.5 * sin(2 * .pi * t / Self.period) * k * k * (3 - 2 * k)
        }
        guard spins else { return middle }
        let t = Float((now - began).truncatingRemainder(dividingBy: Double(Self.period)))
        return middle + reach * sin(2 * .pi * t / Self.period)
    }

    /// The figure follows the finger as if it were being turned by hand.
    func drag(_ points: CGFloat) {
        if held == nil { from = angle(at: CACurrentMediaTime()) }
        held = from - Float(points) * 0.75
    }

    func release(_ points: CGFloat, flick: CGFloat) {
        let at = held ?? from - Float(points) * 0.75
        left = (CACurrentMediaTime(), at, at - Float(max(-240, min(240, flick))) * 0.25)
        held = nil
    }
}

/// The figure playing an exercise. It turns slowly to show it from the best sides; a finger can turn it any way.
struct ExerciseFigure: View {
    let move: FigMove
    /// Frames a second while it plays (more while a finger turns it).
    var fps: Double = 60
    /// Muscles to light up on the figure, main one first.
    var muscles: [Muscle] = []
    /// Turn slowly to and fro.
    var spin = true
    /// Let a finger turn the figure (drag left or right); the slow turn picks up again a few seconds after letting go.
    var interactive = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @AppStorage(ThemeSettings.key) private var themeID = Theme.classic.id
    @State private var turn = FigureTurn()

    var body: some View {
        FigureLive(move: move, style: FigureStyle(muscles: muscles, dark: scheme == .dark, accent: Theme.named(themeID).figureAccent),
                   fps: fps, spins: spin && !reduceMotion, plays: !reduceMotion, turn: turn)
            .contentShape(Rectangle())
            .gesture(interactive ? turning : nil)
            .accessibilityHidden(true)
    }

    private var turning: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { g in turn.drag(g.translation.width) }
            .onEnded { g in turn.release(g.translation.width, flick: g.predictedEndTranslation.width - g.translation.width) }
    }
}

extension Theme {
    /// The color of the figure's straps, sleeves and other small parts.
    var figureAccent: Color { accent == .primary ? .blue : accent }
}

private struct FigureLive: UIViewRepresentable {
    let move: FigMove
    let style: FigureStyle
    let fps: Double
    let spins: Bool
    let plays: Bool
    let turn: FigureTurn

    func makeUIView(context: Context) -> FigureCanvas { FigureCanvas(turn: turn) }
    func updateUIView(_ v: FigureCanvas, context: Context) { v.show(move, style, fps: fps, spins: spins, plays: plays) }
    static func dismantleUIView(_ v: FigureCanvas, coordinator: ()) { v.stop() }
}

final class FigureCanvas: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    private var metal: CAMetalLayer? { layer as? CAMetalLayer }

    private let turn: FigureTurn
    private var move: FigMove?
    private var style: FigureStyle?
    private var fps = 60.0
    private var plays = true
    private var artist: FigureArtist?
    private var stage: FigureStage?
    private var orbit: FigOrbit?
    private var orbitShape: Float = 0
    private var surfaces: FigureArtist.Surfaces?
    private var link: CADisplayLink?
    private var began: CFTimeInterval = 0
    /// The moment last shown. Time never goes back, whatever asks for a picture.
    private var clock: CFTimeInterval = 0
    private var asked = 0
    private var drawn = false
    /// The angle and time last drawn, so a figure that holds still isn't drawn again and again.
    private var last: (angle: Float, time: Double, style: FigureStyle)?

    init(turn: FigureTurn) {
        self.turn = turn
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        guard let metal else { return }
        metal.isOpaque = false
        metal.pixelFormat = FigureArtist.pixel
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.framebufferOnly = true
        metal.allowsNextDrawableTimeout = true
        // While its frame changes, the picture from before isn't stretched.
        metal.contentsGravity = .resizeAspect
        metal.opacity = 0
        NotificationCenter.default.addObserver(self, selector: #selector(cameBack), name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    /// Back on screen: draw again, even a figure that holds still.
    @objc private func cameBack() { last = nil }

    required init?(coder: NSCoder) { nil }

    func show(_ move: FigMove, _ style: FigureStyle, fps: Double, spins: Bool, plays: Bool) {
        let new = self.move?.id != move.id || self.move == nil
        self.move = move
        self.style = style
        self.fps = fps
        self.plays = plays
        turn.spins = spins
        // Anything else that changed shows with the next frame.
        if new { prepare() }
    }

    // MARK: Getting ready

    private var shape: Float { bounds.height > 1 ? Float(bounds.width / bounds.height) : 0 }

    private func prepare() {
        guard let move, shape > 0 else { return }
        asked += 1
        let mine = asked, shape = shape
        FigureArtist.whenReady { [weak self] artist in
            guard let self, self.asked == mine else { return }
            self.artist = artist
            self.metal?.device = artist.device
            DispatchQueue.global(qos: .userInitiated).async {
                let stage = artist.stage(move)
                let orbit = FigOrbit(stage.move, artist.body, gear: stage.gear, aspect: shape)
                DispatchQueue.main.async {
                    guard self.asked == mine else { return }
                    let same = self.stage?.move.id == stage.move.id && self.stage != nil
                    self.stage = stage
                    self.orbit = orbit
                    self.orbitShape = shape
                    self.last = nil
                    if !same {
                        // Not any earlier: the exercise before plays on until now.
                        self.turn.aim(at: stage.move)
                        self.began = max(self.clock, CACurrentMediaTime())
                    }
                    self.start()
                    self.tick()
                }
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let metal, shape > 0 else { return }
        let scale = window?.screen.scale ?? traitCollection.displayScale
        metal.contentsScale = max(1, scale)
        let size = CGSize(width: (bounds.width * metal.contentsScale).rounded(), height: (bounds.height * metal.contentsScale).rounded())
        if metal.drawableSize != size { metal.drawableSize = size; last = nil }
        if stage == nil || abs(orbitShape / shape - 1) > 0.01 { prepare() } else { tick() }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stop() } else { start() }
    }

    // MARK: Playing

    private func start() {
        guard link == nil, window != nil, stage != nil else { return }
        let l = CADisplayLink(target: Beat(self), selector: #selector(Beat.tick))
        l.add(to: .main, forMode: .common)
        link = l
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    deinit { link?.invalidate() }

    /// The display link keeps what it calls alive; this in between lets the view go.
    private final class Beat: NSObject {
        weak var canvas: FigureCanvas?
        init(_ c: FigureCanvas) { canvas = c }
        @objc func tick(_ link: CADisplayLink) {
            guard let canvas else { return link.invalidate() }
            canvas.tick(link)
        }
    }

    private func tick(_ link: CADisplayLink? = nil) {
        guard let artist, let stage, let orbit, let style, let metal, window != nil,
              UIApplication.shared.applicationState != .background else { return }
        if let link {
            // While a finger is turning it, up to 120 frames a second.
            let quick = turn.isHeld || turn.isMoving
            let want = Float(quick ? 120 : fps)
            if link.preferredFrameRateRange.preferred != want { link.preferredFrameRateRange = CAFrameRateRange(minimum: min(30, want), maximum: want, preferred: want) }
        }
        let now = max(clock, link?.targetTimestamp ?? CACurrentMediaTime())
        clock = now
        let angle = turn.angle(at: now)
        let time = plays ? now - began : Double(stage.move.best)
        if let last, last.angle == angle, last.time == time, last.style == style { return }
        let w = Int(metal.drawableSize.width), h = Int(metal.drawableSize.height)
        guard w > 0, h > 0 else { return }
        if surfaces?.width != w || surfaces?.height != h { surfaces = artist.surfaces(width: w, height: h) }
        guard let surfaces else { return }
        let scene = style.scene(stage, artist.body, at: time, camera: orbit.camera(yaw: angle), middle: orbit.middle, aspect: Float(w) / Float(h), pixels: h)
        guard artist.draw(stage, scene, on: metal, surfaces) else { return }
        last = (angle, time, style)
        if !drawn {
            drawn = true
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = 1
            fade.duration = 0.18
            metal.opacity = 1
            metal.add(fade, forKey: "appear")
        }
    }
}

// MARK: - Thumbnails

/// A repetition drawn once as a sheet of small pictures, and when to show which.
final class FigureClip {
    let image: CGImage
    let frames: [CGRect]
    let times: [NSNumber]
    let seconds: Double

    init(image: CGImage, frames: [CGRect], times: [NSNumber], seconds: Double) {
        self.image = image
        self.frames = frames
        self.times = times
        self.seconds = seconds
    }

    var cost: Int { image.bytesPerRow * image.height }

    /// Not for the main thread.
    static func make(_ move: FigMove, _ style: FigureStyle, pixels: Int, still: Bool, _ artist: FigureArtist) -> FigureClip? {
        let stage = artist.stage(move)
        let view = FigOrbit(move, artist.body, gear: stage.gear, aspect: 1, margin: 0.015, allRound: false)
        // Which moments to draw, and (24 times a second) which of them to show.
        var moments: [Float], order: [Int] = []
        let steps = max(1, Int((move.seconds * 24).rounded()))
        if still || move.still {
            moments = [move.best]
            order = [0]
        } else if let along = move.progress {
            // Out and back look the same, so one way is enough.
            let count = 18
            var first = [Float?](repeating: nil, count: count)
            for k in 0..<steps {
                let t = move.seconds * Float(k) / Float(steps), i = Int((along(t) * Float(count - 1)).rounded())
                if first[i] == nil { first[i] = t }
                order.append(i)
            }
            // A quick rep can skip some.
            var place = [Int](repeating: 0, count: count)
            moments = []
            for i in 0..<count { if let t = first[i] { place[i] = moments.count; moments.append(t) } }
            order = order.map { place[$0] }
        } else {
            let count = min(steps, 24)
            moments = (0..<count).map { move.seconds * Float($0) / Float(count) }
            order = (0..<count).map { $0 }
        }
        let camera = view.camera(yaw: move.yaw)
        let scenes = moments.map { style.scene(stage, artist.body, at: Double($0), camera: camera, middle: view.middle, aspect: 1, pixels: pixels) }
        let columns = min(scenes.count, 5), rows = (scenes.count + columns - 1) / columns
        guard let image = artist.sheet(stage, scenes, width: pixels, height: pixels, columns: columns) else { return nil }
        let cw = 1 / CGFloat(columns), ch = 1 / CGFloat(rows)
        func cell(_ i: Int) -> CGRect { CGRect(x: CGFloat(i % columns) * cw, y: CGFloat(i / columns) * ch, width: cw, height: ch) }
        // Only when the picture changes.
        var frames: [CGRect] = [], times: [NSNumber] = []
        var shown = -1
        for (k, i) in order.enumerated() where i != shown {
            shown = i
            frames.append(cell(i))
            times.append(NSNumber(value: Double(k) / Double(order.count)))
        }
        times.append(1)
        return FigureClip(image: image, frames: frames, times: times, seconds: Double(move.seconds))
    }
}

/// Thumbnails drawn so far.
final class FigureClips {
    static let shared = FigureClips()
    private let store = NSCache<NSString, FigureClip>()
    private let queue = DispatchQueue(label: "figure thumbnails", qos: .userInitiated)

    private init() { store.totalCostLimit = 40 << 20 }

    static func key(_ move: FigMove, _ style: FigureStyle, pixels: Int, still: Bool) -> NSString {
        "\(move.id)|\(style.key)|\(pixels)|\(still)" as NSString
    }

    func ready(_ key: NSString) -> FigureClip? { store.object(forKey: key) }

    /// Gives nothing when it couldn't be drawn: the system stops an app that isn't on screen from using the chip.
    func make(_ move: FigMove, _ style: FigureStyle, pixels: Int, still: Bool, then use: @escaping (FigureClip?) -> Void) {
        let key = Self.key(move, style, pixels: pixels, still: still)
        FigureArtist.whenReady { artist in
            self.queue.async {
                // Another row may have asked for the same one.
                let clip = self.store.object(forKey: key) ?? FigureClip.make(move, style, pixels: pixels, still: still, artist)
                if let clip { self.store.setObject(clip, forKey: key, cost: clip.cost) }
                DispatchQueue.main.async { use(clip) }
            }
        }
    }
}

private struct FigureSmall: UIViewRepresentable {
    let move: FigMove
    let style: FigureStyle
    let still: Bool

    func makeUIView(context: Context) -> FigureThumbView { FigureThumbView() }
    func updateUIView(_ v: FigureThumbView, context: Context) { v.show(move, style, still: still) }
}

final class FigureThumbView: UIView {
    private var move: FigMove?
    private var style: FigureStyle?
    private var still = false
    private var key: NSString?
    private var clip: FigureClip?
    private var misses = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.contentsGravity = .resizeAspect
        layer.minificationFilter = .trilinear
        NotificationCenter.default.addObserver(self, selector: #selector(cameBack), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    /// One that couldn't be drawn while the app was away gets another go.
    @objc private func cameBack() {
        misses = 0
        refresh()
    }

    required init?(coder: NSCoder) { nil }

    func show(_ move: FigMove, _ style: FigureStyle, still: Bool) {
        self.move = move
        self.style = style
        self.still = still
        refresh()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        refresh()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { refresh(); play() }
    }

    private func refresh() {
        guard let move, let style, bounds.width > 1 else { return }
        let scale = max(1, window?.screen.scale ?? traitCollection.displayScale)
        let pixels = Int((min(bounds.width, bounds.height) * scale).rounded(.up))
        let want = FigureClips.key(move, style, pixels: pixels, still: still)
        guard want != key else { return }
        key = want
        if let had = FigureClips.shared.ready(want) { return put(had, fade: false) }
        FigureClips.shared.make(move, style, pixels: pixels, still: still) { [weak self] clip in
            guard let self, self.key == want else { return }
            guard let clip else {
                self.key = nil
                self.misses += 1
                if self.misses < 3 { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.refresh() } }
                return
            }
            self.misses = 0
            self.put(clip, fade: true)
        }
    }

    private func put(_ clip: FigureClip, fade: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.clip = clip
        layer.contents = clip.image
        layer.contentsRect = clip.frames[0]
        CATransaction.commit()
        if fade {
            let f = CABasicAnimation(keyPath: "opacity")
            f.fromValue = 0
            f.toValue = 1
            f.duration = 0.2
            layer.add(f, forKey: "appear")
        }
        layer.removeAnimation(forKey: "play")
        play()
    }

    /// The system flips through the pictures; the app does nothing meanwhile.
    private func play() {
        guard let clip, clip.frames.count > 1, window != nil, layer.animation(forKey: "play") == nil else { return }
        let a = CAKeyframeAnimation(keyPath: "contentsRect")
        a.calculationMode = .discrete
        a.values = clip.frames.map { NSValue(cgRect: $0) }
        a.keyTimes = clip.times
        a.duration = clip.seconds
        a.repeatCount = .infinity
        a.isRemovedOnCompletion = false
        layer.add(a, forKey: "play")
    }
}

/// Small square thumbnail for lists. `working` shows a sparkle while Claude is making its animation.
struct ExerciseThumb: View {
    let move: FigMove
    var size: CGFloat = 46
    /// Muscles to light up, main one first.
    var muscles: [Muscle] = []
    var working = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @AppStorage(ThemeSettings.key) private var themeID = Theme.classic.id

    var body: some View {
        let accent = Theme.named(themeID).figureAccent
        let shape = RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
        FigureSmall(move: move, style: FigureStyle(muscles: muscles, dark: scheme == .dark, accent: accent), still: reduceMotion)
            .frame(width: size - 4, height: size - 4)
            .frame(width: size, height: size)
            .opacity(working ? 0.35 : 1)
            .accessibilityHidden(true)
            .background {
                shape.fill(LinearGradient(colors: [accent.opacity(0.14), accent.opacity(0.04)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .clipShape(shape)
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
#endif
