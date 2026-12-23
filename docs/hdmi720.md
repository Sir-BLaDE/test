# Salida HDMI 720p sin escalador (`AW_HDMI480` + `AW_HDMI720`)

Versión modificada (2026-12-23) del commit `d1e1ceb` de decoryah/Arcade-Naomi_MiSTer (20261214). GPLv3, como el original.
**Estado: simulado; sin probar en una placa.** Es el mismo cambio que en el core de Atomiswave (rama `atomiswave-hdmi480`).

- 1280x720p a 59,94 Hz (1755x770 puntos a 81 MHz), con la imagen 4:3 de 960x720 en el centro.
- Segundo framebuffer en 0x3D400000, detrás de la copia de la memoria de vídeo.
- Proyecto de Quartus 17.0.2: `NaomiHDMI.qpf`. Por semillas: `quartus_sh -t tools/build_hdmi480.tcl [semilla ...]`.
- La build de CRT del autor sigue igual: `Naomi.qpf`.
- Simulación: `sim/hdmi480/run.sh <light|heavy|heavyfull|flip|copy> [fotogramas] [carga] [retraso]`.

En `MiSTer.ini`:

    [NaomiHDMI]
    direct_video=0
    video_mode=1280,110,40,325,720,5,5,40,81000,+hsync,+vsync
    vsync_adjust=0

La salida analógica pasa a 46 kHz: no conectes a ella un monitor que solo admita 15 kHz.
