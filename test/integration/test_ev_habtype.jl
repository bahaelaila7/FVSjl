# test_ev_habtype.jl — the Event Monitor variable HABTYPE = TSTV1(26) = ICL5 (vbase/evtstv.f:310; src/engine/ev_habtype.jl)
# vs the strict live oracles FVS{v}_up, every variant: the grinit default + PROCESS's blank HABTYP (no habitat), STDINFO
# habitat codes (valid / invalid / sequence index / plant-association text), SETSITE's keyword-time translation +
# grincr.f ICL5 update, and the DB StandInit path (PV_CODE / PV_REF_CODE / SN ECOREGION) on FIA fixture stands.
# Expected values = FVS_Compute H1 per cycle MEASURED on FVS{v}_up (2026-12-23); bare stands (NOTREES, NOAUTOES),
# 3 cycles. Keyword cards: "KW:f1,f2" ⇒ fields right-justified in 10-column slots from column 11.

using Test, FVSjl, SQLite

const _EVH_CASES = [
    ("sn_a", [], [122, 122, 122]),
    ("sn_b", ["STDINFO:80106,M231AD"], [320, 320, 320]),
    ("sn_c", ["STDINFO:80106,XYZ"], [122, 122, 122]),
    ("sn_e", ["STDINFO:80106,45", "SETSITE:2,77"], [45, 77, 77]),
    ("ie_a", [], [260, 260, 260]),
    ("ie_b", ["STDINFO:118,530"], [530, 530, 530]),
    ("ie_c", ["STDINFO:118,9999"], [9999, 9999, 9999]),
    ("ie_d", ["STDINFO:621,10"], [290, 290, 290]),
    ("ie_d2", ["STDINFO:118,CDS715"], [260, 260, 260]),
    ("ie_e", ["STDINFO:118,530", "SETSITE:2,310"], [530, 310, 310]),
    ("em_a", [], [260, 260, 260]),
    ("em_b", ["STDINFO:,470"], [470, 470, 470]),
    ("em_c2", ["STDINFO:,ABC"], [260, 260, 260]),
    ("em_e", ["STDINFO:,470", "SETSITE:2,310"], [470, 310, 310]),
    ("kt_a", [], [571, 571, 571]),
    ("kt_b", ["STDINFO:,531"], [531, 531, 531]),
    ("kt_c2", ["STDINFO:,ABC"], [570, 570, 570]),
    ("kt_e", ["SETSITE:2,531"], [571, 530, 530]),
    ("bm_a", [], [79, 79, 79]),
    ("bm_b", ["STDINFO:,CDG111"], [3, 3, 3]),
    ("bm_d", ["STDINFO:,10"], [10, 10, 10]),
    ("bm_e", ["SETSITE:2,CAG4"], [79, 2, 2]),
    ("ci_a", [], [260, 260, 260]),
    ("ci_b", ["STDINFO:,400"], [400, 400, 400]),
    ("ci_c2", ["STDINFO:,ABC"], [260, 260, 260]),
    ("ci_e", ["SETSITE:2,400"], [260, 400, 400]),
    ("cr_a", [], [0, 0, 0]),
    ("cr_b", ["STDINFO:202,001011"], [3, 3, 3]),
    ("cr_b2", ["STDINFO:306,001012"], [379, 379, 379]),
    ("cr_d2", ["STDINFO:306,380"], [380, 380, 380]),
    ("cr_e", ["STDINFO:202,10", "SETSITE:2,20"], [10, 20, 20]),
    ("ec_a", [], [114, 114, 114]),
    ("ec_b", ["STDINFO:,CAG112"], [1, 1, 1]),
    ("ec_e", ["SETSITE:2,CAS311"], [114, 2, 2]),
    ("wc_a", [], [52, 52, 52]),
    ("wc_b", ["STDINFO:,CAF311"], [2, 2, 2]),
    ("wc_e", ["SETSITE:2,20"], [52, 20, 20]),
    ("pn_a", [], [40, 40, 40]),
    ("pn_b", ["STDINFO:,CDS255"], [2, 2, 2]),
    ("pn_e", ["SETSITE:2,CDS651"], [40, 3, 3]),
    ("op_a", [], [40, 40, 40]),
    ("op_b", ["STDINFO:,CDS255"], [2, 2, 2]),
    ("op_c", ["STDINFO:,999"], [40, 40, 40]),
    ("op_e", ["SETSITE:2,20"], [40, 20, 20]),
    ("ls_a", [], [1, 1, 1]),
    ("ls_b", ["STDINFO:,FDN22"], [2, 2, 2]),
    ("ls_d", ["STDINFO:,10"], [10, 10, 10]),
    ("ls_e", ["SETSITE:2,FDN32"], [1, 3, 3]),
    ("so_a", [], [455, 455, 455]),
    ("so_b", ["STDINFO:601,CDS613"], [408, 408, 408]),
    ("so_b2", ["STDINFO:505,43015"], [2, 2, 2]),
    ("so_d", ["STDINFO:601,410"], [410, 410, 410]),
    ("so_e", ["STDINFO:505,10", "SETSITE:2,43016"], [10, 3, 3]),
    ("ca_a", [], [452, 452, 452]),
    ("ca_b", ["STDINFO:610,CDC412"], [408, 408, 408]),
    ("ca_b2", ["STDINFO:505,43015"], [2, 2, 2]),
    ("ca_f", ["STDINFO:,10"], [452, 452, 452]),
    ("ca_e", ["STDINFO:505,10", "SETSITE:2,43016"], [10, 3, 3]),
    ("oc_a", [], [452, 452, 452]),
    ("oc_b", ["STDINFO:610,CDC412"], [408, 408, 408]),
    ("oc_e", ["STDINFO:610,420", "SETSITE:2,30"], [420, 436, 436]),
    ("nc_a", [], [0, 0, 0]),
    ("nc_b", ["STDINFO:611,CDC412"], [408, 408, 408]),
    ("nc_d2", ["STDINFO:505,10"], [10, 10, 10]),
    ("nc_e", ["STDINFO:505,10", "SETSITE:2,43016"], [10, 3, 3]),
    ("ws_a", [], [0, 0, 0]),
    ("ws_b", ["STDINFO:,43015"], [2, 2, 2]),
    ("ws_c2", ["STDINFO:,9999"], [0, 0, 0]),
    ("ws_e", ["SETSITE:2,43016"], [0, 3, 3]),
    ("tt_a", [], [0, 0, 0]),
    ("tt_b", ["STDINFO:,070"], [3, 3, 3]),
    ("tt_e", ["SETSITE:2,060"], [0, 2, 2]),
    ("ut_a", [], [0, 0, 0]),
    ("ut_b", ["STDINFO:,070"], [3, 3, 3]),
    ("ut_c2", ["STDINFO:,9999"], [0, 0, 0]),
    ("ut_e", ["STDINFO:,10", "SETSITE:2,30"], [10, 30, 30]),
    ("ak_a", [], [999, 999, 999]),
    ("ak_b", ["STDINFO:,123"], [999, 999, 999]),
    ("ak_e", ["SETSITE:2,77"], [999, 77, 77]),
    ("cs_a", [], [999, 999, 999]),
    ("cs_b", ["STDINFO:,123"], [999, 999, 999]),
    ("cs_e", ["SETSITE:2,77"], [999, 77, 77]),
    ("ne_a", [], [999, 999, 999]),
    ("ne_b", ["STDINFO:,123"], [999, 999, 999]),
    ("ne_e", ["SETSITE:2,77"], [999, 77, 77]),
    ("on_a", [], [999, 999, 999]),
    ("on_b", ["STDINFO:,123"], [999, 999, 999]),
    ("on_e", ["SETSITE:2,77"], [999, 77, 77]),
    ("bc_a", [], [260, 260, 260]),
    ("bc_b", ["STDINFO:,123"], [123, 123, 123]),
    ("bc_c", ["STDINFO:,IDFdk3"], [0, 0, 0]),
    ("bc_e", ["SETSITE:2,77"], [260, 77, 77]),
]

# FIA fixture stands (DB path, dbsstandin.f:575-623): oracle H1 per cycle.
const _EVH_FIA = [
    ("sn", "east_sweep/sn_161242846010854@plant.db", [215, 215, 215]),   # SN ECOREGION 232Ha (PV_CODE null)
    ("ie", "west_sweep/ie_1856038964290487.db", [530, 530, 530]),        # IE PV_CODE 545 + PV_REF_CODE 110 (ICL5=0 ⇒ MTYPE)
    ("cr", "west_sweep/cr_12226088010690@simfire.db", [368, 368, 368]),  # CR PV_CODE 20404 + PV_REF_CODE 201
    ("ut", "west_sweep/ut_12443126010690.db", [105, 105, 105]),          # UT PV_CODE 42103 + PV_REF_CODE 405
    ("ci", "west_sweep/ci_11792778010690@simfire.db", [260, 260, 260]),  # CI PV_CODE 100 + PV_REF_CODE 401 (ICL5=0)
]

function _evh_card(a::AbstractString)
    occursin(':', a) || return a
    kw, fs = split(a, ':'; limit = 2)
    return rstrip(rpad(kw, 10) * join(lpad(f, 10) for f in split(fs, ',')))
end

function _evh_h1(dbpath)
    db = SQLite.DB(dbpath)
    try
        return [Float32(r.H1) for r in SQLite.DBInterface.execute(db, "select Year, H1 from FVS_Compute order by Year")]
    finally
        SQLite.close(db)
    end
end

@testset "Event Monitor HABTYPE (ICL5) vs FVS{v}_up" begin
    d = mktempdir()
    for (c, cards, want) in _EVH_CASES
        v = FVSjl.variant_from_code(split(c, "_")[1])
        out = joinpath(d, "$c.db")
        lines = ["STDIDENT", "$c HABTYPE", "DATABASE", "DSNout", out, "SUMMARY", "COMPUTDB", "END", "NOTREES", "NOAUTOES",
                 _evh_card.(cards)..., "INVYEAR       2000.0", "NUMCYCLE         3.0",
                 "COMPUTE            0", "H1 = HABTYPE", "END", "PROCESS", "STOP"]
        key = joinpath(d, "$c.key"); write(key, join(lines, "\n") * "\n")
        cd(() -> FVSjl.run_keyfile(key; variant = v), d)
        @test (c, _evh_h1(out)) == (c, Float32.(want))
    end
    fx = joinpath(@__DIR__, "..", "fixtures")
    for (vc, rel, want) in _EVH_FIA
        src = joinpath(fx, rel)
        isfile(src) || (@test_skip rel; continue)
        db = joinpath(d, "fia_$vc.in.db"); cp(src, db; force = true)
        cn = first(SQLite.DBInterface.execute(SQLite.DB(db), "select STAND_CN from FVS_STANDINIT_COND")).STAND_CN
        out = joinpath(d, "fia_$vc.db")
        lines = ["STDIDENT", cn, "DATABASE", "DSNout", out, "SUMMARY", "COMPUTDB", "DSNin", db, "StandSQL",
                 "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'", "EndSQL", "TreeSQL",
                 "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'", "EndSQL", "END",
                 "NUMCYCLE         3.0", "COMPUTE            0", "H1 = HABTYPE", "END", "PROCESS", "STOP"]
        key = joinpath(d, "fia_$vc.key"); write(key, join(lines, "\n") * "\n")
        cd(() -> FVSjl.run_keyfile(key; variant = FVSjl.variant_from_code(vc)), d)
        @test (rel, _evh_h1(out)) == (rel, Float32.(want))
    end
end
