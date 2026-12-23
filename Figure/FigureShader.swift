// The drawing code that runs on the graphics chip. Every pixel keeps the nearest surface (a depth buffer), so a hand
// in front of a bar is always in front of it and nothing can flicker; the muscle colors are part of the skin itself.
//
// It's kept as text and compiled when first needed, so the build doesn't depend on Xcode's separate Metal toolchain.

enum FigureShader {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct SkinVertex {
        short p[4];      // place at rest, and how hollow the surface is there
        short n[4];      // which way it faces, and what it's made of (+ how much it stretches × 16)
        uchar b[4];      // the bones it follows
        uchar w[4];      // and how much
        uchar m[12];     // which muscles it belongs to; the last is a tint (brows, irises)
    };

    struct GearVertex {
        float p[3];
        float n[3];
        uint tag;        // moving part, material << 8, and how thick a round bar or cable is << 16 (in tenths of a millimeter)
    };

    // Matches FigureScene.uniforms in FigureGear.swift.
    struct Scene {
        float4x4 clip;
        float4 eye;           // and the floor's center, z
        float4 key;           // toward the main light; strength
        float4 fill;
        float4 sky;           // light from above; edge light strength
        float4 ground;        // light from below; the floor's center, x
        float4 info;          // body shadow shapes, all shadow shapes, floor radius, floor shadow strength
        float4 paint[10];     // two muscles each: how much it shows as the main one, as a helper
        float4 tone[2];       // their two colors
        float4 cloth[8];      // skin, shorts, shoe, sole, hair, eye, sock
        float4 gear[16];
        float4 shape[96];     // shadow shapes: end a and radius, end b
        float4 grain;         // how big a pixel is one centimeter away
    };

    // `centroid`: at the edge of a shape the color is taken where the shape really is, not from beside it.
    struct Paint {
        float4 position [[position]];
        float3 world [[centroid_perspective]];
        float3 normal [[centroid_perspective]];
        float4 color [[centroid_perspective]];      // and gloss
        float open [[centroid_perspective]];        // how much light gets in here (0 = tucked away)
        float main [[centroid_perspective]];        // how much this is the main muscle, a helping one
        float help [[centroid_perspective]];
        float hollow [[centroid_perspective]];
    };

    static float3 spin(float4 q, float3 v) {
        float3 t = 2.0 * cross(q.xyz, v);
        return v + q.w * t + cross(q.xyz, t);
    }

    // How much of the sky a rounded limb from a to b hides from a surface point.
    static float hides(float3 p, float3 n, float4 a, float4 b) {
        float3 ab = b.xyz - a.xyz;
        float t = clamp(dot(p - a.xyz, ab) / max(dot(ab, ab), 0.001), 0.0, 1.0);
        float3 d = a.xyz + ab * t - p;
        float r = mix(a.w, b.w, t);
        float l = max(length(d), 0.001);
        float k = min(r / l, 1.0);
        return clamp(dot(n, d) / l * 0.75 + 0.25, 0.0, 1.0) * k * k;
    }

    // How much of the main light it blocks (soft edges).
    static float blocks(float3 p, float3 l, float4 a, float4 b) {
        float3 ab = b.xyz - a.xyz, pa = p - a.xyz;
        float ab2 = max(dot(ab, ab), 0.001), al = dot(ab, l), pl = dot(pa, l), pb = dot(pa, ab);
        float den = max(ab2 - al * al, 0.001);
        float t = clamp((pb - al * pl) / den, 0.0, 1.0);
        float3 c = a.xyz + ab * t - p;
        float along = dot(c, l);
        if (along <= 0.0) { return 0.0; }
        float off = length(c - l * along);
        float r = mix(a.w, b.w, t);
        float soft = 2.0 + along * 0.16;
        return (1.0 - smoothstep(r - soft, r + soft, off)) * smoothstep(0.0, r, along);
    }

    vertex Paint figure_skin(uint id [[vertex_id]],
                             const device SkinVertex *verts [[buffer(0)]],
                             constant Scene &s [[buffer(1)]],
                             constant float4 *bones [[buffer(2)]],
                             constant uint *kin [[buffer(3)]]) {
        const device SkinVertex &v = verts[id];
        float3 p = float3(float(v.p[0]), float(v.p[1]), float(v.p[2])) * (128.0 / 32767.0) + float3(0.0, 90.0, 0.0);
        float3 n = float3(float(v.n[0]), float(v.n[1]), float(v.n[2])) / 32767.0;
        // Blend the bones as whole movements (turn and shift together), so joints keep their volume when they bend.
        float4 q = float4(0.0), d = float4(0.0);
        float4 first = bones[int(v.b[0]) * 2];
        float own[4];
        for (int i = 0; i < 4; i++) {
            float w = float(v.w[i]) / 255.0;
            own[i] = w;
            float4 qi = bones[int(v.b[i]) * 2];
            float k = dot(qi, first) < 0.0 ? -w : w;
            q += qi * k;
            d += bones[int(v.b[i]) * 2 + 1] * k;
        }
        float l = max(length(q), 0.0001);
        q = q / l;
        d = d / l;
        float3 world = spin(q, p) + 2.0 * (q.w * d.xyz - d.w * q.xyz + cross(q.xyz, d.xyz));
        float3 normal = normalize(spin(q, n));
        // Around the armpit the skin pulls straight between the arm and the ribs.
        float pull = float(int(v.n[3]) >> 4) / 255.0;
        if (pull > 0.0) {
            float3 flat = float3(0.0), facing = float3(0.0);
            for (int i = 0; i < 4; i++) {
                float4 qi = bones[int(v.b[i]) * 2], di = bones[int(v.b[i]) * 2 + 1];
                flat += (spin(qi, p) + 2.0 * (qi.w * di.xyz - di.w * qi.xyz + cross(qi.xyz, di.xyz))) * own[i];
                facing += spin(qi, n) * own[i];
            }
            world = mix(world, flat, pull);
            normal = normalize(mix(normal, facing, pull));
        }

        // Soft shade where other parts of the body are close (arm against the ribs, chin over the chest).
        float open = 1.0;
        int count = int(s.info.x);
        for (int c = 0; c < count; c++) {
            float mine = 0.0;
            for (int i = 0; i < 4; i++) { mine += own[i] * float((kin[int(v.b[i])] >> uint(c)) & 1u); }
            open *= 1.0 - 0.75 * (1.0 - mine) * hides(world, normal, s.shape[c * 2], s.shape[c * 2 + 1]);
        }
        open *= 1.0 - 0.45 * (1.0 - smoothstep(0.0, 14.0, world.y)) * clamp(0.5 - normal.y * 0.5, 0.0, 1.0);

        int material = int(v.n[3]) & 15;
        float4 base = s.cloth[material];
        float tint = float(v.m[11]) / 255.0;
        float3 color = mix(base.rgb, s.cloth[4].rgb * (material == 5 ? 0.35 : 1.0), tint);
        float hollow = float(v.p[3]) / 32767.0;
        float deep = clamp(0.62 + hollow * 0.76, 0.6, 1.12);
        color = color * deep;
        float main = 0.0, help = 0.0;
        for (int m = 0; m < 11; m++) {
            float k = float(v.m[m]) / 255.0;
            float4 share = s.paint[m / 2];
            main += k * (m % 2 == 0 ? share.x : share.z);
            help += k * (m % 2 == 0 ? share.y : share.w);
        }

        Paint o;
        o.position = s.clip * float4(world.x, world.y, world.z, 1.0);
        o.world = world;
        o.normal = normal;
        o.color = float4(color.x, color.y, color.z, base.w);
        o.open = open;
        o.main = main;
        o.help = help;
        o.hollow = deep;
        return o;
    }

    vertex Paint figure_gear(uint id [[vertex_id]],
                             const device GearVertex *verts [[buffer(0)]],
                             constant Scene &s [[buffer(1)]],
                             constant float4x4 *parts [[buffer(2)]]) {
        const device GearVertex &v = verts[id];
        int part = int(v.tag & 255u), material = int((v.tag >> 8u) & 255u);
        float4 w = parts[part] * float4(v.p[0], v.p[1], v.p[2], 1.0);
        float4 n = parts[part] * float4(v.n[0], v.n[1], v.n[2], 0.0);
        float3 normal = normalize(n.xyz);
        float4 color = s.gear[material];
        // A bar or cable about as thin as a pixel would shimmer as it moves. From far away it's drawn a little thicker, and
        // in one even shade.
        float thin = float(v.tag >> 16u) / 100.0;
        if (thin > 0.0) {
            float4 there = s.clip * w;
            float grain = there.w * s.grain.x;
            w = w + float4(normal.x, normal.y, normal.z, 0.0) * max(0.0, grain - thin);
            float even = 1.0 - smoothstep(0.8, 2.2, thin / grain);
            float3 out = normalize(s.eye.xyz - w.xyz);
            normal = normalize(mix(normal, out, even * 0.9));
            color.w = color.w * (1.0 - even);
        }
        Paint o;
        o.position = s.clip * w;
        o.world = w.xyz;
        o.normal = normal;
        o.color = color;
        o.open = 1.0;
        o.main = 0.0;
        o.help = 0.0;
        o.hollow = 1.0;
        return o;
    }

    static float3 lit(Paint in, constant Scene &s, float open) {
        float3 n = normalize(in.normal);
        float3 v = normalize(s.eye.xyz - in.world);
        float gloss = in.color.w;
        float up = n.y * 0.5 + 0.5;
        float3 light = mix(s.ground.rgb, s.sky.rgb, up) * open;
        float wrap = clamp((dot(n, s.key.xyz) + 0.22) / 1.22, 0.0, 1.0);
        light += float3(1.0, 0.985, 0.96) * (s.key.w * wrap * mix(open, 1.0, 0.45));
        light += float3(0.90, 0.95, 1.0) * (s.fill.w * clamp(dot(n, s.fill.xyz) * 0.6 + 0.4, 0.0, 1.0) * open);
        float3 c = in.color.rgb * light;
        float3 h = normalize(s.key.xyz + v);
        float shine = pow(clamp(dot(n, h), 0.0, 1.0), mix(14.0, 90.0, gloss));
        c += float3(1.0) * (shine * gloss * 0.55 * open);
        float edge = pow(1.0 - clamp(dot(n, v), 0.0, 1.0), 3.0);
        c += float3(1.0) * (edge * s.sky.w * (0.35 + 0.65 * up) * open);
        c += in.color.rgb * (max(in.main, in.help) * 0.16);
        // A gentle roll-off instead of hard white, then display gamma.
        c = c / (1.0 + max(max(c.x, c.y), c.z) * 0.18) * 1.12;
        return pow(clamp(c, 0.0, 1.0), float3(1.0 / 2.2));
    }

    fragment float4 figure_skin_color(Paint in [[stage_in]], constant Scene &s [[buffer(1)]]) {
        // The muscle colors end in a clean line, wherever the triangles are.
        float w = 0.10 + min(0.3, fwidth(in.main) + fwidth(in.help));
        float a = smoothstep(0.46 - w, 0.46 + w, in.main), b = smoothstep(0.46 - w, 0.46 + w, in.help) * (1.0 - a);
        float3 skin = in.color.rgb;
        skin = mix(skin, s.tone[1].rgb * in.hollow, b * s.tone[1].w);
        skin = mix(skin, s.tone[0].rgb * in.hollow, a * s.tone[0].w);
        in.color = float4(skin.x, skin.y, skin.z, in.color.w);
        in.main = a;
        in.help = b;
        float3 c = lit(in, s, in.open);
        return float4(c.x, c.y, c.z, 1.0);
    }

    // Equipment darkens softly where the body touches it. `fade` is below 1 for a weight plate turned toward the
    // viewer, so it never hides the exercise.
    fragment float4 figure_gear_color(Paint in [[stage_in]], constant Scene &s [[buffer(1)]], constant float &fade [[buffer(3)]]) {
        float3 n = normalize(in.normal);
        float open = 1.0;
        int count = int(s.info.x);
        for (int c = 0; c < count; c++) {
            open *= 1.0 - 0.8 * hides(in.world, n, s.shape[c * 2], s.shape[c * 2 + 1]);
        }
        open *= 1.0 - 0.4 * (1.0 - smoothstep(0.0, 10.0, in.world.y)) * clamp(0.5 - n.y * 0.5, 0.0, 1.0);
        float3 c = lit(in, s, open);
        return float4(c.x * fade, c.y * fade, c.z * fade, fade);
    }

    // The floor is only a shadow: soft and dark where something stands on it, fading out toward its edge and toward the
    // edges of the picture. (Without that, the long shadow of a bar held up high ends in a straight line.)
    vertex Paint figure_floor(uint id [[vertex_id]], constant Scene &s [[buffer(1)]]) {
        float r = s.info.z;
        float x = (id == 1u || id == 2u || id == 4u) ? r : -r;
        float z = (id == 2u || id == 4u || id == 5u) ? r : -r;
        Paint o;
        o.world = float3(x + s.ground.w, 0.0, z + s.eye.w);
        o.position = s.clip * float4(o.world.x, 0.0, o.world.z, 1.0);
        o.normal = float3(0.0, 1.0, 0.0);
        o.color = float4(0.0);
        o.open = 1.0;
        o.main = 0.0;
        o.help = 0.0;
        o.hollow = 1.0;
        return o;
    }

    fragment float4 figure_floor_color(Paint in [[stage_in]], constant Scene &s [[buffer(1)]]) {
        float x = (in.world.x - s.ground.w) / s.info.z, z = (in.world.z - s.eye.w) / s.info.z;
        float near = 1.0 - smoothstep(0.5, 1.0, sqrt(x * x + z * z));
        float4 at = s.clip * float4(in.world.x, 0.0, in.world.z, 1.0);
        near *= (1.0 - smoothstep(0.72, 1.0, abs(at.x) / at.w)) * (1.0 - smoothstep(0.92, 1.0, -at.y / at.w));
        if (near <= 0.0) { return float4(0.0); }
        float open = 1.0, sun = 1.0;
        int count = int(s.info.y);
        for (int c = 0; c < count; c++) {
            open *= 1.0 - 0.85 * hides(in.world, float3(0.0, 1.0, 0.0), s.shape[c * 2], s.shape[c * 2 + 1]);
            sun *= 1.0 - blocks(in.world, s.key.xyz, s.shape[c * 2], s.shape[c * 2 + 1]);
        }
        float shade = (1.0 - open) * 0.75 + (1.0 - sun) * 0.38;
        return float4(0.0, 0.0, 0.0, clamp(shade * s.info.w, 0.0, 0.85) * near);
    }
    """
}
