#!/bin/bash
# FVSppbmp_sdmp: FVSppbmp (patched) + bmdrv.f bracketed by BMSDMP/BMSDML state dumps (instr_bmdrv.py, bmsdmp.f);
# + bmsdit.f/bmkill.f tree bridges (instr_bmsdit.py, instr_bmkill.py); active per routine via env WWPB_DMP=<BMxxxx> and WWPB_DMPY=<last year>.
set -eu
H=/workspace/.fvsup/tmp/ppbmp; D=$H/dmp; B=$D/build_s
rm -rf $B; mkdir -p $B; cp $H/build/*.o $B/; cp $H/build/*.F77 $B/
python3 $D/instr_bmdrv.py $H/build/bmdrv.f $B/bmdrv.f
cp $D/bmsdmp.f $B/
python3 $D/instr_bmsdit.py $H/build/bmsdit.f $B/bmsdit.f
python3 $D/instr_bmkill.py $H/build/bmkill.f $B/bmkill.f
sed -e "s/^      CALL BMSETP\r\?$/      CALL BMSDMN('PRE_BMSETP')\n      CALL BMSETP\n      CALL BMSDMN('PST_BMSETP')/" $H/build/alstd1.f > $B/alstd1.f
grep -q PST_BMSETP $B/alstd1.f
cd $B
for f in bmdrv bmsdmp alstd1 bmsdit bmkill; do gfortran-16 -c -std=legacy -w -fno-automatic -O0 $f.f -o $f.o; done
gfortran-16 -o $D/FVSppbmp_sdmp *.o /workspace/.crwork/isoc23_shim.o -lpthread -ldl
cd $D; rm -rf $B
echo BUILT $D/FVSppbmp_sdmp
