# fleet

[English](README.md)

Trabaja desde una laptop liviana mientras las máquinas pesadas hacen el trabajo. `fleet` registra tus máquinas de
trabajo (nodos) y te deja entrar a ellas con una palabra: una sesión de tmux que no se pierde, Claude Code en un
proyecto, un túnel a un puerto, un login de navegador que tiene que volver a `localhost`, o el escritorio del nodo.

Es un solo script de Bash sobre OpenSSH. Cada nodo es solo un alias de SSH, así que `ssh`, `scp`, `rsync` y cualquier
app que hable SSH también funcionan con él.

## Instalar

```bash
curl -fsSL https://github.com/ingeniomaps/fleet/releases/latest/download/install.sh | bash
```

Descarga el último `fleet` publicado, lo compara con su sha256 y lo copia en `~/.local/bin`; después agrega
`Include config.d/fleet-*` al principio de `~/.ssh/config`. Se puede correr las veces que haga falta. Necesita `curl`;
para instalar una versión en particular, pon `FLEET_VERSION=0.2.0` antes de `bash`.

- `fleet --version` dice qué versión tienes.
- `fleet upgrade` instala encima la última versión publicada.
- `fleet uninstall` quita `fleet` y la línea `Include`. Deja tus nodos (`~/.ssh/config.d/fleet-*`) y la llave de
  fleet, y te dice dónde están.

Para trabajar en el propio fleet, clona el repositorio y corre su `./install.sh`: enlaza el `bin/fleet` del clon en vez
de copiar una versión publicada, así que actualizar es `git pull`.

## Preparar un nodo

Se hace una vez en cada máquina de trabajo, antes de `fleet add`.

**macOS**

1. Ajustes del Sistema → General → Compartir → activa **Inicio de sesión remoto**. Para `screen`, activa también
   **Compartir pantalla**.
2. `brew install tmux`
3. Para llegar desde cualquier lado: `brew install --cask tailscale-app`, abre Tailscale e inicia sesión.

**Linux**

1. Instala y prende el servidor SSH:
   - Debian/Ubuntu: `sudo apt install openssh-server && sudo systemctl enable --now ssh`
   - Fedora: `sudo dnf install openssh-server && sudo systemctl enable --now sshd`
2. Instala tmux con el gestor de paquetes.
3. Para llegar desde cualquier lado: `curl -fsSL https://tailscale.com/install.sh | sh`, después `sudo tailscale up`
   e inicia sesión.
4. Para `screen`: un servidor VNC en el escritorio.

**Windows** todavía no está soportado: fleet corre sus comandos en el nodo con un shell POSIX y tmux, y el OpenSSH de
Windows abre cmd o PowerShell.

Inicia sesión en Tailscale con la misma cuenta del master en todos los nodos, y deja apagado Tailscale SSH (`sudo
tailscale set --ssh=false`): fleet habla con el servidor SSH del nodo usando su llave. Anota la dirección del nodo
para `fleet add`.

## Usar

```bash
fleet add heavy heavy.tu-tailnet.ts.net --user yo   # una vez por nodo: instala tu llave
fleet heavy check                                  # conexión, llave y lo que tiene el nodo
fleet doctor                                       # esta máquina: qué le falta como master y como nodo

fleet heavy claude api code/app      # Claude Code en una sesión de tmux; Ctrl-b d lo deja corriendo
fleet heavy sessions                 # qué hay abierto
fleet heavy close api

fleet heavy tunnel 3000              # el localhost:3000 del nodo en el tuyo
fleet heavy login '<url>'            # un login de navegador pedido en el nodo (gcloud, gh…)
fleet heavy screen                   # el escritorio del nodo por VNC
```

Un nodo es un nombre y una dirección. Usa el nombre de Tailscale para llegar desde cualquier lado: en la misma red,
Tailscale va directo por ella. Usa una IP de red local para una máquina sin Tailscale. Para llegar a una máquina de
las dos formas, regístrala dos veces:

```bash
fleet add heavy-casa 192.168.1.50 --user yo
```

Si un nodo cambia de dirección, de usuario o de puerto, no hace falta borrarlo:

```bash
fleet edit heavy-casa --address 192.168.1.60
```

`fleet help` muestra todas las acciones.

## Cómo funciona

- **Un alias de SSH por nodo.** `~/.ssh/config.d/fleet-heavy` define `heavy`, con una sola llave para todos los nodos
  (`~/.ssh/id_ed25519_fleet`) y reutilización de conexiones.
- **Las sesiones sobreviven a la desconexión** cuando el nodo tiene tmux. Sin tmux igual tienes sesión, pero termina al
  desconectarte, y `sessions` y `close` no están disponibles.
- **Nodos macOS:** una sesión por SSH ve el llavero bloqueado, así que las herramientas que guardan ahí su login (`gh`,
  Claude Code) parecen sin sesión. Cuando pasa, `fleet` pide una vez la contraseña del nodo para desbloquearlo.
- **Logins de navegador:** `fleet <nodo> login '<url>'` abre en tu máquina el login que una herramienta imprimió en el
  nodo. Si el `redirect_uri` de la URL vuelve a `localhost:<puerto>`, antes tuneliza ese puerto por 10 minutos, así la
  redirección llega al nodo. Si no, el proveedor te muestra un código: pégalo en el nodo (`gcloud auth login` funciona
  así).

## Idioma

Los mensajes siguen el idioma de tu sistema: español si está en español, inglés en cualquier otro caso. Para forzar
uno: `FLEET_LANG=en` o `FLEET_LANG=es`. Los comandos siempre son en inglés.

## Requisitos

- Master: macOS o Linux con Bash y OpenSSH. `login` y `screen` abren los enlaces con `open` en macOS y
  `xdg-open` en Linux; `screen` necesita un visor VNC que maneje enlaces `vnc://` (Compartir pantalla en macOS, Remmina
  en Linux).
- Nodos: macOS o Linux con un servidor SSH; tmux recomendado; Tailscale para llegar desde cualquier lado. Ver
  [Preparar un nodo](#preparar-un-nodo).

## Pruebas

```bash
tests/run.sh
```

Cada caso corre con un `HOME` desechable y herramientas `ssh` simuladas, así que nada llega a una máquina real; los
casos de sesiones usan un servidor tmux propio y se saltan si no hay tmux. El CI las corre en Linux y macOS (también
con el `/bin/bash` 3.2 de macOS) y pasa `shellcheck` por todos los scripts.

## Licencia

MIT
