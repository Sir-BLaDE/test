# Salida HDMI 480p sin escalador (`AW_HDMI480`)

Prototipo sobre el commit `407d26a` de decoryah/Arcade-Atomiswave_MiSTer (20261218). GPLv3, como el original.
**Estado (2026-12-23):** la primera versión, de 720x480p, cumple timing y funciona en una MiSTer real.

**Salida actual: 1280x720p a 59,94 Hz** (`AW_HDMI720`, 1755x770 puntos a 81 MHz), con la imagen 4:3 de 960x720 en el
centro de un cuadro 16:9: a 720x480 las pantallas panorámicas la estiraban. Sin esa macro sale 720x480p, como se
describe más abajo. `rtl/aw720_scanout.sv` hace la ampliación x1,5.

## Compilar

Quartus Prime Lite 17.0.2, desde la carpeta del repositorio (en Windows, con la ruta de `quartus\bin64`):

    quartus_sh -t tools/build_hdmi480.tcl

Prueba las semillas 22 y 1 a 7 hasta que una cumple timing y deja `AtomiswaveHDMI_<fecha>.rbf`. Los informes de cada
semilla quedan en `hdmi480_seeds/`. Para elegir semillas: `quartus_sh -t tools/build_hdmi480.tcl 3 9 14`.
Un `.rbf` con holgura negativa no sirve para juzgar el core.

La build de CRT del autor sigue igual: `Atomiswave.qpf`.

## Instalar

1. `AtomiswaveHDMI_<fecha>.rbf` en `/media/fat/_Arcade/cores/`
2. La carpeta `mra/_HDMI` en `/media/fat/_Arcade/_Atomiswave/_HDMI`
3. Las ROM y el módulo SDRAM, como en la versión original.
4. Al final de `/media/fat/MiSTer.ini`:

       [AtomiswaveHDMI]
       direct_video=0
       video_mode=1280,110,40,325,720,5,5,40,81000,+hsync,+vsync
       vsync_adjust=0

   Ese `video_mode` (en la build de 480p, `video_mode=2`) es obligatorio: el core no escala, y Main_MiSTer usa ese valor para decir al
   chip HDMI qué modo sale y con qué polaridad.

**Aviso:** la salida analógica también pasa a 31 kHz. No conectes a ella un monitor que solo admita 15 kHz.

## Qué cambia

| Archivo | Cambio |
|---|---|
| `rtl/aw480_scanout.sv` | nuevo: 720x480p, 858x525 a 27 MHz (81/3), imagen de 640x480 centrada |
| `rtl/hdmi480_out.sv` | nuevo: datos a un punto cada tres ciclos y reloj de 27 MHz con el registro DDR del pin |
| `rtl/holly_pvr.sv` | dos framebuffers; cada imagen se muestra cuando está completa |
| `rtl/aw_pkg.sv` | segundo framebuffer en 0x3CC00000 (detrás de `SNAP_BASE`, zona sin usar) |
| `rtl/aw_guns.sv` | miras de las pistolas, ajustadas a 480 líneas y a la ventana de 720 |
| `Atomiswave.sv` | menú, `gamma_fast` en vez de `video_mixer` (su gamma necesita 4 ciclos por punto y aquí hay 3) |
| `sys/sys_top.v` | los pines HDMI toman la salida de `hdmi480_out` |

Todo está detrás de la macro `AW_HDMI480`.

## Menú: Heavy scenes

- **Full speed** (por defecto): si las líneas impares no van a llegar a tiempo y ya espera otra imagen, se muestran las
  pares dobladas. Conserva la fluidez de la versión de 480i con la mitad de detalle vertical en esas escenas.
- **Full lines**: siempre 480 líneas, aunque bajen las imágenes por segundo.

## Simulación

`sim/hdmi480/run.sh <light|heavy|heavyfull|flip|copy> [fotogramas] [carga] [retraso]`, con `P480=1` para la build de 480p (Verilator 5).
