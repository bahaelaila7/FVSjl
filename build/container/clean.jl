# julia --project=<environment> clean.jl [final]: the last step of the container image and of the shared libraries. It removes, from the first folder of
# JULIA_DEPOT_PATH and from this Julia, what no run needs:
#   - the code of packages that are dependencies but are never loaded, such as the package manager (44 MB)
#   - the copy of the source text in the compiled files (the source itself is there)
#   - tests of the packages, programs and C headers of the binary packages, and what belongs to LinearAlgebra
#   - "final": also the linker. After that no package can be added; Julia still compiles every function in memory.
using TOML
const DEPOT = first(DEPOT_PATH); const JULIA = normpath(joinpath(Sys.BINDIR, "..")); const CODE = joinpath(DEPOT, "compiled", "v$(VERSION.major).$(VERSION.minor)")
gone(paths...) = foreach(p -> rm(p; force = true, recursive = true), paths)
under(d) = isdir(d) ? readdir(d; join = true) : String[]
size_of(d) = sum(filesize(joinpath(r, f)) for (r, _, fs) in walkdir(d) for f in fs if !islink(joinpath(r, f)); init = 0)
before = size_of(DEPOT) + size_of(JULIA)

top = unique(["FVSjl", TOML.parsefile(Base.active_project())["name"]])                    # the app loads FVSjl later than itself
used = split(read(`$(Base.julia_cmd()) --project=$(Base.active_project()) -g0 -e "using $(join(top, ", ")); print(join((k.name for k in keys(Base.loaded_modules)), ' '))"`, String))
"YAML" in used || error("the packages of FVSjl were not loaded: ", used)
for d in under(CODE)
    basename(d) in used || startswith(basename(d), "FVSjl") || (println("never loaded: ", basename(d)); gone(d))
end

"The compiled file without its source text, as Julia writes it when there is none (position 0). The last eight bytes are checksums: of the .so file, and of all before."
function without_text(f)
    pos = open(io -> (Base.isvalid_cache_header(io); Base.parse_cache_header(io, f)[4]), f); pos == 0 && return
    b = read(f); n = collect(reinterpret(UInt8, [Int64(pos)])); at = findall(n, @view b[1:pos])
    length(at) == 1 || (println("kept its source text: ", basename(dirname(f))); return)
    b[only(at)] .= 0x00; head = [b[1:pos]; b[end-7:end-4]]
    write(f, head, Base._crc32c(head))
    open(Base.isvalid_file_crc, f) || error("$f is damaged")
end
foreach(d -> foreach(without_text, filter(endswith(".ji"), under(d))), under(CODE))

for p in under(joinpath(DEPOT, "packages")), v in filter(isdir, under(p)); gone(joinpath(v, "test"), joinpath(v, "docs"), joinpath(v, "benchmark")); end
for a in filter(isdir, under(joinpath(DEPOT, "artifacts"))); gone(joinpath(a, "bin"), joinpath(a, "include"), joinpath(a, "share")); end
gone(joinpath.(DEPOT, ("registries", "logs", "scratchspaces"))...)
const LIB = joinpath(JULIA, "lib", "julia"); const STD = only(under(joinpath(JULIA, "share", "julia", "stdlib")))
gone(joinpath.(STD, ("LinearAlgebra", "SparseArrays", "SuiteSparse", "OpenBLAS_jll", "libblastrampoline_jll", "SuiteSparse_jll"))...)
gone(filter(f -> occursin(r"^lib(gfortran|quadmath|gomp)\.", basename(f)), under(LIB))...)             # only OpenBLAS uses them
if "final" in ARGS
    gone(joinpath.(JULIA, "libexec", "julia", ("lld", "7z"))..., filter(f -> occursin(r"\.(o|a)$|^lib(git2|ssh2)\.", basename(f)), under(LIB))...)
end
println("removed ", round(Int, (before - size_of(DEPOT) - size_of(JULIA)) / 1e6), " MB")
