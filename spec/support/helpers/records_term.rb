# frozen_string_literal: true

# Prints TERM on stdout when it gets that signal, and then exits.
trap('TERM') do
  $stdout.write('TERM')
  exit
end
File.write(File.join(__dir__, 'helper.pid'), Process.pid.to_s)
sleep 60
