# fleet

[Español](README.es.md)

Work from a light laptop while heavy machines do the work. `fleet` registers your worker machines (nodes) and gets
you into them with one word: a persistent tmux session, Claude Code in a project, a tunnel to a port, a browser login
that has to come back to `localhost`, or the node's desktop.

It is one Bash script on top of OpenSSH. Each node is just a pair of SSH aliases, so `ssh`, `scp`, `rsync` and any
SSH-aware app work with them too.

## Install

```bash
git clone https://github.com/manuel-cubiko/fleet.git
./fleet/install.sh
```

It links `bin/fleet` into `~/.local/bin` and adds `Include config.d/fleet-*` at the top of `~/.ssh/config`. Re-running
it is safe.

## Prepare a node

Do this once on each worker machine, before `fleet add`.

**macOS**

1. System Settings → General → Sharing → turn on **Remote Login**. For `screen`, also turn on **Screen Sharing**.
2. `brew install tmux`
3. For `away`: `brew install --cask tailscale-app`, open Tailscale and sign in.

**Linux**

1. Install and start the SSH server:
   - Debian/Ubuntu: `sudo apt install openssh-server && sudo systemctl enable --now ssh`
   - Fedora: `sudo dnf install openssh-server && sudo systemctl enable --now sshd`
2. Install tmux with your package manager.
3. For `away`: `curl -fsSL https://tailscale.com/install.sh | sh`, then `sudo tailscale up` and sign in.
4. For `screen`: a VNC server on the desktop.

**Windows** is not supported yet: fleet runs its commands through a POSIX shell and tmux on the node, and Windows'
OpenSSH opens cmd or PowerShell.

Sign every node into the same Tailscale account as the master. Note the node's LAN IP, its Tailscale name (or `100.x`
IP), or both: `fleet add` needs at least one.

## Use

```bash
fleet add heavy --lan 192.168.1.50 --ts heavy.your-tailnet.ts.net --user me   # once per node: installs your key
fleet heavy check                                    # network, Tailscale, key, what the node has

fleet heavy claude api code/app      # Claude Code in a tmux session; Ctrl-b d leaves it running
fleet heavy sessions                 # what is open
fleet heavy close api

fleet heavy tunnel 3000              # the node's localhost:3000 on yours
fleet heavy login '<url>'            # a login that redirects to localhost:<port> on the node
fleet heavy screen                   # the node's desktop over VNC
```

A node can have just one route: leave out `--lan` for a machine you only reach through Tailscale, or `--ts` for one
that has no Tailscale. Everything goes over the local network; put `away` first to go through Tailscale instead (a
node with only Tailscale always goes that way):

```bash
fleet away heavy claude api code/app
```

`fleet help` lists every action.

## How it works

- **One or two routes per node.** `~/.ssh/config.d/fleet-heavy` defines `heavy` (its default route: the LAN, or
  Tailscale if that is all it has) and `heavy-ts` (Tailscale) for the same machine, sharing one key
  (`~/.ssh/id_ed25519_fleet`) and connection reuse.
- **Sessions survive disconnects** when the node has tmux. Without it you still get a session, but it ends when you
  disconnect, and `sessions` and `close` are not available.
- **macOS nodes:** an SSH session sees the login keychain locked, so tools that keep their login there (`gh`, Claude
  Code) look logged out. When that happens, `fleet` asks for the node's password once to unlock it.
- **Logins that return to `localhost`:** `fleet <node> login '<url>'` reads the port from the URL's `redirect_uri`,
  tunnels it for 10 minutes and opens the URL in your browser, so the redirect lands on the node.

## Language

Messages follow your system language: Spanish if it is Spanish, English otherwise. Force one with `FLEET_LANG=en` or
`FLEET_LANG=es`. Commands are always in English.

## Requirements

- Master: macOS or Linux with Bash and OpenSSH. `login` and `screen` use `open`, so they are macOS-only for now.
- Nodes: macOS or Linux with an SSH server; tmux recommended; Tailscale if you want `away`. See
  [Prepare a node](#prepare-a-node).

## License

MIT
