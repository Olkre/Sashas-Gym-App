#include <metal_stdlib>
using namespace metal;

// The Start session sweep (see StartSessionWave.swift). One full-screen pass:
// a frozen Home sits above a wide wall of fire rising past the Start bar.
// Home scorches and burns away along a flickering edge; behind it the overlay
// is clear, so the real workout screen below shows through the flames.

struct WaveUniforms {
    float4 view;  // width, height (points), time (s), workout screen ready (0 or 1)
    float4 dome;  // centre x, top of the rim, radius x, radius y (points)
    float4 look;  // flame trail length (points), colour opacity, max blur (mip level), unused
    float4 warp;  // bulge (points), haze (points), unused, unused
};

struct WaveVertex {
    float4 position [[position]];
    float2 uv;
};

vertex WaveVertex waveVertex(uint id [[vertex_id]]) {
    // One triangle that covers the screen.
    float2 p = float2((id << 1) & 2, id & 2);
    WaveVertex out;
    out.position = float4(p.x * 2 - 1, 1 - p.y * 2, 0, 1);
    out.uv = p;
    return out;
}

/// Estimated distance ahead of the arched edge in screen points. Measuring in
/// points keeps the flame band narrow even when the arc is wide.
static float rimDistance(float2 p, constant WaveUniforms &u) {
    float x = clamp((p.x - u.dome.x) / u.dome.z, -1.0, 1.0);
    float rimY = u.dome.y + u.dome.w * (1.0 - sqrt(1.0 - x * x));
    return rimY - p.y;
}

/// Flame tips, a white-hot rim, then orange and red embers on the Session side.
static float4 waveColor(float s) {
    const float stops[9] = {-0.9, 0.0, 0.25, 0.45, 0.62, 0.74, 0.84, 0.93, 1.02};
    const float4 colors[9] = {
        float4(0.35, 0.05, 0.02, 0.00),
        float4(0.35, 0.05, 0.02, 0.00),
        float4(0.60, 0.08, 0.03, 0.22),
        float4(0.88, 0.18, 0.04, 0.58),
        float4(1.00, 0.36, 0.06, 0.82),
        float4(1.00, 0.58, 0.12, 0.92),
        float4(1.00, 0.90, 0.52, 0.98),
        float4(1.00, 0.70, 0.22, 0.72),
        float4(1.00, 0.45, 0.08, 0.00),
    };
    if (s <= stops[0] || s >= stops[8]) return float4(0);
    for (int i = 0; i < 8; i++) {
        if (s <= stops[i + 1]) {
            float t = smoothstep(stops[i], stops[i + 1], s);
            return mix(colors[i], colors[i + 1], t);
        }
    }
    return float4(0);
}

static float hash(float2 p) {
    return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453);
}

static float valueNoise(float2 p) {
    float2 i = floor(p), f = fract(p);
    float2 w = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + float2(1, 0)), w.x),
               mix(hash(i + float2(0, 1)), hash(i + float2(1, 1)), w.x), w.y);
}

/// Flame noise, 0…1: tall tongues that rise and lick sideways over time.
static float flames(float2 p, float time) {
    float2 q = float2(p.x / 34.0, p.y / 78.0 + time * 1.9);
    q.x += sin(q.y * 1.7 + time * 2.3) * 0.35;
    float n = valueNoise(q) * 0.55;
    n += valueNoise(q * 2.1 + float2(5.2, time * 1.3)) * 0.3;
    n += valueNoise(q * 4.3 + float2(1.7, time * 2.6)) * 0.15;
    return n;
}

/// A soft blur from the mip chain, with four extra taps so it doesn't look blocky.
static float4 blurred(texture2d<float> image, sampler s, float2 uv, float lod, float2 texel) {
    if (lod <= 0.01) return image.sample(s, uv, level(0));
    float2 step = texel * exp2(lod) * 0.6;
    float4 sum = image.sample(s, uv, level(lod)) * 2;
    sum += image.sample(s, uv + float2(step.x, step.y), level(lod));
    sum += image.sample(s, uv + float2(-step.x, step.y), level(lod));
    sum += image.sample(s, uv + float2(step.x, -step.y), level(lod));
    sum += image.sample(s, uv + float2(-step.x, -step.y), level(lod));
    return sum / 6;
}

fragment float4 waveFragment(WaveVertex in [[stage_in]],
                             constant WaveUniforms &u [[buffer(0)]],
                             texture2d<float> home [[texture(0)]]) {
    constexpr sampler linearSampler(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float2 size = u.view.xy;
    float2 p = in.uv * size;
    float time = u.view.z;
    float distance = rimDistance(p, u);
    bool ready = u.view.w > 0.5;
    if (ready && distance < -u.look.x - 16.0) return float4(0);
    if (distance > 40.0 || (!ready && u.look.y == 0.0)) {
        return float4(home.sample(linearSampler, in.uv, level(0)).rgb, 1.0);
    }

    // The same ragged contour drives the reveal and the white-hot rim.
    float n = flames(p, time);
    float edgeDistance = distance - (n - 0.5) * 28.0;
    float homeMask = ready ? smoothstep(-1.0, 1.0, edgeDistance) : 1.0;

    // Heat only distorts Home close to the edge, so it stays crisp until it burns.
    float heat = (1.0 - smoothstep(0.0, 24.0, abs(edgeDistance))) * u.look.y;
    float bulge = heat * u.warp.x;
    float2 shimmer = float2(valueNoise(p / 18.0 + float2(0, time * 5.0)),
                            valueNoise(p / 18.0 + float2(7.3, time * 5.0))) - 0.5;
    float2 offset = float2(0, -bulge) + shimmer * heat * u.warp.y;
    float2 homeTexel = 1.0 / float2(home.get_width(), home.get_height());
    float3 homeColor = blurred(home, linearSampler, (p - offset) / size, u.look.z * 0.5 * heat, homeTexel).rgb;
    homeColor = mix(homeColor, float3(0.32, 0.10, 0.03), heat * 0.55);

    float phase = 0.84 + edgeDistance / (edgeDistance > 0.0 ? 85.0 : u.look.x / 0.84);
    float4 tintHere = waveColor(phase);
    float tint = clamp(tintHere.a * u.look.y * (0.7 + 0.6 * n), 0.0, 1.0);
    float3 fire = min(tintHere.rgb * (0.85 + 0.35 * n), 1.0);

    // Premultiply both layers. Behind the embers, the live workout is clear.
    return float4(fire, 1.0) * tint + float4(homeColor, 1.0) * homeMask * (1.0 - tint);
}

struct BadgeUniforms {
    float4 view;     // width, height (points), time (s), change from the old count 0 … to the new 1
    float4 numbers;  // where the count sits: min x, min y, max x, max y (0…1)
    float4 phase;    // time since it began forming, time since it began burning out (s; negative: not yet), unused…
};

/// The badge's stencil at `q` (red: letters, green: white outline, blue:
/// dark rim): what's left of the old count and what's come of the new one.
static float3 glyph(float2 q, float old, float young, texture2d<float> before, texture2d<float> after) {
    constexpr sampler s(filter::linear, address::clamp_to_zero);
    return max(before.sample(s, q).rgb * old, after.sample(s, q).rgb * young);
}

/// The streak badge: a sticker of the count and its caption, filled with
/// live fire. The letters' edges waver and tongues of fire climb off their
/// tops, outline and all, so the fire shapes them. It condenses out of the
/// sweep's fire. Then the digits that change catch: they flare up, char
/// and burn away from the bottom with a glowing edge, and the new ones rise
/// out of the flames white-hot and cool to the rest. Digits that stay the
/// same aren't touched.
fragment float4 badgeFire(WaveVertex in [[stage_in]],
                          constant BadgeUniforms &u [[buffer(0)]],
                          texture2d<float> before [[texture(0)]],
                          texture2d<float> after [[texture(1)]]) {
    float age = u.phase.x;
    if (age < 0.0) return float4(0);
    float2 size = u.view.xy;
    float2 p = in.uv * size;
    float time = u.view.z;
    float n = flames(p * 1.5, time * 1.5);
    float n2 = flames(p * 0.8 + float2(40.0, 0.0), time * 1.2);
    constexpr sampler soft(filter::linear, mip_filter::linear, address::clamp_to_zero);

    // Where the count changes: the two stencils differ there (softened, so
    // it covers a whole digit and its flames).
    float3 was = before.sample(soft, in.uv, level(3.5)).rgb;
    float3 now = after.sample(soft, in.uv, level(3.5)).rgb;
    float changing = clamp(length(was - now) * 4.0, 0.0, 1.0);

    // The change: the old digit flares (0…0.3), burns away from the bottom
    // up, gathering pace (0.1…0.55), and the new one rises out of the fire
    // behind it, quick at first and settling gently (0.3…1): first a haze
    // of flame, then solid.
    float change = u.view.w;
    float slotY = clamp((in.uv.y - u.numbers.y) / (u.numbers.w - u.numbers.y), 0.0, 1.0);
    float key = valueNoise(p / 9.0) * 0.45 + valueNoise(p / 3.5) * 0.15 + (1.0 - slotY) * 0.5;
    float burnT = clamp((change - 0.1) / 0.45, 0.0, 1.0);
    float riseT = clamp((change - 0.3) / 0.7, 0.0, 1.0);
    float burning = burnT * burnT * (3.0 - 2.0 * burnT) * 1.2 - key;
    float rising = (1.0 - pow(1.0 - riseT, 3.0)) * 1.45 - key;
    float oldLeft = 1.0 - smoothstep(0.0, 0.03, burning);
    float newCome = smoothstep(-0.05, 0.3, rising);
    float old = mix(1.0, oldLeft, changing);
    float young = mix(1.0, newCome, changing);
    float flareUp = changing * smoothstep(0.0, 0.2, change) * (1.0 - smoothstep(0.45, 0.7, change));
    float charring = changing * smoothstep(-0.2, 0.0, burning) * oldLeft * (1.0 - newCome);
    float emberLine = changing * exp(-pow(burning / 0.04, 2.0)) * (1.0 - newCome);
    float whiteHot = changing * smoothstep(-0.05, 0.1, rising) * (1.0 - smoothstep(0.1, 0.7, rising));
    // Ahead of it, a haze of flame in its shape.
    float ghost = changing * clamp(now.g * 2.5, 0.0, 1.0) * smoothstep(-0.35, -0.05, rising) * (1.0 - newCome);

    float2 waver = float2((n - 0.5) * 6.0, (n2 - 0.5) * 3.5) * (1.0 + flareUp * 0.8);
    float3 body = glyph((p + waver) / size, old, young, before, after);

    // Tongues: the stencil seen from a little below, so fire climbs off
    // every top edge (taller on a digit that's catching).
    float reach = 16.0 + (flareUp + whiteHot) * 26.0;
    float lift = pow(n2, 1.6) * reach;
    float2 below = p + float2((n - 0.5) * 8.0, lift);
    float licks = smoothstep(0.5 - flareUp * 0.2, 0.8, n) * (1.0 - lift / reach);
    float3 tongue = glyph(below / size, old, young, before, after) * licks;
    // Only the fire inside wavers and licks; the outline and shadow hold
    // still, and the fire stays within the outline.
    float3 still = glyph(p / size, old, young, before, after);
    float3 shape = float3(min(max(body.r, tongue.r), still.g), still.g, still.b);

    // Forming: loose fire and smoke drift where the badge will be, then the
    // shape condenses out of them, grain by grain.
    float2 drift = float2(sin(time * 1.3 + p.y * 0.05) * 6.0, -age * 12.0);
    float haze = before.sample(soft, (p + drift) / size, level(4.5)).g;
    float wisps = flames(p * 1.1 + float2(0.0, 20.0), time * 0.9);
    float gather = smoothstep(0.0, 0.12, age);
    float formed = smoothstep(0.05, 0.55, age);
    float grain = flames(p * 2.6 + float2(9.0, 3.0), time * 0.4);
    shape *= smoothstep(grain - 0.15, grain + 0.15, formed * 1.35);

    // Fire fill: yellow at the top, orange to red lower down, with darker
    // red flame streaks running up through it; brighter on a digit that's
    // flaring, charred black where it's burning, white-hot where it's new.
    float streak = flames(float2(p.x * 2.2, p.y * 0.9), time * 1.6);
    float heat = clamp(1.4 - in.uv.y * 1.05 + (streak - 0.5) * 0.8 + flareUp * 0.35, 0.0, 1.0);
    float3 fire = mix(float3(0.82, 0.08, 0.03), float3(1.0, 0.42, 0.05), smoothstep(0.1, 0.45, heat));
    fire = mix(fire, float3(1.0, 0.84, 0.22), smoothstep(0.5, 0.85, heat));
    fire = mix(fire, float3(1.0, 0.97, 0.85), clamp(whiteHot * 1.3, 0.0, 1.0));
    float3 outline = mix(float3(1.0, 0.98, 0.95), float3(1.0, 0.85, 0.6), flareUp * 0.6);

    float4 color = float4(float3(0.1, 0.03, 0.02), 1.0) * shape.b * 0.92;
    color = color * (1.0 - shape.g) + float4(outline, 1.0) * shape.g;
    color = color * (1.0 - shape.r) + float4(fire, 1.0) * shape.r;
    color.rgb = mix(color.rgb, float3(0.14, 0.09, 0.07) * color.a, clamp(charring * 1.2, 0.0, 0.92));
    float ember = emberLine * clamp(shape.g * 2.0 + 0.3, 0.0, 1.0);
    color += float4(float3(1.0, 0.55, 0.12) * ember, ember) * (1.0 - color.a * 0.5);

    // Loose fire before it has formed, and flames bursting off a digit as
    // it burns and as the new one rises.
    float smoke = clamp(haze * 2.5, 0.0, 1.0) * smoothstep(0.3, 0.75, wisps) * (1.0 - formed);
    float around = clamp(max(was.g, now.g) * 2.5, 0.0, 1.0);
    float burst = clamp((flareUp * 0.6 + emberLine * 1.4 + whiteHot * 0.6) * around + ghost * 0.9, 0.0, 1.0)
                  * smoothstep(0.4, 0.8, n);
    float loose = clamp(max(smoke, burst), 0.0, 1.0);
    float3 looseColor = mix(float3(0.95, 0.25, 0.04), float3(1.0, 0.7, 0.2), smoothstep(0.5, 0.9, wisps));
    color = color * (1.0 - loose) + float4(looseColor, 1.0) * loose;
    color *= gather;

    // Burning out: a ragged front climbs from the bottom, charring the
    // letters just ahead of it, with a glowing ember line; behind it
    // they're gone.
    float burnOut = u.phase.y;
    if (burnOut >= 0.0) {
        float t = burnOut / 0.8;
        float key = valueNoise(p / 15.0) * 0.5 + valueNoise(p / 5.0) * 0.2 + (1.0 - in.uv.y) * 0.45;
        float since = t * 1.45 - key;
        float charred = smoothstep(-0.14, 0.0, since);
        color.rgb = mix(color.rgb, float3(0.16, 0.11, 0.09) * color.a, charred * 0.9);
        float ember = exp(-pow(since / 0.035, 2.0)) * color.a;
        float intact = 1.0 - smoothstep(0.0, 0.02, since);
        color *= intact;
        color += float4(float3(1.0, 0.5, 0.12) * ember, ember) * (1.0 - intact * 0.5);
    }
    return color;
}
