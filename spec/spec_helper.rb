# frozen_string_literal: true

require 'rspec'

FILES_DIR = File.expand_path('../files', __dir__)
AGENT = File.join(FILES_DIR, 'mcollective', 'agent', 'openbolt_apply')
RPC_PROTOCOL = 'io.choria.mcorpc.external.v1.rpc_request'
ACTIVATION_PROTOCOL = 'io.choria.mcorpc.external.v1.activation_request'

Dir[File.join(__dir__, 'support', '*.rb')].each { |file| require file }

RSpec.configure do |config|
  config.disable_monkey_patching!
  config.expect_with(:rspec) { |expectations| expectations.syntax = :expect }
  config.order = :random
end
