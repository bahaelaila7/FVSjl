#!/bin/bash
# copy of repaired1229/dbg.sh; a unit that does not compile with -fno-automatic (eccalc.f: PURE functions) is compiled without it, as in the stock programs
# dbg.sh <v> <path in fvs> <changed file> [<path> <file> ...] : dbg/FVS<v> = the repaired program with these files instead (extra WRITEs)
D=${BASE:-/workspace/.fvsup/tmp/repaired1229}; T=/workspace/.fvsup/tmp/strict; v=$1; shift
W=$(mktemp -d $D/dbg/w_XXXX); mkdir $W/inc $W/obj $W/ov
for r in $(tr -d '\r' < $T/fvs/bin/FVS${v}_sourceList.txt); do p=$(realpath -m --relative-to=$T/fvs $T/fvs/bin/$r); [ -f $D/src/$p ] || continue; case $p in *.F77|*.inc|*.INC|*.h|*.f77) cp $D/src/$p $W/inc/;; esac; done
ln -s $T/work/$v/obj/*.o $W/obj/; cp $T/work/$v/obj/*.mod $W/inc/
declare -A O; while [ $# -gt 0 ]; do O[$1]=$2; shift 2; done
for r in $(tr -d '\r' < $T/fvs/bin/FVS${v}_sourceList.txt | grep '\.f$\|\.cpp$'); do p=$(realpath -m --relative-to=$T/fvs $T/fvs/bin/$r); b=$(basename ${p%.*}); s=$(basename $p); f=$D/src/$p
  if [ -n "${O[$p]}" ]; then f=${O[$p]}; else cmp -s <(tr -d '\r' < $T/fvs/$p) $D/src/$p && ! grep -qiF -f $D/incnames.txt $D/src/$p && case $s in varmrt.f|seamrt.f|bmtmrt.f|nwcmrt.f|scomrt.f|ttmrt.f|utmrt.f|rdarea.f) ;; *) continue;; esac; fi
  rm -f $W/obj/$b.o
  case $p in *.cpp) g++-16 -c -fPIC -DANSI -DCMPgcc -DSQLITE_THREADSAFE=0 -DSQLITE_OMIT_LOAD_EXTENSION -Dunix -w -I$(dirname $D/src/$p) -I$W/inc $f -o $W/obj/$b.o || exit 1;; *) gfortran-16 -c -fPIC -g -cpp -DCMPgcc -ffpe-trap=invalid,zero,underflow,overflow,denormal -fbacktrace -w -fno-automatic -I$W/inc $f -o $W/obj/$b.o 2>/dev/null || gfortran-16 -c -fPIC -g -cpp -DCMPgcc -ffpe-trap=invalid,zero,underflow,overflow,denormal -fbacktrace -w -I$W/inc $f -o $W/obj/$b.o || exit 1;; esac
done
gfortran-16 -o $D/dbg/FVS$v $W/obj/*.o $T/shims/isoc23_shim.o -lpthread -ldl -lstdc++ && echo "$v OK"; rm -r "${W:?}"
