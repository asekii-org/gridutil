require "./spec_helper"

describe GridUtil::Buffers do
  it "draws frames in turn, each brought up to date" do
    surface = GridUtil::Surface.new(200, 100)
    buffers = GridUtil::Buffers.new(surface, 2)
    begin
      surface.fill(0, 0, 1, 1, ' ', GridUtil::Style.new(bg: "#ff0000"))
      first = buffers.draw.not_nil!
      {first.width, first.height, first.damage}.should eq({200, 100, nil})
      first.planes.empty?.should be_false
      first.pixels[0, 4].should eq Bytes[255, 0, 0, 255]
      buffers.draw.should be_nil

      surface.fill(0, 1, 1, 1, ' ', GridUtil::Style.new(bg: "#00ff00"))
      second = buffers.draw.not_nil!
      below = surface.cell_height * 200 * 4
      second.pixels[0, 4].should eq Bytes[255, 0, 0, 255]
      second.pixels[below, 4].should eq Bytes[0, 255, 0, 255]

      surface.fill(0, 0, 1, 1, ' ', GridUtil::Style.new(bg: "#0000ff"))
      buffers.draw.should be_nil # both are out
      buffers.recycle(first)
      third = buffers.draw.not_nil!
      third.damage.should_not be_nil
      third.pixels[0, 4].should eq Bytes[0, 0, 255, 255]
      third.pixels[below, 4].should eq Bytes[0, 255, 0, 255]
      {second, third}.each { |f| buffers.recycle(f) }

      surface.resize(120, 80)
      buffers.draw.not_nil!.pixels.size.should eq 120 * 80 * 4
    ensure
      buffers.close
    end
  end
end
