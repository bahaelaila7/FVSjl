# build.jl — makes the shared libraries that programs written for FVS's own (FVSie.so, FVSsn.so, …) load instead. See docs/guide/LIBRARY.md.
#
#     julia build/library/build.jl <output directory> [variant ...]
#
# A run needs about 6 GB of memory, gcc (or $CC) and, for the packages, the network. Only for Linux. The variants are compiled in processes of their own, 2 at the
# same time (FVSJL_JOBS), about 2 minutes and 3 GB of memory each.
#
# <output directory>/FVS<v>.so        exports the routines of FVSjl.LIB_CALLS; a few KB each
#                    fvsjl/lib        libfvsjl_call.so (fvsjl_call.c) and the Julia runtime
#                    fvsjl/share/julia   FVSjl with its tables, the packages it uses, and the compiled code of all of them
isempty(ARGS) && (println("usage: julia build.jl <output directory> [variant ...]"); exit(2))
Sys.islinux() || (println("The libraries can only be built on Linux."); exit(2))
const OUT = abspath(ARGS[1])
const HERE = @__DIR__
const ROOT = normpath(joinpath(HERE, "..", ".."))
const ALL = split("ak bc bm ca ci cr cs ec em ie kt ls nc ne oc on op pn sn so tt ut wc ws")
const VARIANTS = length(ARGS) > 1 ? lowercase.(ARGS[2:end]) : ALL        # compiled in advance; the others when a process first needs them
all(in(ALL), VARIANTS) || (println("unknown variant among: ", join(VARIANTS, " ")); exit(2))
const CC = get(ENV, "CC", "gcc")
const ROOTDIR = joinpath(OUT, "fvsjl")
ispath(ROOTDIR) && (println(ROOTDIR, " exists. Remove it, or choose another directory."); exit(2))
mkpath(OUT)

# The runtime, FVSjl and its packages, as in the container image (build/container).
const SHARE = joinpath(ROOTDIR, "share", "julia")
const TREE = joinpath(SHARE, "FVSjl")
const TARGET = get(ENV, "FVSJL_CPU_TARGET", "generic")                     # one processor type: Julia's usual four multiply the size
const WITH = ("JULIA_CPU_TARGET" => TARGET, "JULIA_DEPOT_PATH" => SHARE, "JULIA_LOAD_PATH" => nothing, "JULIA_PROJECT" => nothing)
run(addenv(`sh $(joinpath(HERE, "..", "container", "runtime.sh")) $(normpath(joinpath(Sys.BINDIR, ".."))) $ROOTDIR`, WITH...))
mkpath(TREE); foreach(f -> cp(joinpath(ROOT, f), joinpath(TREE, f)), ("src", "data", "Project.toml", "Manifest.toml", "LICENSE"))
julia(args...) = run(addenv(`$(joinpath(ROOTDIR, "bin", "julia")) --startup-file=no -g0 --project=$TREE $args`, WITH...))
withenv(() -> julia("-e", "using Pkg; Pkg.instantiate()"), "JULIA_PKG_PRECOMPILE_AUTO" => "0")
julia(joinpath(HERE, "..", "container", "compile.jl"))
prepare(v) = julia("-e", "using FVSjl; prepare_variant(ARGS[1]; library = true) || exit(1)", v)
prepare("ie"); asyncmap(prepare, setdiff(VARIANTS, ["ie"]); ntasks = parse(Int, get(ENV, "FVSJL_JOBS", "2")))      # ie holds what all variants share
julia(joinpath(HERE, "..", "container", "compile.jl"), "clean")
foreach(d -> rm(joinpath(SHARE, d); force = true, recursive = true), ("registries", "logs", "scratchspaces"))

# The C part.
run(`$CC -O2 -fPIC -shared -fvisibility=hidden -Wl,-z,nodelete -Wl,-soname,libfvsjl_call.so -o $(joinpath(ROOTDIR, "lib", "libfvsjl_call.so"))
     $(joinpath(HERE, "fvsjl_call.c")) -lpthread -ldl`)
const CALLS = let m = Module(:Calls)
    src = read(joinpath(ROOT, "src", "api", "library.jl"), String)
    i = findfirst("const LIB_CALLS", src); j = findnext(")]", src, last(i))
    Core.eval(m, Meta.parse(src[first(i):last(j)])); Core.eval(m, :LIB_CALLS)
end
const STUB = joinpath(ROOTDIR, "stub.c")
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
rm(STUB)
println("made ", length(ALL), " libraries in ", OUT, "; compiled in advance: ", join(VARIANTS, " "))
