# frozen_string_literal: true

require 'json'

# Reads the job of the 'with a job root' context, and runs a request for it
# in this process.
module JobHelpers
  def job_record
    JSON.parse(File.read(File.join(job_dir, 'job.json')))
  end

  # Runs a request in this process, for the examples that stub something
  # in the agent. The spec has to load the agent and stub its ROOT.
  def reply_in_process(action, data)
    OpenboltApply::Agent.new('action' => action, 'callerid' => 'choria=tester.mcollective', 'data' => data).reply
  end
end
