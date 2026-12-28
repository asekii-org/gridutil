require "./font"

module GridUtil
  # :nodoc:
  # A texture exported as a dma-buf and the framebuffer that draws it: RGBA
  # with premultiplied alpha, top row first.
  class Buffer
    private alias GL = Render::GL

    @@made = Atomic(UInt64).new(0_u64)

    # A number no other buffer of the process has, to tell them apart.
    getter id : UInt64 = @@made.add(1_u64) &+ 1
    getter width : Int32
    getter height : Int32
    getter texture = 0_u32
    getter framebuffer = 0_u32
    getter image : Render::LibEGL::Image
    getter dmabuf : Render::Dmabuf
    # Frames since this buffer was drawn: 0 never.
    property age = 0
    property? held = false

    # The texture is exported before the framebuffer is attached:
    # drivers (iris) otherwise give a buffer the compositor cannot read.
    def initialize(egl : Render::EGL, @width : Int32, @height : Int32)
      GL.gen_textures(1, pointerof(@texture))
      GL.bind_texture(GL::TEXTURE_2D, @texture)
      GL.tex_image2d(GL::TEXTURE_2D, 0, GL::RGBA8, @width, @height, 0, GL::RGBA, GL::UNSIGNED_BYTE, nil)
      GL.tex_parameteri(GL::TEXTURE_2D, GL::TEXTURE_MIN_FILTER, GL::NEAREST)
      GL.tex_parameteri(GL::TEXTURE_2D, GL::TEXTURE_MAG_FILTER, GL::NEAREST)
      @image, @dmabuf = Buffer.export(egl, @texture)
      GL.gen_framebuffers(1, pointerof(@framebuffer))
      GL.bind_framebuffer(GL::FRAMEBUFFER, @framebuffer)
      GL.framebuffer_texture2d(GL::FRAMEBUFFER, GL::COLOR_ATTACHMENT0, GL::TEXTURE_2D, @texture, 0)
      status = GL.check_framebuffer_status(GL::FRAMEBUFFER)
      unless status == GL::FRAMEBUFFER_COMPLETE
        free(egl)
        raise Error.new("framebuffer incomplete (0x#{status.to_s(16)})")
      end
    end

    protected def self.export(egl : Render::EGL, texture : UInt32) : {Render::LibEGL::Image, Render::Dmabuf}
      egl.export(texture)
    rescue ex
      GL.delete_textures(1, pointerof(texture))
      raise Error.new("dma-buf export failed: #{ex.message}", ex)
    end

    # Copies *rects* (nil: all) of *canvas*, rows bottom first, into the buffer.
    def copy(canvas : GL::Framebuffer, rects : Array(Render::Rect)?) : Nil
      GL.bind_framebuffer(GL::READ_FRAMEBUFFER, canvas.id)
      GL.bind_framebuffer(GL::DRAW_FRAMEBUFFER, @framebuffer)
      GL.disable(GL::SCISSOR_TEST)
      (rects || [Render::Rect.new(0, 0, @width, @height)]).each do |r|
        GL.blit_framebuffer(r.x, @height - r.bottom, r.right, @height - r.y, r.x, r.bottom, r.right, r.y,
          GL::COLOR_BUFFER_BIT, GL::NEAREST)
      end
      GL.bind_framebuffer(GL::FRAMEBUFFER, 0)
    end

    # The pixels as straight RGBA rows, top row first.
    def pixels : Bytes
      bytes = GL.read_rgba(@width, @height, @framebuffer, unpremultiply: true)
      # The buffer is top row first already; `read_rgba` flipped it.
      stride = @width * 4
      row = Bytes.new(stride)
      (@height // 2).times do |y|
        top = bytes[y * stride, stride]
        bottom = bytes[(@height - 1 - y) * stride, stride]
        row.copy_from(top)
        top.copy_from(bottom)
        bottom.copy_from(row)
      end
      bytes
    end

    def free(egl : Render::EGL) : Nil
      GL.delete_framebuffers(1, pointerof(@framebuffer)) if @framebuffer != 0
      egl.destroy(@image)
      GL.delete_textures(1, pointerof(@texture))
      @dmabuf.close
      @framebuffer = @texture = 0_u32
    end
  end

  # :nodoc:
  # Buffers drawn in turn and held while someone shows them. Everything but
  # `#release` needs the context of *egl* current.
  class BufferPool
    @buffers = [] of Buffer
    @lock = Mutex.new

    # A pool of *most* buffers of one size at a time.
    def initialize(@egl : Render::EGL, @most : Int32)
    end

    # A free buffer of *width* x *height*, the one drawn last if any; nil when
    # all are held. Free buffers of other sizes go.
    def acquire(width : Int32, height : Int32) : Buffer?
      @lock.synchronize do
        @buffers.reject! do |b|
          next false if b.held? || (b.width == width && b.height == height)
          b.free(@egl)
          true
        end
        same = @buffers.select { |b| b.width == width && b.height == height }
        if free = same.reject(&.held?).min_by? { |b| b.age == 0 ? Int32::MAX : b.age }
          return free
        end
        return if width <= 0 || height <= 0 || same.size >= @most
        Buffer.new(@egl, width, height).tap { |b| @buffers << b }
      end
    end

    # Counts a frame: *drawn* holds it now and is held, the others age.
    def frame(drawn : Buffer? = nil) : Nil
      @lock.synchronize do
        @buffers.each { |b| b.age += 1 if b.age > 0 }
        drawn.try do |b|
          b.age = 1
          b.held = true
        end
      end
    end

    # Gives *buffer* back; any thread may call it.
    def release(buffer : Buffer) : Nil
      @lock.synchronize { buffer.held = false }
    end

    # Frees the buffers nobody holds; true once none is left.
    def drain? : Bool
      @lock.synchronize do
        @buffers.reject! do |b|
          b.free(@egl) unless b.held?
          !b.held?
        end
        @buffers.empty?
      end
    end

    # Frees every buffer, held or not.
    def close : Nil
      @lock.synchronize do
        @buffers.each(&.free(@egl))
        @buffers.clear
      end
    end
  end
end
