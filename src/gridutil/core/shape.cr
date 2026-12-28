require "./base"
require "../render"

module GridUtil
  # A filled outline to draw with `Gfx#shape`, sharp at any size.
  #
  # Coordinates are in units of your own, *y* down. Keep a shape and draw it
  # often: each one takes a place on the GPU that is only given back when the
  # program ends.
  #
  # ```
  # check = GridUtil::Shape.svg("M4 12l5 5L20 6l-2-2-9 9-3-3z")
  # surface.gfx { |g| g.shape(check, 10, 10, scale: 2, fill: "white") }
  # ```
  class Shape
    # Returns the left, top, right and bottom edge, control points included.
    getter bounds : {Float32, Float32, Float32, Float32}

    @placed : Render::Shape? = nil
    @generation = -1

    # Makes a shape of the outline drawn in the block, contours closed.
    #
    # Raises `ArgumentError` when it has no points or one that is not finite.
    def initialize(@rule : Render::FillRule = :nonzero, & : Render::Path ->)
      @path = Render::Path.new
      begin
        yield @path
      rescue ex : Render::Error
        raise ArgumentError.new(ex.message)
      end
      xy = @path.xy
      raise ArgumentError.new("a shape needs points") if xy.empty?
      x0 = y0 = Float32::INFINITY
      x1 = y1 = -Float32::INFINITY
      (xy.size // 2).times do |i|
        x0 = Math.min(x0, xy[2 * i])
        x1 = Math.max(x1, xy[2 * i])
        y0 = Math.min(y0, xy[2 * i + 1])
        y1 = Math.max(y1, xy[2 * i + 1])
      end
      @bounds = {x0, y0, x1, y1}
    end

    # Returns the shape of SVG path data, the `d` of a `<path>`.
    #
    # Raises `ArgumentError` when *data* is no path.
    def self.svg(data : String, rule : Render::FillRule = :nonzero) : Shape
      # The parser is that of vector glyphs, which wants a fill and a view box.
      path = Glyphs::Vector.parse("fill=nonzero,fg:#{data}".to_slice, "0,0,24,24", nil, nil).layers[0].path
      points = path.points.map(&.to_f32)
      new(rule) do |p|
        path.each do |op, i|
          case op
          in .move?  then p.move_to(points[i], points[i + 1])
          in .line?  then p.line_to(points[i], points[i + 1])
          in .quad?  then p.quad_to(points[i], points[i + 1], points[i + 2], points[i + 3])
          in .cubic? then p.cubic_to(points[i], points[i + 1], points[i + 2], points[i + 3], points[i + 4], points[i + 5])
          in .close? then nil
          end
        end
      end
    rescue ex : Glyphs::Error
      raise ArgumentError.new("not a path: #{ex.message}")
    end

    # :nodoc:
    # The shape in the atlas of the process, put there on first use.
    def placed : Render::Shape
      if (placed = @placed) && @generation == Render::Outlines.generation
        return placed
      end
      @generation = Render::Outlines.generation
      @placed = Render::Outlines.atlas.add_path(@path, @rule)
    end
  end
end
