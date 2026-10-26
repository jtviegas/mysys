# per-host overlays

Every machine gets its own `host/<hostname>/` layer (created automatically on
first `mysys apply`). It is the last layer merged, so it can override anything
from the shared / os / role layers. It is gitignored, so secrets and machine
specifics never reach the repo.

Typical contents — all optional, same manifest names as any other layer:

```
host/<hostname>/
  role              # resolved role cache (written by `mysys apply`)
  packages.sh       # host-specific extra packages
  symlinks.list     # host-specific symlinks
  run.list          # host-specific setup scripts
  services.list     # host-specific systemd units
  env.sh            # host-specific env vars (paths, tokens intended for this box)
```

Example — a server that also mounts a data disk:

```
host/my-ubuntu-server-2/env.sh
  export DATA_MOUNT=/mnt/data

host/my-ubuntu-server-2/run.list
  .mysys/bin/mysys_provision_disk.sh
```

To copy a config to a brand-new similar machine, create `host/<newname>/` with
the same `role` file — everything else comes from the shared layers.