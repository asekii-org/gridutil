---
title: Embedding
description: Draw a surface into an OpenGL framebuffer or into dma-bufs, and know when to draw.
tags: [opengl, dma-buf, damage, threads]
---

# Embedding

|           | Draws into                           | For                              |
|-----------|--------------------------------------|----------------------------------|
| `Surface` | a framebuffer of your OpenGL context | games, editors, GL toolkits      |
| `Buffers` | dma-bufs, readable as pixels         | Wayland, Vulkan, everything else |

## In an OpenGL program

The context must be OpenGL 4.3 core or later, and current around `draw` and
`close`. The other calls need no context.

```crystal
surface.resize(width, height, scale) # device pixels, device pixels per logical pixel
damage = surface.draw(framebuffer, age)
```

- *framebuffer* is 0 for the window's. *age* tells how many draws ago it got the
  frame it holds, as `EGL_EXT_buffer_age` reports; 0 when unknown, which draws
  all of it.
- `draw` returns the rectangles that changed, top row first, or nil for all.
- `draw` changes GL state: set yours again afterwards.
- GL functions are found through EGL. Elsewhere, load them first; *name* is a C
  string, a `Pointer(UInt8)`:

```crystal
GridUtil::Render::GL.load { |name| my_proc_address(name) }
```

## With buffers

```crystal
buffers = GridUtil::Buffers.new(surface)
if frame = buffers.draw # nil: nothing changed, or all buffers are out
  frame.pixels          # straight RGBA, top row first
  frame.planes          # or dma-bufs, premultiplied: fd, offset, stride
  buffers.recycle(frame)
end
buffers.close # closes the surface too
```

Give each frame back with `recycle` once it is off the screen. A surface drawn by
`Buffers` must not be drawn elsewhere.

## When to draw

`timeout` returns the milliseconds until the next `draw` is due: 0 when
something changed, nil when nothing will until you write. Wait for your own
events that long, then draw.

While all buffers are out, `Buffers#draw` returns nil and `timeout` stays 0. Wait
for the next `recycle` then, or the loop spins.

## Threads

Use all surfaces of a process on one thread: they share one atlas of glyph
outlines. Only `Buffers#recycle` may be called from any thread.
