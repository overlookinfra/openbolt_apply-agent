# frozen_string_literal: true

require 'spec_helper'

load AGENT unless defined?(OpenboltApply::Agent)

# What only a Windows node runs, with the platform stubbed and every Windows
# command stubbed, since none of it can run on this host.
RSpec.describe 'the openbolt_apply agent on Windows, in process' do
  include_context 'with a job root'

  def first_chunk
    { 'job' => job, 'name' => 'helper', 'offset' => 0, 'data' => chunk('hello') }
  end

  # ROOT is set when the script loads, so the script loads again into a
  # module of its own under a Windows host_os.
  describe 'the root' do
    {
      'C:\ProgramData\PuppetLabs\choria\openbolt_apply-jobs' => nil,
      'D:\Data\PuppetLabs\choria\openbolt_apply-jobs' => 'D:\Data',
    }.each do |expected, profile|
      it "is #{expected} when ALLUSERSPROFILE is #{profile.inspect}" do
        stub_const('RbConfig::CONFIG', RbConfig::CONFIG.merge('host_os' => 'mingw32'))
        stub_const('ENV', ENV.to_h.except('ALLUSERSPROFILE').merge(profile ? { 'ALLUSERSPROFILE' => profile } : {}))
        loaded = Module.new

        load(AGENT, loaded)

        expect(loaded::OpenboltApply::ROOT).to eq(expected)
      end
    end
  end

  describe 'with the platform stubbed' do
    before do
      stub_const('OpenboltApply::WINDOWS', true)
      stub_const('OpenboltApply::ROOT', root)
    end

    describe 'the first put' do
      it 'creates the missing directory above the root, restricts the root with icacls, and creates the job' do
        deep_root = File.join(workdir, 'choria', 'openbolt_apply-jobs')
        stub_const('OpenboltApply::ROOT', deep_root)
        agent = agent_in_process('put', first_chunk)
        allow(agent).to receive(:system).and_return(true)

        reply = agent.reply

        expect(reply['statuscode']).to eq(0)
        expect(agent).to have_received(:system)
          .with('icacls', deep_root, '/inheritance:r', '/grant', '*S-1-5-18:(OI)(CI)F', '/grant', '*S-1-5-32-544:(OI)(CI)F', out: File::NULL).once
        expect(File.exist?(File.join(deep_root, job, 'job.json'))).to be(true)
      end

      it 'runs no icacls for a root that exists' do
        Dir.mkdir(root)
        agent = agent_in_process('put', first_chunk)
        allow(agent).to receive(:system).and_return(true)

        reply = agent.reply

        expect(reply['statuscode']).to eq(0)
        expect(agent).not_to have_received(:system)
      end

      {
        'fails' => false,
        'cannot be started' => nil,
      }.each do |description, outcome|
        it "removes the root again and refuses the put, naming the root, when icacls #{description}" do
          agent = agent_in_process('put', first_chunk)
          allow(agent).to receive(:system).and_return(outcome)

          reply = agent.reply

          expect(reply['statuscode']).to eq(1)
          expect(reply['statusmsg']).to include(root, 'could not be restricted')
          expect(Dir.children(workdir)).to be_empty
        end
      end
    end

    it 'starts the supervisor in a new process group with ALLUSERSPROFILE, TEMP, and TMP and without HOME' do
      put_file('helper', 'exit 0')
      put_file('arguments', '{}')
      stub_const('ENV', { 'PATH' => '/usr/bin' })
      stub_const('OpenboltApply::PROGRAM_DATA', 'D:\Data')
      spawned = stub_spawn

      reply = reply_in_process('run', { 'job' => job, 'timeout' => 30 })

      expect(reply['statuscode']).to eq(0)
      expect(spawned.first).to include('ALLUSERSPROFILE' => 'D:\Data', 'TEMP' => 'C:\Windows\Temp', 'TMP' => 'C:\Windows\Temp')
      expect(spawned.first).not_to include('HOME')
      expect(spawned.last).to include(new_pgroup: true)
      expect(spawned.last).not_to include(:pgroup)
    end

    it 'replaces the TMPDIR that Ruby sets by itself with the directory of TEMP' do
      put_file('helper', 'exit 0')
      put_file('arguments', '{}')
      stub_const('ENV', { 'PATH' => '/usr/bin', 'TMPDIR' => 'C:/Windows/System32/config/systemprofile/AppData/Local/temp' })
      spawned = stub_spawn

      reply = reply_in_process('run', { 'job' => job, 'timeout' => 30 })

      expect(reply['statuscode']).to eq(0)
      expect(spawned.first).to include('TMPDIR' => 'C:\Windows\Temp', 'TEMP' => 'C:\Windows\Temp', 'TMP' => 'C:\Windows\Temp')
    end

    it 'gives the supervisor the tmpdir input as TEMP, TMP, and TMPDIR' do
      put_file('helper', 'exit 0')
      put_file('arguments', '{}')
      stub_const('ENV', { 'PATH' => '/usr/bin' })
      spawned = stub_spawn

      reply = reply_in_process('run', { 'job' => job, 'timeout' => 30, 'tmpdir' => workdir })

      expect(reply['statuscode']).to eq(0)
      expect(spawned.first).to include('TEMP' => workdir, 'TMP' => workdir, 'TMPDIR' => workdir)
    end

    it 'starts the supervisor with a PATH of the bin directory of Ruby, the bin directory of the install directory, and the PATH of the server, in that order' do
      put_file('helper', 'exit 0')
      put_file('arguments', '{}')
      stub_const('RbConfig::CONFIG', RbConfig::CONFIG.merge('bindir' => '/install/puppet/bin'))
      stub_const('ENV', { 'PATH' => '/usr/bin' })
      spawned = stub_spawn

      reply = reply_in_process('run', { 'job' => job, 'timeout' => 30 })

      expect(reply['statuscode']).to eq(0)
      expect(spawned.first['PATH']).to eq(['/install/puppet/bin', '/install/bin', '/usr/bin'].join(File::PATH_SEPARATOR))
    end

    # Gives 2 flags the values that they have on Windows. They are 0 on this
    # host, where their absence would go unnoticed. Returns the flags that a
    # file of the job is opened with, by the name it has then, which starts
    # with the given one. The real open gets neither of the 2.
    def record_open_flags(name)
      stub_const('File::BINARY', 0x8000)
      stub_const('File::SHARE_DELETE', 0x20000000)
      recorded = {}
      [:new, :open].each do |method|
        allow(File).to receive(method).and_call_original
        allow(File).to receive(method).with(start_with(File.join(job_dir, name)), any_args).and_wrap_original do |original, path, flags, *mode, **options, &block|
          recorded[File.basename(path)] = flags
          original.call(path, flags & ~(File::BINARY | File::SHARE_DELETE), *mode, **options, &block)
        end
      end
      recorded
    end

    it 'opens the files for the stdout and stderr of the helper with the binary flag, which makes Ruby share them with a reader on Windows' do
      FileUtils.mkdir_p(job_dir)
      record_open_flags('supervisor_lock')
      spawned = stub_spawn
      allow(Process).to receive(:wait2).and_return([4242, instance_double(Process::Status, exitstatus: 0)])

      OpenboltApply::Supervisor.new(job_dir, 30).run

      flags = File::WRONLY | File::CREAT | File::TRUNC | File::BINARY
      expect(spawned.last).to include(out: [File.join(job_dir, 'stdout'), flags, 0o644], err: [File.join(job_dir, 'stderr'), flags, 0o644])
    end

    it 'opens the lock file with both flags that Ruby needs to share it with a rename on Windows, in the supervisor and in status' do
      put_file('helper', 'exit 0')
      put_file('arguments', '{}')
      stub_spawn
      allow(Process).to receive(:wait2).and_return([4242, instance_double(Process::Status, exitstatus: 0)])
      reply_in_process('run', { 'job' => job, 'timeout' => 30 })
      recorded = record_open_flags('supervisor_lock')

      OpenboltApply::Supervisor.new(job_dir, 30).run
      reply_in_process('status', { 'job' => job })

      both = File::BINARY | File::SHARE_DELETE
      expect(recorded.transform_values { |flags| flags & both }).to eq('supervisor_lock.tmp' => both, 'supervisor_lock' => both)
    end

    it 'opens the result with both flags that Ruby needs to share it with a rename on Windows, in status' do
      run_helper('prints_and_exits')
      wait_for_result
      recorded = record_open_flags('result.json')

      reply_in_process('status', { 'job' => job })

      both = File::BINARY | File::SHARE_DELETE
      expect(recorded.transform_values { |flags| flags & both }).to eq('result.json' => both)
    end

    it 'starts the helper in a new process group and stops it with taskkill at once, with no signal, also when taskkill fails' do
      FileUtils.mkdir_p(job_dir)
      File.write(File.join(job_dir, 'stop'), '')
      supervisor = OpenboltApply::Supervisor.new(job_dir, 30)
      slept = stub_time(supervisor)
      allow(supervisor).to receive(:system).and_return(false)
      spawned = stub_spawn
      allow(Process).to receive(:kill)
      allow(Process).to receive(:wait2).and_return(nil, nil, [4242, instance_double(Process::Status)])

      supervisor.run

      expect(spawned.last).to include(new_pgroup: true)
      expect(spawned.last).not_to include(:pgroup)
      expect(supervisor).to have_received(:system).with('taskkill', '/T', '/F', '/PID', '4242').once
      expect(Process).not_to have_received(:kill)
      expect(slept).to eq([0.5])
      expect(wait_for_result).to eq('error' => 'The helper was stopped on request')
    end

    it 'ends the helper with taskkill, with no signal, and collects it when an exception ends the supervisor while it waits, and lets the exception leave' do
      FileUtils.mkdir_p(job_dir)
      supervisor = OpenboltApply::Supervisor.new(job_dir, 30)
      allow(supervisor).to receive(:sleep).and_raise(SignalException, 'TERM')
      allow(supervisor).to receive(:system).and_return(true)
      stub_spawn
      allow(Process).to receive(:kill)
      allow(Process).to receive(:wait2).and_return(nil, [4242, instance_double(Process::Status)])

      expect { supervisor.run }.to raise_error(SignalException)
      expect(supervisor).to have_received(:system).with('taskkill', '/T', '/F', '/PID', '4242').once
      expect(Process).not_to have_received(:kill)
      expect(Process).to have_received(:wait2).with(4242)
    end
  end
end
