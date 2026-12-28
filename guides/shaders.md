---
title: Shaders
description: Run custom Slang shaders over the picture, compiled with the program or loaded while it runs.
tags: [shaders, slang, animation]
---

# Shaders

Custom shaders run over the finished picture. They are written in
[Slang](https://shader-slang.org), in the format of
[kitty's](https://sw.kovidgoyal.net/kitty/custom-shaders/).

```hlsl
import kitty_custom_shader_types;

public float4 fragment_main(float4 color, KittyTextures t, KittyCustomShaderData d) {
    float edge = distance(t.pos, float2(0.5, 0.5));
    return float4(color.rgb * (1.0 - 0.6 * edge * edge), color.a);
}
```

## Compiled with your program

```crystal
surface.shaders = [GridUtil::Render::ShaderPipeline.embed("shaders/vignette.slang")]
```

The path is relative to the source file. The program then runs without `slangc`,
and a mistake in the shader fails the build.

## Loaded by a running program

```crystal
GridUtil::Render::ShaderPipeline.app = "myapp"
surface.shaders = [GridUtil::Render::ShaderPipeline.load("vignette")]
```

This finds `~/.config/myapp/shaders/vignette.pipeline` or `.slang`, and keeps the
result in `~/.cache/myapp/shaders`. It needs `slangc`: the one `SLANGC` names, one
beside the program, the one a build downloaded, or one on `PATH`.

## Events and the pointer

```crystal
surface.shader_event("user:rain")   # starts or stops groups that name it
surface.pointer = {120.0, 40.0}     # pixels; nil when it left
surface.cell_at(120, 40)            # follows shaders that move the picture
```

With shaders, each frame draws the whole surface. `timeout` counts the frames of
their animations.

tesserula's [guide](https://github.com/asekii-org/tesserula/blob/main/guides/shaders.md)
lists the directives of `.pipeline` files.
