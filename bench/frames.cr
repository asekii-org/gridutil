# How long a frame takes, by what changed on the surface: drawn by the GPU into
# a framebuffer, waited for, without reading pixels back.
#
#   crystal run --release bench/frames.cr
require "../src/gridutil"

alias Surface = GridUtil::Surface
alias GL = GridUtil::Render::GL

# Milliseconds each case runs.
RUN = 400.0

LINE = "some text to look at, on a row "

# The cases: what is done to the surface before each frame.
CASES = {
  "nothing"       => ->(s : Surface, i : Int32) { },
  "one character" => ->(s : Surface, i : Int32) { s.text(i % 80, 1, ('a' + i % 26).to_s); nil },
  "one line"      => ->(s : Surface, i : Int32) { s.scroll; s.text(0, s.rows - 1, "line #{i} of the output"); nil },
  "whole screen"  => ->(s : Surface, i : Int32) do
    cell = s.cell
    s.rows.times do |y|
      s.row(y) { |cells| cells.each_index { |x| cells[x] = cell.copy_with(rune: ('!'.ord + (x + y + i) % 90).to_u32) } }
    end
  end,
  "gfx, 200 boxes" => ->(s : Surface, i : Int32) do
    s.gfx { |g| 200.times { |n| g.rect((n * 37 + i) % s.width, n * 53 % s.height, 30, 20, "#446688", radius: 5) } }
  end,
}

egl = GridUtil::Render::EGL.new
egl.make_current
GL.load { |name| GridUtil::Render::EGL.proc_address(name) }

{ {80, 24}, {240, 67}, {480, 135} }.each do |cols, rows|
  cell_width, cell_height = GridUtil::Font.new.cell_size
  width, height = cols * cell_width, rows * cell_height
  target = GL::Framebuffer.new(width, height, GL::NEAREST)
  puts "#{cols} x #{rows} cells, #{width} x #{height} pixels"
  CASES.each do |name, change|
    surface = Surface.new(width, height)
    rows.times { |y| surface.text(0, y, "#{LINE}#{y}") }
    surface.draw(target.id)
    times = [] of Float64
    start = GridUtil.now_ms
    while GridUtil.now_ms - start < RUN
      before = GridUtil.now_ms
      change.call(surface, times.size)
      surface.draw(target.id, 1)
      GL.finish
      times << GridUtil.now_ms - before
    end
    times.sort!
    puts "  %-14s median %6.3f ms   95%% %6.3f ms" % {name, times[times.size // 2], times[times.size * 95 // 100]}
    surface.close
  end
  target.delete
end
egl.close
