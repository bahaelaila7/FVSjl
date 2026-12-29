# test_insects.jl — Douglas-fir beetle, mountain pine beetle and western spruce budworm (DEFOL) outbreaks through whole runs, vs FVS built
# with the insect models linked (the released programs link stubs): the outbreak decision before growth, the damage on the tripled list at
# full PROB acting on WK2, windthrow, stand-replacing keyword options, the budworm's carry-over between cycles and its effect on natural
# regeneration, with fire, thinning, NOTRIPLE, a 5-year cycle and mistletoe.
# Goldens: test/fixtures/insects/make_goldens.py — the .sum rows + SHA-256 of every output table.

using Test, FVSjl, SQLite, SHA

const _INS_DIR = joinpath(@__DIR__, "..", "fixtures", "insects")
const _INS_CASES = sort([f[1:end-7] for f in readdir(_INS_DIR) if endswith(f, ".key.in")])
_ins_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_ins_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_ins_field(v::Integer) = string(v)
_ins_field(v::AbstractString) = String(v)
_ins_field(::Missing) = "N"

function _ins_table_hash(d, table)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $(join(cols, ','))")
        SHA.update!(ctx, Vector{UInt8}(join((_ins_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _INS_GOLD = Dict{String,Vector{Pair{String,String}}}()
for l in eachline(joinpath(_INS_DIR, "tables.sha256"))
    c, t, h = split(l)
    push!(get!(_INS_GOLD, String(c), Pair{String,String}[]), String(t) => String(h))
end

# INSECTS_VARIANTS=IE,EM… runs part of the variants (one process per part when the suite is split)
const _INS_ONLY = lowercase.(filter(!isempty, split(get(ENV, "INSECTS_VARIANTS", ""), ',')))

@testset "insect outbreaks vs FVS{v} with the insect models linked" begin
    @test length(_INS_CASES) == 48
    d = mktempdir()
    for c in _INS_CASES
        vc = String(split(c, '_')[1])
        isempty(_INS_ONLY) || vc in _INS_ONLY || continue
        key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db"); db_in = joinpath(d, "$vc.db")
        own = joinpath(_INS_DIR, "$(vc)_stands.db")
        isfile(db_in) || cp(isfile(own) ? own : joinpath(_INS_DIR, "..", "tiered", vc, "stands.db"), db_in)
        write(key, replace(read(joinpath(_INS_DIR, "$c.key.in"), String), "@OUT@" => out, "@IN@" => db_in))
        sum_jl = FVSjl.run_keyfile(key; variant = FVSjl.variant_from_code(uppercase(vc)))
        @test (c, _ins_rows(sum_jl)) == (c, _ins_rows(read(joinpath(_INS_DIR, "$c.sum.save"), String)))
        db = SQLite.DB(out)
        for (t, h) in _INS_GOLD[c]
            @test (c, t, _ins_table_hash(db, t)) == (c, t, h)
        end
        SQLite.close(db)
    end
    rm(d; recursive = true, force = true)
end
