# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'the openbolt_apply protocol' do
  include_context 'with a job root'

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
      reply = run_agent('put', { 'job' => job, 'name' => 'helper', 'offset' => -1, 'data' => '' })

      expect(reply.exitstatus).to eq(0)
      expect(reply.raw.keys).to contain_exactly('statuscode', 'statusmsg', 'data')
      expect(reply.statuscode).to eq(4)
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
    end

    it 'reports an action that raises as UnknownError, naming the action and the error on stderr with its backtrace' do
      reply = run_agent('put', { 'job' => job, 'name' => 'helper', 'offset' => 'x', 'data' => '' })

      expect(reply.statuscode).to eq(5)
      expect(reply.statusmsg).to start_with('NoMethodError:')
      expect(reply.data).to eq({})
      expect(reply.stderr).to start_with('The openbolt_apply put action raised NoMethodError:')
      expect(reply.stderr.lines.length).to be > 1
    end
  end

  describe 'the request data' do
    it 'ignores the process_results key the client adds' do
      reply = run_agent('put', { 'job' => job, 'name' => 'helper', 'offset' => 0, 'data' => chunk('hello'), 'process_results' => true }, root: root)

      expect(reply.statuscode).to eq(0)
      expect(reply.data).to include('bytes' => 5, 'size' => 5)
    end
  end

  describe 'the process output' do
    # The server logs stdout at INFO and stderr at ERROR, so a request that
    # succeeds writes nothing to either.
    it 'stays quiet for a successful put and run, and so does the supervisor of the run' do
      replies = [
        put_file('helper', 'exit 0'),
        put_file('arguments', '{}'),
        run_agent('run', { 'job' => job, 'timeout' => 30 }, root: root),
      ]
      wait_for_result

      expect(replies.map(&:statuscode)).to eq([0, 0, 0])
      expect(replies.map(&:stdout)).to all(be_empty)
      expect(replies.map(&:stderr)).to all(be_empty)
      expect(File.read(File.join(job_dir, 'supervisor_stderr'))).to be_empty
    end
  end
end
