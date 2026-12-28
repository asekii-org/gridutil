# Draws cells, shapes, text and an image without a window and writes the
# picture as a PAM file, which ffmpeg, ImageMagick and most viewers read.
#
#   crystal run examples/picture.cr -- out.pam
require "../src/gridutil"

path = ARGV[0]? || abort "usage: picture OUT.pam"

STAR   = GridUtil::Shape.svg("M12 2l3 7h7l-5.500 4.500 2 7.500-6.500-4.500-6.500 4.500 2-7.500L2 9h7z")
COLORS = Bytes[255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255]

surface = GridUtil::Surface.new(480, 200, padding: 4)
surface.text(0, 0, "hello wörld 你好 🎉", GridUtil::Style.new(fg: "tomato", bold: true, underline: :curly))

surface.gfx(:below_text) do |g|
  g.rect(2, 2, 200, 30, "#334", radius: 8, border: "gold", border_width: 2)
end

image = GridUtil::Image.new(2, 2, COLORS)
image.pixelated = true
surface.gfx do |g|
  g.shape(STAR, 20, 60, scale: 4, fill: "gold")
  g.text(130, 60, "Any size 🎉", size: 33, fill: "white")
  g.text(130, 110, "italic", size: 20, fill: "white", italic: true, opacity: 0.5)
  g.image(image, 390, 100, 64, 64)
end

buffers = GridUtil::Buffers.new(surface)
frame = buffers.draw || abort "nothing was drawn"
File.open(path, "w") do |file|
  file << "P7\nWIDTH #{frame.width}\nHEIGHT #{frame.height}\nDEPTH 4\nMAXVAL 255\nTUPLTYPE RGB_ALPHA\nENDHDR\n"
  file.write(frame.pixels)
end
buffers.recycle(frame)
buffers.close
