# frozen_string_literal: true

require 'spec_helper'
require 'json'

RSpec.describe 'the openbolt_apply DDL' do
  job = '0f5c1e2a3b4d4e6f'
  sha = 'a' * 64
  chunk = ['x' * 555_000].pack('m0')
  empty_chunk = ''

  let(:ddl) { RubyDDL.load('openbolt_apply') }
  let(:json) { JSON.parse(File.read(File.join(FILES_DIR, 'mcollective', 'agent', 'openbolt_apply.json'))) }

  it 'declares the same actions in the JSON and Ruby forms' do
    json_actions = json['actions'].map { |action| action['action'] }.sort
    expect(ddl.actions.sort).to eq(json_actions)
  end

  it 'declares the same inputs, outputs, and display in both forms' do
    json['actions'].each do |action|
      interface = ddl.action_interface(action['action'])
      expect(interface[:input].keys.map(&:to_s).sort).to eq(action['input'].keys.sort)
      expect(interface[:output].keys.map(&:to_s).sort).to eq(action['output'].keys.sort)
      expect(interface[:display].to_s).to eq(action['display'])
    end
  end

  it 'declares the same type, optionality, list, validation, and maxlength for every input in both forms' do
    json['actions'].each do |action|
      interface = ddl.action_interface(action['action'])
      action['input'].each do |name, spec|
        ruby_spec = interface[:input][name.to_sym]
        expect(ruby_spec[:type].to_s).to eq(spec['type']), "#{action['action']}.#{name} type"
        expect(ruby_spec[:optional]).to eq(spec['optional']), "#{action['action']}.#{name} optional"
        expect(ruby_spec[:list]).to eq(spec['list']), "#{action['action']}.#{name} list"
        next unless spec['type'] == 'string'

        expect(ruby_spec[:validation]).to eq(spec['validation']), "#{action['action']}.#{name} validation"
        expect(ruby_spec[:maxlength]).to eq(spec['maxlength']), "#{action['action']}.#{name} maxlength"
      end
    end
  end

  it 'marks the agent as an external agent for the Choria server' do
    expect(json['metadata']['provider']).to eq('external')
    expect(ddl.meta[:provider]).to eq('external')
  end

  it 'declares the same version and timeout in both forms' do
    expect(ddl.meta[:version]).to eq(json['metadata']['version'])
    expect(ddl.meta[:timeout]).to eq(json['metadata']['timeout'])
  end

  it 'anchors every validation regex and never starts one with a lowercase letter, which the server reads as a validator name' do
    json['actions'].each do |action|
      action['input'].each do |name, spec|
        next unless spec['type'] == 'string'

        expect(spec['validation']).to start_with('\A').and(end_with('\z')), "#{action['action']}.#{name}"
      end
    end
  end

  it 'declares no default for any output, since the server fills defaults into refused replies too' do
    json['actions'].each do |action|
      action['output'].each do |name, spec|
        expect(spec).not_to have_key('default'), "#{action['action']}.#{name}"
      end
    end
  end

  it 'gives every string input a non-zero maxlength so the Choria server applies the regex' do
    json['actions'].each do |action|
      action['input'].each do |name, spec|
        next unless spec['type'] == 'string'

        expect(spec['maxlength']).to be_positive, "#{action['action']}.#{name}"
      end
    end
  end

  accepted = {
    'a first chunk of the helper' => ['put', { job: job, name: 'helper', offset: 0, data: chunk }],
    'a final chunk of the arguments' => ['put', { job: job, name: 'arguments', offset: 555_000, data: chunk, final: true, sha256: sha }],
    'an empty final chunk of the plugins' => ['put', { job: job, name: 'plugins', offset: 0, data: empty_chunk, final: true, sha256: sha }],
    'run' => ['run', { job: job, timeout: 3600 }],
    'run with a POSIX tmpdir' => ['run', { job: job, timeout: 3600, tmpdir: '/var/tmp' }],
    'run with a Windows tmpdir' => ['run', { job: job, timeout: 3600, tmpdir: 'C:\Temp' }],
    'run with a Windows tmpdir written with a forward slash' => ['run', { job: job, timeout: 3600, tmpdir: 'D:/x' }],
    'status' => ['status', { job: job }],
    'a page of stdout' => ['output', { job: job, stream: 'stdout', offset: 0, max_bytes: 555_000 }],
    'a page of stderr' => ['output', { job: job, stream: 'stderr', offset: 0, max_bytes: 555_000 }],
    'cleanup' => ['cleanup', { job: job }],
  }

  rejected = {
    'a job of 15 characters' => ['put', { job: job[0, 15], name: 'helper', offset: 0, data: empty_chunk }],
    'a job of 17 characters' => ['put', { job: "#{job}0", name: 'helper', offset: 0, data: empty_chunk }],
    'an uppercase job' => ['put', { job: job.upcase, name: 'helper', offset: 0, data: empty_chunk }],
    'a job with a slash' => ['put', { job: "#{job[0, 15]}/", name: 'helper', offset: 0, data: empty_chunk }],
    'a job with a trailing newline' => ['cleanup', { job: "#{job}\n" }],
    'put without a job' => ['put', { name: 'helper', offset: 0, data: empty_chunk }],
    'put without a name' => ['put', { job: job, offset: 0, data: empty_chunk }],
    'a name outside the list' => ['put', { job: job, name: 'catalog', offset: 0, data: empty_chunk }],
    'cleanup without a job' => ['cleanup', {}],
    'data that is not base64' => ['put', { job: job, name: 'helper', offset: 0, data: 'not base64!' }],
    'data with a newline' => ['put', { job: job, name: 'helper', offset: 0, data: "#{chunk}\n" }],
    'data above 64 MiB' => ['put', { job: job, name: 'helper', offset: 0, data: 'A' * 67_108_868 }],
    'a malformed sha256' => ['put', { job: job, name: 'helper', offset: 0, data: empty_chunk, sha256: 'zz' }],
    'an uppercase sha256' => ['put', { job: job, name: 'helper', offset: 0, data: empty_chunk, sha256: sha.upcase }],
    'a string offset' => ['put', { job: job, name: 'helper', offset: '0', data: empty_chunk }],
    'a string final flag' => ['put', { job: job, name: 'helper', offset: 0, data: empty_chunk, final: 'yes' }],
    'put without data' => ['put', { job: job, name: 'helper', offset: 0 }],
    'run without a timeout' => ['run', { job: job }],
    'a string timeout' => ['run', { job: job, timeout: '3600' }],
    'a relative tmpdir' => ['run', { job: job, timeout: 3600, tmpdir: '../x' }],
    'a tmpdir relative to the current directory of a drive' => ['run', { job: job, timeout: 3600, tmpdir: 'C:tmp' }],
    'a tmpdir with a NUL byte' => ['run', { job: job, timeout: 3600, tmpdir: "/tmp\0x" }],
    'a stream outside the list' => ['output', { job: job, stream: 'stdin', offset: 0, max_bytes: 555_000 }],
    'output without max_bytes' => ['output', { job: job, stream: 'stdout', offset: 0 }],
    'a float max_bytes' => ['output', { job: job, stream: 'stdout', offset: 0, max_bytes: 1.5 }],
    'status without a job' => ['status', {}],
  }

  describe 'request validation on the client' do
    accepted.each do |description, (action, arguments)|
      it "accepts #{description}" do
        expect { ddl.validate_rpc_request(action, arguments) }.not_to raise_error
      end
    end

    rejected.each do |description, (action, arguments)|
      it "rejects #{description}" do
        expect { ddl.validate_rpc_request(action, arguments) }.to raise_error(MCollective::DDLValidationError)
      end
    end
  end
end
