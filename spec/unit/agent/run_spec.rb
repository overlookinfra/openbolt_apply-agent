# frozen_string_literal: true

require 'spec_helper'

load AGENT unless defined?(OpenboltApply::Agent)

# What run checks and records. What the supervisor it starts does with the
# helper is in supervisor_spec.rb.
RSpec.describe 'the openbolt_apply agent run action' do
  include_context 'with a job root'

  let(:record_path) { File.join(job_dir, 'job.json') }

  describe 'a job that cannot run' do
    it 'refuses a job that does not exist with Aborted' do
      reply = run_agent('run', { job: job, timeout: 30 }, root: root)

      expect(reply.statuscode).to eq(1)
      expect(reply.statusmsg).to eq("The job #{job} does not exist")
      expect(Dir.children(workdir)).to be_empty
    end

    it 'refuses a job with both files whose record is gone, also from another caller, and starts nothing' do
      put_file('helper', 'exit 0')
      put_file('arguments', '{}')
      File.delete(record_path)

      reply = run_agent('run', { job: job, timeout: 30 }, callerid: 'choria=other.mcollective', root: root)

      expect(reply.statuscode).to eq(1)
      expect(reply.statusmsg).to eq("The job #{job} does not exist")
      expect(Dir.children(job_dir)).to contain_exactly('helper.rb', 'arguments.json')
    end

    {
      'helper' => ['helper.rb', 'arguments', 'arguments.json'],
      'arguments' => ['arguments.json', 'helper', 'helper.rb'],
    }.each do |part, (file, complete, complete_file)|
      it "refuses a job whose #{part} has not all arrived, naming #{file}, and starts nothing" do
        put_file(complete, '{}')
        run_agent('put', { job: job, name: part, offset: 0, data: chunk('{') }, root: root)

        reply = run_agent('run', { job: job, timeout: 30 }, root: root)

        expect(reply.statuscode).to eq(1)
        expect(reply.statusmsg).to include(job, file)
        expect(job_record).not_to include('started')
        expect(Dir.children(job_dir)).to contain_exactly('job.json', complete_file, "#{part}.part")
      end
    end

    # The run is in this process with a stubbed spawn, so one that is not
    # refused starts nothing either.
    it 'refuses a job whose plugins have not all arrived, naming plugins.tgz, and starts nothing, in process' do
      put_file('helper', 'exit 0')
      put_file('arguments', '{}')
      run_agent('put', { job: job, name: 'plugins', offset: 0, data: chunk('the plugins') }, root: root)
      stub_const('OpenboltApply::ROOT', root)
      stub_spawn

      reply = reply_in_process('run', { 'job' => job, 'timeout' => 30 })

      expect(reply['statuscode']).to eq(1)
      expect(reply['statusmsg']).to include(job, 'plugins.tgz')
      expect(job_record).not_to include('started')
      expect(Dir.children(job_dir)).to contain_exactly('job.json', 'helper.rb', 'arguments.json', 'plugins.part')
    end

    it 'refuses a tmpdir that is not a directory with Aborted, naming it, and starts nothing, in process' do
      put_file('helper', 'exit 0')
      put_file('arguments', '{}')
      tmpdir = File.join(workdir, 'file')
      File.write(tmpdir, '')
      stub_const('OpenboltApply::ROOT', root)
      spawned = stub_spawn

      reply = reply_in_process('run', { 'job' => job, 'timeout' => 30, 'tmpdir' => tmpdir })

      expect(reply['statuscode']).to eq(1)
      expect(reply['statusmsg']).to eq("The tmpdir #{tmpdir} is not a directory on this node, so the job #{job} cannot run")
      expect(spawned).to be_empty
      expect(job_record).not_to include('started')
    end

    it 'refuses a timeout below 1 and starts nothing' do
      put_file('helper', 'exit 0')
      put_file('arguments', '{}')

      reply = run_agent('run', { job: job, timeout: 0 }, root: root)

      expect(reply.statuscode).to eq(4)
      expect(reply.statusmsg).to include('The timeout input must be at least 1')
      expect(job_record).not_to include('started')
      expect(Dir.children(job_dir)).to contain_exactly('job.json', 'helper.rb', 'arguments.json')
    end
  end

  describe 'a job that runs' do
    # The examples end the helper in an ensure, so a failed expectation
    # leaves no helper running.
    it 'returns while the helper runs, and records the start, the timeout, and the process id of the supervisor, which leads a process group of its own' do
      earliest = Time.now.to_i
      reply = run_helper('sleeps', timeout: 30)
      helper_pid, supervisor_pid = wait_for('helper.pid').split.map(&:to_i)

      begin
        expect(reply.data['started']).to be_between(earliest, Time.now.to_i)
        expect(job_record['started'].floor).to eq(reply.data['started'])
        expect(job_record).to include('timeout' => 30, 'pid' => supervisor_pid)
        expect(Process.getpgid(supervisor_pid)).to eq(supervisor_pid)
      ensure
        Process.kill('KILL', helper_pid)
        wait_for_result
      end
    end

    # The second run is in this process with a stubbed spawn, so one that is
    # not refused starts nothing either.
    it 'refuses a second run while the first one runs, starts nothing, and changes nothing, in process' do
      run_helper('sleeps')
      helper_pid = wait_for('helper.pid').split.first.to_i
      recorded = File.read(record_path)
      stub_const('OpenboltApply::ROOT', root)
      spawned = stub_spawn

      begin
        reply = reply_in_process('run', { 'job' => job, 'timeout' => 30 })

        expect(reply['statuscode']).to eq(1)
        expect(reply['statusmsg']).to include(job, 'has started already')
        expect(spawned).to be_empty
        expect(File.read(record_path)).to eq(recorded)
      ensure
        Process.kill('KILL', helper_pid)
        wait_for_result
      end
    end
  end

  it 'rejects a job that is not 16 lowercase hex characters as invalid data' do
    reply = run_agent('run', { job: '../0123456789abc', timeout: 30 }, root: root)

    expect(reply.statuscode).to eq(4)
    expect(reply.statusmsg).to include('The job input must be 16 lowercase hex characters')
    expect(reply.data).to eq({})
  end

  describe 'a supervisor that cannot be started, in process' do
    before { stub_const('OpenboltApply::ROOT', root) }

    it 'refuses the run with Aborted and records nothing' do
      ['helper', 'arguments'].each do |name|
        reply_in_process('put', { 'job' => job, 'name' => name, 'offset' => 0, 'data' => chunk('{}'), 'final' => true, 'sha256' => sha256('{}') })
      end
      allow(Process).to receive(:spawn).and_raise(Errno::EAGAIN, 'fork(2)')

      reply = reply_in_process('run', { 'job' => job, 'timeout' => 30 })

      expect(reply['statuscode']).to eq(1)
      expect(reply['statusmsg']).to include('Errno::EAGAIN')
      expect(job_record).not_to include('started')
    end
  end

  describe 'the supervisor it starts, in process' do
    before { stub_const('OpenboltApply::ROOT', root) }

    it 'starts this script again with supervise, the job directory, and the timeout, which can be 1' do
      put_file('helper', 'exit 0')
      put_file('arguments', '{}')
      spawned = stub_spawn

      reply = reply_in_process('run', { 'job' => job, 'timeout' => 1 })

      expect(reply['statuscode']).to eq(0)
      expect(spawned[1...-1]).to eq([OpenboltApply::RUBY, '--disable-gems', AGENT, 'supervise', job_dir, '1'])
    end

    {
      'a whole number in float form' => [3600.0, 3600],
      '1 over the largest 32-bit integer' => [2**31, 2_147_483_647],
      'far over the largest 32-bit integer in float form' => [1.0e16, 2_147_483_647],
    }.each do |description, (timeout, expected)|
      it "records a timeout that is #{description} as the integer #{expected} and passes that to the supervisor" do
        put_file('helper', 'exit 0')
        put_file('arguments', '{}')
        spawned = stub_spawn

        reply = reply_in_process('run', { 'job' => job, 'timeout' => timeout })

        expect(reply['statuscode']).to eq(0)
        # A float is eq to the integer of its value, and eql is not.
        expect(job_record['timeout']).to eql(expected)
        expect(spawned[-2]).to eq(expected.to_s)
      end
    end

    it 'answers Aborted with the error of a record it cannot write after it started the supervisor, and records no start' do
      put_file('helper', 'exit 0')
      put_file('arguments', '{}')
      spawned = stub_spawn
      allow(File).to receive(:write).and_raise(Errno::ENOSPC)

      reply = reply_in_process('run', { 'job' => job, 'timeout' => 30 })

      expect(reply['statuscode']).to eq(1)
      expect(reply['statusmsg']).to include('Errno::ENOSPC')
      expect(spawned).not_to be_empty
      expect(job_record).not_to include('started')
    end

    it 'adds no HOME when the agent has one' do
      put_file('helper', 'exit 0')
      put_file('arguments', '{}')
      stub_const('ENV', { 'PATH' => '/usr/bin', 'HOME' => '/home/agent' })
      spawned = stub_spawn

      reply = reply_in_process('run', { 'job' => job, 'timeout' => 30 })

      expect(reply['statuscode']).to eq(0)
      expect(spawned.first).not_to include('HOME')
    end

    it 'gives the supervisor the tmpdir input as TMPDIR' do
      put_file('helper', 'exit 0')
      put_file('arguments', '{}')
      stub_const('ENV', { 'PATH' => '/usr/bin' })
      spawned = stub_spawn

      reply = reply_in_process('run', { 'job' => job, 'timeout' => 30, 'tmpdir' => workdir })

      expect(reply['statuscode']).to eq(0)
      expect(spawned.first).to include('TMPDIR' => workdir)
    end

    it 'gives the supervisor no TMPDIR without the tmpdir input' do
      put_file('helper', 'exit 0')
      put_file('arguments', '{}')
      stub_const('ENV', { 'PATH' => '/usr/bin' })
      spawned = stub_spawn

      reply = reply_in_process('run', { 'job' => job, 'timeout' => 30 })

      expect(reply['statuscode']).to eq(0)
      expect(spawned.first).not_to include('TMPDIR')
    end
  end
end
