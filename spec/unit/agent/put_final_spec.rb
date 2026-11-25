# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'openbolt_apply put final chunk' do
  include_context 'with a job root'

  let(:content) { 'the quick brown fox jumps over the lazy dog' }
  let(:delivered) { File.join(job_dir, 'helper.rb') }

  # One final chunk containing the whole of content at offset 0, with the
  # digest the agent should compute for it.
  def final_chunk(**extra)
    { job: job, name: 'helper', offset: 0, data: chunk(content), final: true, sha256: sha256(content) }.merge(extra)
  end

  describe 'a final chunk that verifies' do
    it 'delivers an empty file from one final chunk with empty data' do
      reply = run_agent('put', final_chunk(data: chunk(''), sha256: sha256('')), root: root)

      expect(reply.statuscode).to eq(0)
      expect(reply.data).to eq('bytes' => 0, 'size' => 0, 'sha256' => sha256(''))
      expect(File.binread(delivered)).to eq('')
      expect(mode_of(delivered)).to eq('0600')
    end

    it 'verifies a file larger than the 64 KiB the digest reads at a time' do
      large = (0..255).to_a.pack('C*') * 274

      reply = run_agent('put', final_chunk(data: chunk(large), sha256: sha256(large)), root: root)

      expect(reply.statuscode).to eq(0)
      expect(reply.data).to eq('bytes' => 70_144, 'size' => 70_144, 'sha256' => sha256(large))
      expect(File.binread(delivered)).to eq(large)
    end

    it 'verifies a multi-chunk file over the whole content' do
      head = 'the first half of the payload, '
      tail = 'and the second half of it'
      whole = head + tail
      run_agent('put', { job: job, name: 'helper', offset: 0, data: chunk(head) }, root: root)
      reply = run_agent('put', { job: job, name: 'helper', offset: head.bytesize, data: chunk(tail),
                                 final: true, sha256: sha256(whole) }, root: root)

      expect(reply.statuscode).to eq(0)
      expect(reply.data).to eq('bytes' => tail.bytesize, 'size' => whole.bytesize, 'sha256' => sha256(whole))
      expect(File.binread(delivered)).to eq(whole)
    end
  end

  describe 'a final chunk missing its digest or containing the wrong one' do
    it 'answers MissingData when final is set without a sha256 and writes nothing' do
      reply = run_agent('put', final_chunk.except(:sha256), root: root)

      expect(reply.statuscode).to eq(3)
      expect(reply.statusmsg).to include('sha256')
      expect(Dir.children(workdir)).to be_empty
    end

    it 'answers Aborted with both digests when the content does not match the sha256, removes the file and renames nothing' do
      reply = run_agent('put', final_chunk(sha256: 'a' * 64), root: root)

      expect(reply.statuscode).to eq(1)
      expect(reply.statusmsg).to include('a' * 64).and include(sha256(content))
      expect(reply.data['sha256']).to eq(sha256(content))
      expect(Dir.children(job_dir)).to eq(['job.json'])
    end
  end

  describe 'renaming a verified file to its name in the job' do
    it 'renames the part file of each name to the file of that name with mode 0600' do
      replies = ['helper', 'arguments', 'plugins'].map { |name| run_agent('put', final_chunk(name: name), root: root) }
      files = ['helper.rb', 'arguments.json', 'plugins.tgz'].map { |file| File.join(job_dir, file) }

      expect(replies.map(&:statuscode)).to eq([0, 0, 0])
      expect(files.map { |path| File.binread(path) }).to all(eq(content))
      expect(files.map { |path| mode_of(path) }).to all(eq('0600'))
      expect(Dir.children(job_dir)).to contain_exactly('job.json', 'helper.rb', 'arguments.json', 'plugins.tgz')
    end
  end
end
