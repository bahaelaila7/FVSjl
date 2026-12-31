# test_crnmult_oracle.jl — the CRNMULT crown-change multiplier (initre.f option 96 → each variant's crown.f) vs the strict oracles.
#
# Every key carries two activities:
#   CRNMULT 0     ALL 0.7 0.0 20.0 1.0   date ≤ 0 ⇒ fires in EVERY cycle (opexpn.f:93-100). Band [0, 20"]; DUB FLAG ⇒
#                                         ICFLG=1, so crown.f statement 60 reverts CRNMLT to 1 after the LSTART pass.
#   CRNMULT INV+10 ALL 1.5 5.0 (blank)   dated; band low 5", blank upper ⇒ DHI unchanged (crown.f PRM(4)>0 rule).
# What it exercises:
#   - the activity replay in crn_mult_band (date-ordered firings, every-cycle copies, persistence);
#   - stmt 41 CHG·CRNMLT in the band, the 9052 LSTART/ICR=0 dub ×CRNMLT, and the ICRI<10 bumps gated on the raw
#     CRNMLT==1;
#   - the DUB-FLAG reset, which happens only if CRATET ran the LSTART CROWN — `IF(MISSCR) CALL CROWN`, every
#     cratet.f. The shipped keys have missing crowns (reset); the ON FIA stands have none (multiplier persists);
#   - BC/ON: DBH limits converted cm → in.
# Goldens: 2026-12-23 strict FVS{v}_up. ON uses the private fvs-18 build: upstream canada/on/crown.f never sets
# ISPCC=INT(PRM(1)), so any CRNMULT SIGSEGVs (upstream report fvs-18). NE/ON growth does not read the crown ratio, so
# their .sum cannot see CRNMULT; they are checked per tree record (FVS_TreeList PctCr/DBH/Ht).

using Test, FVSjl, SQLite

const _CRN_DIR = joinpath(@__DIR__, "..", "fixtures", "crnmult")
const _CRN_SHIPPED = "/workspace/ForestVegetationSimulator/tests"
const _CRN_TIERED = joinpath(@__DIR__, "..", "fixtures", "tiered")
const _CRN_ONLY = Regex(get(ENV, "CRNMULT_ONLY", ""))      # CRNMULT_ONLY="^ls" runs a part
_crn_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_crn_var(c) = c == "sn" ? FVSjl.Southern() : c == "ne" ? FVSjl.Northeast() : c == "cs" ? FVSjl.CentralStates() :
              c == "ls" ? FVSjl.LakeStates() : FVSjl.variant_from_code(uppercase(c))
_crn_strip(key) = replace(read(key, String), r"CRNMULT[^\n]*\n" => "")

# A temp copy of a shipped-test key with its .tre materialised (CR stripped, as the oracle read it).
function _crn_shipped_key(v, name = v)
    key = joinpath(_CRN_DIR, "shipped", "$name.key"); tre = joinpath(_CRN_SHIPPED, "FVS$v", "$(v)t01.tre")
    (isfile(key) && isfile(tre)) || return nothing
    d = mktempdir(); k = joinpath(d, "$name.key")
    cp(key, k); write(joinpath(d, "$name.tre"), replace(read(tre, String), "\r" => ""))
    return k
end
# A temp FIA key pointing its DSNin at the tiered stands.db.
function _crn_fia_key(v, cn; dsnout = nothing)
    db = joinpath(_CRN_TIERED, v, "stands.db"); tmpl = joinpath(_CRN_DIR, "fia", "$(v)_$cn.key")
    (isfile(db) && isfile(tmpl)) || return nothing
    txt = replace(read(tmpl, String), "@DB@" => db)
    dsnout === nothing || (txt = replace(txt, "@OUT@" => dsnout))
    k = joinpath(mktempdir(), "$cn.key"); write(k, txt)
    return k
end

@testset "CRNMULT vs strict oracle: shipped t01 stand, .sum (22 variants)" begin
    for sav in sort(filter(f -> endswith(f, ".sum.save"), readdir(joinpath(_CRN_DIR, "shipped"))))
        v = replace(sav, ".sum.save" => "")
        occursin(_CRN_ONLY, v) || continue
        key = _crn_shipped_key(v)
        key === nothing && (@test_skip "$v shipped fixture missing"; continue)
        @testset "$v" begin
            jl = _crn_rows(FVSjl.run_keyfile(key; variant = _crn_var(v)))
            ft = _crn_rows(read(joinpath(_CRN_DIR, "shipped", sav), String))
            @test length(jl) == length(ft) > 0
            @test jl == ft
            if v in ("sn", "pn", "oc", "op", "ws")   # non-vacuous: without CRNMULT the projection differs
                write(key, _crn_strip(key))
                @test _crn_rows(FVSjl.run_keyfile(key; variant = _crn_var(v))) != ft
            end
        end
    end
end

@testset "CRNMULT vs strict oracle: FIA stands, .sum (BC + western + SN)" begin
    for sav in sort(filter(f -> endswith(f, ".sum.save"), readdir(joinpath(_CRN_DIR, "fia"))))
        v, cn = split(replace(sav, ".sum.save" => ""), "_"; limit = 2)
        occursin(_CRN_ONLY, v) || continue
        key = _crn_fia_key(v, cn)
        key === nothing && (@test_skip "$v $cn fixture missing"; continue)
        @testset "$v $cn" begin
            jl = _crn_rows(FVSjl.run_keyfile(key; variant = _crn_var(v)))
            ft = _crn_rows(read(joinpath(_CRN_DIR, "fia", sav), String))
            @test length(jl) == length(ft) > 0
            @test jl == ft
        end
    end
end

# Per-record (Year, TreeId, TreeIndex) → (PctCr, DBH, Ht) from an FVS_TreeList* table / a golden CSV.
function _crn_tl_db(db)
    d = SQLite.DB(db)
    tb = first(r.name for r in SQLite.DBInterface.execute(d, "select name from sqlite_master where type='table'")
               if startswith(r.name, "FVS_TreeList"))
    out = Dict((Int(r.Year), String(r.TreeId), Int(r.TreeIndex)) => (Int(r.PctCr), Float64(r.DBH), Float64(r.Ht))
               for r in SQLite.DBInterface.execute(d, "select Year,TreeId,TreeIndex,PctCr,DBH,Ht from $tb"))
    SQLite.close(d)
    return out
end
function _crn_tl_csv(f)
    out = Dict{Tuple{Int,String,Int},Tuple{Int,Float64,Float64}}()
    for l in Iterators.drop(eachline(f), 1)
        y, id, ix, cr, d, h = split(l, ",")
        out[(parse(Int, y), id, parse(Int, ix))] = (parse(Int, cr), parse(Float64, d), parse(Float64, h))
    end
    return out
end

@testset "CRNMULT vs strict oracle: tree-list crowns (NE shipped, ON and LS FIA)" begin
    cases = [("ne_shipped", "ne", nothing), ("on_1803293564290487", "on", "1803293564290487"),
             ("on_21047926010661", "on", "21047926010661"),
             ("ls_103337570010661", "ls", "103337570010661")]     # a second card with a blank upper diameter keeps the 8 inches of the first; with 99 inches 128 of the 320 rows differ
    for (name, v, cn) in cases
        occursin(_CRN_ONLY, name) || continue
        gold = joinpath(_CRN_DIR, "treelist", "$name.csv")
        out = joinpath(mktempdir(), "tl.db")
        key = if cn === nothing
            k = _crn_shipped_key("ne", "ne_tl")
            k === nothing ? nothing : (write(k, replace(read(k, String), "@OUT@" => out)); k)
        else
            _crn_fia_key(v, cn; dsnout = out)
        end
        (key === nothing || !isfile(gold)) && (@test_skip "$name fixture missing"; continue)
        @testset "$name" begin
            cd(dirname(key)) do; FVSjl.run_keyfile(key; variant = _crn_var(v)); end
            jl = _crn_tl_db(out); ft = _crn_tl_csv(gold)
            @test length(ft) > 0
            @test keys(jl) == keys(ft)
            @test count(k -> get(jl, k, nothing) != ft[k], keys(ft)) == 0
            # non-vacuous: without CRNMULT some crown differs from the golden
            out2 = joinpath(mktempdir(), "tl.db")
            write(key, replace(_crn_strip(key), out => out2))
            cd(dirname(key)) do; FVSjl.run_keyfile(key; variant = _crn_var(v)); end
            nocrn = _crn_tl_db(out2)
            @test any(k -> get(nocrn, k, ft[k])[1] != ft[k][1], keys(ft))
        end
    end
end
