require "./base"
require "../render"

module GridUtil
  # Raised when fonts, OpenGL or buffers cannot be set up.
  class Error < Exception
  end

  # A rectangle in pixels, *y* down from the top.
  record Rect, x : Int32, y : Int32, width : Int32, height : Int32

  # A font for a surface's cells: *family* a fontconfig pattern, *size* in
  # points, *features* in HarfBuzz syntax (`"-liga"` turns ligatures off), and
  # *line_height* scaling the height the font gives a line.
  record Font, family : String = "monospace", size : Float64 = 12.0, features : Array(String) = [] of String,
    line_height : Float64 = 1.0 do
    # :nodoc:
    def options : Render::Font::Options
      Render::Font::Options.new(family, size, features: features,
        adjust_cell_height: Render::Font::Adjust.new((line_height - 1.0) * 100, true))
    end

    # Returns the width and height in pixels of a cell at *scale* device
    # pixels per logical pixel.
    #
    # Raises `Error` when no font opens.
    def cell_size(scale : Float64 = 1.0) : {Int32, Int32}
      fonts = Fonts.acquire(self, scale)
      begin
        {fonts.metrics.cell_width, fonts.metrics.cell_height}
      ensure
        Fonts.release(fonts)
      end
    end
  end

  # :nodoc:
  # The opened fonts of the process. They share one FreeType library, since
  # `Render::Font::Cache` hands collections to users that did not open them.
  module Fonts
    @@library : Render::LibFT::Library*? = nil
    @@lock = Mutex.new

    # Returns *font* opened for *scale*; give it back with `.release`.
    def self.acquire(font : Font, scale : Float64) : Render::Font::Collection
      Render::Font::Cache.acquire(library, font.options, 0.0, scale)
    end

    def self.release(fonts : Render::Font::Collection) : Nil
      Render::Font::Cache.release(fonts)
    end

    private def self.library : Render::LibFT::Library*
      @@lock.synchronize do
        @@library ||= begin
          ft = Pointer(Render::LibFT::Library).null
          raise Error.new("FreeType does not start") unless Render::LibFT.FT_Init_FreeType(pointerof(ft)) == 0
          ft
        end
      end
    end
  end
end
