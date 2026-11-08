# mysys

All of my system configurations — for laptops, servers and Raspberry Pis — kept
in one repository so that any system, and any *new* similar one, can be set up
frictionlessly and maintained in the simplest possible way.

The rule of the tool is **"clone it, run `apply`, done"**.

- **What is a system?** server session / workstation / Pi, each detected by OS + role.
- **The model** is *layered, declarative, idempotent*:
  - two Ubuntu servers → one shared `server` role → identical config;
  - a laptop → `workstation` role → adds desktop/GUI tooling;
  - anything machine-specific lives in its own gitignored `host/<hostname>/` overlay.

---

## Quick start (new system)

On a brand-new machine (or one with nothing installed but a shell + git):

```sh
curl -LsSf https://raw.githubusercontent.com/jtviegas/mysys/main/bootstrap.sh | bash
```

That clones the repo into `~/mysys-src`, makes `~/.mysys` point at its config
(`~/.mysys` → `~/mysys-src/.mysys`), and wires the shell in your profile.

Then, in a **new shell**:

```sh
~/.mysys/bin/mysys.sh doctor              # sanity check
~/.mysys/bin/mysys.sh apply --dry-run     # review the plan, touch nothing
~/.mysys/bin/mysys.sh apply               # actually configure this system
```

> `apply` installs packages (needs `sudo`) and runs setup scripts, so it is an
> explicit step — bootstrap never does it behind your back.

### Bootstrap details

The installer stems from the principle that changes to mysys config should be a **single command**, much like applying a new Git commit to an existing repo. A fresh system, in this philosophy, should simply "bootstrap" to get that very workflow.

Bootstrap does all the work necessary to make `~/.mysys` refer to a working config:

1. **Clone the repo** — downloads all the files to `~/mysys-src` (a GitHub checkout).
2. **Set up `~/.mysys`** as a symlink to the *config* under the cloned repo, which is `~/mysys-src/.mysys`. This allows:
   - All paths inside `~/.mysys` to resolve correctly relative to your working checkout
   - If you later update mysys with `git pull` (or `mysys.sh update`), it will update the *repo* — not separate installation files
   - If your system gets a new hostname, only one place needs to be changed (the repo, with its host overlays)
3. **Set up sourcing in your shell profile** — adds `. ~/.mysys/_include` to your shell profile (the first available of: `.zprofile` `.zshrc` `.bash_profile` `.bashrc` `.profile`) so that each new shell will automatically load all environment variables (like `PATH`, `PYTHONPATH`, secret tokens, go path settings, etc.), aliases, and functions from your `~/.mysys` configuration.

The `~/.mysys` is a symlink by design because it will allow `mysys.sh update` to correctly identify when it's running from a git worktree rather than a release artifect, and to gracefully use `git pull` instead of trying to download a broken release tarball.

> ⚠️ It never runs `mysys apply` on its own — it only sets up the system to *install* config later via your explicit `mysys apply` call. This gives you full control over what changes are made, when and how.

> 🌐 Note: If you already have a clone of the repo elsewhere, you can override the source with: `MYSYS_REPO_URL=... bash bootstrap.sh`

---

## Use case 1 — from scratch on a brand-new system

You just got a new Ubuntu server (or a new laptop, or a fresh Raspberry Pi).
There is nothing on it except git and a shell. You want your known-good config
applied, with the minimum of effort.

1. **Install mysys**
   ```sh
   curl -LsSf https://raw.githubusercontent.com/jtviegas/mysys/main/bootstrap.sh | bash
   ```

2. **Open a new shell** (so the `~/.mysys/_include` from your profile is active),
   then confirm you're all good:
   ```sh
   mysys.sh doctor
   ```

3. **Review what will happen:** (recommended the first time)
   ```sh
   mysys.sh apply --dry-run
   ```

4. **Apply** — the role is auto-detected for the hostname:
   ```sh
   mysys.sh apply
   ```

   If the new box is supposed to be a specific type (e.g. a second Ubuntu
   server), force the role explicitly so it matches its siblings:
   ```sh
   mysys.sh apply server           # identical to the other server(s)
   mysys.sh apply workstation      # desk/laptop profile
   ```

5. **Record the machine's identity** so the role is remembered (and add any
   machine-specific bits). The first `apply` already cached the role in the
   gitignored `host/<hostname>/role` and created `host/<hostname>/` for you:
   ```sh
   # any per-box tweak (paths, tokens, extra packages) goes here:
   ~/.mysys/profiles/host/<hostname>/env.sh
   ~/.mysys/profiles/host/<hostname>/packages.sh
   # then re-apply to reconcile:
   mysys.sh apply
   ```
   To make *more* identical servers, set their hostnames in
   `profiles/roles.sh` (e.g. `["server-2"]="server"`) — or just alias them with
   `profiles/.roles.local.sh` if you don't want it committed.

---

## Use case 2 — an already-used system

You set up mysys on a machine you've been using for a while. It already has
tools installed, some configured by hand. You want mysys to take over control
without breaking what works, and to stay in step with the repo as it evolves.

1. **Install as above** (same command), but `apply` is safe to run against an
   existing system — every step is idempotent:
   ```sh
   mysys.sh apply --dry-run     # see what it *would* do to your existing box
   mysys.sh apply
   ```
   - Packages already installed are skipped.
   - Symlinks are created to the declared targets.
   - Services are enabled/started if not already.
   - Nothing destructive runs by default; review the dry-run first.

2. **Reconcile drift.** Your hand-made config can be folded in: anything you
   want versioned goes into a shared/role layer; anything truly local goes into
   the gitignored `host/<hostname>/` overlay. Then `apply` becomes your single
   source of truth.

3. **Update mysys** over time (and pull in the latest shared config):
   ```sh
   mysys.sh update
   ```
   Because the install is a git clone, `update` is just `git pull --ff-only`
   (with a release-tarball fallback for non-clone installs). A one-shot system
   can even pin: `git -C ~/mysys-src checkout <tag>`.

4. **Keep adding features.** New tooling = a line in a manifest, not a new
   script branch:
   ```sh
   # e.g. give every server fail2ban + unattended-upgrades (already done):
   #   profiles/os/linux/packages.sh
   # add a new shared tool:
   #   profiles/shared/packages.sh
   mysys.sh apply
   ```

---

## The core idea (in one picture)

```
profiles/
  shared/                     # on every system
  os/<linux|macos|rpi>/       # auto-detected
  role/<workstation|server>/  # per-host, see roles.sh
  host/<hostname>/            # gitignored per-machine overlay
```

`mysys apply` merges these layers **most-general → most-specific**, then
reconciles them idempotently. A later layer overrides/appends to an earlier one.

| manifest        | what it does                                          |
|-----------------|-------------------------------------------------------|
| `packages.sh`   | `declare -A PACKAGES=( ["pkg"]="probe-cmd" )` — installed if `probe-cmd` is missing (apt/brew) |
| `symlinks.list` | `source|dest` lines — `ln -sf` (dest parent dirs auto-created) |
| `run.list`      | repo-relative setup scripts, run in order             |
| `services.list` | systemd units `enable --now` (Linux)                  |
| `env.sh`        | merged across layers, rendered to `env/.generated_variables` (last wins) |

See [`mysys/profiles/README.md`](.mysys/profiles/README.md) for the full spec.

---

## CLI reference

```
mysys.sh { command }

  update                       git pull (or release-tarball fallback)
  apply [role] [--dry-run]     configure this system from the layered profiles
  doctor                       environment diagnostics
  ssh_default_key <EMAIL>      create a default ssh key if none exists
```

No `helper.sh` needed — uses standard git CLI for updates and maintenance.

---

## Structure

```
bootstrap.sh           one-command installer (new systems)
.mysys/
  _include             source this from your shell profile (self-locating)
  lib/common.sh        shared boilerplate (logging, os detection, env loading)
  profiles/            the layered, declarative manifests
  bin/mysys.sh         the CLI
  bin/mysys_apply.sh   the apply orchestrator
  bin/mysys_tools_*.sh setup scripts (linux / rpi / workstation)
  env/                 per-host .variables, .secrets, and generated env
```

## Notes

- **Env & secrets.** `env/.variables` and `env/.secrets` are gitignored and empty
  by default; put per-box values there or in the host overlay. Template copies
  live in `env/_variables` / `env/_secrets`.
- **Secrets in the repo.** The repo intentionally tracks no secrets. The host
  overlay is gitignored for the same reason.
- **License.** Public domain (Unlicense).
## How it works (a system in detail)

When a system is configured with `mysys apply`, the process follows this flow:

### 1. Environment Loading
All environment variables are sourced from the layered configuration files in this order:
- **`~/.mysys/env/.local_variables`** (gitignored, local system)
- **`~/.mysys/env/.variables`** (gitignored, local system)
- **`~/.mysys/env/.secrets`** (gitignored, local system)
- **`~/.mysys/profiles/shared/env.sh`**
- **`~/.mysys/profiles/os/<os>/env.sh`**
- **`~/.mysys/profiles/role/<role>/env.sh`**
- **`~/.mysys/profiles/host/<hostname>/env.sh`**
- **`~/.mysys/profiles/host/<hostname>/.secrets`** (if present)
- **`~/.mysys/profiles/host/<hostname>/.local_variables`** (if present)
- **`~/.mysys/profiles/host/<hostname>/.variables`** (if present)

The final generated `~/.mysys/env/.generated_variables` is sourced by the shell include to set all environment variables.

### 2. Package Installation
Packages are installed by OS-specific tooling based on manifests in layers:
- **`~/.mysys/profiles/shared/packages.sh`**
- **`~/.mysys/profiles/os/<os>/packages.sh`**
- **`~/.mysys/profiles/role/<role>/packages.sh`**  
- **`~/.mysys/profiles/host/<hostname>/packages.sh`**

Each manifest declares packages to install if their probe command is not already found.

### 3. Tool Installation and Configuration
Setup scripts run in this order:
- **`~/.mysys/profiles/os/<os>/run.list`**
- **`~/.mysys/profiles/role/<role>/run.list`**
- **`~/.mysys/profiles/host/<hostname>/run.list`**

### 4. Symlink Creation
Symbolic links are created from:
- **`~/.mysys/profiles/shared/symlinks.list`**
- **`~/.mysys/profiles/os/<os>/symlinks.list`**
- **`~/.mysys/profiles/role/<role>/symlinks.list`**
- **`~/.mysys/profiles/host/<hostname>/symlinks.list`**

### 5. Service Management
Systemd units are enabled and started on Linux:
- **`~/.mysys/profiles/os/<os>/services.list`**
- **`~/.mysys/profiles/role/<role>/services.list`**
- **`~/.mysys/profiles/host/<hostname>/services.list`**

