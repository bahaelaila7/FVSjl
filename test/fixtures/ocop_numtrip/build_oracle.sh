#!/bin/bash
# build.sh: FVSoc_orgt, FVSop_orgt = strict FVS{oc,op} with docs/patches/organon_maxtre.patch and organon_tripling.patch
# Run in a folder of its own under /workspace/.fvsup/tmp with the two patches beside it (organon_maxtre.patch: upstream draft fvs-100).
cd $(dirname $0); T=$PWD/../strict; W=$PWD
FL="-c -fPIC -g -cpp -DCMPgcc -Wall -Wno-integer-division -ffpe-trap=invalid,zero,underflow,overflow,denormal -fbacktrace -w"
for v in oc op; do
  B=$W/bw_$v; rm -rf $B; mkdir -p $B/tree/bin $B/src $B/o
  ( cd $T/fvs; tar cf - common organon oc op ) | ( cd $B/tree; tar xf - ); find $B/tree -type f -exec sed -i 's/\r$//' {} +
  for p in organon_maxtre organon_tripling; do ( cd $B/tree; tr -d '\r' < $W/$p.patch | patch -p1 -s ) || echo PATCHFAIL $p; done
  ( cd $T/fvs/bin; tr -d '\r' < FVS${v}_sourceList.txt | grep -E '\.F77|\.inc' | xargs -I{} cp -p {} $B/src/ ); cp $B/tree/common/ORGANON.F77 $B/src/
  for o in $T/work/$v/obj/*; do ln -s $(realpath $o) $B/o/; done
  # everything that sees ORGANON.F77, the ORGANON routines, and the sources changed after the strict objects were made
  for f in $(tr -d '\r' < $T/fvs/bin/FVS${v}_sourceList.txt | grep '\.f$'); do s=$T/fvs/bin/$f; b=$(basename $f .f); q=$B/tree/${f#../}; [ -e $q ] || q=$s
    case $f in ../organon/*|../$v/cratet.f|../$v/dgdriv.f|../$v/grinit.f|../$v/regent.f) ;; *) grep -qi "ORGANON.F77" $s || [ $s -nt $T/work/$v/obj/fvs.o ] || continue;; esac
    rm -f $B/o/$b.o; ( cd $B/o; gfortran-16 $FL -I$B/src -I. -J$B/src -o $b.o $q ) || echo FAIL $b; done
  gfortran-16 -o FVS${v}_orgt $B/o/*.o $T/shims/isoc23_shim.o -lpthread -ldl 2>link_$v.err && echo OK $v || { echo LINKFAIL $v; tail -3 link_$v.err; }
  rm -rf $B; done
