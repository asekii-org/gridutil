require "unicodeutil"
require "./core/gfx"
require "./surface/sketch"

module GridUtil
  # A cell as drawn, its colors resolved. `Surface#cell` makes one.
  alias Cell = Render::Ink

  # A grid of styled text with drawing at any pixel under and over it, drawn
  # into the framebuffers of a program with its own OpenGL context.
  #
  # The surface keeps what was written; `#draw` brings a framebuffer up to date
  # and touches only what changed. Use every surface of a process on one thread.
  # Only `#draw` and `#close` need the context, which must be OpenGL 4.3 core or
  # later.
  #
  # ```
  # surface = GridUtil::Surface.new(1280, 720)
  # surface.text(1, 1, "hello", GridUtil::Style.new(fg: "tomato", bold: true))
  # surface.gfx { |g| g.rect(8, 8, 120, 40, radius: 6, border: "tomato") }
  # surface.draw(framebuffer)
  # ```
  class Surface
    include Render::GPU::Overlay

    private POLICY = UnicodeUtil::Cells::Policy.new
    # Bytes of image textures kept beyond the ones drawn.
    private TEXTURE_LIMIT = 32_i64 << 20

    # Returns the size in device pixels.
    getter width = 0
    # :ditto:
    getter height = 0
    # Returns the size in cells.
    getter cols = 0
    # :ditto:
    getter rows = 0
    # Returns the device pixels per logical pixel.
    getter scale : Float64
    # Returns the pixels between the edges and the cells.
    getter padding : Int32
    getter font : Font
    getter theme : Theme

    @fonts : Render::Font::Collection
    # Fonts replaced while the renderer still drew with them.
    @retired = [] of Render::Font::Collection
    @cells = Slice(Cell).empty
    # Its `force` marks the rows written since the last frame.
    @scene = Render::Scene.new
    @sketches = Hash(Layer, Sketch).new
    @typesetter : Typesetter
    @gl : Context? = nil
    @chain : Render::ShaderChain? = nil
    @pipelines = [] of Render::ShaderPipeline
    @inputs : Render::ShaderInputs? = nil
    @relink = false
    # What custom shaders read: the frame as drawn without them.
    @plain : Render::GL::Framebuffer? = nil
    @plain_age = 0
    @no_blocks = [] of Render::Block

    # What the surface holds in the host's context.
    private class Context
      getter shared = Render::Shared.new
      getter gpu : Render::GPU
      getter fonts : Render::Font::Collection
      getter cache : Render::GlyphCache
      getter builder : Render::RowBuilder
      # The generation of `Render::Outlines` the drawing was made with.
      property outlines : Int32

      def initialize(@fonts, scene : Render::Scene)
        @gpu = Render::GPU.new(@shared)
        @cache = @shared.cache(@fonts, 0)
        @builder = Render::RowBuilder.new(@fonts, @cache, scene)
        @outlines = Render::Outlines.generation
      end

      def fonts=(@fonts : Render::Font::Collection) : Render::Font::Collection
        old = @cache
        @cache = @shared.cache(@fonts, 0)
        @builder.set_fonts(@fonts, @cache)
        @shared.release(old)
        @fonts
      end

      def close : Nil
        @builder.close
        @gpu.close
        @shared.release(@cache)
        @shared.close
      end
    end

    # Makes a surface of *width* x *height* device pixels with cells in *font*,
    # *padding* pixels from the edges, *scale* device pixels per logical pixel.
    #
    # Raises `Error` when no font opens.
    def initialize(width : Int32 = 0, height : Int32 = 0, @font : Font = Font.new, *, @theme : Theme = Theme::DEFAULT,
                   padding : Int32 = 0, @scale : Float64 = 1.0)
      @padding = Math.max(padding, 0)
      @fonts = Fonts.acquire(@font, @scale)
      @typesetter = Typesetter.new(@fonts)
      resize(width, height)
    end

    # Returns the size of a cell in device pixels.
    def cell_width : Int32
      @fonts.metrics.cell_width
    end

    # :ditto:
    def cell_height : Int32
      @fonts.metrics.cell_height
    end

    # Returns the font's size in device pixels per em.
    def font_pixels : Float64
      @fonts.size
    end

    # Sets the size in device pixels. Cells that still fit keep what they show,
    # new ones are blank.
    def resize(width : Int32, height : Int32, scale : Float64 = @scale) : Nil
      width = Math.max(width, 0)
      height = Math.max(height, 0)
      reopened = scale != @scale
      return if !reopened && width == @width && height == @height
      @scale = scale
      reopen if reopened
      @width = width
      @height = height
      layout
    end

    # Sets the font. What the cells show stays, as far as it fits.
    def font=(font : Font) : Font
      @font = font
      reopen
      layout
      font
    end

    # Sets the background, and the colors for what is written from now on: cells
    # keep the colors they were written with.
    def theme=(theme : Theme) : Theme
      @theme = theme
      @scene.damage.full!
      theme
    end

    # Writes *text* on row *row* from column *col* and returns the columns it
    # took. Control characters and escape sequences take none; what lies outside
    # is left out.
    def text(col : Int32, row : Int32, text : String, style : Style = Style::DEFAULT) : Int32
      blank = style.cell(@theme)
      col0 = col
      if text.ascii_only? && !text.includes?('\e')
        text.each_byte do |byte|
          next if byte < 0x20 || byte == 0x7f
          put(col, row, blank.copy_with(rune: byte.to_u32))
          col += 1
        end
        return col - col0
      end
      UnicodeUtil::Cells.each_cluster(text, POLICY) do |offset, size, width|
        next if width == 0
        bytes = text.to_slice[offset, size]
        first = Char::Reader.new(text, offset)
        cluster = String.new(bytes) if first.current_char_width < size
        put(col, row, blank.copy_with(rune: first.current_char.ord.to_u32, cluster: cluster), width)
        col += width
      end
      col - col0
    end

    # Fills the *cols* x *rows* cells at *col*, *row* with *char*, one column
    # wide.
    def fill(col : Int32, row : Int32, cols : Int32, rows : Int32, char : Char = ' ', style : Style = Style::DEFAULT) : Nil
      cell = cell(char, style)
      (Math.max(row, 0)...Math.min(row + rows, @rows)).each do |y|
        (Math.max(col, 0)...Math.min(col + cols, @cols)).each { |x| put(x, y, cell) }
      end
    end

    # Blanks every cell with *style*. Drawing of `#gfx` stays.
    def clear(style : Style = Style::DEFAULT) : Nil
      fill(0, 0, @cols, @rows, ' ', style)
    end

    # Returns the cell that shows *char*, one column wide, in *style*, for
    # `#row`.
    def cell(char : Char = ' ', style : Style = Style::DEFAULT) : Cell
      style.cell(@theme).copy_with(rune: char.ord.to_u32)
    end

    # Returns the cell at *col*, *row*, nil outside the grid.
    def cell?(col : Int32, row : Int32) : Cell?
      @cells[row * @cols + col] if 0 <= col < @cols && 0 <= row < @rows
    end

    # Yields the cells of row *row* to change in place, the fastest way to write
    # many. The row is drawn again whether or not they changed. The slice is
    # valid only inside the block.
    #
    # Raises `IndexError` when there is no such row.
    def row(row : Int32, & : Slice(Cell) ->) : Nil
      raise IndexError.new("row #{row} of #{@rows}") unless 0 <= row < @rows
      yield @cells[row * @cols, @cols]
      @scene.force[row] = true
    end

    # Moves the rows *top* to *bottom* up by *by*, down when negative, and
    # blanks the ones coming in with *style*. Rows that moved are not built
    # again, so this is far cheaper than writing them.
    def scroll(by : Int32 = 1, *, top : Int32 = 0, bottom : Int32 = @rows - 1, style : Style = Style::DEFAULT) : Nil
      top = Math.max(top, 0)
      bottom = Math.min(bottom, @rows - 1)
      count = bottom - top + 1
      return if by == 0 || count <= 0
      return fill(0, top, @cols, count, ' ', style) if by.abs >= count
      kept = (count - by.abs) * @cols
      from = @cells.to_unsafe + (by > 0 ? top + by : top) * @cols
      to = @cells.to_unsafe + (by > 0 ? top : top - by) * @cols
      to.move_from(from, kept)
      coming = by > 0 ? bottom - by + 1 : top
      @cells[coming * @cols, by.abs * @cols].fill(cell(' ', style))
      @scene.shift(top, bottom, by)
    end

    # Records drawing at any pixel, which *layer* shows from now on in place of
    # what it showed. An empty block clears it.
    #
    # Only what differs from the last recording is drawn again, so recording a
    # layer for every frame is fine.
    #
    # ```
    # surface.gfx(:below_text) do |g|
    #   g.rect(10, 10, 200, 40, "#223", radius: 6)
    #   g.text(20, 18, "any size", size: 18)
    # end
    # ```
    def gfx(layer : Layer = :above_text, & : Gfx ->) : Nil
      recorder = Gfx.new(self)
      yield recorder
      return if recorder.commands.empty? && !@sketches.has_key?(layer)
      sketch(layer).commands = recorder.commands
    end

    # Returns the width and height in pixels of a line of *text* drawn with
    # `Gfx#text`.
    def measure(text : String, size : Number = font_pixels, *, bold : Bool = false, italic : Bool = false) : {Float64, Float64}
      k = size / @fonts.size
      {@typesetter.line(text, Render::Font::Style.of(bold, italic)).advance * k, @fonts.metrics.cell_height * k}
    end

    # Draws the surface through custom shaders, in order; none turns them off.
    #
    # Shaders that the driver refuses are logged, and the surface is drawn
    # without them.
    def shaders=(pipelines : Array(Render::ShaderPipeline)) : Array(Render::ShaderPipeline)
      @pipelines = pipelines
      @relink = true
      @inputs = pipelines.empty? ? nil : Render::ShaderInputs.new(pipelines, GridUtil.now_ms)
      @scene.damage.full!
      pipelines
    end

    # Sends custom shaders the event *name*, such as `"bell-in-window"` or
    # `"user:rain"`.
    def shader_event(name : String) : Nil
      @inputs.try &.post(name)
    end

    # Tells custom shaders where the pointer is, in pixels; nil when it left.
    def pointer=(position : {Float64, Float64}?)
      @inputs.try &.pointer = position
    end

    # Returns the column and row shown at *x*, *y* in pixels, nil outside the
    # cells. Follows custom shaders that move the content.
    def cell_at(x : Number, y : Number) : {Int32, Int32}?
      x, y = x.to_f, y.to_f
      @chain.try { |chain| x, y = chain.map_pointer(x, y) }
      col = ((x - @padding) / cell_width).floor.to_i
      row = ((y - @padding) / cell_height).floor.to_i
      {col, row} if 0 <= col < @cols && 0 <= row < @rows
    end

    # Returns whether something changed since the last `#draw`.
    def changed? : Bool
      @relink || @scene.force.any? || !@scene.damage.empty? || @sketches.any? { |_, s| s.changed? }
    end

    # Returns the milliseconds until `#draw` is due: 0 now, nil not before
    # something changes. Counts the frames of animated shaders.
    def timeout : Int32?
      return 0 if changed?
      due = {@inputs.try(&.deadline), @chain.try(&.deadline)}.to_a.compact.min?
      due.try { |at| Math.max(0.0, at - GridUtil.now_ms).ceil.to_i }
    end

    # Draws into *framebuffer*, 0 for the window's, which holds the frame drawn
    # *age* draws ago (0: unknown). Returns the rectangles that changed in it,
    # nil for all of it.
    #
    # The framebuffer is bottom row first, as OpenGL draws; the rectangles are
    # top row first. It changes GL state: set yours again afterwards.
    #
    # GL functions are found through EGL, unless `Render::GL.load` ran before.
    # Raises `Render::GL::Error` when the context cannot draw a surface.
    def draw(framebuffer : UInt32 = 0_u32, age : Int32 = 0) : Array(Rect)?
      return [] of Rect if @width == 0 || @height == 0
      gl = context
      relink if @relink
      build(gl)
      rects = @scene.damage.finish
      chain, inputs = @chain, @inputs
      changed = if chain && inputs
                  shade(gl, chain, inputs, rects, framebuffer, age)
                else
                  @scene.damage.since(age).tap { |screen| render(gl, rects, screen, framebuffer) }
                end
      changed.try &.map { |r| Rect.new(r.x, r.y, r.w, r.h) }
    end

    # Frees the GL objects and the fonts. The surface must not be used again.
    def close : Nil
      @chain.try(&.close)
      @plain.try(&.delete)
      @gl.try do |gl|
        @sketches.each_value(&.close(gl.shared))
        gl.close
      end
      @gl = @chain = @plain = nil
      @typesetter.close
      @retired.each { |f| Fonts.release(f) }
      @retired.clear
      Fonts.release(@fonts)
    end

    # :nodoc:
    def draw(gpu : Render::GPU, layer : Render::ImageLayer) : Nil
      return unless gl = @gl
      place = case layer
              when .below_background? then Layer::BelowCells
              when .below_text?       then Layer::BelowText
              else                         Layer::AboveText
              end
      @sketches[place]?.try &.draw(gpu, gl.shared, gl.cache)
    end

    # Sets a cell of *width* columns, blanking the other half of a wide one it
    # breaks. Rows are only marked when a cell differs.
    private def put(col : Int32, row : Int32, cell : Cell, width : Int32 = 1) : Nil
      return unless 0 <= row < @rows && col >= 0 && col + width <= @cols
      if width == 2
        set(row, col, cell.copy_with(attr: cell.attr | Attr::Wide))
        set(row, col + 1, cell.copy_with(rune: 0x20_u32, cluster: nil, attr: cell.attr | Attr::Wdummy))
      else
        set(row, col, cell)
      end
    end

    private def set(row : Int32, col : Int32, cell : Cell) : Nil
      i = row * @cols + col
      old = @cells[i]
      return if old == cell
      if old.attr.wide? && !cell.attr.wide? && col + 1 < @cols
        @cells[i + 1] = blanked(@cells[i + 1])
      elsif old.attr.wdummy? && !cell.attr.wdummy? && col > 0
        @cells[i - 1] = blanked(@cells[i - 1])
      end
      @cells[i] = cell
      @scene.force[row] = true
    end

    private def blanked(cell : Cell) : Cell
      cell.copy_with(rune: 0x20_u32, cluster: nil, attr: cell.attr & ~(Attr::Wide | Attr::Wdummy))
    end

    private def sketch(layer : Layer) : Sketch
      @sketches[layer] ||= Sketch.new
    end

    private def reopen : Nil
      old = @fonts
      @fonts = Fonts.acquire(@font, @scale)
      @typesetter.fonts = @fonts
      @gl ? @retired << old : Fonts.release(old)
    end

    # Fits the grid to the size and starts the drawing anew.
    private def layout : Nil
      cols = Math.max((@width - 2 * @padding) // cell_width, 0)
      rows = Math.max((@height - 2 * @padding) // cell_height, 0)
      unless cols == @cols && rows == @rows
        cells = Slice(Cell).new(cols * rows, cell)
        kept = Math.min(cols, @cols)
        Math.min(rows, @rows).times do |y|
          next if kept == 0
          line = cells[y * cols, cols]
          line[0, kept].copy_from(@cells[y * @cols, kept])
          line[kept - 1] = blanked(line[kept - 1]) if line[kept - 1].attr.wide?
        end
        @cells = cells
        @cols = cols
        @rows = rows
      end
      @scene.cw = cell_width
      @scene.ch = cell_height
      @scene.damage.resize(@width, @height)
      @scene.resize(cols, rows, {@padding, @padding})
      @gl.try(&.builder.resize(cols))
      @sketches.each_value(&.rebuild)
      @plain_age = 0
    end

    private def context : Context
      unless gl = @gl
        Render::GL.load { |name| Render::LibEGL.eglGetProcAddress(name).as(Void*) } unless Render::GL.loaded?
        gl = @gl = Context.new(@fonts, @scene)
        gl.gpu.overlay = self
        gl.builder.resize(@cols)
      end
      unless gl.fonts.same?(@fonts)
        gl.fonts = @fonts
        @retired.each { |f| Fonts.release(f) }
        @retired.clear
      end
      gl
    end

    # Builds the rows and layers that changed. When an atlas is full, it is
    # emptied and all is built once more.
    private def build(gl : Context) : Nil
      gl.gpu.resize(@width, @height)
      unless gl.outlines == Render::Outlines.generation
        gl.outlines = Render::Outlines.generation
        rebuild
      end
      build_changed(gl)
      return unless gl.cache.full?
      gl.cache.clear
      gl.cache.full = false
      rebuild
      build_changed(gl)
      Render::Log.warn { "the glyphs shown do not fit the GPU's largest texture" } if gl.cache.full?
      gl.cache.full = false
    end

    private def build_changed(gl : Context) : Nil
      @rows.times do |y|
        next unless @scene.force[y]
        gl.builder.build_row(y, @cells[y * @cols, @cols], @no_blocks)
        @scene.force[y] = false
      end
      @sketches.each_value(&.prepare(gl.cache, @fonts, @typesetter, gl.shared, @scene.damage, @padding))
    end

    private def rebuild : Nil
      @scene.rebuild_all
      @sketches.each_value(&.rebuild)
    end

    # Redraws *rects* of the frame and copies *screen* of it to *target*, nil for
    # all of it.
    private def render(gl : Context, rects : Array(Render::Rect)?, screen : Array(Render::Rect)?, target : UInt32) : Nil
      all = [@scene.damage.bounds]
      rects ||= all
      screen ||= all
      return if rects.empty? && screen.empty?
      gl.gpu.target = target
      textures = gl.gpu.textures
      textures.next_frame
      @sketches.each_value { |s| textures.prepare(s.pictures, gl.shared) unless s.pictures.empty? }
      gl.gpu.render(@scene, [] of Render::ImageView, gl.cache, [] of Render::Fill,
        {@theme.background_rgba | 0xff000000_u32, @theme.opacity}, false, rects, screen, false, false)
      textures.trim(TEXTURE_LIMIT) { true }
    end

    # Draws the frame aside and runs the custom shaders over it when it changed
    # or an animation goes on.
    private def shade(gl : Context, chain : Render::ShaderChain, inputs : Render::ShaderInputs,
                      rects : Array(Render::Rect)?, target : UInt32, age : Int32) : Array(Render::Rect)?
      now = GridUtil.now_ms
      inputs.resize(@width, @height, @padding)
      inputs.colors(@theme.background_rgba, @theme.rgba(Color::FOREGROUND), @theme.cursor_rgba)
      due = chain.advance(now, inputs.take(now))
      plain = @plain ||= Render::GL::Framebuffer.new(@width, @height)
      plain.resize(@width, @height)
      render(gl, rects, @scene.damage.since(@plain_age), plain.id)
      @plain_age = 1
      return [] of Render::Rect if age == 1 && !due && rects.try(&.empty?)
      chain.render(plain, target, @width, @height, inputs.data(now), now)
      nil
    end

    private def relink : Nil
      @relink = false
      @chain.try(&.close)
      @chain = nil
      @plain_age = 0
      return if @pipelines.empty?
      @chain = Render::ShaderChain.new(@pipelines)
    rescue ex : Render::GL::Error
      Render::Log.error { "custom shaders are off: #{ex.message}" }
    end
  end
end
