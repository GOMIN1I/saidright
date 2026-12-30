import AppKit
import Metal
import QuartzCore
import SwiftUI

/// Saidright's living light: folds of dark silk in the icon's indigo that catch a thin line of
/// light, voice blue into ice and, rarely, the cursor's coral. The folds move by themselves and
/// lift with the voice. It is drawn by the graphics chip, only while its window can be seen;
/// one still frame with Reduce Motion, a plain colour with Reduce Transparency or without Metal.
struct Iridescence: View {
    enum Kind: Float { case silk = 0, halo = 1 }
    var kind: Kind = .silk
    var strength: Double = 1
    /// How far the halo reaches outside the control it surrounds, in points.
    var reach: CGFloat = 0
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            if kind == .silk { DS.Brand.canvas }
            if !reduceTransparency {
                IridescentLayer(kind: kind, dark: scheme == .dark, strength: Float(strength), reach: Float(reach), moving: !reduceMotion)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// How loud the voice is right now, for every light on screen. The record button writes it.
@MainActor enum LiveLight {
    static var target: Float = 0
}

private struct IridescentLayer: NSViewRepresentable {
    var kind: Iridescence.Kind
    var dark: Bool
    var strength: Float
    var reach: Float
    var moving: Bool

    func makeNSView(context: Context) -> IridescentView { IridescentView() }
    func updateNSView(_ view: IridescentView, context: Context) {
        view.configure(kind: kind, dark: dark, strength: strength, reach: reach, moving: moving)
    }
    static func dismantleNSView(_ view: IridescentView, coordinator: ()) { view.stop() }
}

@MainActor final class IridescentView: NSView {
    private struct Uniforms {
        var size: SIMD2<Float>
        var time: Float
        var energy: Float
        var kind: Float
        var dark: Float
        var strength: Float
        var reach: Float
    }

    private let metal = CAMetalLayer()
    private var link: CADisplayLink?
    private var settings = (kind: Iridescence.Kind.silk, dark: true, strength: Float(1), reach: Float(0), moving: true)
    private var phase: Double = 20
    private var last: CFTimeInterval = 0
    private var energy: Float = 0
    private var observers: [NSObjectProtocol] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(metal)
        metal.device = LightEngine.shared?.device
        metal.pixelFormat = .bgra8Unorm
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.isOpaque = false
        metal.framebufferOnly = true
        metal.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull()]
    }
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(kind: Iridescence.Kind, dark: Bool, strength: Float, reach: Float, moving: Bool) {
        settings = (kind, dark, strength, reach, moving)
        refresh()
    }

    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        metal.frame = bounds
        // The silk is soft: one pixel per point is enough. The halo has an edge.
        let scale = settings.kind == .halo ? (window?.backingScaleFactor ?? 2) : 1
        metal.contentsScale = scale
        metal.drawableSize = CGSize(width: max(1, bounds.width * scale), height: max(1, bounds.height * scale))
        CATransaction.commit()
        draw()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        guard let window else { stop(); return }
        observers.append(NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        })
        refresh()
    }

    func stop() { link?.invalidate(); link = nil }

    private func refresh() {
        let visible = window?.occlusionState.contains(.visible) ?? false
        guard settings.moving, visible, LightEngine.shared != nil else { stop(); draw(); return }
        guard link == nil else { return }
        last = 0
        let link = displayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 60, preferred: 30)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        let dt = last == 0 ? 1.0 / 30 : min(link.timestamp - last, 0.1)
        last = link.timestamp
        let target = LiveLight.target
        // Quick to answer the voice, slow to settle.
        energy += (target - energy) * Float(1 - exp(-dt * (target > energy ? 14 : 3)))
        phase += dt * Double(1 + energy * 1.6)
        draw()
    }

    private func draw() {
        guard let engine = LightEngine.shared, bounds.width > 1, bounds.height > 1, let drawable = metal.nextDrawable() else { return }
        var u = Uniforms(size: SIMD2(Float(bounds.width), Float(bounds.height)), time: Float(phase), energy: energy, kind: settings.kind.rawValue, dark: settings.dark ? 1 : 0, strength: settings.strength, reach: settings.reach)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let buffer = engine.queue.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(engine.pipeline)
        encoder.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
}

/// The compiled light. Built once from source, so building the app needs no Metal toolchain.
@MainActor private final class LightEngine {
    static let shared = LightEngine()
    let device: MTLDevice
    let queue: MTLCommandQueue
    let pipeline: MTLRenderPipelineState

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        do {
            let library = try device.makeLibrary(source: Self.source, options: nil)
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: "light_vertex")
            d.fragmentFunction = library.makeFunction(name: "light_fragment")
            d.colorAttachments[0].pixelFormat = .bgra8Unorm
            pipeline = try device.makeRenderPipelineState(descriptor: d)
        } catch {
            Log.error("light: \(error.localizedDescription)")
            return nil
        }
        self.device = device
        self.queue = queue
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { float2 size; float time; float energy; float kind; float dark; float strength; float reach; };
    struct V { float4 pos [[position]]; float2 uv; };

    vertex V light_vertex(uint i [[vertex_id]]) {
        float2 p = float2((i << 1) & 2, i & 2);
        V o; o.pos = float4(p * 2 - 1, 0, 1); o.uv = float2(p.x, 1 - p.y); return o;
    }

    float grain(float2 p) { return fract(sin(dot(p, float2(12.9898, 78.233))) * 43758.5453); }

    // The height of the cloth: a few slow waves, each bent by the one before.
    float cloth(float2 p, float t) {
        p += 0.42 * sin(p.yx * float2(1.7, 1.3) + float2(t * 0.21, -t * 0.17));
        p += 0.24 * sin(p.yx * float2(3.1, 2.6) + float2(-t * 0.19, t * 0.23) + 1.7);
        p += 0.11 * sin(p.yx * float2(6.3, 5.4) + float2(t * 0.27, t * 0.15) + 4.1);
        return sin(p.x * 2.2 + p.y * 3.4) * 0.62 + sin(p.x * 4.6 - p.y * 2.3 + 0.9) * 0.27;
    }

    // Indigo, voice blue, ice, coral: the icon's own colours in the order light would show them.
    float3 film(float x) {
        x = fract(x) * 4.0;
        float3 a = float3(0.17, 0.22, 0.62), b = float3(0.24, 0.42, 1.0), c = float3(0.56, 0.86, 1.0), d = float3(1.0, 0.42, 0.37);
        float f = smoothstep(0.0, 1.0, fract(x));
        return x < 1 ? mix(a, b, f) : x < 2 ? mix(b, c, f) : x < 3 ? mix(c, d, f) : mix(d, a, f);
    }

    float4 silk(float2 uv, constant U& u) {
        float2 p = float2(uv.x * u.size.x, uv.y * u.size.y) / 225.0;
        float t = u.time;
        float lift = 1.0 + u.energy * 0.9, e = 0.012;
        float h = cloth(p, t);
        float2 g = float2(cloth(p + float2(e, 0), t) - h, cloth(p + float2(0, e), t) - h) / e * 0.30 * lift;
        float3 n = normalize(float3(-g, 1));
        float3 l = normalize(float3(-0.45, -0.75, 0.62));
        float body = saturate(dot(n, l));
        float edge = pow(saturate(dot(n, normalize(l + float3(0, 0, 1)))), 46.0);
        float graze = pow(1.0 - n.z, 1.5);
        float3 hue = film(0.30 + n.x * 0.34 - n.y * 0.22 + h * 0.10 + t * 0.012);
        if (u.dark > 0.5) {
            float3 deep = float3(0.028, 0.040, 0.112), cloth_ = float3(0.085, 0.120, 0.335);
            float3 c = mix(deep, cloth_, body * body);
            c += hue * edge * (0.27 + 0.45 * u.energy) * u.strength;
            c += hue * graze * (0.20 + 0.22 * u.energy) * u.strength;
            return float4(c, 1);
        }
        float3 c = mix(float3(0.900, 0.918, 0.970), float3(0.985, 0.988, 1.0), body);
        c = mix(c, mix(float3(1), hue, 0.42), saturate(graze * 0.55 + edge * 0.10 + u.energy * graze) * u.strength);
        return float4(c, 1);
    }

    // Light that leaks from under a capsule and flows around it.
    float4 halo(float2 uv, constant U& u) {
        float2 p = (uv - 0.5) * u.size, b = u.size * 0.5 - u.reach;
        float r = min(b.x, b.y);
        float2 q = abs(p) - (b - r);
        float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
        float a = atan2(p.y, p.x * b.y / b.x), t = u.time;
        float wave = 0.62 + 0.20 * sin(a * 3.0 + t * 0.9) + 0.18 * sin(a * 5.0 - t * 1.3 + 1.0);
        float width = u.reach * (0.10 + 0.16 * wave + 0.20 * u.energy);
        float light = exp(-max(d, 0.0) / width) * smoothstep(u.reach, u.reach * 0.35, d) * smoothstep(-3.0, 0.0, d);
        float3 hue = film(a / 6.2832 * 2.0 + 0.14 * sin(a * 3.0 - t * 0.5) + t * 0.06);
        light *= (0.45 + 0.55 * wave) * u.strength * (u.dark > 0.5 ? 1.0 : 0.8);
        return float4(hue * light, light);
    }

    fragment float4 light_fragment(V in [[stage_in]], constant U& u [[buffer(0)]]) {
        float4 c = u.kind < 0.5 ? silk(in.uv, u) : halo(in.uv, u);
        c.rgb += (grain(in.pos.xy) - 0.5) / 200.0 * c.a; // no bands in the dark
        return saturate(c);
    }
    """
}
