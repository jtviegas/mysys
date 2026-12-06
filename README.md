# mysys

All of my system configurations — for laptops, servers and Raspberry Pis — kept
in one repository so that any system, and any *new* similar one, can be set up
frictionlessly and maintained in the simplest possible way.

The rule of the tool is **"clone it, run `apply`, done"**.

- **What is a system?** server / workstation / Pi, each detected by OS + role.
- **The model** is *layered, declarative, idempotent*:
  - two Ubuntu servers → one shared `server` role → identical config;
  - a laptop → `workstation` role → adds desktop/GUI tooling;
  - anything machine-specific overrides it in the tracked `host/<hostname>/` layer.

---

## Quick start

On a new machine with only git and a shell:

```sh
curl -LsSf https://raw.githubusercontent.com/jtviegas/mysys/main/bootstrap.sh | bash
```

That does three things:
1. Clones the repo to `~/mysys-src`
2. Symlinks `~/.mysys` → `~/mysys-src/.mysys`
3. Adds `. ~/.mysys/_include` to your shell profile

Then, in a **new shell**:

```sh
mysys.sh doctor           # verify setup
mysys.sh apply --dry-run  # review changes
mysys.sh apply            # apply configuration
```

> `apply` installs packages (needs `sudo`). Bootstrap never runs it automatically.

---

## How it works

When you run `mysys apply`, the system:

1. **Detects** your OS (linux/macos/rpi) and **resolves** your role (workstation/server)
2. **Merges** layered configs from:
   - `profiles/shared/` - universal settings
   - `profiles/os/<os>/` - OS-specific settings
   - `profiles/role/<role>/` - role-specific settings
   - `profiles/host/<hostname>/` - per-machine overrides (tracked)
3. **Reconciles** packages, symlinks, scripts, services, and env vars

> In this section, paths like `profiles/shared/` are relative to `~/.mysys/`
> (`~/.mysys` → `~/mysys-src/.mysys`).

### Manifest types

| file            | purpose                                            |
|-----------------|----------------------------------------------------|
| `packages.sh`   | install packages if their probe command is missing |
| `symlinks.list` | create symbolic links (`source|dest` format)      |
| `run.list`      | execute setup scripts in order                    |
| `services.list` | enable systemd units (Linux only)                 |
| `env.sh`        | export environment variables (merged, last wins)  |
| `secrets.sh`    | age-encrypted secrets (merged, last wins)          |

Layers merge in order `shared` → `os` → `role` → `host`; later layers override
earlier ones (last wins).

`mysys apply` decrypts the merged `secrets.sh` values into
`.mysys/env/.generated_secrets`, using the local age identity. If the SSH key
has a passphrase, apply prompts once, unlocks a temporary private copy in the
user's runtime/temp directory, and deletes that copy after decrypting. The
plaintext generated file is mode `0600`, gitignored, and sourced by the shell
include. Re-run `mysys apply` after reboot to regenerate it.

---

## Secrets Management

### How secrets work

Secrets are stored in `profiles/*/secrets.sh` as **age-encrypted** values:

```bash
export API_KEY='-----BEGIN AGE ENCRYPTED FILE-----
YWdlLWVuY3J5cHRpb24ub3JnL3YxCi0+IHNzaC1yc2Egem5hQTJBClNERmdGN1NM
...
-----END AGE ENCRYPTED FILE-----'
```

**Design principles:**
- Secrets are **never stored in plaintext** in the repository
- The repo only contains age-encrypted ciphertext
- Each machine decrypts secrets using its own SSH private key as the age identity
- No secrets are shared between machines (each has its own identity)

### Setting up secrets for a new machine

1. **Generate an SSH key** (if you don't have one):
   ```bash
   ssh-keygen -t rsa -b 4096 -C "your_email@example.com"
   ```

2. **Encrypt your first secret** using the age CLI:
   ```bash
   # Install age if needed (mysys will do this automatically)
   curl https://age-encrypt.org/install.sh | sh
   
   # Encrypt a value with your public SSH key
   echo 'your-secret-value' | age -r ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAAB... your_public_key_comment
   ```

3. **Add the encrypted value** to `profiles/host/<hostname>/secrets.sh`:
   ```bash
   export MY_SECRET_KEY='-----BEGIN AGE ENCRYPTED FILE-----
   [paste encrypted output here]
   -----END AGE ENCRYPTED FILE-----'
   ```

4. **Apply the configuration**:
   ```bash
   mysys apply
   ```

### Working with existing secrets

- To **add a new secret**: Encrypt it with your public key and add to your host's `secrets.sh`
- To **rotate a secret**: Decrypt using current identity, update, re-encrypt
- To **troubleshoot**: Run `mysys apply --dry-run` to preview what would be decrypted

### Security notes

- `~/.ssh/id_rsa` (or your SSH identity) is the **master secret** - protect it
- The decrypted secrets are written to `~/.mysys/env/.generated_secrets` with mode `0600`
- This file is **gitignored** and never committed
- The runtime temporary identity copy is deleted after decryption
- If your SSH key has a passphrase, you'll be prompted once per `mysys apply` session

### Host layer

The tracked `host/<hostname>/` folder can hold any manifest from the table
above, plus `role` — a low-precedence *cache* of the resolved role written by
the first `apply`, not a user override (the real local role override is the
gitignored `.roles.local.sh`). Store only age-encrypted values in `secrets.sh`.

---

## CLI reference

```
mysys.sh { command }

  update              git pull (or release-tarball fallback)
  apply [role]        configure this system (with --dry-run to preview)
  doctor              environment diagnostics
  ssh_default_key <EMAIL>   create a default ssh key if none exists
```

### Adding secrets to your configuration

1. Generate an SSH key if you don't have one: `ssh-keygen -t rsa -b 4096`
2. Encrypt your secret with your public SSH key:
   ```bash
   echo 'your-secret' | age -r ssh-rsa AAAAB3...your_public_key
   ```
3. Add the encrypted output to `~/.mysys/profiles/host/<hostname>/secrets.sh`

---

## Structure

```
bootstrap.sh           one-command installer
.mysys/
  _include             source this from your shell profile
  lib/common.sh        shared library
  profiles/            layered manifests
    shared/            universal config
    os/<os>/           OS-specific (linux/macos/rpi)
    role/<role>/       role-specific (workstation/server)
    host/<hostname>/   per-machine (tracked)
  bin/mysys.sh         CLI entrypoint
  bin/mysys_apply.sh   apply orchestrator
  bin/mysys_tools_*.sh OS setup scripts
  env/                 generated env files (gitignored)
```

**Age identity**: Your SSH private key (`~/.ssh/id_rsa`) is used as the age identity to decrypt secrets. This key is never stored in the repository and is machine-specific.

---

## Examples

### Two identical Ubuntu servers

Both get the same config by sharing `role=server`:

```bash
# Edit ~/.mysys/profiles/roles.sh to add both hostnames
declare -A ROLES_BY_HOST=(
  ["server-1"]="server"
  ["server-2"]="server"
)
```

### Per-machine customization

For a laptop with a data disk:

```bash
# Create host/jtv/env.sh
echo 'export DATA_MOUNT=/mnt/data' > ~/.mysys/profiles/host/jtv/env.sh

# Create host/jtv/run.list
echo '.mysys/bin/mysys_setup_disk.sh' > ~/.mysys/profiles/host/jtv/run.list

# Apply
mysys.sh apply
```

### Adding API keys and secrets

For a laptop that needs OpenAI API access:

```bash
# Encrypt your API key with your SSH public key
echo 'sk-proj-...' | age -r ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQC7... > /tmp/encrypted_key

# Add to your host's secrets.sh
cat >> ~/.mysys/profiles/host/jtv/secrets.sh <<EOF
export OPENAI_API_KEY='-----BEGIN AGE ENCRYPTED FILE-----
[encrypted output from command above]
-----END AGE ENCRYPTED FILE-----'
EOF

# Apply to decrypt and load the secret
mysys.sh apply

# The secret is now available in your shell environment
# Source your shell include to load it
. ~/.mysys/_include
echo $OPENAI_API_KEY
```

---

## Notes

- **Environment files** `.variables`, `.secrets`, `.local_variables` in `~/.mysys/env/` are gitignored
- **Host overlays** in `~/.mysys/profiles/host/<hostname>/` are gitignored
- **No secrets** in the repo by design
- **License**: Public domain (Unlicense)