# frozen_string_literal: true

source 'https://rubygems.org'

group :rubocop do
  gem 'rubocop', '~> 1.93.0'
  gem 'rubocop-performance'
  gem 'rubocop-rake'
  gem 'rubocop-rspec'
end

group :test do
  # The DDL spec loads the Ruby DDL through this gem, which needs Ruby 3.4 or
  # later. On an older Ruby the Gemfile leaves it out and the test task runs
  # every spec but the DDL spec.
  gem 'choria-mcorpc-support', '>= 2.28.0', require: false if Gem::Version.new(RUBY_VERSION) >= Gem::Version.new('3.4')
  gem 'rake', require: false
  gem 'rspec', require: false
end

group :release, optional: true do
  gem 'faraday-retry', '~> 2.1', require: false
  gem 'github_changelog_generator', '~> 1.18', require: false
  gem 'puppet-blacksmith', '~> 9.1', require: false
end
