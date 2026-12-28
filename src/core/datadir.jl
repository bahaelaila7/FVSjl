# datadir.jl — where the coefficient tables are found at run time: `data/` beside `src/`, or, in the compiled library (build/library), the
# directory that `set_root!` names. Paths are therefore never kept as constants, only `DataDir`s.

const _ROOT = Ref(normpath(joinpath(@__DIR__, "..", "..")))
"The path of a file or directory under `data/`."
data_path(parts::AbstractString...) = joinpath(_ROOT[], "data", parts...)

"A variant's directory under `data/`; `joinpath(d, file)` is the path of a file in it."
struct DataDir
    name::String
end
Base.joinpath(d::DataDir, parts::AbstractString...) = data_path(d.name, parts...)

"`dir` holds `data/` and `deps/libfvsmath`: for a program that carries FVSjl compiled, away from its source."
function set_root!(dir::AbstractString)
    _ROOT[] = abspath(dir)
    FMath.load!(joinpath(_ROOT[], "deps"))
    return
end
