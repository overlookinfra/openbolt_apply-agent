# frozen_string_literal: true

require 'spec_helper'

# The first put of a job records its caller, and every later request for
# the job has to come from that caller.
RSpec.describe 'the openbolt_apply caller check' do
  include_context 'with a job root'

  let(:other_caller) { 'choria=other.mcollective' }

  before { run_agent('put', { job: job, name: 'helper', offset: 0, data: chunk('hello') }, root: root) }

  # Every file in the job with its content.
  def job_contents
    Dir.children(job_dir).to_h { |name| [name, File.binread(File.join(job_dir, name))] }
  end

  describe 'put' do
    it 'refuses a later chunk from another caller with Aborted and changes nothing' do
      contents = job_contents

      reply = run_agent('put', { job: job, name: 'helper', offset: 5, data: chunk(' world') }, callerid: other_caller, root: root)

      expect(reply.statuscode).to eq(1)
      expect(reply.statusmsg).to include(job, 'another caller')
      expect(job_contents).to eq(contents)
    end

    it 'refuses the first chunk of another file from another caller with Aborted and changes nothing' do
      contents = job_contents

      reply = run_agent('put', { job: job, name: 'arguments', offset: 0, data: chunk('{}') }, callerid: other_caller, root: root)

      expect(reply.statuscode).to eq(1)
      expect(reply.statusmsg).to include(job, 'another caller')
      expect(job_contents).to eq(contents)
    end
  end
end
