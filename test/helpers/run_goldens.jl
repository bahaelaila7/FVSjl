# Helpers of the tests that compare a whole FVSjl run with a stored reference run: the main report and other text files with version, date
# and time masked (as `mask` in the make_goldens.py scripts), and each output table as a hash over its sorted rows (as `table_hash` there).
using FVSjl, SQLite, SHA

rg_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
rg_field(v::Integer) = string(v)
rg_field(v::AbstractString) = String(v)
rg_field(::Missing) = "N"

function rg_table_hash(d, table)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    q = join(("\"$c\"" for c in cols), ',')                             # a name can begin with a digit
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $q from $table order by $q")
        SHA.update!(ctx, Vector{UInt8}(join((rg_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

rg_mask(t) = join((rstrip(replace(l, r"\d\d-\d\d-\d{4}|\d\d:\d\d:\d\d|RV:\S+|VERSION (?:(?:ON|BC) \()?[0-9a-f]{8}" => "#")) for l in split(t, '\n')), '\n')

"tables.sha256 of a fixture folder: case => [table => hash]."
function rg_gold(file)
    gold = Dict{String,Vector{Pair{String,String}}}()
    for l in eachline(file)
        c, t, h = split(l)
        push!(get!(gold, String(c), Pair{String,String}[]), String(t) => String(h))
    end
    return gold
end

"First line in which `a` differs from the gzipped text `gz`: (number, that line of `a`), (nothing, \"\") if none does."
function rg_first_diff(a::AbstractString, gz)
    x = split(a, '\n'); y = split(read(`gzip -dc $gz`, String), '\n')
    k = findfirst(i -> get(x, i, nothing) != get(y, i, nothing), 1:max(length(x), length(y)))
    return k, k === nothing ? "" : String(get(x, k, ""))
end
