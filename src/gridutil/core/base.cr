require "vtutil/base"

# The base types (`Color`, `Attr`, `UnderlineStyle`, ...) are vtutil's;
# including it makes them reachable as `GridUtil::Color` and so on.
module GridUtil
  include VTUtil

  VERSION = {{ `shards version "#{__DIR__}"`.chomp.stringify }}

  # Returns the monotonic clock in milliseconds, as shaders and surfaces use it.
  def self.now_ms : Float64
    VTUtil.now_ms
  end
end
