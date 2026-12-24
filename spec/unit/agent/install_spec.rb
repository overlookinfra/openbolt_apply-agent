# frozen_string_literal: true

require 'spec_helper'
require 'yaml'

RSpec.describe 'the openbolt_apply module as installed' do
  # The Choria server runs the agent file directly, so what the harness
  # bypasses by naming the interpreter has to be true for the committed file.
  describe 'the agent file' do
    it 'is executable' do
      expect(File.stat(AGENT).mode & 0o111).to eq(0o111)
    end

    it 'starts with an absolute shebang naming the Ruby that OpenVox ships, started without rubygems' do
      expect(File.new(AGENT).readline.chomp).to eq('#!/opt/puppetlabs/puppet/bin/ruby --disable-gems')
    end
  end

  # cmd.exe looks for a program that is named without a path in the current
  # directory before PATH, and the Choria server starts the launcher in its
  # temp directory.
  describe 'the Windows launcher' do
    # A for loop starts the command in its parentheses and the one behind do.
    # echo, set, and setlocal are commands of cmd.exe itself.
    it 'starts every program by its path and none by a bare name' do
      lines = File.readlines("#{AGENT}.bat", chomp: true).grep_v(/\Arem /)
      commands = lines.flat_map { |line| line.sub(/\Aif not defined \w+ /, '').sub(/\Afor .+ in \('(.+)'\) do /, "\\1\n").lines }
      programs = commands.map { |command| command[/\A@?(\S+)/, 1] } - ['echo', 'set', 'setlocal']

      expect(programs).not_to be_empty
      expect(programs).to all(match(/\A"?%\w+%\\/))
    end
  end

  # The Puppet module installs the files data/plugin.yaml lists and no others.
  describe 'the list of files' do
    let(:plugin) { YAML.safe_load_file(File.expand_path('../../../data/plugin.yaml', __dir__)) }

    def listed(key)
      plugin.fetch("mcollective_agent_openbolt_apply::#{key}")
    end

    it 'names every file that ships and none that does not' do
      plugin_root = File.join(FILES_DIR, 'mcollective')
      shipped = Dir.glob('**/*', base: plugin_root).select { |path| File.file?(File.join(plugin_root, path)) }

      expect(listed('server_files') + listed('common_files') + listed('client_files')).to match_array(shipped)
    end

    it 'marks the agent script as the one executable' do
      expect(listed('executable_files')).to eq(['agent/openbolt_apply'])
    end
  end
end
