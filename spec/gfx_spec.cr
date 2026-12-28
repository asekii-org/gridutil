require "./spec_helper"

describe GridUtil::Gfx do
  it "draws rectangles, borders and clear insides" do
    canvas do |c|
      c.surface.gfx do |g|
        g.rect(10, 10, 40, 30, "#ff0000")
        g.rect(60, 10, 40, 30, border: "#00ff00", border_width: 4)
        g.rect(110, 10, 40, 30, "#0000ff", radius: 15)
      end
      c.draw(0)
      c.pixel(10, 10).should eq({255, 0, 0})
      c.pixel(49, 39).should eq({255, 0, 0})
      c.pixel(50, 39).should eq({0x16, 0x16, 0x1c})
      c.pixel(62, 12).should eq({0, 255, 0})
      c.pixel(80, 25).should eq({0x16, 0x16, 0x1c})
      c.pixel(110, 10).should eq({0x16, 0x16, 0x1c})
      c.pixel(130, 25).should eq({0, 0, 255})
    end
  end

  it "draws under backgrounds, under text and over everything" do
    canvas do |c|
      s = c.surface
      s.fill(0, 0, 2, 1, ' ', GridUtil::Style.new(bg: "#ff0000"))
      s.gfx(:below_cells) { |g| g.rect(0, 0, 200, 100, "#00ff00") }
      c.draw(0)
      c.pixel(1, 1).should eq({255, 0, 0})
      c.pixel(1, s.cell_height + 1).should eq({0, 255, 0})
      s.gfx(:below_text) { |g| g.rect(0, 0, 200, 100, "#0000ff") }
      c.draw(1)
      c.pixel(1, 1).should eq({0, 0, 255})
      s.gfx(:below_text) { }
      c.draw(1)
      c.pixel(1, 1).should eq({255, 0, 0})
    end
  end

  # The largest difference from the background, of what the block draws.
  strongest = ->(draw : Proc(GridUtil::Gfx, Nil)) do
    most = 0
    canvas do |c|
      c.surface.theme = GridUtil::Theme.new(background: "#000000")
      c.surface.gfx { |g| draw.call(g) }
      c.draw(0)
      c.pixels.each_with_index { |v, i| most = Math.max(most, v.to_i) unless i % 4 == 3 }
    end
    most
  end

  square = GridUtil::Shape.svg("M0 0H20V20H0z")
  {
    "rectangles" => ->(g : GridUtil::Gfx, o : Float64) { g.rect(10, 10, 40, 40, "white", opacity: o) },
    "borders"    => ->(g : GridUtil::Gfx, o : Float64) { g.rect(10, 10, 40, 40, border: "white", border_width: 6, opacity: o) },
    "shapes"     => ->(g : GridUtil::Gfx, o : Float64) { g.shape(square, 10, 10, scale: 2, fill: "white", opacity: o) },
    "text"       => ->(g : GridUtil::Gfx, o : Float64) { g.text(10, 10, "█", size: 40, fill: "white", opacity: o) },
    "emoji"      => ->(g : GridUtil::Gfx, o : Float64) { g.text(10, 10, "🎉", size: 40, opacity: o) },
  }.each do |name, draw|
    it "applies opacity to #{name}" do
      whole = strongest.call(->(g : GridUtil::Gfx) { draw.call(g, 1.0) })
      half = strongest.call(->(g : GridUtil::Gfx) { draw.call(g, 0.5) })
      whole.should be > 150
      half.should be_close(whole / 2, 3)
      strongest.call(->(g : GridUtil::Gfx) { draw.call(g, 0.0) }).should eq 0
    end
  end

  it "draws nothing for a recording like the last" do
    canvas do |c|
      s = c.surface
      2.times do |i|
        s.gfx do |g|
          g.rect(10, 10, 20, 20, "white")
          g.text(40, 10, "text", size: 20)
        end
        s.changed?.should eq i == 0
        c.draw(i)
      end
    end
  end

  it "shows an image changed in the frame that records it again" do
    canvas do |c|
      image = GridUtil::Texture.new(10, 10)
      record = ->(count : Int32) do
        c.surface.gfx do |g|
          g.image(image, 10, 10)
          count.times { |i| g.rect(100 + 20 * i, 50, 10, 10, "white") }
        end
      end
      record.call(0)
      c.draw(0)
      image.fill(0, 0, 10, 10, 0xff0000ff_u32)
      record.call(1)
      c.draw(1)
      c.pixel(12, 12).should eq({255, 0, 0})
      image.fill(0, 0, 10, 10, 0x0000ffff_u32)
      c.surface.changed?.should be_true
      c.draw(1)
      c.pixel(12, 12).should eq({0, 0, 255})
    end
  end

  it "measures what it draws" do
    canvas do |c|
      s = c.surface
      width, height = s.measure("four")
      width.should be_close(4 * s.cell_width, 4)
      height.should eq s.cell_height
      s.measure("four", s.font_pixels * 2)[0].should be_close(width * 2, 0.01)
      s.measure("").should eq({0.0, s.cell_height.to_f})
    end
  end
end

describe GridUtil::Shape do
  it "reads SVG paths" do
    GridUtil::Shape.svg("M2 4H8V16H2z").bounds.should eq({2_f32, 4_f32, 8_f32, 16_f32})
    expect_raises(ArgumentError) { GridUtil::Shape.svg("nonsense") }
    expect_raises(ArgumentError) { GridUtil::Shape.new { } }
  end

  it "fills its outline" do
    canvas do |c|
      square = GridUtil::Shape.new { |p| p.move_to(0, 0).line_to(10, 0).line_to(10, 10).line_to(0, 10) }
      c.surface.gfx { |g| g.shape(square, 20, 30, scale: 2, fill: "#ff0000") }
      c.draw(0)
      c.pixel(21, 31).should eq({255, 0, 0})
      c.pixel(38, 48).should eq({255, 0, 0})
      c.pixel(42, 48).should eq({0x16, 0x16, 0x1c})
    end
  end
end
