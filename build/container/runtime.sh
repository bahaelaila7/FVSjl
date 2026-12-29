#!/bin/sh
# runtime.sh <julia> <target>: the Julia runtime of the container image and of the shared libraries (build/library), with everything FVSjl needs at run time and nothing else:
#   - the system image made again for one processor type, without line numbers (288 -> 125 MB).
#   - the libraries without tables for debuggers (libjulia-codegen: 88 -> 2 MB)
#   - without the compiled standard library, which belongs to the other system image: compile.jl compiles the parts that are used
# Functions are not removed: the compiler is there, and so is the source of the standard library.
set -e
from=$1; to=$2; target=${JULIA_CPU_TARGET:-generic}
mkdir -p "$to/share/julia"
cp -a "$from/bin" "$from/etc" "$from/lib" "$from/libexec" "$from/LICENSE.md" "$to/"
cp -a "$from/share/julia/base" "$from/share/julia/stdlib" "$from/share/julia/cert.pem" "$to/share/julia/"
for f in "$from"/share/julia/*.jl "$from"/share/julia/base.cache; do [ ! -f "$f" ] || cp -a "$f" "$to/share/julia/"; done
sys=$to/lib/julia/sys.so
"$from/bin/julia" -g0 --startup-file=no -C "$target" --strip-metadata --sysimage "$from/lib/julia/sys.so" --output-o "$to/sys.a" -e nothing
rm "$sys"; "$from/bin/julia" --startup-file=no -e 'Base.Linking.link_image(ARGS[1], ARGS[2])' "$to/sys.a" "$sys"
rm "$to/sys.a"
# Not the .o and .a files in lib/julia: Julia links the code it compiles with them, and without their symbols that code crashes.
! command -v strip > /dev/null || find "$to/lib" -type f -name '*.so*' ! -name '*.debug' | while read -r f; do strip "$f"; done
"$to/bin/julia" --startup-file=no -e 'println("Julia ", VERSION, " for ", Sys.CPU_NAME)'
