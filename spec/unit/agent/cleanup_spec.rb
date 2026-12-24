# frozen_string_literal: true

require 'spec_helper'

load AGENT unless defined?(OpenboltApply::Agent)

RSpec.describe 'the openbolt_apply agent cleanup action' do
  include_context 'with a job root'

  def cleanup
    run_agent('cleanup', { job: job }, root: root)
  end

  describe 'a run in progress, in process' do
    let(:agent) { agent_in_process('cleanup', { 'job' => job }) }

    before { stub_const('OpenboltApply::ROOT', root) }

    it 'asks the supervisor to stop through the stop file and removes the job once the result is there' do
      result = stage_running_job
      stop_asked = nil
      stub_time(agent) do
        stop_asked = File.exist?(File.join(job_dir, 'stop'))
        File.write(File.join(job_dir, 'result.json'), result)
      end

      reply = agent.reply

      expect(stop_asked).to be(true)
      expect(reply['data']).to eq('removed' => true)
      expect(File.exist?(job_dir)).to be(false)
    end

    it 'removes the job once the supervisor is gone without a result' do
      stage_running_job
      slept = stub_time(agent) { supervisor_lock.close }

      reply = agent.reply

      expect(reply['data']).to eq('removed' => true)
      expect(slept).to eq([0.1])
    end

    it 'refuses after 15 seconds without a result and leaves the job with the stop file' do
      stage_running_job
      slept = stub_time(agent)

      reply = agent.reply

      expect(reply['statuscode']).to eq(1)
      expect(reply['statusmsg']).to include(job, job_dir, 'may still be running')
      expect(Dir.children(job_dir)).to include('stop', 'job.json', 'helper.rb')
      expect(slept.sum).to be_within(0.2).of(15)
    end
  end

  it 'removes a job that never started' do
    put_file('helper', 'exit 0')

    reply = cleanup

    expect(reply.data).to eq('removed' => true)
    expect(File.exist?(job_dir)).to be(false)
  end

  # The helper still runs while cleanup removes its job, and the KILL comes
  # before any expectation.
  it 'removes a job whose supervisor is gone before it wrote a result, writing no stop file, so also when the disk is full, in process' do
    run_helper('sleeps')
    helper_pid = wait_for('helper.pid').to_i
    kill_and_wait(job_record['pid'])
    stub_const('OpenboltApply::ROOT', root)
    allow(File).to receive(:write).and_raise(Errno::ENOSPC)

    reply = begin
      reply_in_process('cleanup', { 'job' => job })
    ensure
      kill_and_wait(helper_pid)
    end

    expect(reply['data']).to eq('removed' => true)
    expect(File.exist?(job_dir)).to be(false)
  end

  it 'removes a job whose supervisor is gone without a wait, also when another process has its id, in process' do
    run_helper('sleeps')
    end_supervisor('KILL')
    reuse_supervisor_id
    stub_const('OpenboltApply::ROOT', root)
    agent = agent_in_process('cleanup', { 'job' => job })
    slept = stub_time(agent)

    reply = agent.reply

    expect(reply['data']).to eq('removed' => true)
    expect(slept).to be_empty
    expect(File.exist?(job_dir)).to be(false)
  end

  it 'answers removed false for a job that does not exist' do
    reply = cleanup

    expect(reply.statuscode).to eq(0)
    expect(reply.data).to eq('removed' => false)
  end

  { 'empty' => '', 'missing' => nil }.each do |state, content|
    it "removes a job whose record is #{state} for any caller, since nothing names the job's caller" do
      put_file('helper', 'exit 0')
      record_path = File.join(job_dir, 'job.json')
      File.delete(record_path)
      File.write(record_path, content) if content

      reply = run_agent('cleanup', { job: job }, callerid: 'choria=other.mcollective', root: root)

      expect(reply.statuscode).to eq(0)
      expect(reply.data).to eq('removed' => true)
      expect(File.exist?(job_dir)).to be(false)
    end
  end

  it 'rejects a job that is not 16 lowercase hex characters as invalid data' do
    reply = run_agent('cleanup', { job: '../0123456789abc' }, root: root)

    expect(reply.statuscode).to eq(4)
    expect(reply.statusmsg).to include('The job input must be 16 lowercase hex characters')
    expect(reply.data).to eq({})
  end

  it 'removes a finished job also when the disk is full, since it writes no stop file for it, in process' do
    run_helper('prints_and_exits')
    wait_for_result
    stub_const('OpenboltApply::ROOT', root)
    allow(File).to receive(:write).and_raise(Errno::ENOSPC)

    reply = reply_in_process('cleanup', { 'job' => job })

    expect(reply['data']).to eq('removed' => true)
    expect(File.exist?(job_dir)).to be(false)
  end

  it 'tries the removal again every 0.1 seconds while the job directory is still there, in process' do
    put_file('helper', 'exit 0')
    stub_const('OpenboltApply::ROOT', root)
    agent = agent_in_process('cleanup', { 'job' => job })
    slept = stub_time(agent)
    allow(FileUtils).to receive(:rm_rf).and_wrap_original do |original, *arguments|
      original.call(*arguments) if slept.sum >= 0.2
    end

    reply = agent.reply

    expect(reply['data']).to eq('removed' => true)
    expect(slept).to eq([0.1, 0.1])
    expect(File.exist?(job_dir)).to be(false)
  end

  it 'refuses with Aborted, naming the directory, after 5 seconds of tries while the job directory is still there, in process' do
    put_file('helper', 'exit 0')
    stub_const('OpenboltApply::ROOT', root)
    allow(FileUtils).to receive(:rm_rf)
    agent = agent_in_process('cleanup', { 'job' => job })
    slept = stub_time(agent)

    reply = agent.reply

    expect(reply['statuscode']).to eq(1)
    expect(reply['statusmsg']).to eq("#{job_dir} could not be removed")
    expect(slept.sum).to be_within(0.2).of(5)
  end
end
