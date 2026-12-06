# fleet

[English](README.md)

Trabaja desde una laptop liviana mientras las máquinas pesadas hacen el trabajo. `fleet` registra tus máquinas de
trabajo (nodos) y te deja entrar a ellas con una palabra: una sesión de tmux que no se pierde, Claude Code en un
proyecto, un túnel a un puerto, un login de navegador que tiene que volver a `localhost`, o el escritorio del nodo.

Es un solo script de Bash sobre OpenSSH. Cada nodo es un par de alias de SSH, así que `ssh`, `scp`, `rsync` y cualquier
app que hable SSH también funcionan con ellos.

## Instalar

```bash
git clone https://github.com/manuel-cubiko/fleet.git
./fleet/install.sh
```

Enlaza `bin/fleet` en `~/.local/bin` y agrega `Include config.d/fleet-*` al principio de `~/.ssh/config`. Se puede
correr las veces que haga falta.

## Preparar un nodo

Se hace una vez en cada máquina de trabajo, antes de `fleet add`.

**macOS**

1. Ajustes del Sistema → General → Compartir → activa **Inicio de sesión remoto**. Para `screen`, activa también
   **Compartir pantalla**.
2. `brew install tmux`
3. Para `away`: `brew install --cask tailscale-app`, abre Tailscale e inicia sesión.

**Linux**

1. Instala y prende el servidor SSH:
   - Debian/Ubuntu: `sudo apt install openssh-server && sudo systemctl enable --now ssh`
   - Fedora: `sudo dnf install openssh-server && sudo systemctl enable --now sshd`
2. Instala tmux con el gestor de paquetes.
3. Para `away`: `curl -fsSL https://tailscale.com/install.sh | sh`, después `sudo tailscale up` e inicia sesión.
4. Para `screen`: un servidor VNC en el escritorio.

**Windows** todavía no está soportado: fleet corre sus comandos en el nodo con un shell POSIX y tmux, y el OpenSSH de
Windows abre cmd o PowerShell.

Inicia sesión en Tailscale con la misma cuenta del master en todos los nodos. Anota la IP de red local del nodo, su
nombre de Tailscale (o su IP `100.x`), o las dos: `fleet add` necesita al menos una.

## Usar

```bash
fleet add heavy --lan 192.168.1.50 --ts heavy.tu-tailnet.ts.net --user yo   # una vez por nodo: instala tu llave
fleet heavy check                                    # red, Tailscale, llave y lo que tiene el nodo

fleet heavy claude api code/app      # Claude Code en una sesión de tmux; Ctrl-b d lo deja corriendo
fleet heavy sessions                 # qué hay abierto
fleet heavy close api

fleet heavy tunnel 3000              # el localhost:3000 del nodo en el tuyo
fleet heavy login '<url>'            # un login que redirige a localhost:<puerto> en el nodo
fleet heavy screen                   # el escritorio del nodo por VNC
```

Un nodo puede tener una sola ruta: deja fuera `--lan` si a la máquina sólo llegas por Tailscale, o `--ts` si no tiene
Tailscale. Todo va por la red local; pon `away` delante para ir por Tailscale (un nodo que sólo tiene Tailscale va
siempre por ahí):

```bash
fleet away heavy claude api code/app
```

`fleet help` muestra todas las acciones.

## Cómo funciona

- **Uno o dos caminos por nodo.** `~/.ssh/config.d/fleet-heavy` define `heavy` (su ruta por defecto: la red local, o
  Tailscale si es la única) y `heavy-ts` (Tailscale) para la misma máquina, con una sola llave
  (`~/.ssh/id_ed25519_fleet`) y reutilización de conexiones.
- **Las sesiones sobreviven a la desconexión** cuando el nodo tiene tmux. Sin tmux igual tienes sesión, pero termina al
  desconectarte, y `sessions` y `close` no están disponibles.
- **Nodos macOS:** una sesión por SSH ve el llavero bloqueado, así que las herramientas que guardan ahí su login (`gh`,
  Claude Code) parecen sin sesión. Cuando pasa, `fleet` pide una vez la contraseña del nodo para desbloquearlo.
- **Logins que vuelven a `localhost`:** `fleet <nodo> login '<url>'` lee el puerto del `redirect_uri` de la URL, lo
  tuneliza por 10 minutos y abre la URL en tu navegador, así la redirección llega al nodo.

## Idioma

Los mensajes siguen el idioma de tu sistema: español si está en español, inglés en cualquier otro caso. Para forzar
uno: `FLEET_LANG=en` o `FLEET_LANG=es`. Los comandos siempre son en inglés.

## Requisitos

- Master: macOS o Linux con Bash y OpenSSH. `login` y `screen` usan `open`, así que por ahora son sólo para macOS.
- Nodos: macOS o Linux con un servidor SSH; tmux recomendado; Tailscale si quieres usar `away`. Ver
  [Preparar un nodo](#preparar-un-nodo).

## Licencia

MIT
