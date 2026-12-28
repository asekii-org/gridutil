
[[vk::binding(0)]]
uniform Sampler2D grid_color;
[[vk::binding(1)]]
uniform Sampler2D grid_backbuffer;
[[vk::binding(2)]]
uniform Sampler2D grid_a;
[[vk::binding(3)]]
uniform Sampler2D grid_b;
[[vk::binding(4)]]
uniform Sampler2D grid_persist;

[shader("fragment")]
float4 grid_main(float4 grid_position : SV_Position) : SV_Target
{
    let one = float2(1.0f);
    let max_pos = one - 0.5f / grid_params.size;
    let viewport = grid_params.viewport;
    KittyTextures t;
    t.backbuffer = KittyTexture(grid_backbuffer, one, max_pos);
    t.a = KittyTexture(grid_a, one, max_pos);
    t.b = KittyTexture(grid_b, one, max_pos);
    t.persist = KittyTexture(grid_persist, one, max_pos);
    t.pos = (grid_position.xy / grid_params.size - viewport.xy) / viewport.zw;
    t.viewport = viewport;
    t.animation_progress = grid_params.progress;
    t.group = grid_params.group;
    // targets hold premultiplied alpha, a shader sees straight alpha
    let source = grid_params.source;
    var color = grid_color.Sample(source.xy + t.pos * source.zw);
    color.rgb = color.a > 0.0f ? color.rgb / color.a : float3(0.0f);
    color = fragment_main(color, t, grid_params.data);
    color.a = saturate(color.a);
    return float4(color.rgb * color.a, color.a);
}
