# test_orgvols.jl — ORGANON ORGVOLS volumes (OSUCFVOL / OSUBFVOL) for OC and OP vs the strict oracles.
#
# ORGANON/ORGVOLS 1 (vorganon/orin.f, LORGVOLS) sends every record through organon/vols.f:180-237 → orgvol.f VOLCAL
# (EDIT_VOL / CF / SCRIB_VOL in organon/voleqns.f) instead of the FVS/NVEL volume equations:
#   - TCuFt = MCuFt = the OSU merch cubic (CFTD/CFSH, OSUCFVOL), SCuFt = 0, BdFt = OSU Scribner (LOGTD/LOGSH/LOGTA/LOGLL/
#     LOGML, OSUBFVOL), Ht2TD* = 0, no FVS defect, no accretion column (GO TO 200 skips the WK5 sum);
#   - a record VOLCAL rejects (HT ≤ 4.5, CR outside [0,1] — negative ICR after a fire / HTGSTP —, unknown species) gets
#     cubic 0 and the PREVIOUS accepted record's board feet (BBFV is a VOLS local never reset in the branch);
#   - the crown ratio is the cycle-start ICR (CROWN runs after VOLS), not ORGANON's CR2.
# Port: src/variants/oregoncoast/organon_orgvol.jl. OC runs SWO (version 1), OP NWO (version 2, SMC 3 shares it).
#
# Fixtures (test/fixtures/orgvols):
#   shipped/{ocv,opv}.key — tests/FVSoc/oct01 and FVSop/opt01 with ORGANON/ORGVOLS in all 5 stands (control, THINDBH
#     + OSUBFVOL/OSUCFVOL, shelterwood THINPRSC/THINBTA, FFE SIMFIRE + SALVAGE, NOTREES PLANT); .tre from the shipped
#     tests with CR stripped.
#   fia/{v}_{cn}.key — tiered FIA stands (test/fixtures/tiered/{oc,op}/stands.db), NUMCYCLE 10 + ORGVOLS + THINDBH,
#     two with OSUCFVOL/OSUBFVOL. DSNin opens the output case, so FVS rejects the later DSNout and writes FVSOut.db.
#   rap/oc_rap{,2}.{key,inp} — ORGANON INPFILE with header model type 4 (red alder plantations: RAP_*, RA_SCRIB, TAPER_RA),
#     a stand of red alder, Douglas-fir, hemlock, maple, dogwood, willow and two species RAP rejects; the second with
#     OSUCFVOL/OSUBFVOL and a THINBBA. Goldens 2026-12-27: make_rap.sh. No redcedar: any stops FVS there (docs/FVS_SOURCE_BUGS.md, RAP_CCFV).
# Goldens: .sum.save = oracle .sum; .csv = oracle FVS_TreeList (T) + FVS_CutList (C) rows: Case, Year, TreeId,
#   TreeIndex, Ht, TCuFt, BdFt (shortest Float32 text). Made 2026-12-23 with private builds of the strict OC/OP oracles
#   carrying the fvs-17 (SCRIB_VOL) and fvs-20 (CCFV) EXP-underflow guards: without them FVSop SIGFPEs in SCRIB_VOL on
#   tall slender trees and both SIGFPE in CCFV on any cedar over ~22" (op_374608587489998 has a 55" dead redcedar).
#   On every key that does not crash upstream, those builds give the same .sum and tree lists as FVSoc_up/FVSop_up.
# Not compared per record: fia/oc_15148784010497 (its .sum is): establishment records from 2030 on differ from the
#   oracle by 1 ULP in DBH/Ht, with or without ORGVOLS (a growth difference, not a volume one).

using Test, FVSjl, SQLite

const _OV_DIR = joinpath(@__DIR__, "..", "fixtures", "orgvols")
const _OV_SHIPPED = "/workspace/ForestVegetationSimulator/tests"
const _OV_TIERED = joinpath(@__DIR__, "..", "fixtures", "tiered")
_ov_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_ov_var(v) = v == "oc" ? FVSjl.OregonCoast() : FVSjl.Olympic()
_ov_off(txt) = replace(txt, r"\nORGVOLS +1\.0\n" => "\nORGVOLS          0.0\n")

# Materialise a key (+ shipped .tre) in a temp dir; returns (dir, key) or nothing when a fixture is missing.
function _ov_key(kind, name, v)
    tmpl = joinpath(_OV_DIR, kind, "$name.key")
    isfile(tmpl) || return nothing
    d = mktempdir(); txt = replace(read(tmpl, String), "@OUT@" => "$name.db")
    if kind == "fia"
        db = joinpath(_OV_TIERED, v, "stands.db"); isfile(db) || return nothing
        txt = replace(txt, "@DB@" => db)
    elseif kind == "rap"
        cp(joinpath(_OV_DIR, kind, "$name.inp"), joinpath(d, "$name.inp"))
    else
        tre = joinpath(_OV_SHIPPED, "FVS$v", "$(v)t01.tre"); isfile(tre) || return nothing
        write(joinpath(d, "$name.tre"), replace(read(tre, String), "\r" => ""))
    end
    write(joinpath(d, "$name.key"), txt)
    return d, joinpath(d, "$name.key")
end

_ov_f32(x) = x === missing ? "" : string(Float32(x))
# (Table, Case, Year, TreeId, TreeIndex) => (Ht, TCuFt, BdFt) from the run's output DB; also checks the ORGVOLS shape.
function _ov_db(dir, name)
    f = joinpath(dir, "$name.db")
    (isfile(f) && filesize(f) > 0 && _ov_has(f, "FVS_TreeList")) || (f = joinpath(dir, "FVSOut.db"))
    db = SQLite.DB(f)
    cases = [String(r.CaseID) for r in SQLite.DBInterface.execute(db, "select CaseID from FVS_Cases order by rowid")]
    out = Dict{NTuple{5,String},NTuple{3,String}}(); shape = true
    for (tb, tag) in (("FVS_TreeList", "T"), ("FVS_CutList", "C"))
        _ov_has(f, tb) || continue
        for r in SQLite.DBInterface.execute(db, "select CaseID,Year,TreeId,TreeIndex,Ht,TCuFt,MCuFt,SCuFt,BdFt," *
                                                 "Ht2TDCF,Ht2TDBF from $tb")
            shape &= r.MCuFt == r.TCuFt && r.SCuFt == 0 && r.Ht2TDCF == 0 && r.Ht2TDBF == 0
            k = (tag, string(findfirst(==(String(r.CaseID)), cases)), string(r.Year), String(r.TreeId), string(r.TreeIndex))
            out[k] = (_ov_f32(r.Ht), _ov_f32(r.TCuFt), _ov_f32(r.BdFt))
        end
    end
    SQLite.close(db)
    return out, shape
end
function _ov_has(f, tb)
    db = SQLite.DB(f)
    h = !isempty(collect(SQLite.DBInterface.execute(db, "select name from sqlite_master where name='$tb'")))
    SQLite.close(db); return h
end
function _ov_csv(f)
    out = Dict{NTuple{5,String},NTuple{3,String}}()
    for l in Iterators.drop(eachline(f), 1)
        p = split(l, ","); out[Tuple(String.(p[1:5]))] = Tuple(String.(p[6:8]))
    end
    return out
end

function _ov_case(kind, name, v)
    m = _ov_key(kind, name, v)
    m === nothing && (@test_skip "$kind/$name fixture missing"; return)
    dir, key = m
    sav = joinpath(_OV_DIR, kind, "$name.sum.save"); csv = joinpath(_OV_DIR, kind, "$name.csv")
    @testset "$kind/$name" begin
        jl = _ov_rows(cd(() -> FVSjl.run_keyfile(key; variant = _ov_var(v)), dir))
        ft = _ov_rows(read(sav, String))
        @test length(jl) == length(ft) > 0
        @test jl == ft
        if isfile(csv)
            tl, shape = _ov_db(dir, name); gold = _ov_csv(csv)
            @test shape                       # TCuFt == MCuFt, SCuFt = 0, Ht2TD* = 0 on every record
            @test length(gold) > 0
            @test keys(tl) == keys(gold)
            @test count(k -> get(tl, k, nothing) != gold[k], keys(gold)) == 0
        end
        # non-vacuous: with ORGVOLS 0 (FVS volume equations) the .sum differs, and so do the tree-list volumes
        d2 = mktempdir(); k2 = joinpath(d2, basename(key))
        write(k2, _ov_off(read(key, String)))
        kind == "shipped" && cp(joinpath(dir, "$name.tre"), joinpath(d2, "$name.tre"))
        kind == "rap" && cp(joinpath(dir, "$name.inp"), joinpath(d2, "$name.inp"))
        @test _ov_rows(cd(() -> FVSjl.run_keyfile(k2; variant = _ov_var(v)), d2)) != ft
        if isfile(csv)
            tl2, _ = _ov_db(d2, name); gold = _ov_csv(csv)
            @test count(k -> get(tl2, k, gold[k])[2:3] != gold[k][2:3], keys(gold)) > length(gold) ÷ 4
        end
    end
end

@testset "ORGVOLS vs strict oracle: shipped oct01/opt01 (5 stands each)" begin
    _ov_case("shipped", "ocv", "oc")
    _ov_case("shipped", "opv", "op")
end

@testset "ORGVOLS vs strict oracle: red alder plantation equations (INPFILE model type 4)" begin
    _ov_case("rap", "oc_rap", "oc")
    _ov_case("rap", "oc_rap2", "oc")
end

@testset "ORGVOLS vs strict oracle: tiered FIA stands" begin
    for f in sort(filter(f -> endswith(f, ".key"), readdir(joinpath(_OV_DIR, "fia"))))
        name = replace(f, ".key" => "")
        _ov_case("fia", name, name[1:2])
    end
end
