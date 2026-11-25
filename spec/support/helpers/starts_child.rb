# frozen_string_literal: true

# Writes its process id and its parent's into the job beside it. Forks a
# child that stays in its process group, writes a child_term file when it
# gets TERM, and runs on, so only KILL ends it within 10 seconds. The child
# writes its process id once it handles TERM. The helper itself sleeps
# until TERM ends it.
File.write(File.join(__dir__, 'helper.pid'), "#{Process.pid} #{Process.ppid}")
fork do
  trap('TERM') { File.write(File.join(__dir__, 'child_term'), 'TERM') }
  File.write(File.join(__dir__, 'child.pid'), Process.pid.to_s)
  10.times { sleep 1 }
end
sleep 60
