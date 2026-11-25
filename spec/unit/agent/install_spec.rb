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
