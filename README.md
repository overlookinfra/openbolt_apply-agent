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
its output, and the job's records. It also contains the arguments and the
plugins when the helper never ran or its supervisor ended without a result.
