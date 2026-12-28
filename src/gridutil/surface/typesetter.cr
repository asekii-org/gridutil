require "unicodeutil"
require "../render"

module GridUtil
  # :nodoc:
  # Shapes single lines of text for `Gfx#text`.
  class Typesetter
    private alias Fonts = Render::Font

    # Lines kept shaped.
    LINES_MAX      = 1024
    private POLICY = UnicodeUtil::Cells::Policy.new

    # Glyphs of a line in pixels at the size of *fonts*, each with its face and
    # the pen's place, and how far the line goes.
    record Line, glyphs : Array({Int32, Fonts::ShapedGlyph, Float64}), advance : Float64

    @lines = {} of {String, Fonts::Style} => Line
    @shaper = Fonts::Shaper.new

    def initialize(@fonts : Fonts::Collection)
    end

    def fonts=(@fonts : Fonts::Collection) : Fonts::Collection
      @lines.clear
      @fonts
    end

    def line(text : String, style : Fonts::Style) : Line
      @lines.fetch({text, style}) do
        @lines.clear if @lines.size >= LINES_MAX
        @lines[{text, style}] = shape(text, style)
      end
    end

    private def shape(text : String, style : Fonts::Style) : Line
      glyphs = [] of {Int32, Fonts::ShapedGlyph, Float64}
      pen = 0.0
      face = -1
      cps = [] of UInt32
      UnicodeUtil::Cells.each_cluster(text, POLICY) do |offset, size, width|
        next if width == 0
        cluster = text.byte_slice(offset, size)
        first = cluster[0].ord.to_u32
        emoji = !cluster.includes?('\u{FE0E}') && (cluster.includes?('\u{FE0F}') || Render::RowBuilder.emoji?(first))
        now = @fonts.face_for(first, style, emoji)
        pen = flush(glyphs, face, cps, pen) unless now == face
        face = now
        cluster.each_char { |c| cps << c.ord.to_u32 }
      end
      pen = flush(glyphs, face, cps, pen)
      Line.new(glyphs, pen)
    end

    # Adds the glyphs of *cps* to *glyphs* from *pen* on and returns where the pen
    # ends.
    private def flush(glyphs, face : Int32, cps : Array(UInt32), pen : Float64) : Float64
      return pen if cps.empty?
      @shaper.shape(@fonts.faces[face], cps, Array.new(cps.size) { |i| i }, @fonts.features).each do |g|
        glyphs << {face, g, pen}
        pen += g.x_advance
      end
      cps.clear
      pen
    end

    def close : Nil
      @shaper.close
    end
  end
end
