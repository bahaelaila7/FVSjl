#!/bin/bash
# build_oracle.sh <v> <outdir>: FVS<v>s for <v> = ie, cr or so = the strict oracle's objects with the blister-rust and insect
# models (wpbr, dfb, dftm, lpmpb, wsbwe) in place of their stubs. No FVS build of today links wpbr; FVSiex, FVScrx and FVSsox
# of 2018 did, and their source lists (ForestVegetationSimulator bebb2771) say which files. Needs the strict tree
# (STRICT, default /workspace/.fvsup/tmp/strict: fvs/, work/<v>/obj, shims/) and gfortran-16. Writes only below <outdir>.
set -e
v=$1; OUT=$(realpath -m "$2"); T=${STRICT:-/workspace/.fvsup/tmp/strict}; REPO=${FVSREPO:-/workspace/ForestVegetationSimulator}
W=$(mktemp -d "${TMPDIR:-/tmp}/brust_$v.XXXX"); trap 'rm -rf "$W"' EXIT; mkdir -p "$W/inc" "$W/obj" "$OUT"
FL="-c -fPIC -g -cpp -DCMPgcc -fno-automatic -ffpe-trap=invalid,zero,underflow,overflow,denormal -fbacktrace -w"
L=$(git -C "$REPO" show bebb2771:bin/FVS${v}x_sourceList.txt | tr -d '\r' | grep -E '/(dfb|dftm|lpmpb|wsbwe|wpbr)/' | sed 's#^\.\./##; s#/src/#/#')
(cd "$T/fvs/bin"; cp $(tr -d '\r' < FVS${v}_sourceList.txt | grep F77) "$W/inc/")
ln -s "$T"/work/$v/obj/*.o "$W/obj/"
for f in $L; do case $f in *.F77) cp "$T/fvs/$f" "$W/inc/";; esac; done
for f in $L; do case $f in *.f)
  b=$(basename "$f" .f); [ -e "$W/obj/$b.o" ] || [ ! -f "$T/fvs/$f" ] || gfortran-16 $FL -I"$W/inc" "$T/fvs/$f" -o "$W/obj/$b.o";; esac; done
if [ -e "$W/obj/brin.o" ]; then                  # the DEBUG text of BRIN: its format stops FVS (docs/patches/livecrash_brin_debug_format.patch)
  tr -d '\r' < "$T/fvs/wpbr/brin.f" > "$W/brin.f"; patch -s "$W/brin.f" < "$(dirname "$0")/../../../docs/patches/livecrash_brin_debug_format.patch"
  gfortran-16 $FL -I"$W/inc" "$W/brin.f" -o "$W/obj/brin.o"; fi
for p in dfb/dfbgo:exdfb dftm/dftmgo:exdftm lpmpb/mpbgo:exmpb wsbwe/bwego:exbudl wpbr/brcank:exbrus; do
  if grep -q "^${p%%:*}\.f" <<<"$L"; then rm -f "$W/obj/${p##*:}.o"; fi; done
printf '      SUBROUTINE PPECYC (I,L)\n      INTEGER I\n      LOGICAL L\n      L=.TRUE.\n      RETURN\n      END\n' > "$W/ppecyc.f"   # base/exppe.f of 2018
gfortran-16 -c -fPIC "$W/ppecyc.f" -o "$W/obj/ppecyc.o"
gfortran-16 -o "$OUT/FVS${v}s" "$W"/obj/*.o "$T/shims/isoc23_shim.o" -lpthread -ldl
echo "$OUT/FVS${v}s"
