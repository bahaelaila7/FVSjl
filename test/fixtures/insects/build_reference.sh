#!/bin/bash
# build_reference.sh <v> (ie em so bm tt ci ec ut pn kt cr): today's FVS<v> with the 2018 insect models instead of the ex*.f stubs, static locals (reference S)
v=$1; H=${INSREF:-/workspace/.fvsup/tmp/insref}; T=/workspace/.fvsup/tmp/strict; W=$H/w_$v
mkdir -p $W/inc $W/obj $H/bin
FL="-c -fPIC -g -cpp -DCMPgcc -ffpe-trap=invalid,zero,underflow,overflow,denormal -fbacktrace -w -fno-automatic"
git -C /workspace/ForestVegetationSimulator show bebb2771:bin/FVS${v}x_sourceList.txt | tr -d '\r' > $W/x.txt
( cd $T/fvs/bin; cp -p $(tr -d '\r' < FVS${v}_sourceList.txt | grep F77) $W/inc/ )
L=$(grep -E '/(dfb|dftm|lpmpb|wsbwe|wpbr)/' $W/x.txt | sed 's#^\.\./##; s#/src/#/#')
skip=""; for p in dfb/dfbgo:exdfb dftm/dftmgo:exdftm lpmpb/mpbgo:exmpb wsbwe/bwego:exbudl wpbr/brcank:exbrus; do
  echo "$L" | grep -q "^${p%%:*}\.f" && skip="$skip ${p##*:}.o"; done
for o in $T/work/$v/obj/*.o; do case " $skip " in *" $(basename $o) "*) ;; *) ln -sfn $o $W/obj/;; esac; done
for f in $L; do case $f in *.F77) cp $T/fvs/$f $W/inc/;; esac; done
for f in $L; do case $f in *.f) b=$(basename $f .f); [ -e $T/work/$v/obj/$b.o ] && continue; [ -f $T/fvs/$f ] && echo "$T/fvs/$f $W/obj/$b.o";; esac; done |
  xargs -P 3 -L 1 sh -c 'gfortran-16 '"$FL -I$W/inc"' $0 -o $1 || echo FAIL $0'
printf '      SUBROUTINE PPECYC (I,L)\n      INTEGER I\n      LOGICAL L\n      L=.TRUE.\n      END\n' > $W/ppecyc.f   # exppe.f's ENTRY at bebb2771
gfortran-16 -c -fPIC $W/ppecyc.f -o $W/ppecyc.o
gfortran-16 -o $H/bin/FVS${v}s $W/obj/*.o $W/ppecyc.o $T/shims/isoc23_shim.o -lpthread -ldl 2>$W/link.err && echo "OK $v" || { echo "LINK_FAIL $v"; grep -iE 'undefined ref|multiple def' $W/link.err | sort | uniq -c | head; }
