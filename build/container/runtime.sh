#!/bin/sh
# runtime.sh <julia> <target>: the Julia runtime of the container image and of the shared libraries (build/library), with everything FVSjl needs at run time and nothing else:
#   - the system image made again for one processor type and without line numbers
#   - without LinearAlgebra and its library OpenBLAS: FVSjl multiplies no matrices. (Julia's own way to choose the parts of the system image is its file sysimg.jl.)
#   - the libraries without tables for debuggers (libjulia-codegen: 88 -> 2 MB), and compiled code linked without symbol tables
#   - without the compiled standard library, which belongs to the other system image: compile.jl compiles the parts that are used
# Functions are not removed: the compiler is there, and so is the source of the standard library.
set -e
from=$(cd "$1" && pwd -P); mkdir -p "$2/share/julia"; to=$(cd "$2" && pwd -P)
cp -a "$from/bin" "$from/etc" "$from/lib" "$from/libexec" "$from/LICENSE.md" "$to/"
cp -a "$from/share/julia/base" "$from/share/julia/stdlib" "$from/share/julia/Compiler" "$from/share/julia/terminfo" "$from/share/julia/cert.pem" "$to/share/julia/"
new=$to/new; mkdir "$new"; sys=$to/lib/julia/sys.so
image() { "$from/bin/julia" -g0 -C "${JULIA_CPU_TARGET:-generic}" --startup-file=no --pkgimages=no --threads=1 --output-o "$new/image.a" "$@" > "$new/log" 2>&1 || { tail -30 "$new/log" >&2; exit 1; }; }
link() { "$from/bin/julia" --startup-file=no -e 'Base.Linking.link_image(ARGS[1], ARGS[2])' "$new/image.a" "$1"; }
sed 's/^\( *\):LinearAlgebra,.*/\1# not LinearAlgebra/' "$from/share/julia/base/sysimg.jl" > "$new/sysimg.jl"
cd "$from/share/julia/base"
image Base_compiler.jl --buildroot "" --dataroot ../../; link "$new/compiler.so"
image --sysimage "$new/compiler.so" "$new/sysimg.jl" --buildroot "" --dataroot ../../; link "$new/base.so"
# --strip-metadata empties the documentation tables of the modules but leaves their names defined, and the next documented function in Main would fail. Without the names, Julia makes new tables.
image --strip-metadata --sysimage "$new/base.so" -e '
    foreach(m -> Base.delete_binding(m, Base.Docs.META), Base.Docs.modules); empty!(Base.Docs.modules)
    @eval Base.Linking link_image(path, out, err::IO = stderr, io::IO = stdout) = run(`$(link_image_cmd(path, out)) --strip-all`, Base.DevNull(), err, io)'
rm "$sys"; link "$sys"; cd "$to"; rm -r "$new"
# Not the .o and .a files in lib/julia: Julia links the code it compiles with them, and without their symbols that code crashes.
! command -v strip > /dev/null || find "$to/lib" -type f -name '*.so*' ! -name '*.debug' | while read -r f; do strip "$f"; done
# LinearAlgebra's libraries (OpenBLAS and SuiteSparse), the tests of the standard library, and a tool for macOS
rm -f "$to"/lib/julia/libopenblas* "$to"/lib/julia/libblastrampoline* "$to"/libexec/julia/dsymutil
for l in amd btf camd ccolamd cholmod colamd klu klu_cholmod ldl rbio spqr suitesparseconfig umfpack; do rm -f "$to/lib/julia/lib$l".so*; done
rm -rf "$to"/share/julia/stdlib/*/*/test "$to"/share/julia/stdlib/*/*/docs
"$to/bin/julia" --startup-file=no -e '"a documented function"
f() = VERSION; println("Julia ", f(), " for ", Sys.CPU_NAME)'
