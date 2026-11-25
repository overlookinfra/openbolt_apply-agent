# frozen_string_literal: true

require 'rspec/core/rake_task'

RSpec::Core::RakeTask.new(:test) do |task|
  # The DDL spec loads the Ruby DDL through the choria gem, which the Gemfile
  # leaves out below Ruby 3.4.
  task.exclude_pattern = 'spec/unit/ddl_spec.rb' unless Gem.loaded_specs.key?('choria-mcorpc-support')
end

task default: :test
