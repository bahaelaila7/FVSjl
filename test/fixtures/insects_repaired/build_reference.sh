#!/bin/bash
# build_reference.sh <v> (bm ci cr ec em ie kt so tt ut): today's FVS<v> with the insect models linked as at bebb2771 and docs/patches/insects_*.patch
# applied, static locals -> $INSREP/bin/FVS<v>_S. CR also gets the Douglas-fir beetle and KT every model, from the files written for NI, whose species KT has. It needs the FVS sources and objects of the strict build ($T), read only.
v=$1; here=$(cd "$(dirname "$0")" && pwd); H=${INSREP:-/workspace/.fvsup/tmp/insrep}; T=/workspace/.fvsup/tmp/strict; W=$H/w_$v; SRC=$H/fix
rm -rf $W; mkdir -p $W/inc $W/obj $H/bin
if [ ! -d $SRC ]; then
  mkdir -p $SRC/lpmpb $SRC/dftm $SRC/wsbwe $SRC/dfb; for d in lpmpb dftm wsbwe dfb; do cp $T/fvs/$d/*.* $SRC/$d/; done; mkdir $SRC/base; cp $T/fvs/base/fvs.f $SRC/base/
  for p in $here/../../../docs/patches/insects_{dftm,mpb_popdyn,wsbwe,dfb_cr}.patch; do ( cd $SRC && patch -s --binary -p1 < $p ) || exit 1; done
fi
FL="-c -fPIC -g -cpp -DCMPgcc -ffpe-trap=invalid,zero,underflow,overflow,denormal -fbacktrace -w -fno-automatic"
git -C /workspace/ForestVegetationSimulator show bebb2771:bin/FVS${v}x_sourceList.txt | tr -d '\r' > $W/x.txt
( cd $T/fvs/bin; cp -p $(tr -d '\r' < FVS${v}_sourceList.txt | grep F77) $W/inc/ )
L=$(grep -E '/(dfb|dftm|lpmpb|wsbwe|wpbr)/' $W/x.txt | sed 's#^\.\./##; s#/src/#/#')
xl(){ git -C /workspace/ForestVegetationSimulator show bebb2771:bin/FVS$1x_sourceList.txt | tr -d '\r' | grep -E "/$2/" | sed 's#^\.\./##; s#/src/#/#'; }
[ $v = cr ] && L="$L $(xl ie dfb | sed 's/dfblkdie/dfblkdcr/')"
[ $v = kt ] && L="$L $(xl ie '(dfb|dftm|wpbr)' | sed 's/blkdie/blkd/') $(xl ci wsbwe | sed 's/bwebkci/bwebk/; s/bwebmsci/bwebms/')"
for o in $T/work/$v/obj/*.o; do ln -sfn $o $W/obj/; done
for p in dfb/dfbgo:exdfb dftm/dftmgo:exdftm lpmpb/mpbgo:exmpb wsbwe/bwego:exbudl wpbr/brcank:exbrus; do echo "$L" | grep -q "^${p%%:*}\.f" && rm -f $W/obj/${p##*:}.o; done
from(){ [ -f $SRC/$1 ] && echo $SRC/$1 || echo $T/fvs/$1; }
for f in $L; do case $f in *.F77) cp $(from $f) $W/inc/;; esac; done
[ $v = tt ] && L=${L//tminit.f/tminittt.f}; grep -q dftm/ <<<"$L" && L="$L dftm/ppecyc.f"; L="$L base/fvs.f"
for f in $L; do case $f in *.f) b=$(basename $f .f); case $b in bwepppt|bweppgt|bwepppr) continue;; esac; s=$(from $f); [ -f $s ] || continue
  case $s in $SRC/*) ;; *) [ -e $T/work/$v/obj/$b.o ] && continue;; esac; rm -f $W/obj/$b.o; echo "$s $W/obj/$b.o";; esac; done |
  xargs -P 3 -L 1 sh -c 'gfortran-16 '"$FL -I$W/inc"' $0 -o $1 || echo FAIL $0'
if ! grep -q "dftm/" <<<"$L"; then
  printf '      SUBROUTINE PPECYC (I,L)\n      INTEGER I\n      LOGICAL L\n      L=.TRUE.\n      END\n' > $W/ppecyc.f; gfortran-16 -c -fPIC $W/ppecyc.f -o $W/obj/ppecyc.o; fi
gfortran-16 -o $H/bin/FVS${v}_S $W/obj/*.o $T/shims/isoc23_shim.o -lpthread -ldl 2>$W/link.err && echo "OK $v" || { echo "LINK_FAIL $v"; grep -iE 'undefined ref|multiple def' $W/link.err | sort | uniq -c | head; }
rm -rf $W/obj
