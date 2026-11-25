# frozen_string_literal: true

require 'json'

# Puts files into the job of the 'with a job root' context, runs it, and
# waits for what the helper and the supervisor leave in it.
module JobHelpers
  HELPERS_DIR = File.expand_path('helpers', __dir__)

  # Puts bytes as the one final chunk of a job file.
  def put_file(name, bytes)
    run_agent('put', { job: job, name: name, offset: 0, data: chunk(bytes), final: true, sha256: sha256(bytes) }, root: root)
  end

  # Puts a script from spec/support/helpers as the helper, and its arguments.
  def put_helper(helper, arguments: {})
    put_file('helper', File.binread(File.join(HELPERS_DIR, "#{helper}.rb")))
    put_file('arguments', JSON.generate(arguments))
  end

  def run_helper(helper, arguments: {}, timeout: 30)
    put_helper(helper, arguments: arguments)
    run_agent('run', { job: job, timeout: timeout }, root: root)
  end

  # Gives an object of the agent a time of its own. Each of its sleeps
  # passes at once and moves its clock, after the block, when one is given,
  # ran with the seconds of that sleep. Returns the list of those seconds.
  # The failures after 1000 sleeps and after 1000 reads of the clock without
  # a sleep are no StandardError, so the agent's own rescue cannot turn a
  # wait without an end into a reply.
  def stub_time(object, &block)
    now = 0.0
    reads = 0
    slept = []
    allow(Process).to receive(:clock_gettime).with(Process::CLOCK_MONOTONIC) do
      RSpec::Expectations.fail_with("#{object.class} read the clock 1000 times without a sleep") if reads >= 1000
      reads += 1
      now
    end
    allow(object).to receive(:sleep) do |seconds|
      RSpec::Expectations.fail_with("#{object.class} slept 1000 times without an end") if slept.size >= 1000
      block&.call(seconds)
      slept << seconds
      reads = 0
      now += seconds
    end
    slept
  end

  # Stubs Process.spawn and returns the list that receives the arguments of
  # its call.
  def stub_spawn
    spawned = []
    allow(Process).to receive(:spawn) do |*arguments|
      spawned.replace(arguments)
      4242
    end
    spawned
  end

  def job_record
    JSON.parse(File.read(File.join(job_dir, 'job.json')))
  end

  # Runs a request in this process, for the examples that stub something
  # in the agent. The spec has to load the agent and stub its ROOT.
  def reply_in_process(action, data)
    OpenboltApply::Agent.new('action' => action, 'callerid' => 'choria=tester.mcollective', 'data' => data).reply
  end

  # Waits until a file in the job has content, and returns it. It looks 200
  # times, 0.05 seconds apart, which is 10 seconds for a process to get there.
  def wait_for(name)
    path = File.join(job_dir, name)
    200.times do
      return File.read(path) if File.size?(path)

      sleep 0.05
    end
    raise "#{path} has no content after 200 looks"
  end

  def wait_for_result
    JSON.parse(wait_for('result.json'))
  end

  # Waits until no process has the id, which also takes its reaping after it
  # ended, and returns whether that happened. It looks 100 times, 0.05 seconds
  # apart.
  def gone?(pid)
    100.times do
      Process.kill(0, pid)
      sleep 0.05
    rescue Errno::ESRCH
      return true
    end
    false
  end
end
