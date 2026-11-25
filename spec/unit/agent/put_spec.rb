# frozen_string_literal: true

require 'spec_helper'

load AGENT unless defined?(OpenboltApply::Agent)

# The chunk writing half of put, and the job its first chunk creates.
# Verification and the rename to the final name are in put_final_spec.rb.
RSpec.describe 'the openbolt_apply agent put action' do
  include_context 'with a job root'

  let(:part_file) { File.join(job_dir, 'helper.part') }

  # The first chunk of hello, with any key overridden.
  def chunk_request(**extra)
    { job: job, name: 'helper', offset: 0, data: chunk('hello') }.merge(extra)
  end

  describe 'the first chunk' do
    it 'creates the root and the job with mode 0700 and records the caller and the time in job.json' do
      earliest = Time.now.to_i
      reply = run_agent('put', chunk_request, root: root)

      expect(reply.statuscode).to eq(0)
      expect(mode_of(root)).to eq('0700')
      expect(mode_of(job_dir)).to eq('0700')
      expect(job_record.keys).to contain_exactly('callerid', 'created')
      expect(job_record['callerid']).to eq('choria=tester.mcollective')
      expect(job_record['created']).to be_between(earliest, Time.now.to_i)
      expect(Dir.children(job_dir)).to contain_exactly('job.json', 'helper.part')
    end

    it 'creates the part file in the job with mode 0600 and answers the bytes written and the new size' do
      reply = run_agent('put', chunk_request, root: root)

      expect(reply.statuscode).to eq(0)
      expect(reply.data).to eq('bytes' => 5, 'size' => 5, 'sha256' => nil)
      expect(File.binread(part_file)).to eq('hello')
      expect(mode_of(part_file)).to eq('0600')
      expect(File.exist?(File.join(job_dir, 'helper.rb'))).to be(false)
    end

    it 'creates a job in the root that an earlier job created' do
      earlier_job = SecureRandom.hex(8)
      run_agent('put', chunk_request(job: earlier_job), root: root)

      reply = run_agent('put', chunk_request, root: root)

      expect(reply.statuscode).to eq(0)
      expect(Dir.children(root)).to contain_exactly(earlier_job, job)
      expect(File.binread(part_file)).to eq('hello')
    end

    it 'joins the job for the first chunk of a second file' do
      run_agent('put', chunk_request, root: root)

      reply = run_agent('put', chunk_request(name: 'arguments', data: chunk('{}')), root: root)

      expect(reply.statuscode).to eq(0)
      expect(File.binread(File.join(job_dir, 'arguments.part'))).to eq('{}')
      expect(File.binread(part_file)).to eq('hello')
    end

    it 'refuses a part name that is already taken and leaves that file alone' do
      run_agent('put', chunk_request(data: chunk('first attempt, longer')), root: root)

      reply = run_agent('put', chunk_request, root: root)

      expect(reply.statuscode).to eq(1)
      expect(reply.statusmsg).to include('File exists')
      expect(File.binread(part_file)).to eq('first attempt, longer')
    end

    it 'refuses a first chunk from another caller for a job directory that has no record and leaves the job alone' do
      run_agent('put', chunk_request(final: true, sha256: sha256('hello')), root: root)
      File.delete(File.join(job_dir, 'job.json'))

      reply = run_agent('put', chunk_request(name: 'arguments', data: chunk('{}')), callerid: 'choria=other.mcollective', root: root)

      expect(reply.statuscode).to eq(1)
      expect(reply.statusmsg).to include('File exists')
      expect(File.binread(File.join(job_dir, 'helper.rb'))).to eq('hello')
      expect(Dir.children(job_dir)).to contain_exactly('helper.rb')
    end

    it 'refuses a first and a later chunk of a file that is already complete and leaves it alone' do
      run_agent('put', chunk_request(final: true, sha256: sha256('hello')), root: root)

      first = run_agent('put', chunk_request(data: chunk('again')), root: root)
      later = run_agent('put', chunk_request(offset: 5, data: chunk('again')), root: root)

      [first, later].each do |reply|
        expect(reply.statuscode).to eq(1)
        expect(reply.statusmsg).to include(File.join(job_dir, 'helper.rb'), 'already complete')
      end
      expect(File.binread(File.join(job_dir, 'helper.rb'))).to eq('hello')
      expect(Dir.children(job_dir)).to contain_exactly('job.json', 'helper.rb')
    end
  end

  describe 'a later chunk' do
    it 'writes the chunk in place at the offset, and the same bytes again when the same chunk is sent again at the same offset' do
      run_agent('put', chunk_request, root: root)

      first = run_agent('put', chunk_request(offset: 5, data: chunk(' world')), root: root)

      expect(first.statuscode).to eq(0)
      expect(first.data).to eq('bytes' => 6, 'size' => 11, 'sha256' => nil)
      expect(File.binread(part_file)).to eq('hello world')

      again = run_agent('put', chunk_request(offset: 5, data: chunk(' world')), root: root)

      expect(again.statuscode).to eq(0)
      expect(again.data).to eq('bytes' => 6, 'size' => 11, 'sha256' => nil)
      expect(File.binread(part_file)).to eq('hello world')
    end

    it 'takes a later chunk from a caller whose id has a character outside ASCII' do
      callerid = 'choria=jörg.mcollective'
      run_agent('put', chunk_request, callerid: callerid, root: root)

      reply = run_agent('put', chunk_request(offset: 5, data: chunk(' world')), callerid: callerid, root: root)

      expect(reply.statuscode).to eq(0)
      expect(File.binread(part_file)).to eq('hello world')
    end

    it 'removes the file and reports its size when the offset is past the end of it' do
      run_agent('put', chunk_request, root: root)

      reply = run_agent('put', chunk_request(offset: 10, data: chunk('gap!')), root: root)

      expect(reply.statuscode).to eq(4)
      expect(reply.statusmsg).to match(/is 5 bytes.*offset 10/)
      expect(Dir.children(job_dir)).to eq(['job.json'])
    end

    it 'reports a lost earlier chunk and creates no job when the job does not exist yet' do
      reply = run_agent('put', chunk_request(offset: 5, data: chunk(' world')), root: root)

      expect(reply.statuscode).to eq(4)
      expect(reply.statusmsg).to include('an earlier chunk was lost')
      expect(Dir.children(workdir)).to be_empty
    end

    it 'refuses a symbolic link at the part name and writes nothing through it' do
      run_agent('put', chunk_request, root: root)
      target = File.join(workdir, 'outside.bin')
      File.write(target, 'hello')
      File.unlink(part_file)
      File.symlink(target, part_file)

      reply = run_agent('put', chunk_request(offset: 5, data: chunk(' world')), root: root)

      expect(reply.statuscode).to eq(1)
      expect(reply.statusmsg).to include('Errno::ELOOP')
      expect(File.binread(target)).to eq('hello')
      expect(File.symlink?(part_file)).to be(true)
    end
  end

  describe 'a job that has started' do
    it 'refuses the first chunk of another file and writes nothing' do
      run_helper('prints_and_exits')

      reply = run_agent('put', chunk_request(name: 'plugins'), root: root)
      wait_for_result

      expect(reply.statuscode).to eq(1)
      expect(reply.statusmsg).to include(job, 'has started')
      expect(File.exist?(File.join(job_dir, 'plugins.part'))).to be(false)
    end
  end

  describe 'the chunk data' do
    it 'rejects data that is not base64 and creates nothing' do
      reply = run_agent('put', chunk_request(data: 'not base64!'), root: root)

      expect(reply.statuscode).to eq(4)
      expect(reply.statusmsg).to include('The data is not valid base64')
      expect(Dir.children(workdir)).to be_empty
    end
  end

  describe 'invalid input' do
    {
      'path characters' => '../0123456789abc',
      '15 characters' => '0123456789abcde',
      '17 characters' => '0123456789abcdef0',
      'an uppercase hex digit' => '0123456789abcdeF',
      'a newline after a valid job' => "0123456789abcdef\n",
      'something and a newline before a valid job' => "../x\n0123456789abcdef",
    }.each do |description, invalid_job|
      it "rejects a job with #{description} and creates nothing in the root or beside it" do
        reply = run_agent('put', chunk_request(job: invalid_job), root: root)

        expect(reply.statuscode).to eq(4)
        expect(reply.statusmsg).to include('The job input must be 16 lowercase hex characters')
        expect(Dir.children(workdir)).to be_empty
      end
    end

    it 'rejects a name that is not helper, arguments, or plugins, such as ../../escape, and creates nothing in the root or beside it' do
      reply = run_agent('put', chunk_request(name: '../../escape'), root: root)

      expect(reply.statuscode).to eq(4)
      expect(reply.statusmsg).to eq('The name input must be helper, arguments, or plugins')
      expect(Dir.children(workdir)).to be_empty
    end

    it 'rejects a negative offset and creates nothing' do
      reply = run_agent('put', chunk_request(offset: -1), root: root)

      expect(reply.statuscode).to eq(4)
      expect(reply.statusmsg).to include('The offset input must be at least 0')
      expect(Dir.children(workdir)).to be_empty
    end
  end

  describe 'the reply of a non-final chunk' do
    it 'accepts a sha256 without verifying it and answers a null digest' do
      reply = run_agent('put', chunk_request(sha256: sha256('other content')), root: root)

      expect(reply.statuscode).to eq(0)
      expect(reply.data).to eq('bytes' => 5, 'size' => 5, 'sha256' => nil)
      expect(File.binread(part_file)).to eq('hello')
    end
  end

  describe 'on a disk that fills, in process' do
    before { stub_const('OpenboltApply::ROOT', root) }

    # Ruby buffers a write under 8 KiB, so a full disk refuses it at the
    # flush, and the close after that retries the buffer and fails again.
    it 'removes the part file when the flush and then the close fail' do
      allow(File).to receive(:new).and_wrap_original do |original, *args|
        file = original.call(*args)
        allow(file).to receive(:flush).and_raise(Errno::ENOSPC, 'the disk')
        allow(file).to receive(:close).and_wrap_original do |close|
          close.call
          raise Errno::ENOSPC, 'the disk'
        end
        file
      end

      reply = reply_in_process('put', { 'job' => job, 'name' => 'helper', 'offset' => 0, 'data' => ['partial'].pack('m0') })

      expect(reply['statuscode']).to eq(1)
      expect(reply['statusmsg']).to include('Errno::ENOSPC')
      expect(Dir.children(job_dir)).to eq(['job.json'])
    end
  end
end
