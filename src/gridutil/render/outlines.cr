require "./outlines/reader"
require "./outlines/outline"
require "./outlines/cpal"
require "./outlines/variations"
require "./outlines/colr"
require "../core/base"

module GridUtil::Render::Glyphs
  # :nodoc:
  alias Reason = ::GridUtil::Glyphs::Reason
  # :nodoc:
  alias Format = ::GridUtil::Glyphs::Format
  # :nodoc:
  alias SizeMode = ::GridUtil::Glyphs::SizeMode
  # :nodoc:
  alias HAlign = ::GridUtil::Glyphs::HAlign
  # :nodoc:
  alias VAlign = ::GridUtil::Glyphs::VAlign

  # Largest decoded payload.
  MAX_PAYLOAD = 65536
  # Most outlines in a color payload.
  MAX_OUTLINES = 1024
  # Most points of all outlines of one registration.
  MAX_TOTAL_POINTS = 0x40000

  # :nodoc:
  alias Error = ::GridUtil::Glyphs::Error

  protected def self.malformed : NoReturn
    raise Error.new(Reason::MalformedPayload)
  end

  # The OpenType data of a registration as sent: a `glyf` record per
  # outline, the `COLR` and `CPAL` tables (empty for `glyf`).
  record Tables, glyphs : Array(Bytes), colr : Bytes, cpal : Bytes
end

require "./outlines/registration"
require "./outlines/glossary"
