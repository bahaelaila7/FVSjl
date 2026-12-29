# build.jl — makes the shared libraries that programs written for FVS's own (FVSie.so, FVSsn.so, …) load instead. See docs/guide/LIBRARY.md.
#
#     julia build/library/build.jl <output directory> [variant ...]
#
# A run needs about 14 GB of memory and a quarter to half an hour, gcc (or $CC), and, the first time, the network: PackageCompiler is not a
# dependency of FVSjl and is added to an environment of its own, <output directory>/.build.
#
# <output directory>/FVS<v>.so        exports the routines of FVSjl.LIB_CALLS; a few KB each
#                    fvsjl/lib        libfvsjl_call.so (fvsjl_call.c), libfvsjl.so (FVSjl compiled) and the Julia runtime
#                    fvsjl/data       the coefficient tables
using Pkg
isempty(ARGS) && (println("usage: julia build.jl <output directory> [variant ...]"); exit(2))
Sys.islinux() || @warn "only tried on Linux"
const OUT = abspath(ARGS[1])
const HERE = @__DIR__
const ROOT = normpath(joinpath(HERE, "..", ".."))
const ALL = split("ak bc bm ca ci cr cs ec em ie kt ls nc ne oc on op pn sn so tt ut wc ws")
const VARIANTS = length(ARGS) > 1 ? lowercase.(ARGS[2:end]) : ALL        # compiled in advance; the others when a process first needs them
all(in(ALL), VARIANTS) || (println("unknown variant among: ", join(VARIANTS, " ")); exit(2))
const CC = get(ENV, "CC", "gcc")
const WORK = joinpath(OUT, ".build")
mkpath(WORK)

# The package to compile, with FVSjl as it is in this tree.
const PKG = joinpath(WORK, "FVSjlLib")
rm(PKG; force = true, recursive = true); cp(joinpath(HERE, "FVSjlLib"), PKG)
Pkg.activate(PKG); Pkg.develop(path = ROOT); Pkg.instantiate()
Pkg.activate(joinpath(WORK, "tools"))
haskey(Pkg.project().dependencies, "PackageCompiler") || Pkg.add(name = "PackageCompiler", version = "2")
using PackageCompiler

const ROOTDIR = joinpath(OUT, "fvsjl")
ENV["FVSJL_LIB_VARIANTS"] = join(VARIANTS, " ")
create_library(PKG, ROOTDIR; lib_name = "fvsjl", precompile_execution_file = joinpath(HERE, "workload.jl"), incremental = true, force = true,
               # one processor target: the usual four multiply the size of the library and the memory of the build
               cpu_target = get(ENV, "FVSJL_CPU_TARGET", "generic"), sysimage_build_args = `--strip-metadata`,
               compress_sysimage = VERSION >= v"1.13",        # four fifths of the file is data that Julia unpacks when it loads the library
               include_transitive_dependencies = true)
cp(joinpath(ROOT, "data"), joinpath(ROOTDIR, "data"); force = true)
# Names of internal symbols, a fifth of the file; nothing that runs is removed.
Sys.which("strip") === nothing || run(`strip $(joinpath(ROOTDIR, "lib", "libfvsjl.so"))`)

# The C part.
run(`$CC -O2 -fPIC -shared -fvisibility=hidden -Wl,-z,nodelete -Wl,-soname,libfvsjl_call.so -o $(joinpath(ROOTDIR, "lib", "libfvsjl_call.so"))
     $(joinpath(HERE, "fvsjl_call.c")) -lpthread -ldl`)
const CALLS = let m = Module(:Calls)
    src = read(joinpath(ROOT, "src", "api", "library.jl"), String)
    i = findfirst("const LIB_CALLS", src); j = findnext(")]", src, last(i))
    Core.eval(m, Meta.parse(src[first(i):last(j)])); Core.eval(m, :LIB_CALLS)
end
const STUB = joinpath(WORK, "stub.c")
open(STUB, "w") do io
    println(io, "/* made by build.jl from FVSjl.LIB_CALLS */\nextern void fvsjl_call(const char *, int, void **);")
    for (k, (name, n)) in enumerate(CALLS)
        a = ["a$i" for i in 1:n]
        println(io, "void $name(", join("void *" .* a, ", "), ") { void *v[] = {", join(a, ", "), "}; fvsjl_call(VARIANT, $k, v); }")
    end
end
for v in ALL
    run(`$CC -O2 -fPIC -shared -DVARIANT=\"$v\" -Wl,-rpath,\$ORIGIN/fvsjl/lib -o $(joinpath(OUT, "FVS$v.so")) $STUB -L$(joinpath(ROOTDIR, "lib")) -lfvsjl_call`)
end
println("made ", length(ALL), " libraries in ", OUT, "; compiled in advance: ", join(VARIANTS, " "))
