#include <metal_stdlib>
using namespace metal;

struct Quad {
    float4 rectangle;
    float2 viewSize;
    float texelsPerPixel;
    float unused;
};

struct Fragment {
    float4 position [[position]];
    float2 uv;
};

vertex Fragment quadVertex(uint index [[vertex_id]], constant Quad &quad [[buffer(0)]]) {
    float2 corner = float2(index & 1, index >> 1);
    float2 pixel = quad.rectangle.xy + corner * quad.rectangle.zw;
    float2 clip = pixel / quad.viewSize * 2.0 - 1.0;
    return { float4(clip.x, -clip.y, 0, 1), corner };
}

constexpr sampler nearestSampler(filter::nearest, address::clamp_to_edge);
constexpr sampler linearSampler(filter::linear, address::clamp_to_edge);

static float3 sampleCatmullRom(texture2d<float> image, float2 uv) {
    float2 size = float2(image.get_width(), image.get_height());
    float2 position = uv * size;
    float2 center = floor(position - 0.5) + 0.5;
    float2 f = position - center;
    float2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f));
    float2 w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
    float2 w2 = f * (0.5 + f * (2.0 - 1.5 * f));
    float2 w3 = f * f * (-0.5 + 0.5 * f);
    float2 w12 = w1 + w2;
    float2 columns[3] = { (center - 1.0) / size, (center + w2 / w12) / size, (center + 2.0) / size };
    float2 weights[3] = { w0, w12, w3 };
    float3 color = 0;
    for (int y = 0; y < 3; y++) {
        for (int x = 0; x < 3; x++) {
            float2 point = float2(columns[x].x, columns[y].y);
            color += image.sample(linearSampler, point).rgb * weights[x].x * weights[y].y;
        }
    }
    return saturate(color);
}

static float3 sampleArea(texture2d<float> image, float2 uv, float texelsPerPixel) {
    float2 footprint = texelsPerPixel / float2(image.get_width(), image.get_height());
    float3 color = 0;
    for (int y = 0; y < 4; y++) {
        for (int x = 0; x < 4; x++) {
            float2 offset = (float2(x, y) + 0.5) / 4.0 - 0.5;
            color += image.sample(linearSampler, uv + offset * footprint).rgb;
        }
    }
    return color / 16.0;
}

fragment float4 desktopFragment(Fragment in [[stage_in]], constant Quad &quad [[buffer(0)]],
                                texture2d<float> desktop [[texture(0)]]) {
    if (abs(quad.texelsPerPixel - 1.0) < 0.0005) {
        return float4(desktop.sample(nearestSampler, in.uv).rgb, 1);
    }
    if (quad.texelsPerPixel > 1.0) {
        return float4(sampleArea(desktop, in.uv, quad.texelsPerPixel), 1);
    }
    return float4(sampleCatmullRom(desktop, in.uv), 1);
}

fragment float4 cursorFragment(Fragment in [[stage_in]], texture2d<float> cursor [[texture(0)]]) {
    return cursor.sample(linearSampler, in.uv);
}
