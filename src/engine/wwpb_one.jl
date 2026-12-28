# =============================================================================
# wwpb_one.jl — the Westwide Pine Beetle in an ordinary run (not in FVS, where only the landscape program runs the model).
#
# Each stand is a landscape of one. The cards that the landscape program reads from its master file stand among the stand's keywords:
#   AREALOCS   the stand's area (ppin.f, splard.f), with its records and the closing -999
#   BMPPIN     the beetle's options (bmppin.f) up to END: BMPARM (species, hosts), DISPERSE (start of the outbreak), ...
# and BMIN asks for the tables, as in a landscape. A cycle of the stand is a master cycle; one for which BMPPIN has scheduled something runs
# in two phases with the beetle between them, as in ppe_interact.jl, whose routines do the work. Without DISPERSE nothing happens, and
# without an area the outbreak is cancelled (bmsetp.f), as in the landscape program.
# =============================================================================
mutable struct WwpbOne
    p::WwpbPpe
    sp::PpeSpace
    b::Union{Nothing,PpeBeetle}
    seam::Any                        # the PPEWwpbSeam of the cycle that is running, or `nothing`
    cycle::Int                       # that cycle
    order::Any                       # the record order of BMSDIT, used by BMKILL
    cv::Any                          # BMKILL's OCVREM(7) addends
end
function _wwpb_one!(s::StandState)
    s.wwpb === nothing && (s.wwpb = wwpb_defaults!(s.variant))
    o = s.wwpb.one
    if o === nothing
        o = s.wwpb.one = WwpbOne(wwpb_ppe_init(s.variant), PpeSpace(), nothing, nothing, 0, nothing, nothing)
        o.p.gp = WwpbGP()
    end
    return o::WwpbOne
end
"The stand's landscape, if BMPPIN or AREALOCS was read."
wwpb_one(s::StandState) = s.wwpb === nothing ? nothing : s.wwpb.one::Union{Nothing,WwpbOne}
wwpb_one_card(s::StandState, kw) = kw in ("BMPPIN", "AREALOCS") && s.control.ev_x.ppe === nothing && wwpb_ppe_linked(s.variant)

struct _BeetleEnd <: Exception end       # the end of the file inside BMPPIN

function kw_wwpb_one!(s::StandState, kw::AbstractString, rec, kr::KeywordReader)
    o = _wwpb_one!(s); K = rpad(kw, 8)
    say(f, a...) = ke(s, f, a...)
    if kw == "AREALOCS"
        u = rec.present[1] ? _ifix(rec.values[1]) : kr.iread; d = rec.present[2] ? rec.values[2] : 1f0; a = rec.present[3] ? rec.values[3] : 1f0
        say("(/1X,A8,'   READ THE SIZE AND LOCATION FILE FROM DATA SET',' REFERENCE NUMBER = ',I4/T13,'LOCATIONS ARE SCALED ','BY ',E13.6," *
            "'; AREA DATA BY ',E13.6)", K, u, d, a)
        _metric_variant(s.variant) && (a = a <= 0f0 ? HA_TO_ACRE : a * HA_TO_ACRE)                  # metric/ppbase/splard.f
        n, _ = splard!(o.sp, d, a, u == kr.iread ? (() -> eof(kr.io) ? nothing : readline(kr.io)) : unit_reader(kr, u))
        say("(T13,I5,' STAND LOCATION RECORDS WERE READ.')", n)
        u == kr.iread && (kr.record_count += n)
        return
    end
    say("(/1X,A8,'   MULTI-STAND WESTWIDE PINE BEETLE OPTIONS:')", K)
    io = WwpbPpinIO(w = say, dmp = r -> rpt_keydmp(s, kr, r), unit = u -> unit_reader(kr, u), stem = basename(String(s.control.keyword_file)),
                    err = (n, x) -> n == 1 ? xnokey!(s, x, kr) : n == 2 ? (errgro!(s, 2); throw(_BeetleEnd())) : errgro!(s, n; irecnt = kr.record_count))
    try
        kw_bmppin!(o.p, kr; stdids = [rpad(String(s.plot.stand_id), 26)], io)
    catch e
        e isa _BeetleEnd || rethrow()
    end
    gp_adsd!(o.p.gp, 1); gp_clos!(o.p.gp, 0)              # ADDSTAND puts a stand into the lists that are open, DISPERSE among them
    return
end

"The beetle's stop in the cycle that `run` is in (`sum_advance!`), or `nothing` when BMPPIN has nothing for it."
function wwpb_one_seam!(run)
    s = run.s; o = wwpb_one(s); o === nothing && return nothing
    c = s.control; n = Int(c.ncycle_eff); k = run.c + 1
    k > n && return nothing
    o.cycle == k && return o.seam
    o.cycle == 0 && gp_cset!(o.p.gp, c.cycle_year, n)
    o.cycle = k; o.seam = nothing; o.order = o.cv = nothing
    gp_cycl!(o.p.gp, c.cycle_year[k], c.cycle_year[k+1])
    due = any(i -> 1 in o.p.gp.lists[i].stands, o.p.gp.cur)                                      # GPLOAD: mode 2
    ids = [rpad(String(s.plot.stand_id), 26)]; miy = Int.(c.cycle_year[1:n+1])
    o.b === nothing && (o.b = PpeBeetle(o.p, ids, o.sp.las, miy, k + 1))
    ppe_bmsetp!(o.b, ids, miy, k + 1, (f, a...) -> (rpt_on(s) && rpt(s, f, a...)), s)
    due && (o.seam = PPEWwpbSeam(WwpbOneKill(run), WwpbOneRem(o), _wwpb_one_phase1))
    return o.seam
end
_wwpb_one_phase1(s) = nothing
struct WwpbOneRem <: Function; o::WwpbOne; end
(x::WwpbOneRem)() = x.o.cv
struct WwpbOneKill{R} <: Function; run::R; end
"BMSDIT at the end of the stand's phase 1, BMDRV, and BMKILL at the start of its phase 2."
function (x::WwpbOneKill)(s, prob, wk2)
    o = wwpb_one(s); b = o.b; c = b.ctx
    o.order = ppe_bmsdit!(c, b.bm, 1, s, c.miy[1], b.hostf)
    c.db = (k, ist, iyr, r) -> wwpb_dbs_row!(s, x.run, k, iyr, r)
    bmdrv_ppe!(c, b.bm)
    c.db = nothing
    o.cv = bmkill_ppe!(c, b.bm, 1, s.trees, wk2; order = o.order, hspec = c.p.hspec)
    (o.cv === nothing || !(s.svs isa SVSState)) || svs_svmort!(s, 2, c.btkl[1:s.trees.n], c.miy[c.micyc-1]; prob = prob)    # bmkill.f:309
    return
end

"The beetle's own files (bmout.f), at the end of the stand: `write_unit(path, text)`; `base` is the keyword file without its extension."
function wwpb_one_files!(s::StandState, base::AbstractString, write_unit)
    o = wwpb_one(s); (o === nothing || o.b === nothing) && return
    c = o.b.ctx
    for (e, b) in zip((".bml", ".bmc", ".bmm", ".bmt", ".bmb", ".bmv"), (c.bml, c.bmc, c.bo_tab...))
        x = String(take!(b)); isempty(x) || write_unit(base * e, x)
    end
    return
end
