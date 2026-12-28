# gridutil

An embeddable surface for Crystal, drawn on the GPU: a grid of styled text,
shapes, text and images at any pixel, and custom shaders. It draws into the
OpenGL framebuffer of your program, or into dma-bufs. No window, no input, no
terminal: [tesserula](https://github.com/asekii-org/tesserula) adds those.

## Installation

```yaml
dependencies:
  gridutil:
    github: asekii-org/gridutil
```

Needs Linux, Crystal 1.22, OpenGL 4.3 core and the development files of EGL,
FreeType, HarfBuzz and Fontconfig. Building also takes the Slang compiler
`slangc`: without one, the first build downloads it from GitHub (about 30 MB,
kept in `~/.cache/gfxutil/slangc`).

## Usage

```crystal
require "gridutil"

surface = GridUtil::Surface.new(1280, 720, GridUtil::Font.new("monospace", 12.0))

surface.text(0, 0, "error", GridUtil::Style.new(fg: "tomato", bold: true))
surface.scroll(1, top: 2, bottom: 20)

surface.gfx(:above_text) do |g|
  g.rect(10, 60, 200, 40, "#223", radius: 6, border: "gold")
  g.text(20, 66, "any size", size: 24, fill: "white")
end

surface.draw(framebuffer) # with your OpenGL context current
```

Without an OpenGL context, `Buffers` brings its own:

```crystal
buffers = GridUtil::Buffers.new(surface)
if frame = buffers.draw
  show(frame.pixels) # or frame.planes, without a copy
  buffers.recycle(frame)
end
```

`crystal run examples/picture.cr -- out.pam` draws a picture without a window.

## Guides

- [Drawing](guides/drawing.md): cells, pixels, fonts, what is fast
- [Embedding](guides/embedding.md): framebuffers, dma-bufs, when to draw
- [Shaders](guides/shaders.md): effects over the picture, compiled at build or run time

`make docs` builds the API reference. [AGENTS.md](AGENTS.md) sums up the shard
for coding agents and tells how to work on it.
