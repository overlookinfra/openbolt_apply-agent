# frozen_string_literal: true

# Loads the Ruby DDL through the MCollective client library once per process,
# with a config whose libdir points at this module's files. This is the one
# file of the suite that requires the choria gem, and it does so only when
# a spec loads a DDL, so every spec but the DDL spec runs without the gem.
module RubyDDL
  def self.load(agent)
    @loaded ||= {}
    @loaded[agent] ||= begin
      require 'mcollective'
      require 'tempfile'

      config = Tempfile.new(['openbolt_apply-ddl', '.cfg'])
      config.puts "libdir = #{FILES_DIR}"
      config.puts 'logger_type = console'
      config.puts 'loglevel = error'
      config.close
      MCollective::Config.instance.loadconfig(config.path)
      MCollective::DDL.new(agent, :agent)
    end
  end
end
