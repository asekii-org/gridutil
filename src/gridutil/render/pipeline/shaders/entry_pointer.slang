
[shader("fragment")]
float4 grid_main(float4 grid_position : SV_Position) : SV_Target
{
    let pos = grid_position.xy / grid_params.size;
    return float4(pointer_map(pos, grid_params.data), 0.0f, 1.0f);
}
