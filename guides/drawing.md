---
title: Drawing
description: Write styled cells, scroll them, and draw shapes, text and images at any pixel.
tags: [cells, gfx, fonts, images, performance]
---

# Drawing

A surface keeps what you write. `draw` shows it and touches only what changed,
so write when something changes, not for every frame.

## Cells

```crystal
error = GridUtil::Style.new(fg: "tomato", bold: true, underline: :curly)
surface.text(0, 0, "error", error) # column, row; returns the columns taken
surface.fill(0, 1, 20, 3, '·')
surface.clear
```

Text outside the grid is left out. Wide characters take two columns, clusters
such as `🏳️‍🌈` one cell. `cols` and `rows` follow from `resize`, the font and the
padding.

Colors are names, `#rrggbb`, palette indices or a `Color`. They are resolved
when written: after `theme=`, write the cells again.

## Many cells

`row` yields the cells of a row to change in place. Make the cells once with
`cell`:

```crystal
hot = surface.cell('█', GridUtil::Style.new(fg: "tomato"))
cold = surface.cell('█', GridUtil::Style.new(fg: "steelblue"))
surface.row(5) do |cells|
  cells.each_index { |x| cells[x] = x < load ? hot : cold }
end
```

`text` and `fill` skip cells that already show the same. `row` always draws the
row again.

## Scrolling

`scroll` moves rows that are already built, which is far cheaper than writing
them again:

```crystal
surface.scroll(1, top: 0, bottom: 22) # up by one
surface.text(0, 22, line)
```

## Pixels

`gfx` records drawing at any pixel, positions from the surface's top left
corner, padding included:

```crystal
CHECK = GridUtil::Shape.svg("M4 12l5 5L20 6l-2-2-9 9-3-3z")
PHOTO = GridUtil::Image.read("photo.png")

surface.gfx(:above_text) do |g|
  g.rect(10, 10, 200, 40, "#223", radius: 6, border: "gold", border_width: 2)
  g.shape(CHECK, 18, 18, scale: 1.5, fill: "white")
  g.text(60, 18, "any size", size: 18, fill: "white")
  g.image(PHOTO, 300, 10, 128, 128, fit: :cover)
end
```

| Layer          | Shows                                               |
|----------------|-----------------------------------------------------|
| `:below_cells` | under the cells' backgrounds, where cells have none |
| `:below_text`  | over the backgrounds, under the text                |
| `:above_text`  | over everything                                     |

A recording replaces the one before in its layer; an empty block clears it. Only
what differs is drawn again, so recording a layer for every frame is fine.

`measure` returns the size of a line of text before you draw it.

Keep a `Shape` and draw it often. Each one takes a place on the GPU that is only
given back when the program ends.

An `Image` that changes is a `Texture`: write into it and draw again.

## What is fast

Milliseconds per frame, median, from `make bench` on one machine:

| Grid    | One character | Scroll a line | Whole screen | 200 `gfx` boxes |
|---------|---------------|---------------|--------------|-----------------|
| 80x24   | 0.05          | 0.07          | 0.21         | 0.11            |
| 240x67  | 0.05          | 0.20          | 1.44         | 0.16            |
| 480x135 | 0.06          | 0.39          | 5.91         | 0.32            |

A frame without a change costs nothing.
