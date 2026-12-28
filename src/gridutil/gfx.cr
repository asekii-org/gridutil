require "./font"
require "./image"
require "./shape"
require "./style"

module GridUtil
  # What drawing of `Surface#gfx` lies over and under.
  enum Layer
    # Under the cells' backgrounds: shows where cells have none.
    BelowCells
    # Over the cells' backgrounds, under their text.
    BelowText
    # Over everything.
    AboveText
  end

  # Records drawing at any pixel of a surface, given to the block of
  # `Surface#gfx`.
  #
  # Positions are device pixels from the surface's top left corner, padding
  # included. Later drawing covers earlier. Colors are as in `Style`, *opacity*
  # goes from 0.0 to 1.0.
  class Gfx
    # :nodoc:
    record Box, x : Float32, y : Float32, w : Float32, h : Float32, radius : Float32, width : Float32, fill : UInt32,
      border : UInt32
    # :nodoc:
    record Filled, shape : Shape, x : Float32, y : Float32, scale : Float32, rgba : UInt32
    # :nodoc:
    record Text, text : String, x : Float32, y : Float32, size : Float32, rgba : UInt32, style : Render::Font::Style
    # :nodoc:
    record Shown, image : Render::Image, fit : Fit, x : Float32, y : Float32, w : Float32, h : Float32

    # :nodoc:
    alias Command = Box | Filled | Text | Shown

    # :nodoc:
    getter commands = [] of Command

    # :nodoc:
    def initialize(@surface : Surface)
    end

    # Draws a rectangle with corners of *radius*, and inside its edge a border
    # of *border_width* when *border* names a color. A *fill* of nil leaves the
    # inside clear.
    def rect(x : Number, y : Number, width : Number, height : Number, fill : Color | String | Int | Nil = nil, *,
             radius : Number = 0, border : Color | String | Int | Nil = nil, border_width : Number = 1,
             opacity : Number = 1.0) : Nil
      return unless width > 0 && height > 0 && (fill || border)
      inside = fill ? color(fill, opacity) : 0_u32
      edge = border ? color(border, opacity) : inside
      # The clear inside keeps the border's color, or it would darken the seam.
      inside = edge & 0xffffff_u32 unless fill
      @commands << Box.new(x.to_f32, y.to_f32, width.to_f32, height.to_f32,
        radius.to_f32.clamp(0_f32, Math.min(width, height).to_f32 / 2), border ? border_width.to_f32 : 0_f32, inside, edge)
    end

    # Draws *shape* with its origin at *x*, *y*, *scale* pixels per unit.
    def shape(shape : Shape, x : Number, y : Number, *, scale : Number = 1.0, fill : Color | String | Int = Color::FOREGROUND,
              opacity : Number = 1.0) : Nil
      return unless scale > 0
      @commands << Filled.new(shape, x.to_f32, y.to_f32, scale.to_f32, color(fill, opacity))
    end

    # Draws one line of *text* in the surface's font, *size* pixels per em, the
    # top of the line at *y*. `Surface#measure` tells its size.
    def text(x : Number, y : Number, text : String, *, size : Number = @surface.font_pixels,
             fill : Color | String | Int = Color::FOREGROUND, bold : Bool = false, italic : Bool = false,
             opacity : Number = 1.0) : Nil
      return if text.empty? || size <= 0
      @commands << Text.new(text, x.to_f32, y.to_f32, size.to_f32, color(fill, opacity), Render::Font::Style.of(bold, italic))
    end

    # Shows *image* in the block of *width* x *height* pixels, its own size
    # unless given, fit by *fit*.
    def image(image : Image, x : Number, y : Number, width : Number = image.width, height : Number = image.height, *,
              fit : Fit = Fit::Contain) : Nil
      return unless width > 0 && height > 0
      @commands << Shown.new(image.image, fit, x.to_f32, y.to_f32, width.to_f32, height.to_f32)
    end

    private def color(c : Color | String | Int, opacity : Number) : UInt32
      @surface.theme.rgba(Style.color(c)) & 0xffffff_u32 | (opacity.clamp(0.0, 1.0) * 255).round.to_u32 << 24
    end
  end
end
