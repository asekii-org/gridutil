// src/gridutil/render/gpu/shaders/box.slang
// Rectangles with round corners and a border, edges smoothed over one pixel.
import common;

// `Box`'s fields in declaration order.
struct Instance
{
    [[vk::location(0)]] float4 rect : RECT;     // x, y, width, height in pixels.
    [[vk::location(1)]] float2 shape : SHAPE;   // Corner radius, border width.
    [[vk::location(2)]] float4 fill : FILL;     // Straight alpha.
    [[vk::location(3)]] float4 border : BORDER; // Straight alpha.
};

struct Varyings
{
    float4 position : SV_Position;
    float2 p : TEXCOORD;                    // From the center, in pixels.
    nointerpolation float4 shape : SHAPE;   // Half size, corner radius, border width.
    nointerpolation float4 fill : FILL;     // Premultiplied.
    nointerpolation float4 border : BORDER; // Premultiplied.
};

[shader("vertex")]
Varyings vertex_main(Instance a, uint id : SV_VertexID)
{
    float2 corner = float2(id & 1, id >> 1) * 2.0 - 1.0;
    float2 size = a.rect.zw * 0.5;
    Varyings o;
    o.p = corner * (size + 1.0);
    o.position = ndc(a.rect.xy + size + o.p + float2(view.border));
    o.shape = float4(size, a.shape);
    o.fill = premultiplied(a.fill);
    o.border = premultiplied(a.border);
    return o;
}

[shader("fragment")]
float4 fragment_main(Varyings v) : SV_Target
{
    float radius = v.shape.z;
    float2 q = abs(v.p) - v.shape.xy + radius;
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
    float inner = saturate(0.5 - d - v.shape.w);
    return lerp(v.border, v.fill, inner) * saturate(0.5 - d);
}
