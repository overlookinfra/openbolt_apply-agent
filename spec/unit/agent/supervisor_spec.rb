# frozen_string_literal: true

require 'spec_helper'
require 'etc'
require 'rbconfig'

load AGENT unless defined?(OpenboltApply::Agent)

# What the supervisor that run starts does with the helper, seen in what it
# leaves in the job. A stop runs the supervisor in this process with a time
# of its own, so no example waits through the deadline or the 5 seconds.
RSpec.describe 'the openbolt_apply supervisor' do
  include_context 'with a job root'

  # A supervisor in this process checks its directory against this root.
  before { stub_const('OpenboltApply::ROOT', root) }

  def stop
    File.write(File.join(job_dir, 'stop'), '')
  end

  def job_file(name)
    File.read(File.join(job_dir, name), encoding: Encoding::UTF_8)
  end

  # Starts the supervisor in a process of its own, like run does, and returns
  # its stdout, its stderr, and its exit status.
  def supervise(directory)
    Open3.capture3({ 'PATH' => ENV.fetch('PATH', '') }, RbConfig.ruby, '--disable-gems', agent_with_root(root), 'supervise', directory, '30',
      unsetenv_others: true, chdir: workdir)
  end

  describe 'the helper it starts' do
    it 'gets its arguments on stdin with UTF-8 as its external encoding without a locale, so characters outside ASCII arrive intact' do
      run_helper('probe', arguments: { 'catalog' => 'café ☕' })

      expect(wait_for_result).to eq('exitcode' => 0)
      probe = JSON.parse(job_file('stdout'))
      expect(probe['encoding']).to eq('UTF-8')
      expect(probe['arguments']).to eq('catalog' => 'café ☕')
    end

    it 'runs with rubygems, in /, with the agent environment, HOME, and the bin directory of Ruby first on PATH' do
      run_helper('probe')

      expect(wait_for_result).to eq('exitcode' => 0)
      probe = JSON.parse(job_file('stdout'))
      expect(probe['rubygems']).to be(true)
      expect(probe['directory']).to eq('/')
      expect(probe['environment'].keys).to contain_exactly('CHORIA_EXTERNAL_REQUEST', 'CHORIA_EXTERNAL_REPLY', 'CHORIA_EXTERNAL_PROTOCOL',
        'CHORIA_EXTERNAL_CONFIG', 'CHORIA_EXTERNAL_FACTS', 'PATH', 'HOME')
      expect(probe['environment']['HOME']).to eq(Etc.getpwuid(Process.uid).dir)
      expect(probe['environment']['PATH']).to eq([RbConfig::CONFIG['bindir'], ENV.fetch('PATH', '')].join(File::PATH_SEPARATOR))
    end
  end

  describe 'a helper that ends by itself' do
    it 'removes the arguments and the plugins once the helper has ended and keeps the helper script and the output' do
      put_file('plugins', 'the plugins')
      run_helper('prints_and_exits', arguments: { 'stdout' => 'out' })
      wait_for_result

      expect(Dir.children(job_dir)).to contain_exactly('job.json', 'helper.rb', 'stdout', 'stderr', 'supervisor_stderr', 'supervisor_lock', 'result.json')
      expect(job_file('helper.rb')).to eq(File.read(File.join(JobHelpers::HELPERS_DIR, 'prints_and_exits.rb')))
      expect(job_file('stdout')).to eq('out')
    end
  end

  describe 'a helper that something else ends' do
    it 'records the signal that ended it' do
      run_helper('sleeps')
      Process.kill('KILL', wait_for('helper.pid').split.first.to_i)

      expect(wait_for_result).to eq('error' => 'The helper was ended by signal 9')
    end
  end

  describe 'a supervisor that gets TERM' do
    it 'takes the helper and the child in the group of the helper with it' do
      run_helper('starts_child')
      helper_pid, supervisor_pid = wait_for('helper.pid').split.map(&:to_i)

      begin
        child_pid = wait_for('child.pid').to_i
        Process.kill('TERM', supervisor_pid)

        expect(gone?(helper_pid)).to be(true)
        expect(gone?(child_pid)).to be(true)
      ensure
        # An example that fails leaves the supervisor and the group of the
        # helper to this KILL.
        [supervisor_pid, -helper_pid].each do |pid|
          Process.kill('KILL', pid)
        rescue Errno::ESRCH
          # It has ended.
        end
      end
    end
  end

  describe 'a helper that cannot be started' do
    it 'records the start error of a helper whose arguments file is gone, and removes the plugins' do
      put_file('helper', 'exit 0')
      put_file('plugins', 'the plugins')

      # run checks the arguments file, so it cannot start this supervisor.
      _stdout, _stderr, exit_status = supervise(job_dir)

      expect(exit_status).to be_success
      result = wait_for_result
      expect(result.keys).to eq(['error'])
      expect(result['error']).to start_with('The helper could not be started: Errno::ENOENT')
      expect(Dir.children(job_dir)).not_to include('plugins.tgz')
    end
  end

  # The supervisor removes files under its directory, so it has to refuse
  # every directory that is not the one of a job.
  describe 'a directory that is not the one of a job' do
    # Puts the files of a job into the directory and expects that the
    # supervisor refuses it and leaves exactly those files there.
    def expect_refusal(directory)
      path = File.expand_path(directory, workdir)
      planted = ['helper.rb', 'arguments.json', 'plugins.tgz']
      FileUtils.mkdir_p(path)
      planted.each { |name| File.write(File.join(path, name), 'planted') }

      _stdout, stderr, exit_status = supervise(directory)

      expect(Dir.children(path)).to match_array(planted)
      expect(stderr).to start_with("The directory #{directory.inspect} is not the directory of a job under ")
      expect(exit_status.exitstatus).to eq(1)
    end

    it 'refuses the root itself' do
      expect_refusal(root)
    end

    it 'refuses a directory in the root that is not named like a job' do
      expect_refusal(File.join(root, 'backup'))
    end

    it 'refuses a relative path, also when it leads to a job' do
      expect_refusal(File.join(File.basename(root), job))
    end

    it 'refuses a directory outside the root, also when it is named like a job' do
      expect_refusal(File.join(workdir, job))
    end

    # An empty path leads to files in / of the machine that runs the suite.
    # The expectations stop a supervisor that does not refuse it before it
    # touches one.
    it 'refuses an empty path before it opens, renames, removes, or starts anything, in process' do
      [:new, :rename, :delete].each { |name| expect(File).not_to receive(name) }
      expect(Process).not_to receive(:spawn)

      expect { OpenboltApply::Supervisor.new('', 30).run }
        .to raise_error(SystemExit).and output(/\AThe directory "" is not the directory of a job under /).to_stderr
    end
  end

  # The supervisor runs in this process and starts a real helper, which is
  # then a child of this process.
  describe 'a stop, in process' do
    let(:supervisor) { OpenboltApply::Supervisor.new(job_dir, 30) }
    let(:helpers) { [] }

    before do
      allow(Process).to receive(:spawn).and_wrap_original do |original, *arguments, **options|
        original.call(*arguments, **options).tap { |pid| helpers << pid }
      end
    end

    # An example that fails before the supervisor collected its helper leaves
    # the helper and its group to this hook.
    after do
      helpers.each do |pid|
        Process.kill('KILL', -pid)
        Process.wait(pid)
      rescue Errno::ESRCH, Errno::ECHILD
        # The supervisor ended and collected it.
      end
    end

    it 'stops the helper once its clock passed the deadline, records that it timed out, and keeps neither the arguments nor the plugins' do
      put_file('plugins', 'the plugins')
      put_helper('sleeps')
      slept = stub_time(supervisor) { wait_for('helper.pid') }

      supervisor.run

      expect(wait_for_result).to eq('error' => 'The helper was stopped after 30 seconds', 'timed_out' => true)
      expect(Dir.children(job_dir)).not_to include('arguments.json', 'plugins.tgz')
      expect(slept).to eq(Array.new(61, 0.5) + [5])
    end

    it 'sends TERM first, which reaches a helper that handles it' do
      put_helper('records_term')
      stub_time(supervisor) do |seconds|
        wait_for('helper.pid')
        stop
        wait_for('stdout') if seconds == 5
      end

      supervisor.run

      expect(wait_for_result).to eq('error' => 'The helper was stopped on request')
      expect(job_file('stdout')).to eq('TERM')
    end

    it 'ends a helper that runs on after TERM with KILL once the 5 seconds passed, and collects it' do
      put_helper('survives_term')
      slept = stub_time(supervisor) do |seconds|
        wait_for('helper.pid')
        stop
        wait_for('term') if seconds == 5
      end

      supervisor.run

      expect(wait_for_result).to eq('error' => 'The helper was stopped on request')
      expect(slept).to eq([0.5, 5])
      expect(File.exist?(File.join(job_dir, 'ended'))).to be(false)
      expect { Process.wait(helpers.first, Process::WNOHANG) }.to raise_error(Errno::ECHILD)
    end

    it 'sends TERM and then KILL to the whole group of the helper, which ends a child that runs on after TERM' do
      put_helper('starts_child')
      stub_time(supervisor) do |seconds|
        wait_for('child.pid')
        stop
        wait_for('child_term') if seconds == 5
      end

      supervisor.run

      expect(wait_for_result).to eq('error' => 'The helper was stopped on request')
      expect(gone?(wait_for('child.pid').to_i)).to be(true)
    end
  end

  # status takes a lock file without a lock for the one of a supervisor that
  # ended. So it gets a request here each time the supervisor opened or
  # renamed a file, and none may find a file like that. One more request comes
  # after a garbage collection while the helper runs.
  describe 'the lock it takes, in process' do
    it 'is on its file before status can find the file, so status answers completed only with the result' do
      put_file('helper', 'exit 0')
      put_file('arguments', '{}')
      stub_spawn
      allow(Process).to receive(:kill).with(0, 4242).and_return(1)
      reply_in_process('run', { 'job' => job, 'timeout' => 30 })
      answers = []
      # A lock file that nothing refers to is closed by a garbage collection.
      allow(Process).to receive(:wait2) do
        GC.start
        answers << reply_in_process('status', { 'job' => job })['data'].values_at('completed', 'exitcode')
        [4242, instance_double(Process::Status, exitstatus: 3)]
      end
      [:new, :rename].each do |step|
        allow(File).to receive(step).and_wrap_original do |original, *arguments|
          original.call(*arguments).tap { answers << reply_in_process('status', { 'job' => job })['data'].values_at('completed', 'exitcode') }
        end
      end

      OpenboltApply::Supervisor.new(job_dir, 30).run

      expect(answers.pop).to eq([true, 3])
      expect(answers.uniq).to eq([[false, nil]])
    end
  end

  # The supervisor looks at the helper's exit before the reason to stop it.
  # Only a stubbed wait can make the helper end between those 2 looks.
  describe 'a helper that has ended by the time the supervisor sees the stop file, in process' do
    let(:supervisor) { OpenboltApply::Supervisor.new(job_dir, 30) }

    before do
      FileUtils.mkdir_p(job_dir)
      allow(Process).to receive(:spawn).and_return(4242)
      allow(Process).to receive(:kill)
      allow(Process).to receive(:wait2).and_return(nil, [4242, instance_double(Process::Status, exitstatus: 3)])
      stub_time(supervisor)
    end

    it 'keeps the exit code of a helper that ended when the stop file appeared and does not stop it' do
      stop

      supervisor.run

      expect(Process).not_to have_received(:kill)
      expect(wait_for_result).to eq('exitcode' => 3)
    end
  end

  # The helper has ended with exit code 3 at the first look, so every sleep
  # is one of the removal.
  describe 'the removal of the inputs, in process' do
    let(:supervisor) { OpenboltApply::Supervisor.new(job_dir, 30) }
    let(:arguments_path) { File.join(job_dir, 'arguments.json') }
    let(:plugins_path) { File.join(job_dir, 'plugins.tgz') }

    before do
      FileUtils.mkdir_p(job_dir)
      File.write(arguments_path, '{}')
      stub_spawn
      allow(Process).to receive(:wait2).and_return([4242, instance_double(Process::Status, exitstatus: 3)])
      allow(File).to receive(:delete).and_call_original
    end

    def warning(path, error)
      "The openbolt_apply supervisor could not remove #{path}: #{error}: #{error.new.message}\n"
    end

    it 'removes the arguments before the result appears' do
      arguments_left = []
      allow(File).to receive(:rename).and_wrap_original do |original, from, to|
        arguments_left << File.exist?(arguments_path) if to == File.join(job_dir, 'result.json')
        original.call(from, to)
      end
      stub_time(supervisor)

      supervisor.run

      expect(arguments_left).to eq([false])
    end

    it 'tries the removal again every 0.1 seconds and writes the result without a warning once it works' do
      failures = 0
      allow(File).to receive(:delete).with(arguments_path).and_wrap_original do |original, path|
        failures += 1
        raise Errno::EACCES if failures <= 2

        original.call(path)
      end
      slept = stub_time(supervisor)

      expect { supervisor.run }.not_to output.to_stderr
      expect(wait_for_result).to eq('exitcode' => 3)
      expect(slept).to eq([0.1, 0.1])
      expect(File.exist?(arguments_path)).to be(false)
    end

    it 'removes the plugins and writes the result with the exit code and a warning when the arguments cannot be removed in 5 seconds of tries' do
      File.write(plugins_path, 'the plugins')
      allow(File).to receive(:delete).with(arguments_path).and_raise(Errno::EROFS)
      slept = stub_time(supervisor)

      expect { supervisor.run }.to output(warning(arguments_path, Errno::EROFS)).to_stderr
      expect(wait_for_result).to eq('exitcode' => 3)
      expect(File.exist?(plugins_path)).to be(false)
      expect(slept.sum).to be_within(0.2).of(5)
    end

    it 'writes the result with the exit code and a warning for each input after 5 seconds of tries for both' do
      File.write(plugins_path, 'the plugins')
      allow(File).to receive(:delete).with(arguments_path).and_raise(Errno::EACCES)
      allow(File).to receive(:delete).with(plugins_path).and_raise(Errno::EACCES)
      slept = stub_time(supervisor)

      expect { supervisor.run }.to output(warning(arguments_path, Errno::EACCES) + warning(plugins_path, Errno::EACCES)).to_stderr
      expect(wait_for_result).to eq('exitcode' => 3)
      expect(slept.sum).to be_within(0.2).of(5)
    end
  end
end
