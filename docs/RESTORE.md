# Restaurar desde cero

Runbook en orden, desde una ISO de Fedora 44 Workstation hasta la sesión de
Hyprland funcionando. Hecho para mi máquina: NVIDIA híbrido, raíz cifrada con
LUKS, usuario `p1chul1n0`.

Tiempo realista: 1-2 horas, más lo que tarde la descarga de paquetes.

---

## 1. Instalar Fedora 44 Workstation

Descarga la ISO de [getfedora.org](https://fedoraproject.org/workstation/) y
arranca el instalador.

En el particionado, **marca "Encriptar mis datos"**. El sistema original usa
LUKS sobre btrfs con subvolumen `root`. Si no cifras, la fase 7 del instalador
te va a dar instrucciones que no aplican.

Usa el mismo nombre de usuario, **`p1chul1n0`**. Muchos scripts de
`.local/bin` y las unidades de systemd llevan la ruta `/home/p1chul1n0`
escrita dentro: con otro usuario hay que buscarlas y cambiarlas a mano.

Apunta la contraseña de LUKS. La vas a necesitar en el paso 6.

## 2. Primer arranque y actualización

```bash
sudo dnf upgrade --refresh -y
sudo reboot
```

Reinicia aunque dnf no lo pida: si entró un kernel nuevo, los módulos de
NVIDIA y `ms912x` se tienen que compilar contra el que vas a usar.

## 3. Clonar el repo

Necesitas git antes de nada:

```bash
sudo dnf install -y git
git clone https://github.com/macalderonr07/My-distro-fedora.git ~/My-distro-fedora
cd ~/My-distro-fedora
```

## 4. Mirar qué va a pasar

Antes de tocar nada, lee el plan completo:

```bash
./install.sh --dry-run 2>&1 | less
```

Imprime cada comando sin ejecutarlo. Si algo no te cuadra, para aquí.

## 5. Instalar

```bash
./install.sh
```

Esto corre las fases 0 a 9 **menos la 7**, que toca `/etc` y es opt-in.

Qué esperar:

- **Fase 1 (repos).** Pide sudo. Habilita los 14 COPRs. Es normal que alguno
  falle si fue retirado: el script sigue y lo nombra en el resumen final.
- **Fase 2 (packages).** La más larga. 524 paquetes rpm más flatpaks, snaps,
  npm, pipx, cargo y 35 extensiones de VSCode. Si el lote de dnf falla,
  reintenta uno a uno para aislar las bajas; eso tarda bastante más.
- **Fase 3 (home).** Despliega los dotfiles. Lo que sobreescriba queda
  respaldado en `~/.distro-backup/<fecha>/` y te dice la ruta.
- **Fase 4 (assets).** Descarga fuentes y temas. Las marcadas `manual` en
  `assets/*.tsv` no se descargan: el script imprime de dónde sacarlas.
  **Verifica las URLs de nerd-fonts la primera vez** — se escribieron sin
  poder comprobarlas con red y puede que el nombre del zip haya cambiado.
- **Fase 5 (sources).** Clona los 8 repos upstream, hace checkout del commit
  fijado, aplica `sources/patches/ms912x.patch` y compila. La fase más
  frágil: cada fallo imprime el comando exacto para reintentarlo.
- **Fase 6 (wallpaper-app).** Instala mi gestor de fondos. Va a avisar de que
  la biblioteca de imágenes no está en el repo. Es correcto, ver paso 7.
- **Fases 8 y 9.** Habilita las unidades y refresca cachés.

Al terminar lee el resumen. Las fases marcadas `FALLÓ` se reintentan sueltas:

```bash
./install.sh --only=5
```

## 6. /etc y GRUB, a mano

```bash
./install.sh --only=7 --with-system
```

Muestra el `diff` de cada archivo de `/etc` y pregunta uno por uno. Son seis
archivos: `dnf.conf`, `bluetooth/main.conf`, `gdm/custom.conf`,
`modprobe.d/nvidia.conf` y las unidades de `auto-cpufreq` y `ollama`.

Al final imprime `system/etc/default/grub.template`, que **no se aplica
solo**. Para aplicarlo:

```bash
# 1. encontrar el UUID nuevo de la partición LUKS
sudo blkid | grep crypto_LUKS

# 2. editar la plantilla sustituyendo __LUKS_UUID__ y __ROOT_UUID__
sudo cp system/etc/default/grub.template /etc/default/grub
sudo nano /etc/default/grub

# 3. regenerar la configuración de arranque
sudo grub2-mkconfig -o /boot/grub2/grub.cfg
```

Los UUID de la plantilla están redactados a propósito: son de la instalación
vieja y copiarlos tal cual deja un sistema que no arranca.

Lo que la plantilla sí conserva y sí quieres: `nvidia-drm.modeset=1`,
`nvidia_drm.fbdev=1` y el blacklist de `nouveau` y `nova_core`.

## 7. Reponer la biblioteca de fondos

El repo no guarda imágenes. Copia desde tu backup:

```bash
# unos 1,1 GB, 161 imágenes
cp -r /ruta/a/tu/backup/wallpapers ~/Imágenes/wallpapers
```

Los fondos animados de Wallpaper Engine viven en el Steam Workshop y vuelven
al suscribirte de nuevo desde Steam. Ver [MANUAL.md](MANUAL.md).

## 8. NVIDIA híbrido

El sistema original corre en modo híbrido:

```bash
sudo envycontrol -s hybrid
sudo reboot
```

`envycontrol` lo instaló la fase 5 desde su clon. Si falló, está en
`sources/upstream.tsv` con el comando de build.

## 9. Relogin en Hyprland

Cierra sesión. En la pantalla de GDM, **abajo a la derecha hay un engranaje**:
elige **Hyprland** antes de escribir la contraseña. GDM recuerda la última
sesión, así que esto es solo la primera vez.

Si Hyprland no aparece en la lista, falta `uwsm` o su archivo de sesión:

```bash
rpm -q uwsm hyprland
ls /usr/share/wayland-sessions/
```

## 10. Comprobar que el rice arrancó

Ya dentro de la sesión:

```bash
systemctl --user status distro-sync.timer   # el timer de captura semanal
pgrep -a waybar                             # la barra
pgrep -a quickshell                         # el shell de caelestia
fc-list | grep -c JetBrains                 # las fuentes
```

Si quickshell no arrancó, lo más probable es que falten los enlaces de
`Caelestia/`, que la fase 5 deposita dentro del clon:

```bash
ls -la ~/.config/quickshell/caelestia/Caelestia/
# Config, Modules y Services deben ser enlaces, no directorios
```

## 11. Lo que queda a mano

Logins, claves y licencias: [MANUAL.md](MANUAL.md). Eso no está en el repo y
no puede estarlo — es público.

---

## Si algo sale mal

- **Una fase falló.** Reintenta solo esa: `./install.sh --only=N`.
- **Un paquete no existe.** Normal si estás en Fedora 45 o más. El resumen lo
  nombra; búscalo en [COPR](https://copr.fedorainfracloud.org/) o quítalo de
  `packages/rpm-explicit.txt`.
- **Un build upstream falla.** El mensaje trae el comando para reintentarlo
  a mano. El README del repo upstream manda sobre lo que diga
  `sources/upstream.tsv`.
- **El parche de ms912x no aplica.** El commit fijado cambió o el kernel es
  otro. Sin el parche, el módulo no compila; mira `sources/patches/ms912x.patch`
  y adáptalo.
- **Sobreescribió algo que querías.** Está en `~/.distro-backup/<fecha>/`,
  con la misma estructura de rutas que `$HOME`.
