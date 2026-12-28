require "spec"
require "../src/gridutil"

alias GL = GridUtil::Render::GL

EGL_CONTEXT = GridUtil::Render::EGL.new
EGL_CONTEXT.make_current
GL.load { |name| GridUtil::Render::EGL.proc_address(name) } unless GL.loaded?

# A surface and the framebuffer it draws into.
class Canvas
  getter surface : GridUtil::Surface
  getter target : GL::Framebuffer

  def initialize(@surface)
    EGL_CONTEXT.make_current
    @target = GL::Framebuffer.new(@surface.width, @surface.height, GL::NEAREST)
  end

  def draw(age : Int32 = 1) : Array(GridUtil::Rect)?
    @surface.draw(@target.id, age)
  end

  # RGBA rows, top row first.
  def pixels : Bytes
    @target.read_rgba
  end

  def pixel(x : Int32, y : Int32) : {UInt8, UInt8, UInt8}
    at = (y * @surface.width + x) * 4
    all = pixels
    {all[at], all[at + 1], all[at + 2]}
  end

  def close : Nil
    @surface.close
    @target.delete
  end
end

def canvas(width : Int32 = 200, height : Int32 = 100, **options, & : Canvas ->) : Nil
  c = Canvas.new(GridUtil::Surface.new(width, height, **options))
  begin
    yield c
  ensure
    c.close
  end
end

# The first pixel that differs, nil when none does.
def difference(a : Bytes, b : Bytes, width : Int32) : {Int32, Int32}?
  return if a == b
  at = (0...a.size).find! { |i| a[i] != b[i] } // 4
  {at % width, at // width}
end
