# :nodoc:
# Compile-time helper of `ShaderPipeline.embed`, run by the macro: compiles the
# shaders of a pipeline and prints the Crystal expression that makes it.
#
# Arguments: the caller's directory and the pipeline's path, relative to it.
require "./pipeline"

module GridUtil::Render
  begin
    dir, name = ARGV
    GfxUtil::GL::SlangCompiler.path? || GfxUtil::GL::SlangCompiler.download
    source = ShaderPipeline.source(name, [::Path[dir].expand]) || abort "no shader pipeline #{name} in #{dir}"
    shaders = ShaderPipeline.load(name, [::Path[dir].expand]).groups.flat_map(&.shaders)
    list = shaders.map do |s|
      "::GridUtil::Render::ShaderPipeline::Shader.new(#{s.name.inspect}, #{s.glsl.inspect}, #{s.pointer_glsl.inspect})"
    end
    print "::GridUtil::Render::ShaderPipeline.compiled(#{File.basename(source[0]).inspect}, #{source[1].inspect}, [#{list.join(", ")}])"
  rescue ex : ShaderPipeline::Error | GfxUtil::GL::SlangCompiler::Error
    abort ex.message
  end
end
