# test_kwfin_misc.jl — keyword-reader and HABTYP error paths vs the strict live oracles FVS{v}_up.
#
#   sn_offblk   FFE / ESTAB / DM keywords OUTSIDE their FMIN / ESTAB / MISTOE block (SIMFIRE, POTFIRE, CARBREPT,
#               CARBCALC, FMORTMLT, SALVAGE, AUTALLY, NOSPROUT, INGROW, THRSHOLD, LEAVESP, MISTMULT, MISTOFF, NOAUTALY,
#               NOINGROW, NEWSPRED, DMAUTO, MISTPRT, MOISTURE, FUELMOVE, END): initre.f FNDKEY ⇒ FVS01 each, no effect
#   <v>_hab     ca/nc/so/oc/ws: STDINFO with a blank or given forest and an alpha / numeric habitat — HABTYP's KODFOR is 0
#               until a FORKOD ran and its R5HABT/PCOML text loop compares KARD2 as typed ⇒ FVS14 before PROCESS's FVS03
#   bc_hab      canada/bc/habtyp.f:173 — an unparseable BEC string (KARD(1)//KARD(2)) ⇒ FVS03
# FVS_Error is compared in its INSERT order. Goldens: test/fixtures/kwfin_misc/make_goldens.py (FVS{sn,ca,nc,so,oc,ws,bc}_up
# 2026-12-23) — each .sum (when written) + SHA-256 of every output table.

using Test, FVSjl, SQLite, SHA

const _KWM_DIR = joinpath(@__DIR__, "..", "fixtures", "kwfin_misc")
const _KWM_CASES = sort([f[1:end-7] for f in readdir(_KWM_DIR) if endswith(f, ".key.in")])
_kwm_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_kwm_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_kwm_field(v::Integer) = string(v)
_kwm_field(v::AbstractString) = String(v)
_kwm_field(::Missing) = "N"

function _kwm_table_hash(d, table)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    order = table == "FVS_Error" ? "rowid" : join(cols, ',')
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_kwm_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _KWM_GOLD = Dict{String,Vector{Pair{String,String}}}()
for l in eachline(joinpath(_KWM_DIR, "tables.sha256"))
    c, t, h = split(l)
    push!(get!(_KWM_GOLD, String(c), Pair{String,String}[]), String(t) => String(h))
end

@testset "keyword reader FVS01 + HABTYP FVS14/FVS03 vs FVS{v}_up" begin
    @test length(_KWM_CASES) == 7
    d = mktempdir()
    for c in _KWM_CASES
        v = FVSjl.variant_from_code(uppercase(split(c, '_')[1]))
        key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
        write(key, replace(read(joinpath(_KWM_DIR, "$c.key.in"), String), "@OUT@" => out))
        isfile(joinpath(_KWM_DIR, "$c.tre")) && cp(joinpath(_KWM_DIR, "$c.tre"), joinpath(d, "$c.tre"))
        sum_jl = cd(() -> FVSjl.run_keyfile(key; variant = v), d)
        sv = joinpath(_KWM_DIR, "$c.sum.save")
        isfile(sv) && @test (c, _kwm_rows(sum_jl)) == (c, _kwm_rows(read(sv, String)))
        db = SQLite.DB(out)
        for (t, h) in _KWM_GOLD[c]
            @test (c, t, _kwm_table_hash(db, t)) == (c, t, h)
        end
        SQLite.close(db)
    end
    rm(d; recursive = true, force = true)
end
