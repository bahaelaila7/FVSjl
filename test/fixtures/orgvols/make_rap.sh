#!/bin/bash
# make_rap.sh [oracle]: goldens of rap/*.key (ORGANON INPFILE header model type 4: the red alder plantation volumes, RAP_*).
# The oracle is FVSoc with the fvs-17 and fvs-20 underflow guards (upstream_reports fvs-17 and fvs-20, as for fia/):
# FVSoc_up stops in SCRIB_VOL on every conifer of these keys.
set -e; B=${1:-/workspace/.fvsup/tmp/orgvol/fvs20/FVSoc_fvs20}; H=$(cd $(dirname $0) && pwd); ulimit -c 0
for k in $H/rap/*.key; do
  n=$(basename $k .key); d=$(mktemp -d); sed "s#@OUT@#$n.db#" $k > $d/$n.key; cp $H/rap/$n.inp $d/
  (cd $d && timeout 100 $B --keywordfile=$n.key > log 2>&1); cp $d/$n.sum $H/rap/$n.sum.save
  julia --project=$H/../../.. $H/mkgold.jl $d/$n.db $H/rap/$n.csv; rm -rf $d
done
