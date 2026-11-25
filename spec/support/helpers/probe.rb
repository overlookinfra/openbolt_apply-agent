# frozen_string_literal: true

# Prints whether it has rubygems, its working directory, its environment,
# its external encoding, and the arguments it parsed from stdin, as JSON.
require 'json'

arguments = JSON.parse($stdin.read)
$stdout.write(JSON.generate('rubygems' => !defined?(Gem).nil?, 'directory' => Dir.pwd, 'environment' => ENV.to_h,
  'encoding' => Encoding.default_external.name, 'arguments' => arguments))
