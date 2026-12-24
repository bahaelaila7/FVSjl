#!/bin/bash
# FVSppbmp_dmp: FVSppbmp + BMPDMP called at BMPPIN label 900 (state dump for parse validation).
set -eu
H=/workspace/.fvsup/tmp/ppbmp; D=$H/dmp; B=$D/build
rm -rf $B; mkdir -p $B; cp $H/build/*.o $B/
cd $H/build
sed 's/^  900 RETURN/  900 CALL BMPDMP\n      RETURN/' bmppin.f > $B/bmppin.f
grep -q 'CALL BMPDMP' $B/bmppin.f
cp *.F77 $B/ 2>/dev/null || true
cp $D/bmpdmp.f $B/
cd $B
gfortran-16 -c -std=legacy -w -fno-automatic -O0 bmppin.f -o bmppin.o
gfortran-16 -c -std=legacy -w -fno-automatic -O0 bmpdmp.f -o bmpdmp.o
gfortran-16 -o $D/FVSppbmp_dmp *.o /workspace/.crwork/isoc23_shim.o -lpthread -ldl
rm -f *.f *.F77
echo BUILT $D/FVSppbmp_dmp
