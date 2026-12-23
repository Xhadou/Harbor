import HarborKit
import Metal
import QuartzCore

/// Draws the light of `ProfileEntry` (profile-entry-light.ts): a black frame, and in it the profile's
/// picture turning into thin strands of light that streak past as the camera pushes in. Its bright
/// parts flare, each upright column of it is drawn out above and below, the columns narrow to strands
/// with black between them, and the strands carry its colours out into the frame. Without a picture
/// they are the profile's colours and shoot out from behind it instead.
///
/// It keeps its own thread and clock, so the new profile's pages being built never hold it up.
final class EntryLight: NSObject, CAMetalDisplayLinkDelegate, @unchecked Sendable {
    struct Scene: Sendable {
        var entry: ProfileEntry
        var palette: [ProfileEntry.RGB]
        /// The picture's middle square, 224 px a side, RGBA; nil where there is none.
        var picture: [UInt8]?
        var ring: ProfileEntry.RGB
        /// Where the ring begins, as a part of the radius.
        var ringFrom: Double
        /// The picture's width on screen and the width that covers the window, in points.
        var size, cover: Double
        var height: Double
        /// Of the profile, so each one's strands fall differently.
        var seed: Int
    }

    static let pictureSide = 224

    private struct Tools: @unchecked Sendable {
        let device: MTLDevice
        let queue: MTLCommandQueue
        let pipeline: MTLRenderPipelineState
    }

    private static let tools = Locked<Tools?>(nil)

    /// Made ahead of any press; until then an entry is the dark and the picture alone.
    static func prepare() {
        guard tools.withLock({ $0 == nil }), let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: shader, options: nil) else { return }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "corner")
        d.fragmentFunction = library.makeFunction(name: "entry")
        d.colorAttachments[0].pixelFormat = .bgra8Unorm
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: d) else { return }
        tools.withLock { $0 = Tools(device: device, queue: queue, pipeline: pipeline) }
    }

    private let scene: Scene
    private let pressed: CFTimeInterval
    private let tool: Tools
    private let texture: MTLTexture
    private let depth: Double
    private var link: CAMetalDisplayLink?
    /// For looking at one moment of it while working on it.
    private let held: Double?

    init?(_ scene: Scene, on layer: CAMetalLayer, pressed: CFTimeInterval, held: Double? = nil) {
        guard let tool = Self.tools.withLock({ $0 }) else { return nil }
        let side = scene.picture == nil ? 1 : Self.pictureSide
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: side, height: side, mipmapped: side > 1)
        guard let texture = tool.device.makeTexture(descriptor: d) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, withBytes: scene.picture ?? [28, 28, 28, 255], bytesPerRow: side * 4)
        if side > 1, let b = tool.queue.makeCommandBuffer(), let blit = b.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: texture)
            blit.endEncoding()
            b.commit()
        }
        (self.scene, self.pressed, self.tool, self.texture, self.held) = (scene, pressed, tool, texture, held)
        depth = ProfileEntry.depth(size: scene.size, cover: scene.cover)
        super.init()
        layer.device = tool.device
        layer.pixelFormat = .bgra8Unorm
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer.isOpaque = false
        layer.framebufferOnly = true
        nonisolated(unsafe) let layer = layer
        let thread = Thread { [self] in
            let l = CAMetalDisplayLink(metalLayer: layer)
            l.delegate = self
            l.add(to: .current, forMode: .default)
            link = l
            while link != nil, RunLoop.current.run(mode: .default, before: .distantFuture) {}
        }
        thread.qualityOfService = .userInteractive
        thread.name = "profile entry"
        thread.start()
    }

    private struct Uniforms {
        var size: SIMD2<Float>
        var radius, seed, zoom, speed, cover, ignite, glow, flash, light, flare, stretch, comb, tint, shown, hasPicture, ringFrom: Float
        var ring: SIMD4<Float>
        var palette: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
    }

    func metalDisplayLink(_ link: CAMetalDisplayLink, needsUpdate update: CAMetalDisplayLink.Update) {
        let ms = held ?? max(0, (update.targetPresentationTimestamp - pressed) * 1000)
        if held == nil, ms > scene.entry.endAt + 200 {
            link.invalidate()
            self.link = nil
            return
        }
        let l = scene.entry.light(depth, ms), t = update.drawable.texture
        func colour(_ c: ProfileEntry.RGB) -> SIMD4<Float> { SIMD4(SIMD3<Float>(c), 1) }
        let p = (0..<ProfileEntry.colours).map { colour(scene.palette[$0 % scene.palette.count]) }
        var u = Uniforms(
            size: [Float(t.width), Float(t.height)], radius: Float(scene.size * 1.36 / 2 / scene.height), seed: Float(scene.seed % 1000),
            zoom: Float(l.zoom), speed: Float(l.speed), cover: Float(l.cover), ignite: Float(l.ignite), glow: Float(l.glow), flash: Float(l.flash),
            light: Float(l.light), flare: Float(l.flare), stretch: Float(l.stretch), comb: Float(l.comb), tint: Float(l.tint), shown: Float(l.shown),
            hasPicture: scene.picture == nil ? 0 : 1, ringFrom: Float(scene.ringFrom), ring: colour(scene.ring), palette: (p[0], p[1], p[2], p[3], p[4], p[5]))
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = t
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let b = tool.queue.makeCommandBuffer(), let e = b.makeRenderCommandEncoder(descriptor: pass) else { return }
        e.setRenderPipelineState(tool.pipeline)
        e.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        e.setFragmentTexture(texture, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding()
        b.present(update.drawable)
        b.commit()
    }

    /// One fragment shader over the whole window. It is light and not paint: every strand has a white-hot
    /// core and a soft coloured halo, strands add where they cross, they sit at three depths so the near
    /// ones pass faster, and they smear sideways with the camera's pace.
    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct U {
        float2 size;      // the frame, in its own pixels
        float radius;     // the picture's radius before the push, in heights of the window
        float seed, zoom, speed, cover, ignite, glow, flash, light, flare, stretch, comb, tint, shown, hasPicture, ringFrom;
        float4 ring;
        float4 palette[6];
    };

    vertex float4 corner(uint i [[vertex_id]]) {
        return float4(i == 1 ? 3.0 : -1.0, i == 2 ? 3.0 : -1.0, 0.0, 1.0);
    }

    static float smooth_(float a, float b, float v) {
        float p = clamp((v - a) / (b - a), 0.0f, 1.0f);
        return p * p * (3.0f - 2.0f * p);
    }

    static float chance(float n, constant U &u) { return fract(sin(n * 127.1f + u.seed) * 43758.5453f); }

    // The first colours come up most, the last ones only now and then.
    static float3 pick(float at, constant U &u) { return u.palette[int(min(at * at * 6.0f, 5.0f))].rgb; }

    // The picture's colour for a column of it (x from -1 to 1) at a height (y from -1 to 1). Above and
    // below it the column keeps the colour of the picture's edge there.
    static float3 column(float x, float y, float blur, float2 at, texture2d<float> picture, constant U &u) {
        constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge);
        float chord = sqrt(max(1.0f - x * x, 0.0f)) * u.ringFrom;
        // Each pixel takes its samples at slightly different heights: a smooth smear, not a stack of copies.
        float shift = fract(52.9829189f * fract(dot(at, float2(0.06711056f, 0.00583715f))));
        float coarse = clamp(log2(blur * 224.0f / 10.0f + 1.0f), 0.0f, 5.0f);
        float3 sum = 0.0f;
        for (float i = 0.0f; i < 10.0f; i += 1.0f) {
            float h = clamp(y + ((i + shift) / 10.0f - 0.5f) * 2.0f * blur, -chord, chord);
            float4 t = picture.sample(s, float2(x, -h) / u.ringFrom * 0.5f + 0.5f, level(coarse));
            sum += t.rgb + 0.11f * (1.0f - t.a);
        }
        return sum / 10.0f;
    }

    // A colour made into light: its hue kept and lifted, so a dark part of the picture is a dim
    // coloured strand and not a missing one.
    static float3 alight(float3 c) {
        float grey = dot(c, float3(0.299f, 0.587f, 0.114f));
        c = clamp(mix(float3(grey), c, 1.8f), 0.0f, 1.0f);
        float top = max(max(c.r, c.g), max(c.b, 0.001f));
        return (c / top) * clamp(top, 0.3f, 0.82f);
    }

    // One sheet of strands at one distance from the camera.
    static float3 strands(float2 p, float depth, float count, float sheet, float2 at, texture2d<float> picture, constant U &u) {
        float grow = exp(u.zoom * depth);
        float xw = p.x / grow;
        float cell = 2.0f * u.radius / count;
        float mine = floor(xw / cell);
        float disc = u.radius * exp(u.zoom);
        float3 sum = 0.0f;
        for (float k = -1.0f; k <= 1.0f; k += 1.0f) {
            float id = mine + k;
            float key = id * 7.13f + sheet * 311.7f;
            float xs = (id + 0.5f + (chance(key, u) - 0.5f) * 0.86f) * cell;
            // Only as wide as the picture, and none dead ahead: that one would never leave.
            float inside = smooth_(u.radius * 1.02f, u.radius * 0.8f, abs(xs)) * step(cell * 0.3f, abs(xs));
            if (inside <= 0.0f) continue;
            float dx = abs(xw - xs) * grow;
            float away = abs(xs) * grow;
            float core = (0.0007f + 0.0011f * chance(key + 1.7f, u)) * (0.7f + 0.5f * depth) * (1.0f + u.speed * away * 0.4f);
            float halo = core * (4.0f + 5.0f * chance(key + 2.3f, u));
            float bright = 0.3f + 0.7f * pow(chance(key + 3.1f, u), 1.6f);
            float early = mix(u.ignite, smooth_(0.05f, 0.95f, u.comb), u.hasPicture);
            float lit = smooth_(chance(key + 4.9f, u) * 0.45f, 1.0f, early * 1.45f);
            float reach = lit * (0.45f + 1.2f * chance(key + 5.5f, u)) * (1.0f + u.zoom * 0.6f);
            float along = smooth_(reach, reach * 0.35f, abs(p.y)) * (1.0f - 0.35f * smooth_(0.2f, 0.6f, abs(p.y)));
            if (lit <= 0.0f || along <= 0.0f) continue;
            float3 hue = pick(chance(key + 6.7f, u), u);
            if (u.hasPicture > 0.5f && u.tint < 1.0f) {
                float3 own = alight(column(clamp(xs / u.radius, -0.97f, 0.97f), p.y / disc, 1.1f, at, picture, u));
                hue = mix(own, hue, u.tint);
            }
            float c = exp(-(dx * dx) / (core * core));
            float h = exp(-dx / halo);
            // The smear spreads the same light over more of the frame, so it dims as it widens; packed
            // together in the picture the strands would add up to one white bar, so they start dimmer.
            float spread = 1.0f / sqrt(1.0f + u.speed * away * 0.4f);
            float apart = clamp(0.24f + 0.2f * grow, 0.24f, 1.0f);
            float hot = mix(0.45f, 0.3f, u.hasPicture);
            sum += inside * lit * along * bright * spread * apart * (mix(hue, float3(1.0f), hot) * c * 1.5f + hue * h * 0.42f);
        }
        return sum;
    }

    // How much of the picture is left here as its columns narrow: all of it at first, then only what
    // lies on a strand of the middle sheet.
    static float combed(float2 p, constant U &u) {
        float grow = exp(u.zoom);
        float xw = p.x / grow;
        float cell = 2.0f * u.radius / 46.0f;
        float mine = floor(xw / cell);
        float best = 0.0f;
        for (float k = -1.0f; k <= 1.0f; k += 1.0f) {
            float id = mine + k;
            float xs = (id + 0.5f + (chance(id * 7.13f + 623.4f, u) - 0.5f) * 0.86f) * cell;
            float dx = abs(xw - xs) * grow;
            float wide = mix(cell * grow * 0.8f, 0.0022f, u.comb);
            best = max(best, exp(-(dx * dx) / (wide * wide)));
        }
        return mix(1.0f, best, smooth_(0.0f, 0.35f, u.comb));
    }

    fragment float4 entry(float4 at [[position]], constant U &u [[buffer(0)]], texture2d<float> picture [[texture(0)]]) {
        float2 p = float2(at.x - 0.5f * u.size.x, 0.5f * u.size.y - at.y) / u.size.y;
        float r = length(p);
        float disc = u.radius * exp(u.zoom);
        float3 light = strands(p, 0.72f, 34.0f, 1.0f, at.xy, picture, u) * 0.6f
            + strands(p, 1.0f, 46.0f, 2.0f, at.xy, picture, u)
            + strands(p, 1.38f, 26.0f, 3.0f, at.xy, picture, u) * 0.85f;

        // Without a picture the profile's circle turns into a ball of light.
        float ball = disc * 0.95f;
        float3 warm = mix(u.palette[0].rgb, float3(1.0f), 0.55f);
        float thin = 1.0f / (1.0f + ball * ball / 0.03f);
        light += warm * u.glow * (1.0f - u.hasPicture) * thin * (exp(-(r * r) / (ball * ball)) * 0.9f + exp(-r / (ball * 2.4f)) * 0.3f);

        // The hit: the whole frame lifts for a moment, most in the middle.
        light += mix(u.palette[0].rgb, float3(1.0f), 0.6f) * u.flash * (0.07f + 0.5f * exp(-r * r * 5.0f));
        // Where light piles up it runs to white instead of clipping to a flat colour.
        light = 1.0f - exp(-light * u.light * 1.35f);

        // The picture itself, and its columns drawn out above and below.
        if (u.hasPicture > 0.5f && u.shown > 0.0f) {
            float2 a = p / disc;
            float x = clamp(a.x, -1.0f, 1.0f);
            float beyond = max(abs(a.y) - sqrt(max(1.0f - x * x, 0.0f)), 0.0f);
            // Each column goes its own distance, so their ends are ragged like things shooting out.
            float slot = floor(p.x / exp(u.zoom) / (2.0f * u.radius / 46.0f));
            float far = u.stretch * (1.0f + 3.8f * chance(slot * 7.13f + 628.9f, u));
            float carry = abs(a.x) < 1.0f ? exp(-beyond / (far + 0.0005f)) : 0.0f;
            // It melts upright: by the time its columns narrow, each is one even colour.
            float3 c = column(x, a.y, u.stretch * 1.15f, at.xy, picture, u);
            float ring = smooth_(u.ringFrom - 0.012f, u.ringFrom + 0.012f, length(a)) * step(length(a), 1.0f);
            c = mix(c, u.ring.rgb, ring * (1.0f - smooth_(0.0f, 0.2f, u.stretch)));
            float lum = dot(c, float3(0.299f, 0.587f, 0.114f));
            c += c * smooth_(0.7f, 1.0f, lum) * u.flare * 0.35f;
            c = mix(c, alight(c), max(u.comb, u.stretch * 0.6f));
            float held = carry * combed(p, u) * u.shown;
            light = light * (1.0f - held * (1.0f - u.comb)) + c * held;
        }
        float seen = max(light.r, max(light.g, light.b));
        // Over the black it is simply shown; where the black has lifted it is laid over the app as light.
        return float4(min(light, float3(1.0f)), max(u.cover, min(seen, 1.0f)));
    }
    """
}
