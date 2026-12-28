# gridutil for agents

Crystal shard: an embeddable surface drawn on the GPU, with a grid of styled
text, drawing at any pixel and custom shaders. No window, input or terminal.
Linux only. tesserula draws its terminals with `gridutil/render`.

## Using it

- `require "gridutil"`: `Surface`, `Gfx`, `Shape`, `Image`, `Buffers`.
  `require "gridutil/render"`: only the renderer below them.
- `Surface#draw(framebuffer, age)` needs an OpenGL 4.3 core context;
  `Buffers#draw` brings one.
- Cell positions are 0-based `col, row`; those of `gfx` are device pixels.
- Write only what changes. `draw` without a change costs nothing.
- Colors resolve when written: after `theme=`, write the cells again.
- All surfaces of a process belong on one thread.

| Want                       | Use                                         |
|----------------------------|---------------------------------------------|
| styled text in cells       | `text(col, row, text, style)`               |
| many cells                 | `row(y) { \|cells\| }` with cells of `cell` |
| scrolled text              | `scroll(by, top:, bottom:)`                 |
| boxes, icons, text, images | `gfx(layer) { \|g\| }`                      |
| when to draw next          | `timeout`                                   |
| a shader without `slangc`  | `ShaderPipeline.embed(path)`                |

## Working on it

### Layout

| Path                            | Holds                                                                                         |
|---------------------------------|-----------------------------------------------------------------------------------------------|
| `src/gridutil/surface.cr`       | `Surface`: cells, layers, shaders, `draw`                                                     |
| `src/gridutil/surface/`         | what `gfx` recorded, lines of text at any size                                                |
| `src/gridutil/core/`            | `Gfx`, `Shape`, `Buffers`, `BufferPool`, `Font`, `Style`, `Theme`, `Image` and the base types |
| `src/gridutil/render/`          | glyphs, sprites, atlases, scenes, passes, shaders                                             |
| `src/gridutil/render/pipeline/` | custom shaders; `embed.cr` runs at compile time                                               |

`render/` must not require anything above it but `core/base.cr`.

### Rules

- tesserula uses `render/` and, of `core/`, `font.cr`, `style.cr`, `image.cr` and
  `buffer_pool.cr`, `:nodoc:` parts included. Run its specs after changing them.
- Only `gridutil` and `gridutil/render` are paths for others to require.
- Who changes a row of a `Scene` calls `Scene#touch`: the GPU gets only touched
  rows.
- `src/gridutil/render.cr` holds a reference of the renderer's API. Keep it in
  step with the doc comments.
- When behavior changes, update the README and the matching guide.
- Every guide starts with front matter: `title`, `description` and `tags`.

### Checks

```sh
make spec     # needs EGL with dma-buf export and a color emoji font
make check
make docs
make bench    # compare before and after a change to drawing
```

- `spec/surface_spec.cr` compares random changes with a new surface, pixel by
  pixel, and checks the damage. It is what finds a stale row.
- Runs of `crystal spec` at the same time need a `CRYSTAL_CACHE_DIR` each, or
  one runs the other's program.
- `shard.override.yml` (not in git) can point dependencies at local checkouts.

The renderer was split from tesserula 0.13.
