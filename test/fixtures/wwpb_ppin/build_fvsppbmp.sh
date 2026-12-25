#!/bin/bash
# Build FVSppbmp = PPE + Blue Mountains + Westwide Pine Beetle, historical snapshot bc6e2377^
# (sources /workspace/.ppework, READ-ONLY). Mirrors bin/oldmakefile target FVSppbmp (939005c2^:
# bin/oldmakefile:12431): BM_LINK + PPBM_LINK (ppbm/ppdgf + ppni/varget,varput + ppso/ppregt +
# ppbase) + WWPB_LINK (wwpb bm*.o + ppbase gpget2) + bmblkdbm + BM ex* stubs (exdfb exdftm exmpb
# exbrus exbudl exrd exbgc exclim execon) -- i.e. base/exbm.f stub REMOVED.
# Glue identical to /workspace/.ppework/build_fvsppe.sh (patch_sources.sh, odbc stubs).
set -u
ROOT=/workspace/.ppework
BIN=$ROOT/bin
HERE=/workspace/.fvsup/tmp/ppbmp
B=$HERE/build
SHIM=/workspace/.crwork/isoc23_shim.o
FC=gfortran-16
CC=gcc-16
FF="-c -std=legacy -w -fno-automatic -O0"
CF="-c -w -O0 -fpermissive -DANSI -DCMPgcc"
rm -rf "$B"; mkdir -p "$B"
cd "$BIN"
while read -r rel; do
  [ -z "$rel" ] && continue
  src="$BIN/$rel"
  if [ -f "$src" ]; then cp -f "$src" "$B/"; else echo "MISSING: $rel"; fi
done < FVSbmc_sourceList.txt
cd "$B"
rm -f main.f exppe.f exmpb.f exppnb.f exbm.f
rm -f fvsSQL.c mkdbsTypeDefs.c
rm -f getstd.f putstd.f chget.f chput.f cvget.f cvput.f ecnget.f ecnput.f \
      stash.f putgetsubs.f varget.f varput.f
cp -f "$ROOT"/ppbase/src/*.f "$B/"
cp -f "$ROOT"/ppbm/src/ppdgf.f "$B/"
cp -f "$ROOT"/ppni/src/varget.f "$ROOT"/ppni/src/varput.f "$B/"
cp -f "$ROOT"/ppso/src/ppregt.f "$B/"
# WWPB (WWPB_LINK list + bmblkdbm); bmdvo/bmoutm/other bmblkd* are NOT in WWPB_LINK.
for f in bmagdw bmatct bmavg bmcbet bmcbkp bmcgrf bmcnum bmcspt bmcwin bmdam bmdbhc bmdfol \
         bmdrgt bmdrv bmfdbk bmfint bmfire bmfmrt bmin bminit bmips bmistd bmkill bmlite bmmort \
         bmobb bmout bmpher bmppgt bmppin bmpppt bmpstc bmqmrt bmrann bmrrgt bmrrpt bmrrsr bmsalv \
         bmsani bmsdit bmsetp bmslsh bmsmgt bmtrip bmblkdbm; do
  cp -f "$ROOT/wwpb/src/$f.f" "$B/"
done
cp -f "$ROOT"/wwpb/src/*.F77 "$B/"
# dbsbm*.f: WWPB DBS writers called from bmout.f (only when JBMDB>0, i.e. DATABASE kw -> ODBC stub)
cp -f "$ROOT"/dbs/src/dbsbm*.f "$B/"
cp -f "$ROOT"/common/PP*.F77 "$B/"
cp -f "$ROOT"/common/HVDNCM.F77 "$B/"
bash "$ROOT/patch_sources.sh" "$B"
# FVS live-crash fixes (docs/patches/livecrash_*.patch; one flat file each): PATCHES=0 builds pristine
if [ "${PATCHES:-1}" = 1 ]; then
  for p in ${PATCHDIR:-$HERE/patches}/*.patch; do
    f=$(sed -n 's#^+++ b/.*/\([^/]*\)$#\1#p' "$p" | head -1)
    patch -s "$B/$f" < "$p" || { echo "PATCH FAIL $p"; exit 1; }
  done
fi
cp -f "$ROOT"/odbcshim/DBSTYPEDEFS.F77 "$B/"
cp -f "$ROOT"/odbcshim/dbssql_stub.c   "$B/"
cp -f "$ROOT"/odbcshim/fmppstubs.f     "$B/"
nok=0; nfail=0; : > $HERE/fc.err
for f in *_mod.f; do [ -f "$f" ] || continue; $FC $FF "$f" -o "${f%.f}.o" 2>>$HERE/fc.err && nok=$((nok+1)) || { nfail=$((nfail+1)); echo "FC FAIL(mod): $f" >> $HERE/fc.err; }; done
for f in *.f; do case "$f" in *_mod.f) continue;; esac
  if $FC $FF "$f" -o "${f%.f}.o" 2>>$HERE/fc.err; then nok=$((nok+1)); else nfail=$((nfail+1)); echo "FC FAIL: $f" >> $HERE/fc.err; fi; done
echo "fortran ok=$nok fail=$nfail"
for c in *.c; do $CC $CF "$c" -o "${c%.c}.o" 2>>$HERE/cc.err || echo "CC FAIL $c"; done
$FC -o "$HERE/FVSppbmp" *.o "$SHIM" -lpthread -ldl 2>$HERE/link.err
if [ -x "$HERE/FVSppbmp" ]; then echo LINK_OK; else echo LINK_FAILED; grep -i 'undefined reference\|multiple definition' $HERE/link.err | sed "s/.*\`//; s/'.*//" | sort | uniq -c | head -60; fi
