# frozen_string_literal: true

require 'spec_helper'

load AGENT unless defined?(OpenboltApply::Agent)

RSpec.describe 'the openbolt_apply agent output action' do
  include_context 'with a job root'

  # 10 distinct 10 byte runs, so a chunk read from the wrong offset cannot
  # look like the right one.
  let(:content) { ('a'..'j').map { |letter| letter * 10 }.join }

  def output(**inputs)
    run_agent('output', { job: job, stream: 'stderr', offset: 0, max_bytes: 1000 }.merge(inputs), root: root)
  end

  describe 'a job whose helper printed' do
    # stdout contains other bytes than stderr, so a read of the wrong stream shows.
    before do
      run_helper('prints_and_exits', arguments: { 'stdout' => 'z' * 50, 'stderr' => content })
      wait_for_result
    end

    it 'reads the stream it names' do
      expect(decoded(output(stream: 'stdout'))).to eq('z' * 50)
      expect(decoded(output(stream: 'stderr'))).to eq(content)
    end

    it 'reads max_bytes from the offset it is given' do
      reply = output(offset: 40, max_bytes: 10)

      expect(decoded(reply)).to eq('e' * 10)
      expect(reply.data).to include('bytes' => 10, 'size' => 100)
    end

    it 'answers 0 bytes for an offset at the end of the stream' do
      reply = output(offset: 100, max_bytes: 10)

      expect(reply.statuscode).to eq(0)
      expect(decoded(reply)).to eq('')
      expect(reply.data).to include('bytes' => 0, 'size' => 100)
    end

    it 'answers at most MAX_REPLY_BYTES for a max_bytes above it, in process' do
      stub_const('OpenboltApply::ROOT', root)
      stub_const('OpenboltApply::MAX_REPLY_BYTES', 4)

      reply = reply_in_process('output', { 'job' => job, 'stream' => 'stderr', 'offset' => 0, 'max_bytes' => 10 })

      expect(reply['data']['data'].unpack1('m0')).to eq('aaaa')
      expect(reply['data']).to include('bytes' => 4, 'size' => 100)
    end
  end

  it 'answers 0 bytes and size 0 for a stream the job never wrote' do
    put_file('helper', 'exit 0')

    reply = output

    expect(reply.statuscode).to eq(0)
    expect(decoded(reply)).to eq('')
    expect(reply.data).to include('bytes' => 0, 'size' => 0)
  end

  {
    'offset' => { offset: -1 },
    'max_bytes' => { max_bytes: -1 },
  }.each do |input, inputs|
    it "rejects a negative #{input} as invalid data" do
      reply = output(**inputs)

      expect(reply.statuscode).to eq(4)
      expect(reply.statusmsg).to include("The #{input} input must be at least 0")
    end
  end

  it 'rejects a stream that is neither stdout nor stderr, such as ../job.json, as invalid data' do
    reply = output(stream: '../job.json')

    expect(reply.statuscode).to eq(4)
    expect(reply.statusmsg).to include('The stream input must be stdout or stderr')
    expect(reply.data).to eq({})
  end

  it 'refuses a job that does not exist with Aborted' do
    reply = output

    expect(reply.statuscode).to eq(1)
    expect(reply.statusmsg).to eq("The job #{job} does not exist")
  end

  it 'rejects a job that is not 16 lowercase hex characters as invalid data' do
    reply = output(job: '../0123456789abc')

    expect(reply.statuscode).to eq(4)
    expect(reply.statusmsg).to include('The job input must be 16 lowercase hex characters')
    expect(reply.data).to eq({})
  end
end
