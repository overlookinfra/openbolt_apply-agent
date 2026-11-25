# frozen_string_literal: true

# Writes its process id and its parent's into the job beside it, and sleeps
# until something ends it.
File.write(File.join(__dir__, 'helper.pid'), "#{Process.pid} #{Process.ppid}")
sleep 60
