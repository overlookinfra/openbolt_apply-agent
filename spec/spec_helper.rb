# frozen_string_literal: true

require 'rspec'
require 'fileutils'
require 'securerandom'
require 'tmpdir'

FILES_DIR = File.expand_path('../files', __dir__)
AGENT = File.join(FILES_DIR, 'mcollective', 'agent', 'openbolt_apply')
LAUNCHER = File.join(__dir__, 'support', 'launcher.rb')
RPC_PROTOCOL = 'io.choria.mcorpc.external.v1.rpc_request'
ACTIVATION_PROTOCOL = 'io.choria.mcorpc.external.v1.activation_request'

# The launcher is a program the runner starts, not a file the suite loads.
(Dir[File.join(__dir__, 'support', '*.rb')] - [LAUNCHER]).each { |file| require file }

# Every example gets its own directory for the job root the launcher gives
# the agent, a job, and the AgentRunner and JobHelpers methods that run the
# agent against them. The root does not exist until the first put creates it.
RSpec.shared_context 'with a job root' do
  include AgentRunner
  include JobHelpers

  let(:workdir) { Dir.mktmpdir('openbolt_apply-root') }
  let(:root) { File.join(workdir, 'openbolt_apply-jobs') }
  let(:job) { SecureRandom.hex(8) }
  let(:job_dir) { File.join(root, job) }

  after { FileUtils.remove_entry_secure(workdir) }
end

RSpec.configure do |config|
  config.disable_monkey_patching!
  config.expect_with(:rspec) { |expectations| expectations.syntax = :expect }
  config.order = :random
end
