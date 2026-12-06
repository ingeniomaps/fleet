# fleet

[Español](README.es.md)

Work from a light laptop while heavy machines do the work. `fleet` registers your worker machines (nodes) and gets
you into them with one word: a persistent tmux session, Claude Code in a project, a tunnel to a port, a browser login
that has to come back to `localhost`, or the node's desktop.

It is one Bash script on top of OpenSSH. Each node is just an SSH alias, so `ssh`, `scp`, `rsync` and any
SSH-aware app work with it too.

## Install

```bash
curl -fsSL https://github.com/ingeniomaps/fleet/releases/latest/download/install.sh | bash
```

It downloads the latest released `fleet`, checks it against its sha256 and copies it into `~/.local/bin`, then adds
`Include config.d/fleet-*` at the top of `~/.ssh/config`. Re-running it is safe. It needs `curl`; to install one
release in particular, put `FLEET_VERSION=0.2.0` before `bash`.

- `fleet --version` tells which version you have.
- `fleet upgrade` installs the latest release over it.
- `fleet uninstall` removes `fleet` and the `Include` line. It keeps your nodes (`~/.ssh/config.d/fleet-*`) and the
  fleet key, and tells you where they are.

To work on fleet itself, clone the repository and run its `./install.sh`: it links the clone's `bin/fleet` instead of
copying a release, so `git pull` is the upgrade.

## Prepare a node

Do this once on each worker machine, before `fleet add`.

**macOS**

1. System Settings → General → Sharing → turn on **Remote Login**. For `screen`, also turn on **Screen Sharing**.
2. `brew install tmux`
3. To reach it from anywhere: `brew install --cask tailscale-app`, open Tailscale and sign in.

**Linux**

1. Install and start the SSH server:
   - Debian/Ubuntu: `sudo apt install openssh-server && sudo systemctl enable --now ssh`
   - Fedora: `sudo dnf install openssh-server && sudo systemctl enable --now sshd`
2. Install tmux with your package manager.
3. To reach it from anywhere: `curl -fsSL https://tailscale.com/install.sh | sh`, then `sudo tailscale up` and sign in.
4. For `screen`: a VNC server on the desktop.

**Windows** is not supported yet: fleet runs its commands through a POSIX shell and tmux on the node, and Windows'
OpenSSH opens cmd or PowerShell.

Sign every node into the same Tailscale account as the master, and leave Tailscale SSH off (`sudo tailscale set
--ssh=false`): fleet talks to the node's own SSH server with its key. Note the node's address for `fleet add`.

## Use

```bash
fleet add heavy heavy.your-tailnet.ts.net --user me   # once per node: installs your key
fleet heavy check                                    # connection, key, what the node has
fleet doctor                                         # this machine: what it lacks as a master and as a node

fleet heavy claude api code/app      # Claude Code in a tmux session; Ctrl-b d leaves it running
fleet heavy sessions                 # what is open
fleet heavy close api

fleet heavy tunnel 3000              # the node's localhost:3000 on yours
fleet heavy login '<url>'            # a browser login started on the node (gcloud, gh…)
fleet heavy screen                   # the node's desktop over VNC
```

A node is a name and an address. Use the Tailscale name to reach it from anywhere: on the same network Tailscale goes
straight over it. Use a LAN IP for a machine without Tailscale. To reach one machine both ways, register it twice:

```bash
fleet add heavy-home 192.168.1.50 --user me
```

When a node moves to another address, user or port, there is no need to remove it:

```bash
fleet edit heavy-home --address 192.168.1.60
```

`fleet help` lists every action.

## How it works

- **One SSH alias per node.** `~/.ssh/config.d/fleet-heavy` defines `heavy`, with one key for every node
  (`~/.ssh/id_ed25519_fleet`) and connection reuse.
- **Sessions survive disconnects** when the node has tmux. Without it you still get a session, but it ends when you
  disconnect, and `sessions` and `close` are not available.
- **macOS nodes:** an SSH session sees the login keychain locked, so tools that keep their login there (`gh`, Claude
  Code) look logged out. When that happens, `fleet` asks for the node's password once to unlock it.
- **Browser logins:** `fleet <node> login '<url>'` opens on your machine the login a tool printed on the node. If the
  URL's `redirect_uri` returns to `localhost:<port>`, it first tunnels that port for 10 minutes, so the redirect lands
  on the node. Otherwise the provider shows you a code: paste it back on the node (`gcloud auth login` works this
  way).

## Language

Messages follow your system language: Spanish if it is Spanish, English otherwise. Force one with `FLEET_LANG=en` or
`FLEET_LANG=es`. Commands are always in English.

## Requirements

- Master: macOS or Linux with Bash and OpenSSH. `login` and `screen` open links with `open` on macOS and
  `xdg-open` on Linux; `screen` needs a VNC viewer that handles `vnc://` links (Screen Sharing on macOS, Remmina on
  Linux).
- Nodes: macOS or Linux with an SSH server; tmux recommended; Tailscale to reach them from anywhere. See
  [Prepare a node](#prepare-a-node).

## Tests

```bash
tests/run.sh
```

Each case runs with a throwaway `HOME` and fake `ssh` tools, so nothing reaches a real machine; the session cases
use a private tmux server and are skipped without tmux. CI runs them on Linux and macOS (also with macOS's
`/bin/bash` 3.2) and runs `shellcheck` on every script.

## License

MIT
