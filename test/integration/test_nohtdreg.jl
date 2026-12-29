# test_nohtdreg.jl — NOHTDREG keyword (sn keyword option 60): HT-DBH (LHTDRG) regression-calibration control.
#
# FVS logic (sn option-60 handler, initre.f:2605-2674): field 2 > 0 INVOKES the per-species height-diameter
# calibration (LHTDRG=.TRUE.); blank/zero SUPPRESSES it (= the SN default, grinit.f:104 LHTDRG=.FALSE.). Field 1
# is the species (SPDECD): <0 group / 0 or blank = all / >0 one. BOTH paths are now ported:
#   • SUPPRESS/default leaves LHTDRG=.FALSE. (jl's default Curtis-Arney HTDBH dub) — identical to no keyword;
#   • INVOKE sets ht_drag_sp[sp]=true; `dub_missing_heights!` then fits the Wykoff HT-DBH intercept AA from the
#     species' measured-height trees (cratet.f:292-335) and dubs missing heights with the calibrated Wykoff curve.
# Validated bit-exact at the dub cycle vs live FVSsn (see the nohtdreg_cal integration test below).

using Test, FVSjl

@testset "NOHTDREG → HT-DBH (LHTDRG) calibration control" begin
    mkrec(f1, f2) = begin
        fields = fill("", 12); values = zeros(Float32, 12); present = falses(12)
        fields[1] = f1; values[1] = something(tryparse(Float32, f1), 0f0); present[1] = true
        if f2 !== nothing
            fields[2] = string(f2); values[2] = Float32(f2); present[2] = true
        end
        FVSjl.KeywordRecord("NOHTDREG", "", fields, values, present, 1, FVSjl.KW_OK, 0)
    end

    # SUPPRESS / default form (field 2 blank or 0): LHTDRG stays FALSE for all species.
    s = FVSjl.StandState(FVSjl.Southern())
    FVSjl.kw_nohtdreg!(s, mkrec("0", nothing))
    @test !any(s.control.ht_drag_sp)
    FVSjl.kw_nohtdreg!(s, mkrec("0", 0))
    @test !any(s.control.ht_drag_sp)

    # INVOKE all species (field 1 = 0, field 2 > 0): LHTDRG TRUE everywhere.
    FVSjl.kw_nohtdreg!(s, mkrec("0", 1))
    @test all(s.control.ht_drag_sp)
    # SUPPRESS again resets.
    FVSjl.kw_nohtdreg!(s, mkrec("0", nothing))
    @test !any(s.control.ht_drag_sp)

    # INVOKE a single species (field 1 = a species code) flags only that species.
    s2 = FVSjl.StandState(FVSjl.Southern()); FVSjl.init_blockdata!(s2, s2.variant)      # the species codes SPDECD compares with
    idx = Int(first(FVSjl.resolve_species("SM", s2.variant, s2.species, s2.coef)))
    if idx > 0
        FVSjl.kw_nohtdreg!(s2, mkrec("SM", 1))
        @test s2.control.ht_drag_sp[idx]
        @test count(s2.control.ht_drag_sp) == 1
    end

    # NOHTDREG must be RECOGNIZED by the dispatcher (not flagged as an unrecognized/silent-gap keyword).
    @test !("NOHTDREG" in s.control.unrecognized_keywords)
end

# INVOKE form end-to-end vs the strict oracles: SN nohtdreg_cal (carbon_snt + `NOHTDREG 0 1`) and the shipped CS/LS/NE
# test stands with `NOHTDREG 0 1` after every STDINFO/DESIGN. Every .sum row and column is asserted BIT-EXACT against the
# strict oracle's .sum (goldens = FVS{sn,cs,ls,ne}_up output, 2026-12-23, /workspace/.postswap/broken7/{nhd,nhdx}).
# Mechanisms exercised: cratet.f's Wykoff intercept fit + calibrated dub with HT2 as SITSET/BLOCKDATA leave it
# (eastern_wykoff_sp), and regent.f's Wykoff small-tree DBH branch for IABFLG≠1 species (regent_wykoff_dk) — the
# latter was unported until 2026-12-23 (SN drifted from cycle 1: 1990 accretion 125 vs 126; CS/LS/NE crashed with
# KeyError :wykoff_ht2). The earlier "shared DGSCOR tail" attribution of the SN drift was wrong: without NOHTDREG
# the same stand is bit-exact, and the drift was the unported regent.f:294-332 branch.
const _NHD_DIR = joinpath(@__DIR__, "..", "harness", "scenarios")
const _NHD_SHIPPED = "/workspace/ForestVegetationSimulator/tests"
_nhd_rows(t) = [split(strip(l)) for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", strip(l))]

@testset "NOHTDREG invoke form vs strict oracle .sum (SN/CS/LS/NE)" begin
    cases = (("nohtdreg_cal", FVSjl.Southern(), nothing),
             ("nohtdreg_cs", FVSjl.CentralStates(), "FVScs/cst01.tre"),
             ("nohtdreg_ls", FVSjl.LakeStates(), "FVSls/lst01.tre"),
             ("nohtdreg_ne", FVSjl.Northeast(), "FVSne/net01.tre"))
    for (name, v, shipped) in cases
        key = joinpath(_NHD_DIR, name * ".key"); sav = joinpath(_NHD_DIR, name * ".sum.save")
        tre = joinpath(_NHD_DIR, name * ".tre")
        shipped !== nothing && !isfile(tre) && isfile(joinpath(_NHD_SHIPPED, shipped)) &&
            cp(joinpath(_NHD_SHIPPED, shipped), tre)                       # materialise the (gitignored) .tre
        if !isfile(key) || !isfile(sav) || !isfile(tre)
            @test_skip "$name scenario not available"; continue
        end
        @testset "$name" begin
            jl = _nhd_rows(FVSjl.run_keyfile(key; variant = v, faithful = true)); ft = _nhd_rows(read(sav, String))
            @test length(jl) == length(ft) > 0
            @test all(jl[k] == ft[k] for k in 1:min(length(jl), length(ft)))   # every row, every column, exact
        end
    end
    # NON-VACUOUS: the calibration changes the SN result (vs the same stand without NOHTDREG, also bit-exact vs live).
    key = joinpath(_NHD_DIR, "nohtdreg_cal.key")
    if isfile(key)
        notc = tempname() * ".key"
        write(notc, join(filter(l -> !startswith(strip(l), "NOHTDREG"), readlines(key)), "\n") * "\n")
        cp(joinpath(_NHD_DIR, "nohtdreg_cal.tre"), replace(notc, ".key" => ".tre"); force = true)
        dflt = _nhd_rows(FVSjl.run_keyfile(notc; faithful = true))
        cal = _nhd_rows(read(joinpath(_NHD_DIR, "nohtdreg_cal.sum.save"), String))
        @test dflt[1][9] != cal[1][9]                       # the 1990 dub volume differs (TCuFt 1368 vs 1358)
    end
end
