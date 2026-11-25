# frozen_string_literal: true

# Runs the agent with a test's own job root in place of its fixed one, since
# the agent reads no settings. The runner starts it as the server starts the
# agent, with the agent's path and the root in front of the arguments.
agent, root = ARGV
load agent
OpenboltApply.send(:remove_const, :ROOT) # rubocop:disable RSpec/RemoveConst
OpenboltApply.const_set(:ROOT, root)
OpenboltApply.run(ENV)
