#!/bin/bash
# insects.sh <folder of build.py> <output folder> <v> ...: the reference with the models that no FVS program links: beetles, tussock moth and budworm (dfb, dftm, lpmpb,
# wsbwe) and blister rust (wpbr) -> <output folder>/FVS<v>, the FVS_INSECTS of sweep.py and of the make_goldens.py of the fixtures.
#
#     bash insects.sh <folder> <folder>ins ak bc bm ca ci cr cs ec em ie kt ls nc ne oc on op pn sn so tt ut wc ws
#
# test/fixtures/insects_repaired/build_reference.sh links them. It gets these files of the models first:
#   - docs/patches/insects_*.patch
#   - the patches in <folder>/patches.txt for these models: build.py passes over them, because its base has no such file
#   - three report units that the root disease model and other reports of FVS use as well: JODFB 98 (not 19), JOWSBW 99 (not 26), JODFTM 97 (not 10)
# WORK (/workspace/.fvsup/tmp/ins<name of the folder>) stays, so that variants can be added later. JOBS: compilers at a time.
REF=$(realpath "$1"); OUT=$(realpath -m "$2"); shift 2; HERE=$(cd "$(dirname "$0")" && pwd); WT=$(realpath $HERE/../../../..); P=$WT/docs/patches
D=${BASE:-/workspace/.fvsup/tmp/repaired1229}; T0=/workspace/.fvsup/tmp/strict; H=${WORK:-/workspace/.fvsup/tmp/ins$(basename $REF)}; T=$H/T; ulimit -c 0
if [ ! -d $T/fvs ]; then mkdir -p $T/work; cp -rs $T0/fvs $T/fvs; ln -s $T0/shims $T/shims
  (cd $D/src && find . -type f | while read f; do { [ -f $T0/fvs/$f ] && cmp -s <(tr -d '\r' < $T0/fvs/$f) $f; } || cp --remove-destination $f $T/fvs/$f; done); (cd $REF/f && find . -type f | while read f; do cp --remove-destination $f $T/fvs/$f; done); fi
if [ ! -d $H/fix ]; then mkdir -p $H/fix/base; for d in lpmpb dftm wsbwe dfb wpbr; do mkdir $H/fix/$d; cp -L $T/fvs/$d/*.* $H/fix/$d/; done; sed 's/\r*$/\r/' $T/fvs/base/fvs.f > $H/fix/base/fvs.f; cd $H/fix       # build.py writes fvs.f without CR, the patches of the models have it
  for p in insects_{dftm,mpb_popdyn,wsbwe,dfb_cr,hosts,dfb_no_large_trees}; do patch -s --binary -p1 < $P/$p.patch || exit 1; done
  for p in $(awk '{print $1}' $REF/patches.txt); do f=$P/$p.patch; [ -f $f ] || continue; m=$(sed -n 's#^+++ b/\(\(dfb\|dftm\|lpmpb\|wsbwe\|wpbr\)/[^[:space:]]*\).*#\1#p' $f); [ -n "$m" ] || continue
    sed -i 's/\r$//' $m; tr -d '\r' < $f | patch -s --no-backup-if-mismatch -p1 || exit 1; echo "$p" >> $H/patches; done
  sed -i 's/^\( *JODFB *= *\)19/\198/' dfb/dfbint.f; sed -i 's/^\( *JOWSBW *= *\)26/\199/' wsbwe/bweint.f; sed -i 's/^\( *JODFTM *= *\)10/\197/' dftm/tminit*.f; fi
[ $(cat $H/fix/dfb/dfbint.f $H/fix/wsbwe/bweint.f $H/fix/dftm/tminit*.f | grep -c '^ *JO[A-Z]* *= *9[789]') = 7 ] || { echo "units not changed"; exit 1; }
mkdir -p $OUT
for v in "$@"; do W=$T/work/$v; mkdir -p $W/inc $W/obj; cp $T0/work/$v/obj/*.mod $W/inc/ 2>/dev/null; ln -sf $T0/work/$v/obj/* $W/obj/
  for r in $(tr -d '\r' < $T0/fvs/bin/FVS${v}_sourceList.txt); do p=$(realpath -m --relative-to=$T0/fvs $T0/fvs/bin/$r); case $p in *.F77|*.inc|*.INC|*.h|*.f77) cp -L $T/fvs/$p $W/inc/;; esac; done
  for r in $(tr -d '\r' < $T0/fvs/bin/FVS${v}_sourceList.txt | grep '\.f$\|\.cpp$'); do p=$(realpath -m --relative-to=$T0/fvs $T0/fvs/bin/$r); b=$(basename ${p%.*}); s=$(basename $p); f=$T/fvs/$p; [ $v = on ] && [ $p = fire/base/fmsvol.f ] && f=$T/fvs/canada/on/fmsvol.f
    [ -L $f ] && ! grep -qiF -f $D/incnames.txt $f && case $s in varmrt.f|seamrt.f|bmtmrt.f|nwcmrt.f|scomrt.f|ttmrt.f|utmrt.f|rdarea.f) ;; *) continue;; esac
    rm -f $W/obj/$b.o; echo "$f $W/obj/$b.o"; done | xargs -P ${JOBS:-1} -L 1 sh -c 'case $0 in *.cpp) g++-16 -c -fPIC -DANSI -DCMPgcc -DSQLITE_THREADSAFE=0 -DSQLITE_OMIT_LOAD_EXTENSION -Dunix -w -I$(dirname $0) -I'$W/inc' $0 -o $1;; *) gfortran-16 -c -fPIC -g -cpp -DCMPgcc -ffpe-trap=invalid,zero,underflow,overflow,denormal -fbacktrace -w -fno-automatic -I'$W/inc' -J'$W/inc' $0 -o $1 2>/dev/null || gfortran-16 -c -fPIC -g -cpp -DCMPgcc -ffpe-trap=invalid,zero,underflow,overflow,denormal -fbacktrace -w -I'$W/inc' -J'$W/inc' $0 -o $1;; esac || echo FAIL $0'
  JOBS=${JOBS:-1} STRICT=$T INSREP=$H bash $WT/test/fixtures/insects_repaired/build_reference.sh $v && cp $H/bin/FVS${v}_S $OUT/.new_$v && mv $OUT/.new_$v $OUT/FVS$v; rm -r $T/work/$v/obj; done
