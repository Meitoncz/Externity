#include <metal_stdlib>
using namespace metal;

struct PatternUniforms {
    float4 layout;    // kind (0 checker, 1 scene, 2 black), unused, width, height
    float4 levels;    // fixed level, adjustable level, saturation, headroom
};

vertex float4 patternVertex(uint id [[vertex_id]]) {
    return float4(id == 1 ? 3 : -1, id == 2 ? 3 : -1, 0, 1);
}

fragment half4 patternFragment(float4 position [[position]],
                               constant PatternUniforms &u [[buffer(0)]],
                               texture2d<float> sdr [[texture(0)]],
                               texture2d<float> gain [[texture(1)]]) {
    float2 size = u.layout.zw;
    if (u.layout.x > 1.5) { return half4(0, 0, 0, 1); }
    if (u.layout.x < 0.5) {
        // A centered square covering 10 % of the screen, the size HDR peaks are rated at.
        float2 extent = float2(sqrt(0.1 * size.x * size.y));
        float2 point = position.xy - (size - extent) / 2;
        if (any(point < 0) || any(point >= extent)) { return half4(0, 0, 0, 1); }
        float cell = extent.x / 8;
        int2 index = int2(point / cell);
        float level = (index.x + index.y) % 2 == 0 ? u.levels.x : u.levels.y;
        return half4(half3(level), 1);
    }
    // The same picture twice: SDR on the left, HDR on the right.
    float gap = size.x * 0.01;
    float2 extent = float2((size.x - 3 * gap) / 2, 0);
    extent.y = extent.x * sdr.get_height() / sdr.get_width();
    bool isHDR = position.x >= size.x / 2;
    float2 origin = float2(isHDR ? 2 * gap + extent.x : gap, size.y * 0.1);
    float2 uv = (position.xy - origin) / extent;
    if (any(uv < 0) || any(uv >= 1)) { return half4(0, 0, 0, 1); }

    constexpr sampler linear(filter::linear, mip_filter::linear);
    float3 color = sdr.sample(linear, uv).rgb;
    float limit = 1;
    if (isHDR) {
        color *= exp2(4 * gain.sample(linear, uv).r);
        limit = u.levels.w;
    }
    // Scale down instead of clipping channels, so highlights keep their hue.
    color *= min(1.0, limit / max(max(color.r, color.g), max(color.b, 1e-4)));
    // The color the panel shows once SaturationProfile is active: the inverse of moving primaries toward white.
    float saturation = u.levels.z;
    color = (color - saturation * (color.r + color.g + color.b) / 3) / (1 - saturation);
    return half4(half3(color), 1);
}
