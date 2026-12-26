# openbolt_apply agent

A Choria external agent that runs apply blocks from OpenBolt plans on a
node, for OpenBolt's Choria transport. The controller puts a helper
script, its arguments, and the module plugins into a job directory on the
node, starts the helper under a supervisor that stops it at its deadline,
reads its status and output, and removes the job.

The agent runs under the Ruby of the OpenVox agent, 3.2 on OpenVox 8 and
4.0 on OpenVox 9, and loads only the standard library.

## Installation

The module depends on `choria/mcollective`. Install it with a Puppetfile
entry:

```
mod 'overlookinfra-mcollective_agent_openbolt_apply'
```

or with a clone of the repository into the environment's modules directory
under the directory name `mcollective_agent_openbolt_apply`. Then add the
class to the plugins the Choria module installs:

```yaml
mcollective::plugin_classes:
  - mcollective_agent_openbolt_apply
```

The class installs the agent, its DDL files, and its policy file where
`mcollective::server` is true. OpenBolt contains the client logic and its
own copy of the Ruby DDL, so the controller needs no part of the module.

## Authorization

The Choria server denies every request to an agent without a policy file.
The module writes `policies/openbolt_apply.policy` from
`mcollective::policy_default`, `mcollective::site_policies`, and this
module's own policies:

```yaml
mcollective_agent_openbolt_apply::policies:
  - action: allow
    callers: choria=openbolt.example.net
    actions: "*"
    facts: "*"
    classes: "*"
```

The agent runs the helper script a caller puts into a job with the Choria
server's privileges, so a caller allowed `put` and `run` can run any Ruby
code on the node. Grant the agent to OpenBolt controllers alone.

## The job directory

Each job is a directory under `/opt/puppetlabs/mcollective/openbolt_apply-jobs`
on POSIX nodes and under `C:\ProgramData\PuppetLabs\choria\openbolt_apply-jobs`
on Windows nodes. `cleanup` removes it. A controller that stops in the
middle of a job, as OpenBolt does on Ctrl+C, leaves the directory on the
node, and nothing sweeps it. Such a directory contains the helper script,
its output, the job's records, and the supervisor's lock file. It also
contains the arguments and the plugins when the helper never ran, when its
supervisor ended without a result, or when its supervisor could not remove
them, which it reports in the job's supervisor_stderr.

## Releasing

The Prepare Release and Release workflows under Actions do a release in 3
steps. Their steps call the rake tasks under `rakelib/`.

1. Run Prepare Release with the version, such as `1.1.0`. It sets that
   version in metadata.json and in both DDL files, regenerates CHANGELOG.md
   from the merged pull requests and closed issues, and opens a pull request.
2. Review and merge that pull request.
3. Run Release with the same version. It creates a signed tag, builds the
   module and pushes it to the Puppet Forge as
   `overlookinfra/mcollective_agent_openbolt_apply`, and creates the GitHub
   release with the tarball attached and the changelog section as its notes.
   If the Forge push fails, the tag already exists and a rerun stops on it,
   so delete the tag and run Release again.

The changelog lists every merged pull request and closed issue, grouped
under the labels `enhancement`, `bug`, and `backwards-incompatible`, and
leaves out those labeled `skip-changelog`, `dependencies`, `duplicate`,
`question`, `invalid`, `wontfix`, or `wont-fix`.

Both workflows run as a bot account in the `release` environment and need
these repository settings:

- `RELEASE_GITHUB_PAT`, a secret with a fine-grained token of the bot that
  has read and write access to contents and pull requests
- `RELEASE_SSH_PRIVATE_KEY`, a secret with an SSH key registered as a
  signing key on the bot's account
- `PUPPET_FORGE_API_KEY`, a secret with an API key of the `overlookinfra`
  Forge account
- `RELEASE_GIT_NAME` and `RELEASE_GIT_EMAIL`, variables with the bot's git
  identity
