#!/bin/bash
# build_reference.sh <v>: today's FVS<v> with the insect models linked as at bebb2771 and docs/patches/insects_*.patch
# applied, static locals -> $INSREP/bin/FVS<v>_S. CR also gets the Douglas-fir beetle and KT every model, from the files written for NI, whose species KT has. Every other model that
# a variant has hosts for is linked with the block data host_blockdata.py makes from data/insect_hosts.csv. It needs the FVS sources and objects of a build ($STRICT, or the strict one), read only.
v=$1; here=$(cd "$(dirname "$0")" && pwd); H=${INSREP:-/workspace/.fvsup/tmp/insrep}; T=${STRICT:-/workspace/.fvsup/tmp/strict}; W=$H/w_$v; SRC=$H/fix
rm -rf $W; mkdir -p $W/inc $W/obj $H/bin
if [ ! -d $SRC ]; then
  mkdir -p $SRC/lpmpb $SRC/dftm $SRC/wsbwe $SRC/dfb; for d in lpmpb dftm wsbwe dfb; do cp $T/fvs/$d/*.* $SRC/$d/; done; mkdir $SRC/base; cp $T/fvs/base/fvs.f $SRC/base/
  for p in $here/../../../docs/patches/insects_{dftm,mpb_popdyn,wsbwe,dfb_cr,hosts,dfb_no_large_trees}.patch; do ( cd $SRC && patch -s --binary -p1 < $p ) || exit 1; done
fi
FL="-c -fPIC -g -cpp -DCMPgcc -ffpe-trap=invalid,zero,underflow,overflow,denormal -fbacktrace -w -fno-automatic"
git -C /workspace/ForestVegetationSimulator show bebb2771:bin/FVS${v}x_sourceList.txt 2>/dev/null | tr -d '\r' > $W/x.txt
( cd $T/fvs/bin; cp -p $(tr -d '\r' < FVS${v}_sourceList.txt | grep F77) $W/inc/ )
L=$(grep -E '/(dfb|dftm|lpmpb|wsbwe|wpbr)/' $W/x.txt | sed 's#^\.\./##; s#/src/#/#')
xl(){ git -C /workspace/ForestVegetationSimulator show bebb2771:bin/FVS$1x_sourceList.txt | tr -d '\r' | grep -E "/$2/" | sed 's#^\.\./##; s#/src/#/#'; }
[ $v = cr ] && L="$L $(xl ie dfb | sed 's/dfblkdie/dfblkdcr/')"
[ $v = kt ] && L="$L $(xl ie '(dfb|dftm|wpbr)' | sed 's/blkdie/blkd/') $(xl ci wsbwe | sed 's/bwebkci/bwebk/; s/bwebmsci/bwebms/')"
[ $v = bc ] && L="$L $(xl ie dfb | sed 's/dfblkdie/dfblkdbc/; s,dfb/dfbin.f,metric/dfb/dfbin.f,') $(xl ci wsbwe | sed 's/bwebkci/bwebkbc/; s/bwebmsci/bwebmsbc/')"                     # the program of 2012 had it
n=$(tr -d '\r' < $W/inc/PRGPRM.F77 | sed -n 's/.*(MAXSP *= *\([0-9]*\).*/\1/p' | head -1)
for f in $(python3 $here/host_blockdata.py $SRC:$T/fvs $v $n $W/new); do                       # the models FVS has no block data for
  case $f in dfb/*) L="$L $(xl ie dfb | sed "s/dfblkdie/dfblkd$v/")";; dftm/*) L="$L $(xl ie dftm | sed "s/tminit/tminit$v/")";; lpmpb/*) L="$L $(xl ie lpmpb | sed "s/mpblkdie/mpblkd$v/")";;
    */bwebk*) L="$L $(xl ci wsbwe | sed "s/bwebkci/bwebk$v/; s/bwebmsci/bwebms$v/")";; wpbr/*) L="$L $(xl ie wpbr | sed "s/brblkdie/brblkd$v/")";; esac
done
for o in $T/work/$v/obj/*.o; do ln -sfn $o $W/obj/; done
for p in dfb/dfbgo:exdfb dftm/dftmgo:exdftm lpmpb/mpbgo:exmpb wsbwe/bwego:exbudl wpbr/brcank:exbrus; do echo "$L" | grep -q "^${p%%:*}\.f" && rm -f $W/obj/${p##*:}.o; done
from(){ [ -f $W/new/$1 ] && echo $W/new/$1 || { [ -f $SRC/$1 ] && echo $SRC/$1 || echo $T/fvs/$1; }; }
for f in $L; do case $f in *.F77) cp $(from $f) $W/inc/;; esac; done
[ -e $W/inc/MISCOM.F77 ] || cp $T/fvs/common/MISCOM.F77 $W/inc/                          # bwepdm.f reads IMIST: 0 without the mistletoe model
[ $v = tt ] && L=${L//tminit.f/tminittt.f}; grep -q dftm/ <<<"$L" && L="$L $(grep -q /garbel.f <<<"$L" || echo dftm/garbel.f dftm/grpsum.f dftm/grclas.f)"; grep -q lpmpb/ <<<"$L" && L="$L wsbwe/txnote.f"
PC=; grep -q ' ppecyc_$' <(nm $T/work/$v/obj/exppe.o 2>/dev/null) && PC=1                                  # BC and ON: exppe.f still has PPECYC
grep -q dftm/ <<<"$L" && [ -z "$PC" ] && L="$L dftm/ppecyc.f"; L="$L base/fvs.f"
for f in $L; do case $f in *.f) b=$(basename $f .f); case $b in bwepppt|bweppgt|bwepppr) continue;; esac; s=$(from $f); [ -f $s ] || continue
  case $s in $SRC/*|$W/new/*) ;; *) [ -e $T/work/$v/obj/$b.o ] && continue;; esac; rm -f $W/obj/$b.o; echo "$s $W/obj/$b.o";; esac; done |
  xargs -P ${JOBS:-3} -L 1 sh -c 'gfortran-16 '"$FL -I$W/inc"' $0 -o $1 || echo FAIL $0'
if [ -z "$PC" ] && ! grep -q "dftm/" <<<"$L"; then
  printf '      SUBROUTINE PPECYC (I,L)\n      INTEGER I\n      LOGICAL L\n      L=.TRUE.\n      END\n' > $W/ppecyc.f; gfortran-16 -c -fPIC $W/ppecyc.f -o $W/obj/ppecyc.o; fi
# TRAP=invalid,zero,overflow: a program that goes on after an underflow -> FVS<v>_U
[ -n "$TRAP" ] && { rm $W/obj/main.o; ( cd $W; gfortran-16 -c -fPIC -g -cpp -DCMPgcc -ffpe-trap=$TRAP -fbacktrace -w -I$W/inc -I$T/work/$v/obj $T/fvs/base/main.f90 -o $W/obj/main.o ); }
gfortran-16 -o $H/bin/FVS${v}_$([ -n "$TRAP" ] && echo U || echo S) $W/obj/*.o $T/shims/isoc23_shim.o -lpthread -ldl 2>$W/link.err && echo "OK $v" || { echo "LINK_FAIL $v"; grep -iE 'undefined ref|multiple def' $W/link.err | sort | uniq -c | head; }
rm -rf $W/obj
