# frozen_string_literal: true

require 'rspec'

FILES_DIR = File.expand_path('../files', __dir__)

Dir[File.join(__dir__, 'support', '*.rb')].each { |file| require file }

RSpec.configure do |config|
  config.disable_monkey_patching!
  config.expect_with(:rspec) { |expectations| expectations.syntax = :expect }
  config.order = :random
end
