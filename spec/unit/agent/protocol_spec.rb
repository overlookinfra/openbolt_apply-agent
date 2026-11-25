# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'the openbolt_apply protocol' do
  include AgentRunner

  let(:job) { '0f5c1e2a3b4d4e6f' }

  describe 'activation' do
    it 'answers an activation request with activate true even though argv names the rpc protocol' do
      reply = run_agent('status', { 'job' => job }, protocol: ACTIVATION_PROTOCOL)

      expect(reply.raw).to eq('activate' => true)
      expect(reply.exitstatus).to eq(0)
      expect(reply.stderr).to be_empty
    end
  end

  describe 'the reply for a request that fails' do
    it 'exits 0 and writes a reply containing all 3 protocol keys' do
      reply = run_agent('status', { 'job' => job })

      expect(reply.exitstatus).to eq(0)
      expect(reply.raw.keys).to contain_exactly('statuscode', 'statusmsg', 'data')
      expect(reply.statuscode).to eq(5)
      expect(reply.statusmsg).to eq('The status action is not implemented yet')
      expect(reply.data).to be_empty
    end

    it 'answers an action named like a method with the UnknownAction status and still writes the reply' do
      reply = run_agent('exit', {})

      expect(reply.statuscode).to eq(2)
      expect(reply.statusmsg).to include('exit')
      expect(reply.exitstatus).to eq(0)
    end

    it 'reports a request file that is not JSON as UnknownError with the error and its backtrace on stderr' do
      reply = run_agent('status', {}, request_body: 'this is not a request')

      expect(reply.exitstatus).to eq(0)
      expect(reply.statuscode).to eq(5)
      expect(reply.statusmsg).to start_with('JSON::ParserError:')
      expect(reply.data).to eq({})
      expect(reply.stderr).to start_with('The openbolt_apply agent raised JSON::ParserError:')
      expect(reply.stderr.lines.length).to be > 1
      expect(reply.stderr.lines[1]).to include('.rb:')
    end
  end
end
