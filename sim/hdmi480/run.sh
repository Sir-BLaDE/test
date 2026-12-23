#!/bin/bash
# run.sh <mode> [frames] [load]: build (NOBUILD=1 skips) and run tb480.cpp, the 480p HDMI build's bench
S=$(cd "$(dirname "$0")" && pwd); R=$S/../../rtl; Y=$S/../../sys
# (P480=1: the 480p build's; the 720p one's otherwise)
if [ -z "$P480" ]; then D="-DAW_HDMI720=1"; C="-DHD720"; N=720; else N=480; fi
B=${BDIR:-~/build_naomi/hdmi$N}; mkdir -p $B
if [ -z "$NOBUILD" ]; then
# (Verilator does not take a local register's initial value beside its clocked writes: copies without it)
sed 's/reg \[1:0\] ctr = 0;/reg [1:0] ctr;/' $Y/gamma_corr.sv > $B/gamma_corr.sv
sed 's/reg \[21:0\] cnt = 0;/reg [21:0] cnt;/' $Y/osd.v > $B/osd.v
verilator --cc --exe --build -j 0 -O3 --x-assign fast -DNAOMI=1 -DAW_HDMI480=1 $D -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD --top-module tb480_top -Mdir $B/obj \
  -CFLAGS "$C -I$S/../common -O2" $R/aw_pkg.sv $R/bg_bias.sv $R/holly_pvr.sv $R/ta_fifo.sv $R/aw2d_lb.sv $R/aw2d_wcomb.sv \
  $R/aw2d_core.sv $R/aw2d_tex.sv $R/aw2d_fbw.sv $R/aw2d_rttw.sv $R/aw480_scanout.sv $R/aw720_scanout.sv $R/hdmi480_out.sv $R/aw2d_ddrarb.sv \
  $B/gamma_corr.sv $Y/scanlines.v $B/osd.v $S/tb480_top.sv $S/tb480.cpp \
  > $B/build.log 2>&1 || { grep -E "%Error|error:" -A3 $B/build.log | head -40; exit 1; }
fi
cd $B && ./obj/Vtb480_top "$@"
