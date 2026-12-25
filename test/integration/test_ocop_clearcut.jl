# test_ocop_clearcut.jl — OC/OP ORGANON after a clearcut + PLANT (THINDBH 0–999" proportion 1, ESTAB/PLANT the same year):
#
#   * op/cratet.f:160-208 IORG(1..IREC1) is a slot-indexed COMMON array set at LSTART; DGDRIV does not rewrite a slot until
#     ITRN reaches it again, so the stump sprouts / plants ESTAB adds after the clearcut read the inventory record's flag in
#     CROWN (op/crown.f:279: IORG=1 ⇒ CRNEW = ANINT(CR2·100) with CR2 = 0 ⇒ ICR 1).
#   * {oc,op}/dgdriv.f:129-132 ITRN = 0 at a cycling DGDRIV ⇒ INDS(4) = INDS(11) = 1; OSTORY then re-runs SUBMAX at every
#     EXECUTE (execute2.f:327-331).
#   * {oc,op}/dgdriv.f:298-321 the thinning bookkeeping (YST/BART/BABT) sits after the big-6 gate, so the clearcut cycle
#     (no records, no ORGANON) books no thinning — jl had booked BART(1) = the pre-cut BA ⇒ HG_THIN/DG_THIN on the plantation.
#
#   opccdf  OP rw.db stand 30194263010497, THINDBH 2008 + PLANT DF 2008/2013 (RW/RA sprouts; DF makes ORGANON run in cycle 2)
#   opccrw  the same with PLANT RW (no big-6 after the cut: only the stale-IORG crown)
#   occcdf  OC FIA stand 24061836010900, THINDBH 2002 + PLANT DF 2002/2007
#   occcpp  OC FIA stand 645182389126144, THINDBH 2018 + PLANT PP 2018/2023
#   opccmix opccdf as a dense DF/WH plantation (700+700, 12 cycles): COMCUP's DENSE drops BA below OLDBA at ICYC 7 ⇒ a thin
#           is booked with BART(1) = OLDBA − ATBA = 0 (grincr.f:320); the RA sprouts' HTGRO2 runs after MORTAL_RUN on the
#           survivor expansion zeroed below 1E-5 (grow.f:170-180, mortality.f:317-319) ⇒ HG 0 on the last cycle.
#   occcmix occcpp as a dense DF/PP plantation + `PLANT 2023 WF` (no WF in OC: SPDECD FVS04, nothing planted) and the same
#           post-mortality MA HTGRO2.
#   opcca0  opccdf with the stand AGE blanked, occca0 occcdf likewise: SITSET makes the ageless stand uneven-aged (INDS(4)=0),
#           the clearcut DGDRIV flips it even-aged (INDS(4)=1), so the cycle-2 EXECUTE sees STAGE=5, BHAGE=STAGE−5=0 and EDIT_RUN
#           stops it (SERROR(6), execute2.f:529). Nothing is written: the cycle copies back /ORGANON/ DGRO/HGRO/CR2/MORTEXP as
#           they stood (all 0 — ORGANON never ran) ⇒ DDS floor, HTG floor, ICR 1, FVS-native mortality. The stock oracles SIGFPE on
#           that DGRO=0 at {op,oc}/dgdriv.f ALOG(0); goldens from the private FVS{op,oc}_dgdfix (docs/FVS_SOURCE_BUGS.md).
#   opcc2s  two stands in one run: opcca0's stand uncut (ORGANON every cycle), then the ageless clearcut stand (STAND_CN+'Z');
#           /ORGANON/ DGRO/HGRO/CR2/MORTEXP have no per-stand reset ({oc,op}/grinit.f:390-405 clears IORG &c, :422-427 STOR, not
#           those), so stand B's EDIT_RUN-error cycles copy back stand A's last EXECUTE and CROWN reads stand A's CR2 for the slots
#           stand B's ESTAB fills (stale IORG=1) — FVSjl carries StandState.calib.organon_com across stands (organon_cr2_slot).
#   occc2s  occca0 likewise (live stand B differs from occca0 through the other run-level carries; MEASURED: dropping the
#           /ORGANON/ carry or the COMMON-CR2 crown read fails opcc2s only, so the copy-back itself is pinned by opcc2s).
# Goldens (test/fixtures/ocop_clearcut/make_goldens.py, FVSop_up/FVSoc_up [+ _dgdfix] 2026-12-23): <case>.sum.save + SHA-256 over
# FVS_TreeList / FVS_StrClass (every column but CaseID, full Float64 bits).

using Test, FVSjl, SQLite, SHA

const _OCC_DIR = joinpath(@__DIR__, "..", "fixtures", "ocop_clearcut")
const _OCC_CASES = [("opccdf", "op.db", FVSjl.Olympic()), ("opccrw", "op.db", FVSjl.Olympic()),
                    ("occcdf", "oc.db", FVSjl.OregonCoast()), ("occcpp", "oc.db", FVSjl.OregonCoast()),
                    ("opccmix", "op.db", FVSjl.Olympic()), ("occcmix", "oc.db", FVSjl.OregonCoast()),
                    ("opcca0", "op0.db", FVSjl.Olympic()), ("occca0", "oc0.db", FVSjl.OregonCoast()),
                    ("opcc2s", "op2s.db", FVSjl.Olympic()), ("occc2s", "oc2s.db", FVSjl.OregonCoast())]
const _OCC_TABLES = ["FVS_TreeList" => "StandID,Year,TreeId,TreeIndex", "FVS_StrClass" => "StandID,Year"]
_occ_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_occ_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_occ_field(v::Integer) = string(v)
_occ_field(v::AbstractString) = String(v)
_occ_field(::Missing) = "N"

function _occ_hash(d, table, order)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_occ_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _OCC_GOLD = Dict{Tuple{String,String},String}()
for l in eachline(joinpath(_OCC_DIR, "tables.sha256"))
    isempty(strip(l)) && continue
    c, t, h = split(l)
    _OCC_GOLD[(String(c), String(t))] = String(h)
end

@testset "OC/OP ORGANON after a clearcut + PLANT vs FVSoc_up/FVSop_up: $c" for (c, db, v) in _OCC_CASES
    d = mktempdir()
    cp(joinpath(_OCC_DIR, db), joinpath(d, db))
    key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
    write(key, replace(read(joinpath(_OCC_DIR, "$c.key.in"), String), "@DB@" => joinpath(d, db), "@OUT@" => out))
    sum_jl = FVSjl.run_keyfile(key; variant = v)
    gold = _occ_rows(read(joinpath(_OCC_DIR, "$c.sum.save"), String))
    @test length(gold) >= 6
    @test _occ_rows(sum_jl) == gold
    dbo = SQLite.DB(out)
    for (t, order) in _OCC_TABLES
        @test (t, _occ_hash(dbo, t, order)) == (t, _OCC_GOLD[(c, t)])
    end
    if c == "opccrw"
        # non-vacuity: some post-clearcut records take the stale inventory-slot IORG=1 crown (ICR 1), others the RW form
        pcs = [Int(r.PctCr) for r in SQLite.DBInterface.execute(dbo, "select PctCr from FVS_TreeList where Year = 2013")]
        @test count(==(1), pcs) > 0 && count(>(1), pcs) > 0
    end
    if c == "opcc2s"
        # non-vacuity: stand B's first post-clearcut crowns are ANINT(stand A's leftover /ORGANON/ CR2·100), not ICR 1
        pcs = [Int(r.PctCr) for r in SQLite.DBInterface.execute(dbo,
               "select PctCr from FVS_TreeList where StandID like '%Z' and Year = (select min(Year) from FVS_TreeList) + 5")]
        @test count(>(1), pcs) > 0
    end
    SQLite.close(dbo)
end
