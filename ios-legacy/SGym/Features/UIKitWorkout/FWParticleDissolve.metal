#include <metal_stdlib>
using namespace metal;

struct DissolveUniforms {
    float4 dimensions; // viewport width/height, snapshot width/height (points)
    float4 grid;       // padding x/y, tile size, columns
    float4 timing;     // elapsed, duration
};
struct DissolveVertex {
    float4 position [[position]];
    float2 uv;
    float opacity;
};

float dissolveNoise(float seed) { return fract(sin(seed * 12.9898f + 78.233f) * 43758.5453f); }

vertex DissolveVertex fwDissolveVertex(uint vertexID [[vertex_id]], uint particle [[instance_id]],
                                    constant DissolveUniforms &u [[buffer(0)]]) {
    const float2 corners[] = {float2(0,0), float2(1,0), float2(0,1),
                              float2(1,0), float2(1,1), float2(0,1)};
    uint columns = uint(u.grid.w);
    float2 origin = float2(particle % columns, particle / columns) * u.grid.z;
    float2 size = min(float2(u.grid.z), u.dimensions.zw - origin);
    float seed = float(particle) + 1;
    float noise = dissolveNoise(seed);
    // A short left-to-right sweep, followed by a gentle upward scatter.
    float delay = (origin.x / u.dimensions.z) * 0.14f + noise * 0.035f;
    float progress = clamp((u.timing.x - delay) / (u.timing.y - 0.175f), 0.0f, 1.0f);
    float2 corner = corners[vertexID];
    float2 center = origin + size * 0.5f;
    float2 drift = float2(-8 + noise * 30, -8 - dissolveNoise(seed + 17) * 24);
    float2 point = center + (corner - 0.5f) * size * (1 - progress * 0.8f)
        + drift * (1 - pow(1 - progress, 2.0f)) + u.grid.xy;
    DissolveVertex out;
    out.position = float4(point.x / u.dimensions.x * 2 - 1,
                          1 - point.y / u.dimensions.y * 2, 0, 1);
    out.uv = (origin + corner * size) / u.dimensions.zw;
    out.opacity = 1 - smoothstep(0.05f, 1.0f, progress);
    return out;
}

fragment float4 fwDissolveFragment(DissolveVertex in [[stage_in]], texture2d<float> snapshot [[texture(0)]]) {
    constexpr sampler linearSampler(filter::linear, address::clamp_to_edge);
    // Snapshot pixels are premultiplied; fade RGB and alpha together.
    return snapshot.sample(linearSampler, in.uv) * in.opacity;
}
