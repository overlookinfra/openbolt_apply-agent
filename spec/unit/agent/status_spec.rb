# frozen_string_literal: true

require 'spec_helper'

load AGENT unless defined?(OpenboltApply::Agent)

RSpec.describe 'the openbolt_apply agent status action' do
  include_context 'with a job root'

  let(:result_path) { File.join(job_dir, 'result.json') }

  def status
    run_agent('status', { job: job }, root: root)
  end

  # Ends the supervisor once it started the helper, and the helper after it,
  # so no result is written.
  def kill_supervisor_and_helper
    helper_pid = wait_for('helper.pid').to_i
    kill_and_wait(job_record['pid'])
    kill_and_wait(helper_pid)
  end

  it 'answers not completed, no exit code, no error, sizes of 0, and runtime 0 for a job that never started' do
    put_file('helper', 'exit 0')

    reply = status

    expect(reply.statuscode).to eq(0)
    expect(reply.data).to eq('completed' => false, 'exitcode' => nil, 'timed_out' => false, 'error' => nil, 'stdout_size' => 0,
      'stderr_size' => 0, 'runtime' => 0)
  end

  # The run starts 0.37 seconds into a second, and status asks 1.234 seconds
  # later. A start cut to whole seconds would give 1.6.
  it 'answers not completed for a run in progress, with the seconds from its start to now, rounded to the nearest hundredth, in process' do
    put_file('helper', 'exit 0')
    put_file('arguments', '{}')
    stub_const('OpenboltApply::ROOT', root)
    stub_spawn
    allow(Process).to receive(:kill).with(0, 4242).and_return(1)
    start = Time.at(1_700_000_000, 370, :millisecond)
    allow(Time).to receive(:now).and_return(start, start + 1.234)

    run_reply = reply_in_process('run', { 'job' => job, 'timeout' => 30 })
    reply = reply_in_process('status', { 'job' => job })

    expect(run_reply['data']).to eq('started' => 1_700_000_000)
    expect(reply['data']).to include('completed' => false, 'runtime' => 1.23)
  end

  it 'answers completed with the exit code and the size of each stream once the helper exited' do
    run_helper('prints_and_exits', arguments: { 'stdout' => 'out', 'stderr' => 'errors', 'exitcode' => 3 })
    wait_for_result

    reply = status

    expect(reply.data).to include('completed' => true, 'exitcode' => 3, 'timed_out' => false, 'error' => nil, 'stdout_size' => 3,
      'stderr_size' => 6)
  end

  it 'answers completed with timed_out and the error for the result of a stop at the deadline' do
    run_helper('prints_and_exits')
    wait_for_result
    File.write(result_path, JSON.generate('error' => 'The helper was stopped after 1 seconds', 'timed_out' => true))

    reply = status

    expect(reply.data).to include('completed' => true, 'exitcode' => nil, 'timed_out' => true,
      'error' => 'The helper was stopped after 1 seconds')
  end

  it 'answers the error of a result that has a character outside ASCII' do
    run_helper('prints_and_exits')
    wait_for_result
    File.write(result_path, JSON.generate('error' => 'The helper could not be started: Errno::EACCES: Accès refusé'))

    reply = status

    expect(reply.statuscode).to eq(0)
    expect(reply.data).to include('completed' => true, 'error' => 'The helper could not be started: Errno::EACCES: Accès refusé')
  end

  it 'answers completed with an error for a run whose supervisor was killed before it wrote a result' do
    run_helper('sleeps')
    kill_supervisor_and_helper

    reply = status

    expect(reply.data).to include('completed' => true, 'exitcode' => nil, 'timed_out' => false,
      'error' => 'The run ended without a result, since the node restarted or the supervisor was killed')
  end

  it 'answers the first 4096 bytes of supervisor_stderr, with ? for an invalid byte, as the error of a supervisor that left no result' do
    run_helper('sleeps')
    kill_supervisor_and_helper
    File.binwrite(File.join(job_dir, 'supervisor_stderr'), "\xFF".b + ('a' * 4999))

    reply = status

    expect(reply.data).to include('completed' => true, 'error' => "?#{'a' * 4095}")
  end

  it 'counts the runtime of a finished run to its result and not to now' do
    run_helper('prints_and_exits')
    wait_for_result
    ended = Time.at(job_record['started'] + 100)
    File.utime(ended, ended, result_path)

    reply = status

    expect(reply.data['runtime']).to eq(100)
  end

  it 'refuses a job that does not exist with Aborted' do
    reply = status

    expect(reply.statuscode).to eq(1)
    expect(reply.statusmsg).to eq("The job #{job} does not exist")
  end

  it 'rejects a job that is not 16 lowercase hex characters as invalid data' do
    reply = run_agent('status', { job: '../0123456789abc' }, root: root)

    expect(reply.statuscode).to eq(4)
    expect(reply.statusmsg).to include('The job input must be 16 lowercase hex characters')
    expect(reply.data).to eq({})
  end

  describe 'the test for the supervisor, in process' do
    before do
      stub_const('OpenboltApply::ROOT', root)
      run_helper('prints_and_exits')
      wait_for_result
    end

    it 'answers the result of a supervisor that writes it and ends while status tests for it' do
      result = File.read(result_path)
      File.delete(result_path)
      allow(Process).to receive(:kill).with(0, job_record['pid']) do
        File.write(result_path, result)
        raise Errno::ESRCH
      end

      reply = reply_in_process('status', { 'job' => job })

      expect(reply['data']).to include('completed' => true, 'exitcode' => 0, 'error' => nil)
    end

    it 'takes a supervisor that the system does not let it test for one that still runs' do
      File.delete(result_path)
      allow(Process).to receive(:kill).with(0, job_record['pid']).and_raise(Errno::EPERM)

      reply = reply_in_process('status', { 'job' => job })

      expect(reply['data']).to include('completed' => false, 'error' => nil)
    end
  end
end
