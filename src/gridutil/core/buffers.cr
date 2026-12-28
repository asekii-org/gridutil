require "./buffer_pool"
require "../surface"

module GridUtil
  # Draws a surface into dma-bufs with an OpenGL context of its own, for hosts
  # without one: Wayland, Vulkan, or plain pixels.
  #
  # ```
  # buffers = GridUtil::Buffers.new(surface)
  # if frame = buffers.draw
  #   show(frame.pixels) # or frame.planes, without a copy
  #   buffers.recycle(frame)
  # end
  # ```
  class Buffers
    # A plane of a frame: its dma-buf file descriptor, owned by the frame's
    # `Buffers`, the byte offset of its first pixel and its row stride.
    record Plane, fd : Int32, offset : UInt32, stride : UInt32

    # A drawn buffer: RGBA with premultiplied alpha, top row first, in the DRM
    # format *fourcc* with *modifier*.
    #
    # Its descriptors stay valid until `Buffers#recycle` got it back and a frame
    # of another size is drawn, or the `Buffers` closes.
    class Frame
      getter width : Int32
      getter height : Int32
      getter fourcc : UInt32
      getter modifier : UInt64
      getter planes : Array(Plane)
      # Returns the rectangles that changed since the frame the same buffer
      # showed last, nil for all of it.
      getter damage : Array(Rect)?

      # :nodoc:
      getter buffer : Buffer

      # :nodoc:
      def initialize(@egl : Render::EGL, @buffer : Buffer, @damage : Array(Rect)?)
        @width = @buffer.width
        @height = @buffer.height
        @fourcc = @buffer.dmabuf.fourcc
        @modifier = @buffer.dmabuf.modifier
        @planes = @buffer.dmabuf.planes.map { |p| Plane.new(p.fd, p.offset, p.stride) }
      end

      # Returns the pixels as straight RGBA rows, top row first. Call it before
      # `Buffers#recycle`.
      def pixels : Bytes
        @egl.make_current
        @buffer.pixels
      end
    end

    getter surface : Surface

    @egl : Render::EGL
    @pool : BufferPool
    # The frame is drawn here, rows bottom first, then copied into a buffer.
    @canvas : Render::GL::Framebuffer? = nil
    # What changed since each of the last frames.
    @damage = Render::Damage.new
    @size = {0, 0}
    @fresh = false
    @closed = false

    # Makes an output for *surface*, which no other context may draw, with up to
    # *count* buffers, 2 or more.
    #
    # Raises `Error` when there is no OpenGL 4.3 core context.
    def initialize(@surface : Surface, count : Int32 = 3)
      raise ArgumentError.new("need 2 buffers or more") if count < 2
      @egl = begin
        Render::EGL.new
      rescue ex : Render::EGL::Error
        raise Error.new(ex.message, ex)
      end
      @pool = BufferPool.new(@egl, count)
    end

    # Draws a frame when the surface changed; nil when it did not, or when all
    # buffers are out. Makes the context of the output current.
    def draw : Frame?
      width, height = @surface.width, @surface.height
      return if @closed || width == 0 || height == 0
      @egl.make_current
      Render::GL.load { |name| Render::LibEGL.eglGetProcAddress(name).as(Void*) } unless Render::GL.loaded?
      return unless buffer = @pool.acquire(width, height)
      canvas = @canvas ||= Render::GL::Framebuffer.new(width, height, Render::GL::NEAREST)
      unless @size == {width, height}
        @size = {width, height}
        canvas.resize(width, height)
        @damage.resize(width, height)
        @fresh = true
      end
      changed = @surface.draw(canvas.id, @fresh ? 0 : 1)
      return if changed && changed.empty? && !@fresh
      @fresh = false
      changed ? changed.each { |r| @damage.add(r.x, r.y, r.width, r.height) } : @damage.full!
      @damage.finish
      rects = @damage.since(buffer.age)
      buffer.copy(canvas, rects)
      @pool.frame(buffer)
      Render::GL.finish
      Frame.new(@egl, buffer, rects.try &.map { |r| Rect.new(r.x, r.y, r.w, r.h) })
    end

    # Gives *frame*'s buffer back to draw into; any thread may call it.
    def recycle(frame : Frame) : Nil
      @pool.release(frame.buffer)
    end

    # Closes the surface, the buffers and the context.
    def close : Nil
      return if @closed
      @closed = true
      @egl.make_current
      @surface.close
      @pool.close
      @canvas.try(&.delete)
      @egl.close
    end
  end
end
