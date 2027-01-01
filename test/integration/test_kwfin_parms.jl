# test_kwfin_parms.jl — the OPNEWC activity keywords in their plain and PARMS forms vs the strict live oracles FVS{v}_up.
#
# Every case runs the keyword plain (sn_<kw>) and with PARMS (sn_<kw>p; OPNEWC → OPEVAL at the consumer's OPGET):
#   fixdg / fixhtg   grincr.f:463-525 (raw OPNEW PRMS, consumer-side clamps; cycle-number dates)
#   htgstp           HTGSTOP/TOPKILL (htgstp.f, act 110/111; initre.f defaults, AVEPRB blank ⇒ 1)
#   fixmort          morts.f:781-808 (NP-dependent options; an all-kill FIXMORT ⇒ crown.f TPROB ≤ 0 bypass)
#   crnmult          crown.f CRNMULT (act 81); crnmult1: in the first cycle, where CRATET's CROWN fetches it for the missing crown ratios
#   resage           RESETAGE (resage.f, act 443: the LAST due activity; PARMS IDT=1)
#   yard             YARDLOSS (cuts.f:1457, act 203) — PARMS acts keep their input order among the cut cards (OPSORT)
#   prune            PRUNE (cuts.f:1870-2036, act 249) methods 1-7 + FMPRUN
#   fixcw / fixcw0   FIXCW (cwidth.f, act 90): ICYC-0 application without OPDONE, the inventory dead records (IREC2)
#   setsite          SETSITE (grincr.f:92, act 120) — PARMS evaluated at the top of GRINCR on the previous cycle's registers
#   ccadj / ccadjq   CCADJ (sstage.f UPDATECCCOEF, act 444; CCCOEF2 at SSTAGE(1)) + the THINCC DO-1100 last-tree PREM
#   thinqfa          THINQFA (ICFLAG 17, QFATAR from PARMS 7)
#   ak_prmfrost      PRMFROST (grincr.f:206-221, act 445) ⇒ ak/dgf.f LPERM
#   sn_ffe1..10      PARMS inside FMIN (fmin.f OPNEWC): MOISTURE+SIMFIRE (SIMFIRE placeholder until FMBURN's OPGET),
#                    FLAMEADJ, SALVAGE (FMSALV in CUTS), PILEBURN, FUELMOVE, DROUGHT, FMORTMLT (+ the plain FMORTMLT
#                    SPDECD/999 fix), FUELTRET+FMODLIST, FUELMODL — PRMS raw, the consumer's own limits
#   sn_estab         PARMS inside ESTAB (esin.f OPNEWC): PLANT / NATURAL (NATURAL's keyword-time flags)
# Goldens: make_goldens.py (FVS{sn,ak}_up 2026-12-23) — each .sum + SHA-256 of every output table + FVS_Error.

using Test, FVSjl, SQLite, SHA

const _KWP_DIR = joinpath(@__DIR__, "..", "fixtures", "kwfin_parms")
const _KWP_ALL = sort([f[1:end-7] for f in readdir(_KWP_DIR) if endswith(f, ".key.in")])
# KWP_ONLY="sn_prune,sn_fixcw0" runs a subset (mutation checks)
const _KWP_CASES = haskey(ENV, "KWP_ONLY") ? filter(in(split(ENV["KWP_ONLY"], ',')), _KWP_ALL) : _KWP_ALL
_kwp_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_kwp_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_kwp_field(v::Integer) = string(v)
_kwp_field(v::AbstractString) = String(v)
_kwp_field(::Missing) = "N"

function _kwp_table_hash(d, table)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $(join(cols, ','))")
        SHA.update!(ctx, Vector{UInt8}(join((_kwp_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _KWP_GOLD = Dict{String,Vector{Pair{String,String}}}()     # case => [table => hash] (every oracle table + FVS_Error)
for l in eachline(joinpath(_KWP_DIR, "tables.sha256"))
    c, t, h = split(l)
    push!(get!(_KWP_GOLD, String(c), Pair{String,String}[]), String(t) => String(h))
end

@testset "activity keywords plain + PARMS (OPNEWC/OPEVAL; base, FMIN, ESTAB) vs FVSsn_up / FVSak_up" begin
    @test length(_KWP_ALL) == 48
    d = mktempdir()
    for c in _KWP_CASES
        v = FVSjl.variant_from_code(uppercase(split(c, '_')[1]))
        key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
        write(key, replace(read(joinpath(_KWP_DIR, "$c.key.in"), String), "@OUT@" => out))
        cp(joinpath(_KWP_DIR, "$c.tre"), joinpath(d, "$c.tre"))
        sum_jl = cd(() -> FVSjl.run_keyfile(key; variant = v), d)
        gold = _kwp_rows(read(joinpath(_KWP_DIR, "$c.sum.save"), String))
        @test length(gold) >= 6
        @test (c, _kwp_rows(sum_jl)) == (c, gold)
        db = SQLite.DB(out)
        for (t, h) in _KWP_GOLD[c]
            @test (c, t, _kwp_table_hash(db, t)) == (c, t, h)
        end
        SQLite.close(db)
    end
    rm(d; recursive = true, force = true)
end
