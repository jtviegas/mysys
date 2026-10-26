# mysys

Configurations for my systems (laptops, servers & Raspberry Pi), kept in one
repo so any system — and any *new* similar one — can be configured frictionlessly
and maintained in the simplest possible way.

## The model

Configuration is expressed as **declarative manifests** organised into layers
that `mysys apply` merges from most-general to most-specific:

```
shared  <  os/<linux|macos|rpi>  <  role/<workstation|server>  <  host/<hostname>
```

- Two Ubuntu servers with the same **role** get identical config.
- Anything machine-specific (a disk to share, a path, a per-box token) lives in
  the gitignored **host/`hostname`/** overlay.
- Add new tooling/features by editing a manifest, not by adding script branches.

### Getting started

On any system you own:

```sh
curl -LsSf https://raw.githubusercontent.com/jtviegas/mysys/main/bootstrap.sh | sh
```

or, to run directly from a clone (recommended: enables git-based update):

```sh
git clone git@github.com:jtviegas/mysys.git ~/.mysys
~/.mysys/.mysys/bin/mysys.sh update
```

Then source the include file from your shell profile:

```sh
. ~/.mysys/include        # copy the template from ~/.mysys/_include
```

The include exports `MYSYS_*`, loads your env/secrets, wires aliases, and puts
`mysys.sh` (and the `mysys_*` tools) on your PATH.

### Provisioning a system

```sh
mysys.sh apply                 # role auto-detected from profiles/roles.sh
mysys.sh apply server          # force the role
mysys.sh apply server --dry-run# review the plan without changing anything
mysys.sh doctor                # environment diagnostics
```

`apply` reconciles packages, symlinks, setup scripts, systemd services and env
vars across all layers, idempotently (installs only what's missing).

### Maintaining

- Add a shared feature → edit `profiles/shared/<manifest>`.
- Scope a feature to an OS or role → put it in the matching layer.
- Machine-specific tweak → drop it in the gitignored `host/<hostname>/` overlay.
- Update the vendored `bashutils` dependency: `./helper.sh bashutils_up`.

### Layout

```
.mysys/
  lib/common.sh           shared boilerplate + vendored bashutils
  profiles/               the layered manifests (profiles/README.md)
  bin/                    mysys.sh CLI, mysys_apply.sh, mysys_tools_*.sh
  env/                    per-host .variables/.secrets + generated env
```

`helper.sh` is the dev tooling: `release` (tarball via CI), `shlint`
(shellcheck), `bashutils_up` (refresh the vendored subtree).