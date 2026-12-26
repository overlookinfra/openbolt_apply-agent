# frozen_string_literal: true

require 'digest'
require 'json'
require 'open3'
require 'rbconfig'
require 'securerandom'
require 'tempfile'
require 'tmpdir'

# Runs the agent the way the Choria server does, with one process per request,
# a request file and a reply file, 6 environment variables and nothing
# else, and the OS temp dir as the working directory.
module AgentRunner
  # The parsed reply file plus what the process wrote and how it exited.
  # For an activation request the reply has no status fields, only raw.
  Reply = Struct.new(:statuscode, :statusmsg, :data, :raw, :stdout, :stderr, :exitstatus)

  # request_body replaces the generated request file with the given text.
  # The settings path the server names points at nothing, since the agent
  # reads no settings. With a root, the agent has that job root in place of
  # its own.
  def run_agent(action, data, protocol: RPC_PROTOCOL, request_body: nil, callerid: 'choria=tester.mcollective', root: nil)
    Dir.mktmpdir('openbolt_apply-spec') do |dir|
      request_path = File.join(dir, 'request.json')
      reply_path = File.join(dir, 'reply.json')
      facts_path = File.join(dir, 'facts.json')
      File.write(facts_path, '{}')
      File.write(request_path, request_body || JSON.generate(request(action, data, callerid)))
      env = {
        'CHORIA_EXTERNAL_REQUEST' => request_path,
        'CHORIA_EXTERNAL_REPLY' => reply_path,
        'CHORIA_EXTERNAL_PROTOCOL' => protocol,
        'CHORIA_EXTERNAL_CONFIG' => File.join(dir, 'plugin.d', 'openbolt_apply'),
        'CHORIA_EXTERNAL_FACTS' => facts_path,
        'PATH' => ENV.fetch('PATH', ''),
      }
      program = root ? agent_with_root(root) : AGENT
      stdout, stderr, status = Open3.capture3(env, RbConfig.ruby, '--disable-gems', program, request_path, reply_path,
        RPC_PROTOCOL, unsetenv_others: true, chdir: Dir.tmpdir)
      reply = File.exist?(reply_path) ? JSON.parse(File.read(reply_path)) : {}
      Reply.new(statuscode: reply['statuscode'], statusmsg: reply['statusmsg'], data: reply['data'], raw: reply,
        stdout: stdout, stderr: stderr, exitstatus: status.exitstatus)
    end
  end

  # The path of a copy of the agent that has the example's job root in place
  # of its fixed one, since the agent reads no settings. The run action starts
  # its own file again as the supervisor, so the supervisor is the copy too.
  def agent_with_root(root)
    @agent_copy ||= Tempfile.new('openbolt_apply-agent').tap do |copy|
      source = File.read(AGENT).sub!(/^  ROOT = .*/) { "  ROOT = #{root.inspect}" }
      raise "#{AGENT} has no line that sets ROOT" if source.nil?

      copy.write(source)
      copy.close
    end
    @agent_copy.path
  end

  def request(action, data, callerid)
    {
      '$schema' => 'https://choria.io/schemas/mcorpc/external/v1/rpc_request.json',
      'protocol' => RPC_PROTOCOL,
      'agent' => 'openbolt_apply',
      'action' => action,
      'requestid' => SecureRandom.hex(16),
      'senderid' => 'tester.example.net',
      'callerid' => callerid,
      'collective' => 'mcollective',
      'ttl' => 60,
      'msgtime' => Time.now.to_i,
      'data' => data,
    }
  end

  # Chunk data as put receives it and output answers it.
  def chunk(bytes)
    [bytes].pack('m0')
  end

  def decoded(reply)
    reply.data['data'].unpack1('m0')
  end

  def sha256(bytes)
    Digest::SHA256.hexdigest(bytes)
  end

  def mode_of(path)
    format('%04o', File.lstat(path).mode & 0o7777)
  end
end
