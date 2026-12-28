require "../src/gridutil"
s = GridUtil::Surface.new(400, 200, padding: 4)
s.text(0, 0, "hello wörld 你好 🎉", GridUtil::Style.new(fg: "tomato", bold: true, underline: :curly))
star = GridUtil::Shape.svg("M12 2l3 7h7l-5.500 4.500 2 7.500-6.500-4.500-6.500 4.500 2-7.500L2 9h7z")
s.gfx(:below_text) { |g| g.rect(2, 2, 200, 30, "#334", radius: 8, border: "gold", border_width: 2) }
s.gfx do |g|
  g.shape(star, 20, 60, scale: 4, fill: "gold")
  g.text(130, 60, "Any size 🎉 fi", size: 33, fill: "white")
  g.text(130, 110, "italic", size: 20, fill: "white", italic: true, opacity: 0.5)
  g.image(GridUtil::Image.new(2, 2, Bytes[255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255]).tap(&.pixelated=(true)), 320, 100, 64, 64)
end
b = GridUtil::Buffers.new(s)
f = b.draw.not_nil!
File.write(ARGV[0], "P7\nWIDTH #{f.width}\nHEIGHT #{f.height}\nDEPTH 4\nMAXVAL 255\nTUPLTYPE RGB_ALPHA\nENDHDR\n".to_slice + f.pixels)
b.recycle(f)
p b.draw.nil?, s.cols, s.rows, s.timeout
b.close
