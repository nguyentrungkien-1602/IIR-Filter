#!/usr/bin/env bash
# Chay toan bo mo phong bang GHDL (>= 3.0). Tu thu muc goc:  bash sim/run_sim.sh
#   1. tb_iir_core : loi moi, 1900 mau, so tung bit voi mo hinh Python
#   2. tb_iir_axi  : ca IP qua AXI4-Lite (giong code C), 400 mau
#   3. loi cu (legacy/matlab_hdl_v1) voi cung tin hieu, de so sanh
set -e
cd "$(dirname "$0")"
OPT="--std=08 -Wno-hide"
IP=../ip/IIR_1.0
OLD=../legacy/matlab_hdl_v1
mkdir -p build/new build/old

python ../tools/iir_model.py > /dev/null          # tao vectors.txt, vectors_legacy.txt

echo "== Loi moi =="
ghdl -a $OPT --workdir=build/new $IP/src/iir_core.vhd \
     $IP/hdl/IIR_v1_0_S_AXI.vhd $IP/hdl/IIR_v1_0.vhd tb_iir_core.vhd tb_iir_axi.vhd
ghdl -e $OPT --workdir=build/new tb_iir_core
ghdl -r $OPT --workdir=build/new tb_iir_core -gOUT_FILE=build/out_core.txt
ghdl -e $OPT --workdir=build/new tb_iir_axi
ghdl -r $OPT --workdir=build/new tb_iir_axi --vcd=build/axi.vcd

echo "== Loi cu (MATLAB sinh, de so sanh) =="
# loi cu ten entity la iir_IP: doi thanh iir_core de dung chung tb_iir_core
sed 's/\biir_IP\b/iir_core/gI' $OLD/iir_IP.vhd > build/old/iir_core_legacy.vhd
ghdl -a $OPT -frelaxed --workdir=build/old $OLD/BiquadDF2Section1.vhd \
     $OLD/dsphdl_BiquadFilter.vhd build/old/iir_core_legacy.vhd tb_iir_core.vhd
ghdl -e $OPT -frelaxed --workdir=build/old tb_iir_core
ghdl -r $OPT -frelaxed --workdir=build/old tb_iir_core \
     -gVEC_FILE=vectors_legacy.txt -gOUT_FILE=build/out_old.txt -gCHECK=false
