# frozen_string_literal: true

# Prints what its arguments ask for on stdout and stderr and exits with the
# exit code they ask for.
require 'json'

arguments = JSON.parse($stdin.read)
$stdout.write(arguments.fetch('stdout', ''))
$stderr.write(arguments.fetch('stderr', ''))
exit arguments.fetch('exitcode', 0)
