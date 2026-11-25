# frozen_string_literal: true

# Writes a term file beside it when it gets TERM and runs on. It writes an
# ended file when nothing ended it within 10 seconds.
trap('TERM') { File.write(File.join(__dir__, 'term'), 'TERM') }
File.write(File.join(__dir__, 'helper.pid'), Process.pid.to_s)
10.times { sleep 1 }
File.write(File.join(__dir__, 'ended'), 'ended')
