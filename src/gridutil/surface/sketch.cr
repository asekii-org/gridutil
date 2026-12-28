require "../core/gfx"
require "./typesetter"

module GridUtil
  # :nodoc:
  # One layer of `Gfx` commands on the GPU: turned into instances when they
  # change, drawn in runs of the same kind.
  class Sketch
    private alias GL = Render::GL

    # A rectangle, uploaded as is: the attributes of `shaders/box.slang`.
    @[Extern]
    struct BoxInstance
      def initialize(@x : Float32, @y : Float32, @w : Float32, @h : Float32, @radius : Float32, @width : Float32,
                     @fill : UInt32, @border : UInt32)
      end
    end

    private enum Kind
      Boxes
      Glyphs
      Bitmaps
      Picture
    end

    private record Run, kind : Kind, first : Int32, count : Int32

    # The commands to show; `#prepare` takes them.
    @commands = [] of Gfx::Command
    @stale = false
    # The commands shown and the pixels each covers.
    @shown = [] of Gfx::Command
    @covered = [] of Render::Rect
    @versions = [] of UInt64

    @runs = [] of Run
    @boxes = [] of BoxInstance
    @glyphs = [] of Render::Instance
    @bitmaps = [] of Render::Quad
    @pictures = [] of Render::ImageView

    @box_vao = 0_u32
    @box_buf = 0_u32
    @quad_vao = 0_u32
    @quad_buf = 0_u32
    @batch : Render::TextBatch? = nil

    getter pictures

    def commands=(commands : Array(Gfx::Command)) : Array(Gfx::Command)
      unless commands == @commands
        @commands = commands
        @stale = true
      end
      commands
    end

    # Makes everything anew: after a change of fonts or atlases.
    def rebuild : Nil
      @shown.clear
      @stale = true unless @commands.empty? && @covered.empty?
    end

    def empty? : Bool
      @runs.empty?
    end

    # Whether the next frame shows something else.
    def changed? : Bool
      @stale || @pictures.each_with_index.any? { |v, i| v.image.version != @versions[i] }
    end

    # Hands what changed to the GPU and adds the pixels it changes to *damage*.
    # *padding* is where the grid starts, which the passes count from.
    def prepare(cache : Render::GlyphCache, fonts : Render::Font::Collection, typesetter : Typesetter,
                shared : Render::Shared, damage : Render::Damage, padding : Int32) : Nil
      @pictures.each_with_index do |v, i|
        next if v.image.version == @versions[i]
        damage.add(v.clip_x + padding, v.clip_y + padding, v.clip_w, v.clip_h)
      end
      if @stale
        @stale = false
        {@runs, @boxes, @glyphs, @bitmaps, @pictures}.each(&.clear)
        covered = @commands.map do |c|
          r = emit(c, cache, fonts, typesetter, padding)
          Render::Rect.new(r.x + padding, r.y + padding, r.w, r.h)
        end
        Math.max(covered.size, @covered.size).times do |i|
          next if i < @shown.size && i < @commands.size && @shown[i] == @commands[i]
          {@covered[i]?, covered[i]?}.each { |r| damage.add(r.x, r.y, r.w, r.h) if r }
        end
        @shown = @commands
        @covered = covered
        upload(shared)
      end
      @versions = @pictures.map(&.image.version)
    end

    def draw(gpu : Render::GPU, shared : Render::Shared, cache : Render::GlyphCache) : Nil
      @runs.each do |run|
        case run.kind
        in .glyphs?  then @batch.try { |b| gpu.draw_glyphs(b, run.first, run.count) }
        in .picture? then gpu.draw_image(@pictures[run.first])
        in .boxes?
          shared.box.use
          GL.bind_vertex_array(@box_vao)
          GL.draw_arrays_instanced_base_instance(GL::TRIANGLE_STRIP, 0, 4, run.count, run.first)
        in .bitmaps?
          shared.text.use
          GL.bind_vertex_array(@quad_vao)
          GL.active_texture(GL::TEXTURE0 + 1)
          GL.bind_texture(GL::TEXTURE_2D, cache.color.texture)
          GL.active_texture(GL::TEXTURE0)
          GL.bind_texture(GL::TEXTURE_2D, cache.gray.texture)
          GL.draw_arrays_instanced_base_instance(GL::TRIANGLE_STRIP, 0, 4, run.count, run.first)
        end
      end
    end

    def close(shared : Render::Shared) : Nil
      @batch.try { |b| shared.slug.destroy_batch(b) }
      @batch = nil
      {pointerof(@box_buf), pointerof(@quad_buf)}.each { |b| GL.delete_buffers(1, b) }
      {pointerof(@box_vao), pointerof(@quad_vao)}.each { |v| GL.delete_vertex_arrays(1, v) }
      @box_buf = @quad_buf = @box_vao = @quad_vao = 0_u32
    end

    # Adds what *c* draws and returns the pixels it covers, from the grid's
    # corner.
    private def emit(c : Gfx::Box, cache, fonts, typesetter, padding : Int32) : Render::Rect
      x, y = c.x - padding, c.y - padding
      add(Kind::Boxes, @boxes, BoxInstance.new(x, y, c.w, c.h, c.radius, c.width, c.fill, c.border))
      around(x, y, x + c.w, y + c.h)
    end

    private def emit(c : Gfx::Filled, cache, fonts, typesetter, padding : Int32) : Render::Rect
      x, y, s = c.x - padding, c.y - padding, c.scale
      style = Render::Style.new(StaticArray[s, 0_f32, 0_f32, s, x, y], color(c.rgba))
      GfxUtil.emit_shape(style, c.shape.placed).try { |i| add(Kind::Glyphs, @glyphs, i) }
      x0, y0, x1, y1 = c.shape.bounds
      around(x + x0 * s, y + y0 * s, x + x1 * s, y + y1 * s)
    rescue ex : Render::Error
      Render::Log.error { "shape: #{ex.message}" }
      Render::Rect.new(0, 0, 0, 0)
    end

    private def emit(c : Gfx::Text, cache, fonts, typesetter, padding : Int32) : Render::Rect
      x, y = c.x - padding, c.y - padding
      m = fonts.metrics
      k = c.size / fonts.size
      baseline = y + m.ascent * k
      box = Render::Rect.new(0, 0, 0, 0)
      typesetter.line(c.text, c.style).glyphs.each do |(face, g, pen)|
        px = (x + (pen + g.x_offset) * k).to_f32
        py = (baseline - g.y_offset * k).to_f32
        r = if ol = cache.outline(face, g.gid)
              outline(cache, ol, c, px, py, k)
            else
              bitmap(cache, face, g, c, px, py, y, k, m)
            end
        box = box.empty? ? r : box.union(r) unless r.empty?
      end
      box
    end

    private def emit(c : Gfx::Shown, cache, fonts, typesetter, padding : Int32) : Render::Rect
      x, y = (c.x - padding).round.to_i, (c.y - padding).round.to_i
      w, h = Math.max(c.w.round.to_i, 1), Math.max(c.h.round.to_i, 1)
      src, dst = c.fit.place(c.image.width, c.image.height, x, y, w, h)
      @runs << Run.new(Kind::Picture, @pictures.size, 1)
      @pictures << Render::ImageView.new(c.image, Render::ImageLayer::AboveText, *src, *dst, *dst)
      Render::Rect.new(*dst)
    end

    private def outline(cache, ol : Render::OutlineGlyph, c : Gfx::Text, px : Float32, py : Float32, k : Float64) : Render::Rect
      return Render::Rect.new(0, 0, 0, 0) if ol.empty
      s = (ol.size * k).to_f32
      if ol.layered
        style = Render::Style.new(StaticArray[s, 0_f32, 0_f32, -s, px, py], color(c.rgba))
        cache.emit(ol, style).each { |i| add(Kind::Glyphs, @glyphs, i) }
      else
        i = ol.template
        i.xform = StaticArray[s, 0_f32, ol.slant * s, -s]
        origin = i.origin
        origin[0] = px
        origin[1] = py
        i.origin = origin
        r, g, b, a = color(c.rgba)
        i.col = StaticArray[r * a, g * a, b * a, a]
        add(Kind::Glyphs, @glyphs, i)
      end
      lean = ol.slant.abs * Math.max(ol.y0.abs, ol.y1.abs)
      around(px + (ol.x0 - lean) * s, py - ol.y1 * s, px + (ol.x1 + lean) * s, py - ol.y0 * s)
    end

    # A glyph without outlines, such as a bitmap emoji.
    private def bitmap(cache, face : Int32, g, c : Gfx::Text, px : Float32, py : Float32, top : Float32, k : Float64,
                       m) : Render::Rect
      # The box a wide cell has at this size: the cache tells glyphs apart by
      # their scale alone.
      lay = Render::Layout.new(0, Math.max((m.cell_width * k).round.to_i, 1), 0, Math.max((m.cell_height * k).round.to_i, 1),
        (m.ascent * k).round.to_i, k, k)
      ag = cache.glyph(face, g.gid, 2, lay)
      return Render::Rect.new(0, 0, 0, 0) if ag.nil? || ag.w == 0 || ag.h == 0
      if ag.color
        x = (px + (g.x_advance * k - ag.w) / 2).round.to_i
        y = (top + (lay.height - ag.h.to_i) / 2).round.to_i
      else
        x = px.round.to_i + ag.left
        y = py.round.to_i - ag.top
      end
      add(Kind::Bitmaps, @bitmaps, Render::Quad.new(x.to_i16!, y.to_i16!, ag.x, ag.y, ag.w, ag.h, c.rgba,
        Render::Quad::FADED | (ag.color ? Render::Quad::COLOR : 0_u32)))
      Render::Rect.new(x, y, ag.w.to_i, ag.h.to_i)
    end

    private def add(kind : Kind, list : Array(T), item : T) : Nil forall T
      if (run = @runs.last?) && run.kind == kind
        @runs[-1] = run.copy_with(count: run.count + 1)
      else
        @runs << Run.new(kind, list.size, 1)
      end
      list << item
    end

    # The whole pixels from *x0*, *y0* to *x1*, *y1* and those smoothing reaches.
    private def around(x0 : Number, y0 : Number, x1 : Number, y1 : Number) : Render::Rect
      x, y, right, bottom = {x0.floor, y0.floor, x1.ceil, y1.ceil}.map { |v| v.clamp(-1e6, 1e6).to_i }
      Render::Rect.new(x - 1, y - 1, right - x + 2, bottom - y + 2)
    end

    private def color(rgba : UInt32) : StaticArray(Float32, 4)
      StaticArray(Float32, 4).new { |i| ((rgba >> (8 * i)) & 0xff) / 255_f32 }
    end

    private def upload(shared : Render::Shared) : Nil
      unless @boxes.empty?
        if @box_vao == 0
          make(pointerof(@box_vao), pointerof(@box_buf))
          stride = sizeof(BoxInstance)
          { {4, GL::FLOAT, false, 0}, {2, GL::FLOAT, false, 16}, {4, GL::UNSIGNED_BYTE, true, 24},
           {4, GL::UNSIGNED_BYTE, true, 28} }.each_with_index do |(size, type, normalized, at), i|
            GL.enable_vertex_attrib_array(i)
            GL.vertex_attrib_pointer(i, size, type, normalized, stride, Pointer(Void).new(at.to_u64))
            GL.vertex_attrib_divisor(i, 1)
          end
        end
        send(@box_buf, @boxes)
      end
      unless @bitmaps.empty?
        if @quad_vao == 0
          make(pointerof(@quad_vao), pointerof(@quad_buf))
          Render::GPU.quad_attributes
        end
        send(@quad_buf, @bitmaps)
      end
      GL.bind_vertex_array(0)
      if batch = @batch
        shared.slug.update_batch(batch, @glyphs)
      elsif !@glyphs.empty?
        @batch = shared.slug.create_batch(@glyphs)
      end
    end

    private def make(vao : UInt32*, buffer : UInt32*) : Nil
      GL.gen_vertex_arrays(1, vao)
      GL.gen_buffers(1, buffer)
      GL.bind_vertex_array(vao.value)
      GL.bind_buffer(GL::ARRAY_BUFFER, buffer.value)
    end

    private def send(buffer : UInt32, items : Array(T)) : Nil forall T
      GL.bind_buffer(GL::ARRAY_BUFFER, buffer)
      GL.buffer_data(GL::ARRAY_BUFFER, items.size * sizeof(T), items.to_unsafe.as(Void*), GL::STREAM_DRAW)
    end
  end
end
