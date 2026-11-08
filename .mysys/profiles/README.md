# mysys :: profiles

The declarative layer behind `mysys apply`. Configuration is expressed as data
(manifests) organised into layers that get merged from most-general to
most-specific:

```
profiles/
  shared/            # everything, on every system
  os/<os>/           # macos | linux | rpi   (auto-detected)
  role/<role>/       # workstation | server (assigned per-host, see roles.sh)
  host/<hostname>/   # per-machine overlays (gitignored — created on first apply)
```

`mysys apply` auto-detects the OS, looks up the role for the current hostname,
then merges manifest files across the layers. A later layer overrides / appends
to an earlier one, so two Ubuntu servers that share a role get identical config
while any host-specific tweak lives only in its own `host/<hostname>/` overlay.

## Manifests (all optional per layer)

| file            | purpose                                            |
|-----------------|----------------------------------------------------|
| `packages.sh`   | `declare -A PACKAGES=( ["apt/brew-name"]="check-cmd" )` — installed if `check-cmd` is not on PATH |
| `symlinks.list` | lines `source|dest`, links `dest` -> `source` (`source` relative to the layer dir) |
| `run.list`      | lines: repo-relative paths of setup scripts to execute in order |
| `services.list` | systemd unit names to `enable --now` (Linux only)  |
| `env.sh`        | `export X=...` lines; merged across layers, last-wins, rendered to `env/.generated_variables` |
| `role`          | (host layer only) a single-line role override for this exact hostname |

## Assigning roles

Edit `roles.sh` (committed) to map hostnames to roles, or set a per-machine
override in `profiles/.roles.local.sh` (gitignored). A role passed to
`mysys apply <role>` wins over both. The role for the current host is cached in
`host/<hostname>/role` after the first apply so a plain `mysys apply` repeats it.

## Host overlays (gitignored)

The `host/<hostname>/` layer is gitignored and can contain any or all of:

| file             | purpose                                               |
|------------------|-------------------------------------------------------|
| `env.sh`         | `export X=...` lines (host-specific env vars)         |
| `.local_variables` | `VAR=value` lines for local config (gitignored)      |
| `.secrets`       | `export SECRET=...` lines for secret tokens (gitignored) |
| `role`           | overrides the role resolved from `roles.sh`           |
| `packages.sh`    | extra packages only for this host                     |
| `symlinks.list`  | extra symlinks only for this host                     |
| `run.list`       | extra setup scripts only for this host                |
| `services.list`  | extra systemd units only for this host                |
