require "./spec_helper"

private RED  = GridUtil::Style.new(bg: "#ff0000")
private BLUE = GridUtil::Style.new(bg: "#0000ff")

# What a surface shows, drawn by one that never drew before.
private def fresh(surface : GridUtil::Surface, & : GridUtil::Surface ->) : Bytes
  other = Canvas.new(GridUtil::Surface.new(surface.width, surface.height, surface.font, padding: surface.padding,
    scale: surface.scale, theme: surface.theme))
  surface.rows.times { |y| other.surface.row(y) { |cells| surface.cols.times { |x| cells[x] = surface.cell?(x, y).not_nil! } } }
  yield other.surface
  other.draw(0)
  other.pixels
ensure
  other.try &.close
end

describe GridUtil::Surface do
  it "fits the grid to its size and padding" do
    canvas(200, 100, padding: 7) do |c|
      s = c.surface
      s.cols.should eq (200 - 14) // s.cell_width
      s.rows.should eq (100 - 14) // s.cell_height
      s.cell_at(7, 7).should eq({0, 0})
      s.cell_at(6, 7).should be_nil
      s.cell_at(7 + s.cell_width, 7 + s.cell_height).should eq({1, 1})
    end
  end

  it "takes a size without cells" do
    canvas(0, 0) do |c|
      c.surface.text(0, 0, "x").should eq 1
      c.draw.should eq [] of GridUtil::Rect
      c.surface.scroll
      c.surface.resize(1, 1)
      c.draw(0).should be_nil
    end
  end

  it "returns the columns text takes" do
    canvas do |c|
      s = c.surface
      s.text(0, 0, "abc").should eq 3
      s.text(0, 0, "a你e\u0301").should eq 4
      s.text(0, 0, "a\tb\n").should eq 2
      s.text(0, 0, "\e[31mab").should eq 2
      s.text(0, 0, "\e[31mäb").should eq 2
      s.cell?(0, 0).not_nil!.rune.should eq 'ä'.ord
    end
  end

  it "leaves out what lies outside" do
    canvas do |c|
      s = c.surface
      s.text(-1, 0, "abc")
      s.cell?(0, 0).not_nil!.rune.should eq 'b'.ord
      s.text(s.cols - 1, 0, "你")
      s.cell?(s.cols - 1, 0).not_nil!.blank?.should be_true
      s.text(0, s.rows, "x")
      s.fill(-5, -5, 1000, 1000, 'z')
      s.cell?(s.cols - 1, s.rows - 1).not_nil!.rune.should eq 'z'.ord
      s.cell?(s.cols, 0).should be_nil
      expect_raises(IndexError) { s.row(s.rows) { } }
    end
  end

  it "blanks the other half of a wide character it breaks" do
    canvas do |c|
      s = c.surface
      s.text(0, 0, "你")
      s.text(1, 0, "x")
      s.cell?(0, 0).not_nil!.blank?.should be_true
      s.cell?(0, 0).not_nil!.attr.wide?.should be_false
      s.text(0, 0, "你")
      s.text(0, 0, "x")
      s.cell?(1, 0).not_nil!.attr.wdummy?.should be_false
    end
  end

  it "draws backgrounds where the cells are" do
    canvas(200, 100, padding: 3) do |c|
      s = c.surface
      s.fill(1, 1, 1, 1, ' ', RED)
      c.draw(0).should be_nil
      c.pixel(3 + s.cell_width, 3 + s.cell_height).should eq({255, 0, 0})
      c.pixel(2 + s.cell_width, 3 + s.cell_height).should eq({0x16, 0x16, 0x1c})
    end
  end

  it "draws nothing when nothing changed" do
    canvas do |c|
      s = c.surface
      s.text(0, 0, "abc")
      s.changed?.should be_true
      s.timeout.should eq 0
      c.draw(0)
      s.changed?.should be_false
      s.timeout.should be_nil
      s.text(0, 0, "abc")
      s.changed?.should be_false
      c.draw(1).should eq [] of GridUtil::Rect
      c.draw(0).should be_nil
    end
  end

  it "reports the rows that changed" do
    canvas do |c|
      s = c.surface
      c.draw(0)
      s.text(0, 1, "abc")
      rects = c.draw(1).not_nil!
      rects.size.should eq 1
      rects[0].y.should be <= s.cell_height
      rects[0].height.should be < 3 * s.cell_height
    end
  end

  it "brings older framebuffers up to date" do
    canvas do |c|
      s = c.surface
      other = GL::Framebuffer.new(s.width, s.height, GL::NEAREST)
      c.draw(0)
      s.draw(other.id, 0)
      s.text(0, 0, "first", RED)
      c.draw(1)
      s.text(0, 2, "second", BLUE)
      s.draw(other.id, 2)
      c.draw(2)
      difference(c.pixels, other.read_rgba, s.width).should be_nil
      other.delete
    end
  end

  it "scrolls the rows given" do
    canvas do |c|
      s = c.surface
      s.rows.times { |y| s.text(0, y, y.to_s) }
      s.scroll(1, top: 1, bottom: 2, style: RED)
      s.cell?(0, 0).not_nil!.rune.should eq '0'.ord
      s.cell?(0, 1).not_nil!.rune.should eq '2'.ord
      s.cell?(0, 2).not_nil!.bg.should eq RED.cell(s.theme).bg
      s.cell?(0, 3).not_nil!.rune.should eq '3'.ord if s.rows > 3
      s.scroll(-1)
      s.cell?(0, 0).not_nil!.blank?.should be_true
      s.cell?(0, 1).not_nil!.rune.should eq '0'.ord
      s.scroll(1000)
      s.cell?(0, 1).not_nil!.blank?.should be_true
    end
  end

  it "keeps cells through a new size, font and scale" do
    canvas do |c|
      s = c.surface
      s.text(0, 0, "abc")
      s.resize(300, 150)
      s.cell?(2, 0).not_nil!.rune.should eq 'c'.ord
      width = s.cell_width
      s.resize(300, 150, scale: 2.0)
      s.cell_width.should be > width
      s.cell?(2, 0).not_nil!.rune.should eq 'c'.ord
      c.target.resize(300, 150)
      c.draw(0)
      s.font = GridUtil::Font.new("monospace", 9.0)
      c.draw(0)
      difference(c.pixels, fresh(s) { }, s.width).should be_nil
    end
  end

  it "shows what a new surface would after any changes" do
    random = Random.new(7)
    styles = [GridUtil::Style::DEFAULT, RED, BLUE, GridUtil::Style.new(fg: "gold", bold: true, underline: :curly),
              GridUtil::Style.new(fg: 3, italic: true, struck: true), GridUtil::Style.new(reverse: true)]
    words = ["hello", "你好", "fi => !=", "e\u0301a", "🎉", "│┌─┐", "Ågj", " "]
    star = GridUtil::Shape.svg("M12 2l3 7h7l-5.500 4.500 2 7.500-6.500-4.500-6.500 4.500 2-7.500L2 9h7z")
    image = GridUtil::Texture.new(8, 8, Bytes.new(8 * 8 * 4, 200_u8))
    canvas(330, 240, padding: 5) do |c|
      s = c.surface
      recorded = {} of GridUtil::Layer => Proc(GridUtil::Gfx, Nil)
      c.draw(0)
      before = c.pixels
      250.times do |step|
        random.rand(1..3).times do
          style = styles.sample(random)
          case random.rand(9)
          when 0..3 then s.text(random.rand(-2..s.cols), random.rand(s.rows), words.sample(random), style)
          when 4    then s.fill(random.rand(s.cols), random.rand(s.rows), random.rand(1..9), random.rand(1..3), ' ', style)
          when 5    then s.row(random.rand(s.rows)) { |cells| cells.fill(s.cell('x', style)) }
          when 6
            top = random.rand(s.rows)
            s.scroll(random.rand(-3..3), top: top, bottom: random.rand(top...s.rows), style: style)
          when 7
            x, y, size, word = random.rand(-20..300), random.rand(-20..200), random.rand(8..40), words.sample(random)
            count = random.rand(4)
            layer = GridUtil::Layer.values.sample(random)
            block = ->(g : GridUtil::Gfx) do
              g.rect(x, y, 60, 30, "#445566", radius: 6, border: "white", border_width: 2, opacity: 0.7) if count > 0
              g.text(x + 10, y, word, size: size, fill: "white", italic: count == 2) if count > 1
              g.shape(star, x, y, scale: 1.5, fill: "gold") if count > 2
              g.image(image, x + 30, y + 10, 20, 20) if count == 1
            end
            recorded[layer] = block
            s.gfx(layer) { |g| block.call(g) }
          when 8 then image.fill(random.rand(8), random.rand(8), 3, 3, random.rand(UInt32) | 0xff)
          end
        end
        damage = c.draw(1)
        after = c.pixels
        expected = fresh(s) { |other| recorded.each { |layer, block| other.gfx(layer) { |g| block.call(g) } } }
        if at = difference(after, expected, s.width)
          fail "step #{step}: pixel #{at} is not what a new surface shows"
        end
        if damage
          s.height.times do |y|
            s.width.times do |x|
              i = (y * s.width + x) * 4
              next if after[i, 4] == before[i, 4]
              next if damage.any? { |r| r.x <= x < r.x + r.width && r.y <= y < r.y + r.height }
              fail "step #{step}: pixel #{x}, #{y} changed outside the damage"
            end
          end
        end
        before = after
      end
    end
  end

  describe "#shaders=" do
    it "draws through custom shaders, embedded ones too" do
      canvas do |c|
        s = c.surface
        s.fill(0, 0, s.cols, 1, ' ', RED)
        s.shaders = [GridUtil::Render::ShaderPipeline.embed("render/shaders/mirror.slang")]
        c.draw(0).should be_nil
        c.pixel(s.width - 1, 1).should eq({255, 0, 0})
        c.draw(1).should eq [] of GridUtil::Rect
        s.shaders = [] of GridUtil::Render::ShaderPipeline
        c.draw(1).should be_nil
        c.pixel(1, 1).should eq({255, 0, 0})
      end
    end
  end
end
