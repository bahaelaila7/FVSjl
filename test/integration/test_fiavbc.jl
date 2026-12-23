# test_fiavbc.jl — FIAVBC (initre.f opt 147, LFIANVB: the NVEL NSVB volume / biomass / carbon path) vs the strict live
# oracles FVS{v}_up. Every case thins once and COMPUTEs the event-monitor biomass/carbon variables (B*, A*, R*).
#
#   sn_tre    SN tree file: NVBC cubic + R8 BF call (BFPFLG 0), the R8 10-ft rules, intree.f's stale-ITH DECAYCD on the
#             file's dead records, FVS_FIAVBC_Summary (RmvCode 1 + 2) / TreeList / CutList / ATRTList, InvReference 'FIA'
#   sn_db     SN FIA stand (DSNin: CULL, DECAYCD, ECOREGION division)
#   sn_merch  FIAVBC cards: field 1 = 0, species WO all six cubic standards, SO TOPD only (initre.f:6164-6315 + :440-462
#             defaults for the fields still <= 0); short WO (12"x11', 14"x20' board HT1PRD 9.4, 16"x18') and a 14" WO
#             top-killed at 8 ft (the R8 10-ft rules, fvsvol.f:342-345/504-507); YARDLOSS before the thin (cuts.f:1382,
#             :1688-1702 PREM2 = PREM - DSNG - SSNG on the merch/sawlog removals, PREM on the above-ground ones)
#   ne_card   FIAVBC card setting SCFMIND/SCFTOPD/SCFSTMP = NE's BFMIND/BFTOPD/BFSTMP: still two NVEL calls (fvsvol.f:245-251
#             BFPFLG needs VEQNNB = VEQNNC, never true under FIAVBC)
#   sn_nofia  VBCSUMDB/VBCTRLDB/VBCCUTDB/VBCATRDB without FIAVBC ⇒ FVS52 at every writer call, no FIAVBC tables
#   ne_db, cs_db, ls_db   region-9 Clark builds: NVBC cubic, separate board call (BFPFLG 0), eastern MCFV = PULPV + SCFV
#   ie_db, pn_db          western builds: the variant board call on BFTOPD/BFSTMP, NVBC cubic + biomass (PN: IREGN remap).
#             pn_db writes no FVS_CutList/FVS_ATRTList: their DG column on this stand's cycle-1 thin differs from
#             FVSpn_up with or without FIAVBC (a pre-existing PN gap, not FIAVBC); FVS_FIAVBC_CutList/ATRTList are compared.
# Goldens: test/fixtures/fiavbc/make_goldens.py (FVS{sn,ne,cs,ls,ie,pn}_up 2026-12-23) — each .sum + SHA-256 of every output
# table; the DSNin stands come from the tiered fixtures (make_stand_dbs.py).

using Test, FVSjl, SQLite, SHA

const _FVB_DIR = joinpath(@__DIR__, "..", "fixtures", "fiavbc")
const _FVB_CASES = sort([f[1:end-7] for f in readdir(_FVB_DIR) if endswith(f, ".key.in")])
_fvb_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_fvb_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_fvb_field(v::Integer) = string(v)
_fvb_field(v::AbstractString) = String(v)
_fvb_field(::Missing) = "N"

function _fvb_table_hash(d, table)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    order = table == "FVS_Error" ? "rowid" : join(cols, ',')
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_fvb_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _FVB_GOLD = Dict{String,Vector{Pair{String,String}}}()
for l in eachline(joinpath(_FVB_DIR, "tables.sha256"))
    c, t, h = split(l)
    push!(get!(_FVB_GOLD, String(c), Pair{String,String}[]), String(t) => String(h))
end

function _fvb_setup(d, c; edit = identity)
    key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
    write(key, edit(replace(read(joinpath(_FVB_DIR, "$c.key.in"), String), "@OUT@" => out)))
    for ext in (".tre", ".stand.db")
        isfile(joinpath(_FVB_DIR, c * ext)) && cp(joinpath(_FVB_DIR, c * ext), joinpath(d, c * ext); force = true)
    end
    return key, out
end

@testset "FIAVBC NSVB volume/biomass/carbon vs FVS{v}_up" begin
    @test length(_FVB_CASES) == length(_FVB_GOLD) >= 8
    d = mktempdir()
    for c in _FVB_CASES
        v = FVSjl.variant_from_code(uppercase(split(c, '_')[1]))
        key, out = _fvb_setup(d, c)
        sum_jl = cd(() -> FVSjl.run_keyfile(key; variant = v), d)
        @test (c, _fvb_rows(sum_jl)) == (c, _fvb_rows(read(joinpath(_FVB_DIR, "$c.sum.save"), String)))
        db = SQLite.DB(out)
        for (t, h) in _FVB_GOLD[c]
            @test (c, t, _fvb_table_hash(db, t)) == (c, t, h)
        end
        SQLite.close(db)
    end
    rm(d; recursive = true, force = true)
end

# What stays unported refuses the run with a precise message (never a silent fallback): a woodland species' NSVB volume
# (VOLINITNVB → VOLINIT + WOODLAND_BIO), FIAVBC under the Fire and Fuels Extension (fmsvol.f NSVB snag volumes), and the
# ORGANON / BC / ON builds (organon/vols.f, canada vols.f).
@testset "FIAVBC unported paths refuse" begin
    d = mktempdir()
    err(f) = try f(); nothing catch e; e end
    # IE stand 3356357010690 carries MM / PI / JU woodland records
    key, _ = _fvb_setup(d, "ie_db"; edit = k -> replace(k, "3285544010690" => "3356357010690"))
    cp(joinpath(_FVB_DIR, "ie_wdl.stand.db"), joinpath(d, "ie_db.stand.db"); force = true)
    e = err(() -> cd(() -> FVSjl.run_keyfile(key; variant = FVSjl.InlandEmpire()), d))
    @test e isa ErrorException && occursin("woodland species", e.msg) && occursin("FIAVBC", e.msg)
    # FFE active (FMIN … END) with FIAVBC
    key, _ = _fvb_setup(d, "sn_tre"; edit = k -> replace(k, "\nECHOSUM" => "\nFMIN\nEND\nECHOSUM"; count = 1))
    e = err(() -> cd(() -> FVSjl.run_keyfile(key; variant = FVSjl.Southern()), d))
    @test e isa ErrorException && occursin("Fire and Fuels Extension", e.msg)
    rm(d; recursive = true, force = true)
end
