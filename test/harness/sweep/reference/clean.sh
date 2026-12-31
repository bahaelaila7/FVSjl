#!/bin/bash
# clean.sh <folder of build.py> <output folder> <v> ...: the reference once more, with nothing undefined in it (FVS_CLEAN of sweep.py).
# The makefile of FVS puts the locals of a routine on the stack, where they start with what an earlier call left. Here every local starts at 0 in every call
# (-finit-local-zero with automatic locals); what one call of a routine leaves in an array for a later step of the same call stays, as in every build of FVS.
# clean_guards.patch: places that FVS reads outside an array (a disease type or an index on a card that is out of range), and WK6 as HTGSTP finds it.
# FVSjl has to be equal to this program without the rules of unset.tsv. For the comparison only. Run it with `ulimit -s unlimited`.
H=$(realpath "$1"); O=$(realpath -m "$2"); shift 2; HERE=$(cd "$(dirname "$0")" && pwd); D=${BASE:-/workspace/.fvsup/tmp/repaired1229}; T=/workspace/.fvsup/tmp/strict; mkdir -p $O; ulimit -c 0
[ ! -f $O/patches.txt ] || cmp -s $H/patches.txt $O/patches.txt || { echo "$O has programs with other patches: use a new folder"; exit 1; }; cp $H/patches.txt $O/ || exit 1
G=$(mktemp -d)
for p in $(sed -n 's#^+++ b/##p' $HERE/clean_guards.patch); do mkdir -p $G/$(dirname $p); if [ -f $H/f/$p ]; then tr -d '\r' < $H/f/$p; else tr -d '\r' < $D/src/$p; fi > $G/$p; done
patch -s -p1 -d $G < $HERE/clean_guards.patch || exit 1
file(){ for d in $G $H/f $D/src; do [ -f $d/$1 ] && { echo $d/$1; return; }; done; }
one(){ f=$(file $1); b=$(basename ${1%.*}); [ -n "$f" ] || { echo "no $1"; return; }; nice gfortran-16 $FL -J$W/inc -I$W/inc $f -o $W/obj/$b.new 2> $W/obj/$b.err && mv $W/obj/$b.new $W/obj/$b.o || echo "kept: $1 $(grep -m1 rror $W/obj/$b.err)"; }
export G H D W; export -f file one
export FL="-c -fPIC -g -cpp -DCMPgcc -std=legacy -w -O0 -finit-local-zero -fmax-stack-var-size=400000000 -ffpe-trap=invalid,zero,overflow -fbacktrace"
for v in "$@"; do W=$(mktemp -d); mkdir $W/inc $W/obj; L=$(for r in $(tr -d '\r' < $T/fvs/bin/FVS${v}_sourceList.txt); do realpath -m --relative-to=$T/fvs $T/fvs/bin/$r; done)
for p in $L; do case $p in *.F77|*.inc|*.INC|*.h|*.f77) f=$(file $p); [ -n "$f" ] && cp $f $W/inc/;; esac; done
cp $T/work/$v/obj/*.o $W/obj/; cp $T/work/$v/obj/*.mod $W/inc/
for p in $L; do case $p in *.f|*.f90|*.F90) echo $p;; esac; done | xargs -P 2 -I{} bash -c 'one {}' > $O/$v.log
gfortran-16 -o $O/FVS$v $W/obj/*.o $T/shims/isoc23_shim.o -lpthread -ldl -lstdc++ >> $O/$v.log 2>&1 && echo "$v built, $(grep -c '^kept' $O/$v.log) files kept"; rm -r "${W:?}"; done; rm -r "${G:?}"
