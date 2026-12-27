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
#   ie_db, pn_db          western builds: the variant board call on BFTOPD/BFSTMP, NVBC cubic + biomass (PN: IREGN remap);
#             pn_db's FVS_CutList/ATRTList carry the cycle-1 DO-220 DG (dbscuts.f:207) of the western DUB variants
#   ut_wdl, ut_wdl2, cr_wdl, tt_wdl   woodland species (fvsvol.f NATCRS → VOLINITNVB → VOLINIT on the cruise equation
#             (CHOJNACKY15_30 / DVEST R2OLDV, R3D2HV, R4D2H MSTEM) + WOODLAND_BIO / CHO_WDBK; ie/vols.f:250-258 woodland
#             merch = 0; VOLINIT's DBH<1 ERRFLAG 3); ut_wdl2 has dead and cull records; cr_wdl is state 4 (IREGN 3)
#   ut_wdl6, ut_wdl41     the UT woodland stand moved to state 6 / 41 (woodland IREGN 5 / 6, regions 5-6 CV15·WDSG) with
#             top-killed (BRKHT), dead (HISTORY 8, DECAYCD) and cull woodland records (make_stand_dbs.py MODS)
#   sn_ffe, ie_ffe, ne_ffe, ut_ffe   FIAVBC under the Fire and Fuels Extension: fmsvol.f FMSVL2 → NATCRS (METHC 10)
#             snag/stem volumes, SALVAGE (fmsalv.f LMERCH harvested products) + SIMFIRE, the carbon reports
#   {ak,cr,ec,ie,oc,op,wc,ws}_m, _m2, cr_n   several stands in one run, FIAVBC in some of them: what the stand before leaves behind
#             (SCFV, the merchantable tops, METHC), the ecological province, the CR DVE and woodland equations
#   so_def, so_f, so_fd, so_fdd, so_mbn, so_sn   SO: defect cards, the fire model's first year (DECAYX, HTX), snags
#   {ie,cr,wc,ec,ak}_tk   TOPKILL and HTGSTOP: the reduced crown is stored as -ICR and CROWN keeps it (every crown.f); the
#             permanent-kill test uses the variant's own BRATIO (htgstp.f:80); then a SIMFIRE, under FIAVBC
# Goldens: test/fixtures/fiavbc/make_goldens.py (FVS{sn,ne,cs,ls,ie,pn,ut,cr,tt}_up 2026-12-23) — each .sum + SHA-256 of every output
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

# nsvb.f:181-195 (the 4-digit-species VOLEQ reset) — no FVS build reaches it (NVBEQDEF writes 'NVB'//division//
# ADJUSTL(I4 FIAJSP) and every blkdat FIAJSP is ≤ 3 digits), so it is validated against NVBC itself: nvbc_drv.f, linked
# against the strict SN oracle's objects by make_goldens.py, calls NVBC on these VOLEQ/FIASPCD pairs for both cruise types
# (SPCD from VOLEQ cols 8-11 > 999 ⇒ 'NVB000000'//JKSPGRP; < 100 / ≥ 100 ⇒ the 10-character form; FIASPCD 2042 ⇒ 42).
@testset "FIAVBC NVBC 4-digit-species VOLEQ vs nsvb.f (nvbc_drv)" begin
    gold = readlines(joinpath(_FVB_DIR, "nvbc_drv.golden"))
    eqs = ["NVB02300122", "NVB02300122", "NVB02300095", "NVB02302042", "NVB02302042", "NVB00001122"]
    sps = [0, 122, 0, 0, 2042, 0]
    hx(x::Float32) = uppercase(string(reinterpret(UInt32, x); base = 16, pad = 8))
    @test length(gold) == 12
    k = 0
    for ct in ('I', 'F'), j in 1:6
        k += 1
        bio = zeros(Float32, 15)
        r = FVSjl.nvbc_fia!(bio, eqs[j], 9, 14.3f0, 81f0, 4f0, 4f0, 1f0, "01", 0f0, 'L', 0f0, 0f0, 0, sps[j]; ctype = ct)
        g = split(gold[k])                                   # CTYPE EQ FIASPCD VOLEQ' ERRFLG VOL1 VOL4 VOL7 HT1 HT2 DRYBIO×15
        @test (ct, eqs[j], sps[j]) == (only(g[1]), g[2], parse(Int, g[3]))
        @test g[5] == "0"
        @test hx.(Float32[r[1], r[2], r[3], r[4], r[5], bio...]) == g[6:end]
    end
end
