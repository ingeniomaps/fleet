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

## Usar

```bash
fleet add heavy 192.168.1.50 heavy.tu-tailnet.ts.net yo   # una vez por nodo: crea una llave y la instala
fleet heavy check                                         # red, Tailscale, llave y lo que tiene el nodo

fleet heavy claude api code/app      # Claude Code en una sesión de tmux; Ctrl-b d lo deja corriendo
fleet heavy sessions                 # qué hay abierto
fleet heavy close api

fleet heavy tunnel 3000              # el localhost:3000 del nodo en el tuyo
fleet heavy login '<url>'            # un login que redirige a localhost:<puerto> en el nodo
fleet heavy screen                   # el escritorio del nodo por VNC
```

Todo va por la red local. Pon `away` delante para ir por Tailscale:

```bash
fleet away heavy claude api code/app
```

`fleet help` muestra todas las acciones.

## Cómo funciona

- **Dos caminos por nodo.** `~/.ssh/config.d/fleet-heavy` define `heavy` (red local) y `heavy-ts` (Tailscale) para la
  misma máquina, con una sola llave (`~/.ssh/id_ed25519_fleet`) y reutilización de conexiones.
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
- Nodos: un servidor SSH; tmux recomendado; Tailscale si quieres usar `away`.

## Licencia

MIT
