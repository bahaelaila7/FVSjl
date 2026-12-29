#!/bin/sh
# Installs FVSjl:  ./install.sh IE SN      with the variants (regions) you use; docs/guide/VARIANTS.md tells you their letters
#
# It fetches the Julia packages, stores the compiled model of these variants and links the command "fvsjl" into ~/.local/bin (or the folder in
# FVSJL_BIN). Everything else stays in this folder. Run it again whenever you like. To remove FVSjl, delete that link and this folder.
set -e
root=$(cd "$(dirname "$0")" && pwd)
case ${1:-} in -h|--help) sed -n '2,/^set -e/{/^#/s/^# \{0,1\}//p;}' "$0"; exit 0 ;; esac
if ! command -v "${JULIA:-julia}" >/dev/null; then
    echo "FVSjl needs Julia. Install it with this command, open a new terminal and start again:"; echo; echo "    curl -fsSL https://install.julialang.org | sh"; exit 1
fi
command -v gfortran >/dev/null || echo "Note: without gfortran the last printed digit can differ from FVS."

if [ $# -gt 0 ]; then "$root/bin/fvsjl" variants "$@"; else "${JULIA:-julia}" --startup-file=no --project="$root" -e 'using Pkg; Pkg.instantiate()'; fi

bin=${FVSJL_BIN:-$HOME/.local/bin}; mkdir -p "$bin"
if [ -e "$bin/fvsjl" ] && [ ! -L "$bin/fvsjl" ]; then echo "$bin/fvsjl is another file and stays as it is. Use $root/bin/fvsjl."; else ln -sfn "$root/bin/fvsjl" "$bin/fvsjl"; fi
echo; echo "FVSjl is installed. Grow a first stand:"; echo
echo "    fvsjl run $root/docs/guide/tutorials/files/grow.yaml"
[ $# -gt 0 ] || { echo; echo "It is compiled at its first run, which takes a few minutes. \"fvsjl variants IE\" stores that for a variant."; }
case ":$PATH:" in *":$bin:"*) ;; *) echo; echo "$bin is not on your path yet. Add it with this line in ~/.profile, and open a new terminal:"; echo; echo "    export PATH=\"$bin:\$PATH\"" ;; esac
