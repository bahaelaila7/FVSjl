# =============================================================================
# echo_base.jl — OPTIONS SELECTED BY INPUT / BY DEFAULT: what INITRE (vbase/initre.f; metric/vbase for ON, canada/bc for BC)
# writes on JOSTND for the base keywords, and the CALL OPNEW each of them makes (opcom.jl).
#
# `echo_card!` runs after the keyword's handler (keyword_dispatch.jl): a card the handler rejected (ERRGRO, GOTO 10) writes no
# more. `echo_open!` runs before it: the lines INITRE writes ahead of an extension's own reader or of an ERRGRO. A keyword that
# reads its own records writes inside its handler, between the READs, through `ke` / `kw!`. FORMATs: echo_formats.jl. Nothing
# here runs without a report, and nothing feeds back into the engine.
# =============================================================================

# FORMAT statement `label` of the INITRE this variant links.
function _kfmt(s, label::Int)::String
    own = s.variant isa Ontario ? _INITRE_FMT_ON : s.variant isa BritishColumbia ? _INITRE_FMT_BC : nothing
    (own !== nothing && haskey(own, label)) && return own[label]
    return _INITRE_FMT[label]
end
"IF(LKECHO)WRITE(JOSTND,label) list"
ke(s, label::Int, list...) = (rpt_on(s) && rpt_echo(s)) ? rpt(s, _kfmt(s, label), list...) : nothing
ke(s, f::String, list...) = (rpt_on(s) && rpt_echo(s)) ? rpt(s, f, list...) : nothing
"WRITE(JOSTND,label) list"
kw!(s, label::Int, list...) = rpt_on(s) ? rpt(s, _kfmt(s, label), list...) : nothing

_a8(x) = rpad(first(x, 8), 8)
_a10(x) = rpad(first(x, 10), 10)
_ifx(x) = unsafe_trunc(Int32, Float32(x))                                # IFIX / INT
_nt(x) = (y = Float32(x); unsafe_trunc(Int, y < 0f0 ? y - 0.5f0 : y + 0.5f0))   # NINT

# KEYDMP (base/keydmp.f) of the card being read, and KEYDMP + ERRGRO(.TRUE.,code): the base reader's rejection of a card.
function _kdmp!(s)
    rpt_on(s) || return
    k = get(_mrep(s).e, :kw, nothing); k === nothing && return
    r, rec = k
    v = copy(rec.values); raw = get(_mrep(s).e, :raw, v)
    if _metric_variant(s.variant)                                        # these options convert into PRMS or their own variables
        kw = strip(rec.name)
        i = kw in ("THINSDI", "THINPT", "THINCC", "THINRDSL", "THINRDEN") ? (2, 5, 6) : kw == "THINQFA" && s.variant isa Ontario ? (2, 3, 6) : kw == "MORTMSB" ? (1, 4, 5) :
            kw == "TREESZCP" ? (2, 5) : kw == "CWEQN" ? (2,) : kw in ("TREEDATA", "DATASCRN") ? (1, 2, 3, 4) : ()
        for k in i; v[k] = raw[k]; end
    end
    rpt(s, "(/,' CARD NUM =',I5,'; KEYWORD FIELD = ''',A8,''''/'      PARAMETERS ARE:',12F14.12,/'      COL 11 TO 130 =''',12A10,'''')",
        r.record_count, _a8(rec.name), v, _a10.(rec.fields))
    return
end
kerr!(s, code::Integer; kws...) = (_kdmp!(s); errgro!(s, code; kws...))

# What SPDECD (spdecd.f, sgdecd.f) leaves in KARD(k) and ARRAY(k) after decoding `isp` (nothing = -999); a second decode of
# the field gives the same species.
function _kard_back!(s, rec, k::Int, isp)
    f = rec.fields; v = rec.values; t = lstrip(f[k])
    code = rpad(first(uppercase(rstrip(first(t, 3))), 3), 4)
    (length(rstrip(code)) == 1) && (code = " " * first(code, 3))
    if isp === nothing
        _ifx(v[k]) == 0 && (f[k] = _a10(code))
        _mrep(s).e[:spbad] = true
    elseif isp < 0
        g = -isp
        f[k] = g <= length(s.control.sp_group_names) ? _a10(s.control.sp_group_names[g]) : " "^10
        v[k] = Float32(isp)
    elseif isp == 0
        f[k] = _a10("ALL"); v[k] = 0f0
    elseif _ifx(v[k]) == isp
        f[k] = _a10(_cnsp(s, isp))
    else
        f[k] = _a10(code); v[k] = Float32(isp)
    end
    return
end
# KARD(k)(1:ILEN): ILEN = 3, or the group name's length ISPGRP(-IS,92)
function _kl(s, rec, k::Int, is::Integer)
    is < 0 || return first(_a10(rec.fields[k]), 3)
    g = -is
    n = g <= length(s.control.sp_group_names) ? length(rstrip(s.control.sp_group_names[g])) : 0      # ISPGRP(-IS,92)
    return first(_a10(rec.fields[k]), n)
end

# One card as its echo sees it: KEYWRD, ARRAY, LNOTBK, IDT; `c(label, list...)` = IF(LKECHO)WRITE(JOSTND,label) list.
struct EchoCard{S}
    s::S; rec::KeywordRecord; kw::String; a::Vector{Float32}; p::Vector{Bool}; idt::Int32
end
EchoCard(s, rec) = EchoCard(s, rec, _a8(rec.name), rec.values, rec.present, rec.present[1] ? _ifx(rec.values[1]) : Int32(1))
(c::EchoCard)(label::Int, list...) = ke(c.s, label, list...)
_dflt(c::EchoCard, k::Int, d) = c.p[k] ? c.a[k] : Float32(d)
_is(c::EchoCard, k::Int) = Int(_ifx(c.a[k]))
_kl(c::EchoCard, k::Int) = _kl(c.s, c.rec, k, _is(c, k))
_new!(c::EchoCard, code::Int, prms) = op_new!(c.s, c.idt, code, prms)

# common/METRIC.F77: the metric INITREs convert ARRAY on entry (_ON_KW_METRIC) and back for the WRITE.
_met(c::EchoCard) = _metric_variant(c.s.variant)
_on(c::EchoCard) = c.s.variant isa Ontario
_xcm(c, x) = _met(c) ? Float32(x) * 2.54f0 : Float32(x)                  # INtoCM
_xm(c, x) = _met(c) ? Float32(x) * 0.3048f0 : Float32(x)                 # FTtoM
_xha(c, x) = _met(c) ? Float32(x) / 0.4046945f0 : Float32(x)             # /ACRtoHA
_xba(c, x) = _met(c) ? Float32(x) * 0.2295643f0 : Float32(x)             # FT2pACRtoM2pHA
_xvol(c, x) = Float32(x) * 0.0699713f0                                   # FT3pACRtoM3pHA
_d999(c) = _on(c) ? 999f0 * 0.3937f0 : 999f0                             # a blank upper DBH (ON: 999.*CMtoIN)
_h999(c) = _on(c) ? 999f0 * 3.28084f0 : 999f0
_eastv(v) = v isa Union{CentralStates,LakeStates,Northeast,Southern}

# ── lines ahead of the handler ──────────────────────────────────────────────────────────────────────────────────

const _ECHO_BLOCK = Dict("MPB" => 1610, "DFTM" => 1710, "WSBW" => 1810, "ESTAB" => 4910, "BRUST" => 7710, "MISTOE" => 9710,
    "DFB" => 9987, "RDIN" => 9997, "FMIN" => 10210, "ECON" => 11610, "DATABASE" => 11710, "BMIN" => 12610, "CLIMATE" => 13910)

function echo_open!(s, rec, kw::AbstractString)
    rpt_on(s) || return
    k = _a8(rec.name); fia = s.control.fia_nvb; met = _metric_variant(s.variant)
    if haskey(_ECHO_BLOCK, kw); ke(s, _ECHO_BLOCK[kw], k)
    elseif kw == "ORGANON"; ke(s, s.variant isa Union{OregonCoast,Olympic} ? 14310 : 14315, k)
    elseif kw == "CFVOLEQU"; met || ke(s, 9902, k)
    elseif kw == "BFVOLEQU"; met || ke(s, 9951, k)
    elseif !fia; return
    elseif kw == "MCFDLN"; ke(s, 4101, k)
    elseif kw == "BFFDLN"; ke(s, 4201, k)
    elseif kw == "MCDEFECT"; ke(s, 4301, k)
    elseif kw == "VOLUME"; ke(s, 4531, k)
    elseif kw == "VOLEQNUM"; ke(s, 13010, k)
    end
    return
end

# ── lines after the handler ─────────────────────────────────────────────────────────────────────────────────────

const _ECHO = Dict{String,Function}()
_ech!(f, kws::String...) = for k in kws; _ECHO[k] = f; end
# keywords INITRE goes on with after one of their ERRGROs; only a species SPDECD does not know ends them
const _ECHO_ON_ERR = Set(["VOLUME", "BFVOLUME", "BFFDLN", "VOLEQNUM", "FIAVBC", "STATS", "SETSITE"])

"""
    echo_card!(s, rec, kw, erred)

INITRE's echo of option `kw` and its CALL OPNEW, after the handler has decoded the card; `erred` = the handler raised an ERRGRO.
"""
function echo_card!(s, rec, kw::AbstractString, erred::Bool)
    rpt_on(s) || return
    f = get(_ECHO, kw, nothing); f === nothing && return
    e = _mrep(s).e
    get(e, :spbad, false) && return
    (erred && !(kw in _ECHO_ON_ERR)) && return
    f(EchoCard(s, rec))
    return
end

_ech!("TIMEINT") do c                                                    # opt 2
    i2 = c.p[2] ? _ifx(c.a[2]) : Int32(10)
    i = c.p[1] ? abs(_ifx(c.a[1])) : Int32(0)
    i == 0 ? c(1235, c.kw, i2) : c(1215, c.kw, i, i2)
end
_fixd!(c, label, code, echo_first) = begin                               # FIXCW, FIXDG, FIXHTG: opts 3, 110, 111
    a3 = _dflt(c, 3, 1f0); a4 = _dflt(c, 4, 0f0); a5 = _dflt(c, 5, label == 1330 && _met(c) ? 999f0 * 0.3937f0 : _d999(c))
    c(label, c.kw, c.idt, _kl(c, 2), _is(c, 2), a3, _xcm(c, a4), _xcm(c, a5))
    _new!(c, code, (c.a[2], a3, a4, a5))
end
_ech!(c -> _fixd!(c, 1330, 90, true), "FIXCW")
_ech!(c -> _fixd!(c, 11030, 98, true), "FIXDG")
_ech!(c -> _fixd!(c, 11130, 99, true), "FIXHTG")
_ech!("DESIGN") do c                                                     # opt 10
    p = c.s.plot; n = Int(p.points_inv); ns = Int(p.nonstockable)
    x = p.gross_space
    if x < 0f0
        x = 1f0
        (n > 0 && ns > 0 && n - ns > 0) && (x = (Float32(n) - Float32(ns)) / Float32(n))
    end
    b, f, k = _design3(c.s)
    c(2010, c.kw, b, f, k, max(0, n), max(0, ns), max(0f0, p.sample_weight), x)
    c(2030)
end
# BAF, FPA, BRK as the 2010 lines print them
function _design3(s)
    p = s.plot
    _metric_variant(s.variant) || return (p.baf, p.fixed_plot_inv, p.min_dbh_var_plot)
    return (p.baf < 0f0 ? p.baf / 0.4046945f0 : p.baf * 0.2295643f0, p.fixed_plot_inv / 0.4046945f0, p.min_dbh_var_plot * 2.54f0)
end
_ech!(c -> c(2120, c.kw, c.s.control.ncycle), "NUMCYCLE")                # opt 11
_ech!("TFIXAREA") do c                                                   # opt 12
    t = c.s.plot.total_fixed_plot; c(2210, c.kw, _met(c) ? t * 0.4046945f0 : t)
end
_ech!("GROWTH") do c                                                     # opt 13
    k = c.s.control
    if _met(c); c(2310, c.kw, k.growth_idg, _ifx(k.growth_fint), k.growth_ihtg, _ifx(k.growth_finth), _ifx(k.growth_fintm))
    else; c(2310, c.kw, k.growth_idg, k.growth_fint, k.growth_ihtg, k.growth_finth, k.growth_fintm)
    end
end
_ech!(c -> c(2610, c.kw, c.s.control.cycle_year[1]), "INVYEAR")          # opt 16
_ech!("TREELIST") do c                                                   # opt 17
    a = c.a; p = c.p; a2 = _dflt(c, 2, 3f0); idt = c.idt; np = 2
    p[4] && (np = 3)
    (p[5] && a[5] > 0f0) && (np = 4)
    (p[6] && a[6] > 0f0) && (np = 5)
    (p[7] && a[7] > 0f0 && idt in (0, 1) && !(p[4] && a[4] == 1f0)) && (np = 6)
    _new!(c, 80, (a2, a[3:np+1]...))
    c(2710, c.kw, idt, a2, a[3])
    (np >= 3 && a[4] == 1f0) && c(2720)
    (np >= 3 && a[4] == 2f0) && c(2721)
    a[5] > 0f0 && c(2740)
    np == 6 && c(2745)
end
_ech!("CUTLIST") do c                                                    # opt 92
    a = c.a; a2 = _dflt(c, 2, 3f0); np = c.p[6] ? 5 : c.p[4] ? 3 : 2
    _new!(c, 199, (a2, a[3:np+1]...))
    c(9410, c.kw, c.idt, a2, a[3])
    (np == 3 && a[4] == 2f0) && c(9411)
    (np == 5 && a[6] > 0f0) && c(9412)
end
_ech!("ATRTLIST") do c                                                   # opt 135
    a2 = _dflt(c, 2, 3f0); np = c.p[4] ? 3 : 2
    _new!(c, 198, (a2, c.a[3:np+1]...))
    c(13510, c.kw, c.idt, a2, c.a[3])
end
_ech!(c -> (c(2910, c.kw); c.s.control.ev_x.mrep.e[:josum] = 0), "NOSUM")                             # opt 19
_ech!("ECHOSUM") do c                                                    # opt 21: LSUMRY, JOSUM (blkdat.f: 4)
    e = _mrep(c.s).e
    c.a[1] >= 1f0 && (e[:josum1] = _ifx(c.a[1]))
    e[:josum] = Int(get(e, :josum1, 4)); c(3110, c.kw, e[:josum])
end
_ech!("ENDFILE") do c                                                    # opt 65
    c(1410, c.kw, c.a[1] >= 1f0 ? _ifx(c.a[1]) : Int(get(_mrep(c.s).e, :josum1, 4)))
end
_ech!(c -> (c.kw == "NODEBUG " && delete!(_mrep(c.s).e, :debug); c(9999, c.kw)), "NODEBUG", "NOTRIPLE")   # opts 51, 53
_ech!("THINAUTO") do c                                                   # opt 23
    k = c.s.control; pr = (_dflt(c, 2, k.auto_min), _dflt(c, 3, k.auto_max), _dflt(c, 4, k.cut_eff))
    _new!(c, 222, pr); c(3310, c.kw, c.idt, pr)
end
for (kw, code) in ("THINBTA" => 223, "THINATA" => 224, "THINBBA" => 225, "THINABA" => 226)             # opts 24-27, :4090
    _ech!(kw) do c
        pr = (c.a[2], _dflt(c, 3, c.s.control.cut_eff), _dflt(c, 4, 0f0), _dflt(c, 5, _d999(c)), _dflt(c, 6, 0f0), _dflt(c, 7, _h999(c)))
        _new!(c, code, pr)
        c(4095, c.kw, c.idt, code <= 224 ? _xha(c, pr[1]) : _xba(c, pr[1]), pr[2], _xcm(c, pr[3]), _xcm(c, pr[4]), _xm(c, pr[5]), _xm(c, pr[6]))
    end
end
_ech!("THINPRSC") do c                                                   # opt 28
    p1 = _dflt(c, 2, c.s.control.cut_eff)
    _new!(c, 227, c.p[3] ? (p1, c.a[3]) : (p1,))
    c(3810, c.kw, c.idt, p1); c.p[3] && c(3820, _ifx(c.a[3]))
end
for (kw, code) in ("THINDBH" => 228, "THINHT" => 232)                    # opts 29, 35: :3901
    _ech!(kw) do c
        a = c.a; a3 = _dflt(c, 3, _d999(c)); a4 = _dflt(c, 4, c.s.control.cut_eff)
        a7 = (a[7] < 0f0 || a[6] > 0f0) ? 0f0 : a[7]; a6 = max(a[6], 0f0)
        _new!(c, code, (a[2], a3, a4, a[5], a6, a7))
        w = code == 228 ? "DBH=" : "HEIGHT="; x = code == 228 ? _xcm : _xm
        c(3910, c.kw, c.idt, w, x(c, a[2]), w, x(c, a3), a4)
        is = _is(c, 5)
        is != 0 ? c(3920, "SPECIES= ", _kl(c, 5), is, "IS") : c(3920, "ALL", " SPECIES", is, "ARE")
        (a6 > 0f0 || a7 > 0f0) && c(3930, _xha(c, a6), _xba(c, a7))
    end
end
_ech!("STATS") do c                                                      # opt 36
    c.p[1] && (_mrep(c.s).e[:alpha] = c.a[1])
    al = Float32(get(_mrep(c.s).e, :alpha, 0.05f0))                      # grinit.f ALPHA = 0.05
    if al <= 0f0 || al >= 1f0; al = 0.05f0; _mrep(c.s).e[:alpha] = al; c(4069); end
    c(4062, c.kw, al)
end
for (kw, code) in ("TOPKILL" => 111, "HTGSTOP" => 110)                   # opts 37, 38
    _ech!(kw) do c
        a = c.a; a6 = (code == 110 && !c.p[6]) ? 1f0 : a[6]
        _new!(c, code, (a[2], a[3], a[4], a[5], a6, a[7]))
        c(4082, c.kw, c.idt, _kl(c, 2), _is(c, 2), _xm(c, a[3]), _xm(c, a[4]), c.kw, a[5])
        c(4083, "HEIGHT GROWTH", a6, a[7])
        code == 111 && c(4083, "HEIGHT", a6, a[7])
    end
end
# SDEFLN (base/sdefln.f): MCFDLN, BFFDLN — opts 39, 40
function _echo_sdefln!(c, b0, b1)
    s = c.s; is = _is(c, 1); t = "(T13,'SPECIES= ',A,' (CODE= ',I2,'); B0=',F8.5,'; B1=',F8.5)"
    rpt(s, "(/1X,A8,'   COEFFICIENTS FOR LOG-LINEAR FORM AND',' DEFECT CORRECTION EQUATION')", c.kw)
    if is < 0
        g = Int(last(s.control.sp_groups[-is])); rpt(s, t, _kl(c, 1), is, b0[g], b1[g])
    elseif is == 0
        rpt(s, "(T13,'FOR ALL SPECIES THE FOLLOWING COEFFICIENTS HAVE ','BEEN SPECIFIED:')")
        for i in 2:3; c.p[i] && rpt(s, "(T23,'B',I1,'= ',F8.5)", i - 2, c.a[i]); end
    else
        rpt(s, t, first(_a10(c.rec.fields[1]), 3), is, b0[is], b1[is])
    end
end
_ech!("MCFDLN") do c
    c.s.control.fia_nvb && return
    _echo_sdefln!(c, c.s.control.sp_cf_form0, c.s.control.sp_cf_form1)
    v = c.s.variant; c(_on(c) ? 4111 : _eastv(v) ? 4110 : 4120)
end
_ech!("BFFDLN") do c
    _echo_sdefln!(c, c.s.control.sp_bf_form0, c.s.control.sp_bf_form1)
    v = c.s.variant; c(_eastv(v) || _on(c) ? 4210 : 4220)
end
# SDEFET (base/sdefet.f) when dated or in an event; else INITRE's own lines — opts 41, 42
for (kw, code, l0, l1) in (("MCDEFECT", 215, (4312, 4320, 4313), (4332, 4340, 4333)), ("BFDEFECT", 216, (4412, 4420, 4412), (4432, 4440, 4432)))
    _ech!(kw) do c
        is = _is(c, 2); a = c.a; v = c.s.variant
        if (c.p[1] && a[1] > 0f0) || c.s.control.lopevn
            vals = _fill_defect_vals(c.rec)
            _new!(c, code, (a[2], vals...))
            # WRITE (KARD(2)(7:10),'(I4)') IDT comes before KARD(2)(1:ILEN) is printed
            k2 = first(_a10(c.rec.fields[2]), 6) * (0 <= c.idt <= 9999 || -999 <= c.idt < 0 ? lpad(c.idt, 4) : "****")
            n = is < 0 ? length(rstrip(c.s.control.sp_group_names[-is])) : 3
            rpt(c.s, "(/1X,A8,T13,A,'; SPECIES=',A,' (CODE=',I2,'); 5 INCH TREES=',F6.2,'; 10 INCH TREES=',F6.2,'; 15 INCH TREES=',F6.2,/T13,'20 INCH TREES=',F6.2,';  25 INCH AND LARGER TREES=',F6.2)",
                c.kw, "DATE/CYCLE= " * k2[7:10], first(k2, n), is, vals)
            return
        end
        j = _on(c) ? 3 : _eastv(v) ? 1 : 2
        is == 0 && return c(l0[j], c.kw, a[3:7])
        is < 0 && j == 3 && (j = 1)                                      # metric/vbase: the group branch has no CASE('ON')
        c(l1[j], c.kw, _kl(c, 2), is, a[3:7])
    end
end
# DBHMIN TOPD STMP, BFMIND BFTOPD BFSTMP, SCFMIND SCFTOPD SCFSTMP of a species before any VOLUME card ({v}/grinit.f)
function _merch0(v, sp::Int)::NTuple{9,Float32}
    if v isa Ontario; t = (0f0, 10f0 * 0.3937f0, 30f0 * 0.0328084f0); return (t..., t..., 0f0, 0f0, 1f0)
    elseif v isa BritishColumbia
        t = ((sp == 7 ? 12.5f0 : 17.5f0) * 0.3937f0, 10f0 * 0.3937f0, 30f0 * 0.0328084f0); return (t..., t..., 0f0, 0f0, 1f0)
    elseif v isa Union{BlueMountains,EasternMontana,InlandEmpire,Kootenai,EastCascades}; t = (sp == 7 ? 6f0 : 7f0, 4.5f0, 1f0)
    elseif v isa Union{CentralCalifornia,OregonCoast}; t = (sp == 11 ? 6f0 : 7f0, 0f0, 1f0)
    elseif v isa Union{CentralIdaho,Teton,Utah}; t = (sp == 7 ? 7f0 : 8f0, 6f0, 1f0)
    elseif _eastv(v); return (0f0, 0f0, 0.5f0, 0f0, 0f0, 1f0, 0f0, 0f0, 1f0)
    elseif v isa SouthCentralOregon; t = (9f0, 0f0, 1f0)
    elseif v isa WestSierra; return (7f0, 4.5f0, 1f0, 10f0, 6f0, 1f0, 10f0, 6f0, 1f0)
    else; t = (0f0, 0f0, 1f0)
    end
    return (t..., t..., t...)
end
function _merch(s)::Matrix{Float32}                                      # (standard, species), kept while the cards are read
    get!(_mrep(s).e, :merch) do
        n = nspecies(s.variant); m = zeros(Float32, 9, n)
        for sp in 1:n, k in 1:9; m[k, sp] = _merch0(s.variant, sp)[k]; end
        m
    end
end
_kspp(s, is::Int) = is < 0 ? Int.(s.control.sp_groups[-is]) : is == 0 ? collect(1:nspecies(s.variant)) : [is]
_ech!("VOLUME") do c                                                     # opt 43
    s = c.s; s.control.fia_nvb && return
    a = c.a; is = _is(c, 2); m = _merch(s); fc = s.control.sp_form_class; v = s.variant; east = _eastv(v)
    sps = _kspp(s, is)
    put(k, sp) = begin
        for (r, f) in ((1, 3), (2, 4), (3, 5)); c.p[f] && (m[r, sp] = a[f]); end
        east && for (r, f) in ((7, 8), (8, 9), (9, 10)); c.p[f] && (m[r, sp] = a[f]); end
    end
    line(sp, lab) = begin
        k = (c.kw, _kl(c, 2), sp, _xcm(c, m[1, sp]), _xcm(c, m[2, sp]), _met(c) ? m[3, sp] * 30.48f0 : m[3, sp], fc[sp])
        v isa SoutheastAlaska ? c(4534, k...) : east ? c(4535, k..., m[7, sp], m[8, sp], m[9, sp]) : c(lab, k...)
        c.p[7] && c(4536, s.control.sp_methc[sp])
    end
    if is < 0
        for sp in sps; put(c, sp); line(sp, _met(c) ? 4535 : 4537); end
    elseif is == 0
        for sp in sps; put(c, sp); end
        c(4520, c.kw)
        c.p[3] && c(4521, _xcm(c, a[3]))
        c.p[4] && (v isa BritishColumbia ? c(4528) : c(4522, _xcm(c, a[4])))
        c.p[5] && c(4523, _met(c) ? a[5] * 30.48f0 : a[5])
        c.p[6] && c(v isa SoutheastAlaska ? 4526 : 4524, a[6])
        c.p[7] && c(4525, _met(c) ? a[7] : Float32(s.control.sp_methc[1]))   # ARRAY(7), 6 when the method was replaced
        if east; c.p[8] && c(4527, a[8]); c.p[9] && c(4528, a[9]); c.p[10] && c(4529, a[10]); end
    else
        put(c, is); line(is, 4535)
    end
end
_ech!("BFVOLUME") do c                                                   # opt 44
    s = c.s; a = c.a; is = _is(c, 2); m = _merch(s); fc = s.control.sp_form_class; ak = s.variant isa SoutheastAlaska
    sps = _kspp(s, is); mt = _on(c) || (_met(c) && is > 0)
    put(sp) = for (r, f) in ((4, 3), (5, 4), (6, 5)); c.p[f] && (m[r, sp] = a[f]); end
    line(sp) = begin                                                     # canada/bc prints a group's stored inches and feet
        c(ak ? 4634 : 4635, c.kw, _kl(c, 2), sp, mt ? _xcm(c, m[4, sp]) : m[4, sp], mt ? _xcm(c, m[5, sp]) : m[5, sp],
          mt ? m[6, sp] * 30.48f0 : m[6, sp], fc[sp])
        c.p[7] && c(4536, s.control.sp_methb[sp])
    end
    if is == 0
        for sp in sps; put(sp); end
        c(4620, c.kw)
        c.p[3] && c(4621, _xcm(c, a[3])); c.p[4] && c(4522, _xcm(c, a[4]))
        c.p[5] && c(4623, _met(c) ? a[5] * 30.48f0 : a[5])
        c.p[6] && c(ak ? 4626 : 4624, a[6])
        c.p[7] && c(4625, _met(c) ? a[7] : Float32(s.control.sp_methb[1]))
    else
        for sp in sps; put(sp); line(sp); end
    end
end
for (kw, code) in ("REGDMULT" => 96, "BAIMULT" => 91, "HTGMULT" => 92, "REGHMULT" => 93)               # opts 45, 58, 62, 70: :6005
    _ech!(kw) do c
        a3 = _dflt(c, 3, 1f0); _new!(c, code, (c.a[2], a3)); c(6030, c.kw, c.idt, _kl(c, 2), _is(c, 2), a3)
    end
end
_ech!("MINHARV") do c                                                    # opt 48
    a = c.a
    if _met(c)
        a3 = _on(c) ? a[3] : 0f0
        _new!(c, 200, (a[2], a3, a[4], a[5]))
        _on(c) ? c(5012, c.kw, c.idt, _xvol(c, a[2]), _xba(c, a[4]), _xvol(c, a[5])) :
                 c(5011, c.kw, c.idt, _xvol(c, a[2]), a3, _xba(c, a[4]), _xvol(c, a[5]))
    else
        _new!(c, 200, a[2:6]); c(5011, c.kw, c.idt, a[2:6])
    end
end
_ech!(c -> (_new!(c, 201, (c.a[2], c.a[3])); c(5160, c.kw, c.idt, _kl(c, 2), _is(c, 2), c.a[3])), "SPECPREF")   # opt 49
_ech!(c -> c(5410, c.kw, c.s.control.cut_eff), "CUTEFF")                 # opt 52
_ech!(c -> c(5610, c.kw), "REUSCORD")                                    # opt 55
_ech!(c -> c(6910, c.kw), "REUSCORH")                                    # opt 68
_ech!(c -> c(7510, c.kw), "REUSCORR")                                    # opt 74
_ech!(c -> _is(c, 1) == 0 ? c(5804, c.kw) : c(5808, c.kw, _kl(c, 1), _is(c, 1)), "NOCALIB")            # opt 56
_ech!("DGSTDEV") do c                                                    # opt 57
    d = c.s.control.dg_stddev_bound; c(5910, c.kw, d); d < 1f0 && c(5920)
end
_ech!("MORTMULT") do c                                                   # opt 59
    a3 = _dflt(c, 3, 1f0); a5 = _dflt(c, 5, _d999(c))
    _new!(c, 94, (c.a[2], a3, c.a[4], a5))
    c(6131, c.kw, c.idt, _kl(c, 2), _is(c, 2), a3)
    a3 > 0f0 && c(6130, _xcm(c, c.a[4]), _xcm(c, a5))
end
_ech!("NOHTDREG") do c                                                   # opt 60
    on = c.p[2] && c.a[2] > 0f0; is = _is(c, 1)
    is == 0 ? c(on ? 6206 : 6220, c.kw) : c(on ? 6215 : 6230, c.kw, _kl(c, 1), is)
end
_ech!(c -> c(6310, c.kw, Float32(c.s.rng.ss)), "RANNSEED")        # opt 61: RANSED gives the seed in use back in ARRAY(1)
_ech!("CHEAPO") do c                                                     # opt 63: JOSUME (blkdat.f: 13), LECBUG
    e = _mrep(c.s).e; c.p[1] && (e[:josume] = _ifx(c.a[1]))
    c(1410, c.kw, Int(get(e, :josume, 13))); c.p[6] && c(6510, true)
end
_ech!(c -> (c.p[1] && (_mrep(c.s).e[:icl4] = _ifx(c.a[1])); c(6610, c.kw, c.s.control.icl4)), "NUMTRIP")   # opt 64
_ech!(c -> c(6810, c.kw, _xba(c, c.s.control.ba_max)), "BAMAX")          # opt 66
_ech!("TCONDMLT") do c                                                   # opt 71
    _new!(c, 202, c.a[2:6]); c(7330, c.kw, c.idt, c.a[2:6])
end
_ech!("SCREEN") do c                                                     # opt 77: JOSCRN (blkdat.f: 6)
    e = _mrep(c.s).e; c.p[1] && (e[:joscrn] = _ifx(c.a[1])); c(7910, c.kw, Int(get(e, :joscrn, 6)))
end
_ech!("COMPRESS") do c                                                   # opt 78
    a2 = _dflt(c, 2, variant_maxtre(c.s.variant) ÷ 2); a3 = _dflt(c, 3, 50f0)
    _new!(c, 250, (a2, a3)); c(8020, c.kw, c.idt, a2, a3)
end
_ech!(c -> (c(8410, c.kw); rpt_esezcr(c.s)), "NOTREES")                  # opt 82
# ESEZCR ({estb,strp,ci}/esinit.f)
rpt_esezcr(s) = ke(s, "(T12,'(EZCRUISE OPTION IN REGENERATION ESTABLISHMENT ','MODEL IS AUTOMATICALLY INVOKED.)')")
_ech!("CALBSTAT") do c                                                   # opt 83: JOCALB = JOSUME, FNMIN, NCALHT
    e = _mrep(c.s).e
    c.p[2] && (e[:fnmin] = c.a[2]); c.p[3] && (e[:ncalht] = _ifx(c.a[3]))
    f = max(3f0, Float32(get(e, :fnmin, c.s.control.cal_fnmin))); n = max(3, Int(get(e, :ncalht, c.s.control.cal_ncalht)))
    e[:fnmin] = f; e[:ncalht] = n
    c(8510, c.kw, c.p[1] ? _ifx(c.a[1]) : Int(get(e, :josume, 13)), f, n)
end
_ech!(c -> _on(c) || _met(c) ? c(8720, c.kw, _ifx(c.a[1])) : c(8720, c.kw, _ifx(c.a[1]), c.a[2] > 0f0 ? _ifx(c.a[2]) : 15), "CLOSE")   # opt 85
_ech!(c -> c(8810, c.kw), "NOSCREEN")                                    # opt 86
_ech!(c -> c(8910, c.kw), "RRIN")                                        # opt 87
_ech!(c -> c(9977, c.kw), "ANIN")                                        # opt 99
_ech!("FIXMORT") do c                                                    # opt 88
    a = c.a; a3 = a[3]; a5 = _dflt(c, 5, _d999(c))
    a[6] < 3f0 && (a3 = clamp(a3, 0f0, 1f0))
    c(9030, c.kw, c.idt, _kl(c, 2), _is(c, 2), a3, _xcm(c, a[4]), _xcm(c, a5), a[6])
    if a[7] > 0f0
        l = a[7] == 1f0 ? 9032 : a[7] == 10f0 ? 9033 : a[7] == 11f0 ? 9034 : a[7] == 20f0 ? 9035 : a[7] == 21f0 ? 9036 : 0
        l == 0 ? kw!(c.s, 9037, a[7]) : c(l, a[7])
    end
    _new!(c, 97, (a[2], a3, a[4], a5, a[6], a[7]))
end
_ech!("SDIMAX") do c                                                     # opt 89
    a = c.a; is = _is(c, 1); p = c.s.plot
    c(9101, c.kw)
    a[2] > 0f0 && (is == 0 ? c(9104, _xha(c, a[2])) : c(9108, _kl(c, 1), is, _on(c) && is < 0 ? a[2] : _xha(c, a[2])))
    pc(x) = round(x * 100f0; digits = 3)
    c(9109, p.pct_sdimax_mort_lo > 0f0 ? pc(p.pct_sdimax_mort_lo) : 55f0, p.pct_sdimax_mort_hi > 0f0 ? pc(p.pct_sdimax_mort_hi) : 85f0)   # GRINIT 55., 85.
    c.p[7] || return
    c.s.variant isa Union{CentralRockies,Teton,Utah} || return c(9120)
    is == 0 ? c(9116, a[7]) : c(9117, _kl(c, 1), is, a[7])
end
_ech!("DELOTAB") do c                                                    # opt 90
    t = get!(() -> zeros(Int, 5), _mrep(c.s).e, :itable); j = c.p[1] ? Int(_ifx(c.a[1])) : 0
    j == 0 && (fill!(t, 1); return c(9215, c.kw))
    j > 4 && return c(9220, c.kw, j)
    j >= 1 || return
    t[j] = 1; c((9226, 9225, 9227, 9228)[j], c.kw, j)
end
_ech!(c -> c(9310, c.kw, c.s.control.dg_bjphi, c.s.control.dg_bjthet), "SERLCORR")                     # opt 91
_ech!(c -> (_new!(c, 443, (c.a[2],)); c(9510, c.kw, c.idt, c.a[2])), "RESETAGE")                       # opt 93
_ech!("SITECODE") do c                                                   # opt 94
    a = c.a; is = _is(c, 1); _mrep(c.s).e[:ipsi] = true
    is == 0 ? c(9618, c.kw, _xm(c, a[2])) : c(9610, c.kw, _kl(c, 1), is, _xm(c, a[2]))
    (is > 0 && c.p[3] && a[3] > 0f0) && c(9611)
    (c.p[2] && a[2] <= 7f0 && c.s.variant isa Union{CentralCalifornia,Klamath,SouthCentralOregon,WestSierra,OregonCoast}) && c(9620)
end
_ech!("CRNMULT") do c                                                    # opt 96
    a = c.a; _new!(c, 81, a[2:6]); a5 = a[5] <= 0f0 ? 99f0 : a[5]
    c(9854, c.kw, c.idt, _kl(c, 2), _is(c, 2), a[3], _xcm(c, a[4]), _xcm(c, a5), a[6])
end
_ech!("MANAGED") do c                                                    # opt 102
    idt = c.p[1] ? c.idt : Int32(0)
    if idt > 0; op_new!(c.s, idt, 82, (c.a[2],)); c(10010, c.kw, idt, c.a[2])
    else; c(c.p[2] && c.a[2] == 0f0 ? 10015 : 10020, c.kw, idt)
    end
end
_ech!("YARDLOSS") do c                                                   # opt 103
    x(k, d) = c.p[k] ? min(1f0, max(0f0, c.a[k])) : d
    pr = (x(2, 0f0), x(3, 0f0), x(4, 1f0)); _new!(c, 203, pr); c(10110, c.kw, c.idt, pr)
end
_ech!("STRCLASS") do c                                                   # opt 105: KSSTAG (base/ksstag.f; metric/base)
    e = _mrep(c.s).e; c.p[1] && (e[:sstg_prt] = c.a[1] != 0f0)
    t = c.s.control.strclass_thresh
    ke(c.s, "(/A8,'   STAND STRUCTURAL CLASSES WILL BE ','COMPUTED.'/T12,'OUTPUT PRINTING CODE = ',F3.0,' (0=NO OUTPUT, 1=PRINT)'/T12,'THE PERCENTAGE OF A TREE HEIGHT THAT A GAP MUST EXCEED =',T76,F6.1/T12,'THE DBH BREAK BETWEEN SEEDLING/SAPLINGS AND ','POLE-SIZED TREES =',T76,F6.1/T12,'THE DBH BREAK BETWEEN POLE-SIZED AND LARGE, OLDER, TREES =',T76,F6.1/T12,'THE MINIMUM COVER PERCENT TO QUALIFY A POTENTIAL STRATUM =',T76,F6.1/T12,'THE MINIMUM TREE/" *
       (_met(c) ? "HA" : "ACRE") * " TO BE CLASSIFIED STAND INITIATION =',T76,F6.1/T12,'THE MINIMUM PERCENT OF MAXSDI TO BE CLASSIFIED ','STEM EXCLUSION =',T76,F6.1)",
       c.kw, get(e, :sstg_prt, true) ? 1f0 : 0f0, t[1], _xcm(c, t[2]), _xcm(c, t[3]), t[4], _xha(c, t[5]), t[6])
end
_ech!("MODTYPE") do c                                                    # opt 106
    p = c.s.plot
    c.s.variant isa CentralRockies && (c(10430, c.kw, p.model_type); c(10450))
    c(10455, c.kw, p.user_forest_type)
    _on(c) && c(10440)
end
_ech!("FVSSTAND") do c                                                   # opt 107
    _new!(c, 204, c.p[2] ? (c.a[2], c.a[3]) : (c.a[2],))                # NP=1; a non-blank field 2: NP=2
    c(c.p[2] && c.a[2] == 1f0 ? 10510 : c.p[2] && c.a[2] == 2f0 ? 10515 : 10520, c.kw, c.idt)
end
_ech!("PRUNE") do c                                                      # opt 108
    a = c.a; a2 = a[2] <= 0f0 ? 2f0 : a[2]; a4 = a[4] <= 0f0 ? 0.5f0 : min(a[4], 1f0); a7 = a[7] <= 0f0 ? (_met(c) ? 99f0 * 0.3937f0 : 99f0) : a[7]
    _new!(c, 249, (a2, a[3], a4, a[5], a[6], a7))
    c(10605, c.kw, c.idt, a2, a[3], a4, _kl(c, 5), _is(c, 5), a[6], a7)              # the metric copies print the converted values
end
_ech!("SVS") do c                                                        # opt 109: SVKEY (base/svkey.f)
    k = c.s.control; s = c.s; e = _mrep(s).e; t = "(T12,A)"
    rpt(s, "(/A8,'   PRODUCE SVS-READY DATA'/T12,'PLOT GEOMETRY CODE = ',I2,' (0=SQUARE, IGNORE POINTS; 1=SUBDIVIDED SQUARE; ','2=ROUND, IGNORE POINTS; 3=SUBDIVIDED CIRCLE)'/T12,'GROUND FILE GRID RESOLUTION (ZERO IMPLIES NO GROUND FILE)= ',I3)",
        c.kw, k.svs_iplgem, k.svs_igrid)
    rpt(s, t, k.svs_irpoles == 0 ? "RANGE POLES ARE NOT DRAWN." : "RANGE POLES ARE DRAWN.")
    rpt(s, t, k.svs_idplots == 0 ? "SUBPLOT BOUNDARIES ARE NOT DRAWN." : "SUBPLOT BOUNDARIES ARE DRAWN.")
    rpt(s, t, k.svs_imetric == 0 ? "OUTPUT DATA ARE IMPERIAL." : "OUTPUT DATA ARE METRIC.")
    rpt(s, "(T12,'COLOR INDEX= ',I4)", k.svs_icolidx)
    c.p[7] && rpt(s, t, "SVS RUNS BUT NO OUTPUT FILES ARE PRODUCED.")
end
# THINSDI 11200, THINCC 11500, THINRDEN 12400, THINPT 12900, THINRDSL 13600 — opts 112, 115, 124, 129, 136
for (kw, code, l) in (("THINSDI", 230, 11220), ("THINCC", 231, 11520), ("THINRDEN", 234, 12420), ("THINPT", 235, 12920), ("THINRDSL", 236, 12420))
    _ech!(kw) do c
        if kw == "THINRDSL" && !(c.s.variant isa Northeast)
            _kdmp!(c.s); return kw!(c.s, 13601)
        end
        p2 = _dflt(c, 3, c.s.control.cut_eff); is = _is(c, 4)
        d = _d999(c); (_on(c) || _met(c)) && kw in ("THINSDI", "THINPT") && (d *= 0.3937f0)            # converted after the default
        p4 = _dflt(c, 5, 0f0); p5 = _dflt(c, 6, d); p6 = _dflt(c, 7, 0f0)
        (p6 == 0f0 && p2 > 0f0) && (p2 = 0f0)
        _new!(c, code, (c.a[2], p2, Float32(is), p4, p5, p6))
        c(l, c.kw, c.idt, (_met(c) && kw in ("THINRDEN", "THINRDSL")) ? c.a[2] / 4.3560773f0 : c.a[2])
        p2 == 0f0 ? c(l + 1, _kl(c, 4), is, _xcm(c, p4), _xcm(c, p5)) : c(l + 2, p2, _kl(c, 4), is, _xcm(c, p4), _xcm(c, p5))
        c(l + (p6 == 0f0 ? 3 : p6 == 1f0 ? 4 : 5))
        kw == "THINPT" && c(12926)
    end
end
_ech!("LOCATE") do c                                                     # opt 113
    p = c.s.plot; c(11310, c.kw, p.latitude, p.longitude, p.state, p.county)
end
_ech!("THINMIST") do c                                                   # opt 122
    p1 = c.a[2]; (p1 < 0f0 || p1 > 6f0) && (p1 = 0f0)
    pr = (p1, max(0f0, c.a[3]), _dflt(c, 4, _d999(c)), _dflt(c, 5, c.s.control.cut_eff))
    _new!(c, 233, pr)
    p1 == 0f0 ? c(12215, c.kw, c.idt) : c(12220, c.kw, c.idt, p1)
    c(12225, _xcm(c, pr[2]), _xcm(c, pr[3]), pr[4])
end
_ech!("TREESZCP") do c                                                   # opt 123
    cd = _dflt(c, 2, _d999(c)); cp = _dflt(c, 3, 1f0); id = _ifx(c.a[4]); ch = _dflt(c, 5, _h999(c)); is = _is(c, 1)
    is == 0 ? c(12315, c.kw, _xcm(c, cd), cp, id, _xm(c, ch)) : c(12320, c.kw, _kl(c, 1), is, _xcm(c, cd), cp, id, _xm(c, ch))
end
_ech!("DATASCRN") do c                                                   # opt 127
    k = c.s.control; is = _is(c, 3); c(12708, c.kw)
    is != 0 ? c(12709, "SPECIES= ", _kl(c, 3), is, "IS") : c(1411, "ALL", " SPECIES", is, "ARE")
    x = c.s.variant isa BritishColumbia ? 2.54f0 : 1f0                   # metric/vbase (ON) prints inches
    c(12710, k.scrn_lo * x, k.scrn_hi * x)
end
_ech!("POINTREF") do c                                                   # opt 131
    c(c.s.control.ithnpi == 1 ? 13110 : 13111, c.kw)
end
_ech!("ECHO") do c                                                       # opt 132
    m = _mrep(c.s); m.lkecho = true; kw!(c.s, 13210, c.kw, _jrecnt!(c.s))
end
_ech!("NOECHO") do c                                                     # opt 133
    m = _mrep(c.s); m.lkecho = false; m.e[:jrecnt] = m.e[:kw][1].record_count; kw!(c.s, 13310, c.kw)
end
# JRECNT at ECHO and at a PROCESS under NOECHO
function _jrecnt!(s)
    e = _mrep(s).e; i = Int(e[:kw][1].record_count); j = Int(get(e, :jrecnt, 0))
    return e[:jrecnt] = i > j ? i - j - 1 : i
end
_ech!(c -> c(13410, c.kw, _ifx(c.a[1])), "CYCLEAT")                      # opt 134
_ech!("MORTMSB") do c                                                    # opt 137
    k = c.s.control; f = Int(k.msb_flag)
    c(13710, c.kw, _xcm(c, k.msb_qmd), k.msb_slope, k.msb_eff, _xcm(c, k.msb_dlo), _xcm(c, k.msb_dhi), f)
    f == 1 && rpt_echo(c.s) ? kw!(c.s, 13711) : f == 2 && rpt_echo(c.s) ? kw!(c.s, 13712) : kw!(c.s, 13713)
end
_ech!("SETSITE") do c                                                    # opt 138
    a = c.a; is = _is(c, 4)
    h = c.p[2] ? Float32(get(_mrep(c.s).e, :setsite_kodtyp, _ifx(a[2]))) : a[2]
    c(13830, c.kw, c.idt)
    h != 0f0 && c(13832, _ifx(h))
    a[3] != 0f0 && c(13836, a[3])
    a[5] != 0f0 && (c(13833, _kl(c, 4), is, a[5]); c(a[6] == 0f0 ? 13834 : 13835))
    a[7] != 0f0 && c(13837, a[7])
    _new!(c, 120, (h, a[3], a[4], a[5], a[6], a[7]))
end
_ech!("SDICALC") do c                                                    # opt 140
    k = c.s.control; c(14010, c.kw, rpad(k.zeide_sdi ? "ZEIDE" : "REINEKE", 7), _xcm(c, k.dbh_stage), _xcm(c, k.dbh_zeide))
end
_ech!("SPLEAVE") do c                                                    # opt 144
    p2 = _dflt(c, 3, 1f0); is = _is(c, 2); _new!(c, 206, (Float32(is), p2))
    c(p2 > 0f0 ? 14410 : 14420, c.kw, c.idt, _kl(c, 2), is)
end
_ech!("CCADJ") do c                                                      # opt 145
    c.p[1] || return c(14505, c.kw, c.s.control.cc_coef)
    _new!(c, 444, (c.a[2],)); c(14510, c.kw, c.idt, c.a[2])
end
_ech!("PRMFROST") do c                                                   # opt 146
    _new!(c, 445, (c.a[2],)); c(14620, c.kw, c.idt, c.a[2] == 1f0 ? "ON " : "OFF")
end
_ech!("FERTILIZ") do c                                                   # opt 34: FFIN (base/ffin.f)
    s = c.s; a = c.a; a2 = _dflt(c, 2, 200f0)
    if a2 != 200f0
        ke(s, "(T13,'ONLY TREATMENTS WITH 200 POUNDS NITROGEN ','CAN BE REPRESENTED.  PARAMETER CHANGED ACCORDINGLY.')")
        a2 = 200f0
    end
    a5 = _dflt(c, 5, 1f0); _new!(c, 260, (a2, a[3], a[4], a5))
    rpt(s, "(/1X,A8,'   DATE/CYCLE=',I5,'; APPLY ',F6.0,' POUNDS ','NITROGEN, ',F6.0,' POUNDS PHOSPHORUS, AND ',F6.0,' POUNDS POTASSIUM PER ACRE.'/T13,'THE EFFECT OF THIS APPLICATION IS MULTIPLIED BY ',F10.4)",
        c.kw, c.idt, a2, a[3], a[4], a5)
    (a[3] > 0f0 || a[4] > 0f0) && rpt(s, "(T13,'TREATMENTS WITH PHOSPHORUS AND POTASSIUM CAN NOT ','BE REPRESENTED.  THESE VALUES WILL BE IGNORED.')")
end
_ech!("SETPTHIN") do c                                                   # opt 128 (12812, 12816: `_setpthin_params`)
    p1, p2 = c.s.control.schedule[end].params
    _new!(c, 248, (p1, p2))
    c(p2 == 1f0 ? 12824 : p2 == 2f0 ? 12825 : p2 == 3f0 ? 12826 : p2 == 4f0 ? 12827 : p2 == 5f0 ? 12828 : 12829, c.kw, c.idt, p1, p2)
end
# opt 130 (KODFOR's region first: `voleqnum_region`; an invalid number prints the message in either echo mode)
_ech!("VOLEQNUM") do c
    s = c.s; s.control.fia_nvb && return
    v = s.variant; is = _is(c, 1); known = s.plot.user_forest_code > 0
    ir = v isa BritishColumbia ? 1 : known ? voleqnum_region(s) : _voleqnum_default_region(v)
    ok = [true, true]; k = [_a10(c.rec.fields[2]), _a10(c.rec.fields[3])]
    for i in 1:2
        c.p[i+1] || continue
        ok[i], ir = voleqnum_check(v, ir, rstrip(k[i]), known)
    end
    put(good, lg, lb, list...) = good ? c(lg, list...) : kw!(s, lb, list...)
    if is < 0
        c.p[2] && put(ok[1], 13008, 13003, c.kw, _kl(c, 1), is)
        c.p[3] && put(ok[2], 13009, 13004, c.p[2] ? " "^8 : c.kw, _kl(c, 1), is)
        return
    elseif is == 0
        c.p[2] && put(ok[1], 13020, 13006, c.kw)
        c.p[3] && put(ok[2], 13021, 13016, c.p[2] ? " "^8 : c.kw)
        return
    end
    if c.p[2]
        put(ok[1], 13030, 13030, c.kw, _kl(c, 1), is); ok[1] || (k[1] = "***INVALID")
    end
    if c.p[3]
        c.p[2] || put(ok[2], 13030, 13030, c.kw, _kl(c, 1), is)
        ok[2] || (k[2] = "***INVALID")
    end
    c.p[2] && c.p[3] ? c(13040, k[1], k[2]) : c.p[2] ? c(13041, k[1]) : c.p[3] ? c(13042, k[2]) : kw!(s, 13043)
end

# ── keywords with their own records, and the ones whose echo falls between two ERRGROs ──────────────────────────

# FNDKEY's miss (base/fndkey.f) and INITRE's ERRGRO(.TRUE.,1)
fndkey_miss!(s, rec, kr) = (rpt(s, "(/1X,'''',A8,''' :KEYWORD SPECIFIED')", _a8(rec.name)); errgro!(s, 1; irecnt = kr.record_count))

# READCORD, READCORH, READCORR (opts 54, 67, 73): 5670 (NSP(I,1)(1:2),COR(I),I=1,MAXSP)
_echo_corr(s, l::Int, vals) = rpt_on(s) ?
    (ke(s, l); ke(s, 5670, [(_cnsp(s, i), Float32(vals[i])) for i in 1:nspecies(s.variant)]); nothing) : nothing

function _echo_treedata(s, rec, istdat)                                  # opt 4
    c = EchoCard(s, rec); c(1410, c.kw, istdat)
    if c.p[5]
        is = _is(c, 5)
        is != 0 ? c(1411, "SPECIES= ", _kl(c, 5), is, "IS") : c(1411, "ALL", " SPECIES", is, "ARE")
    end
    (c.p[3] || c.p[4]) && (k = c.s.control; c(1405, _xcm(c, k.scrn_lo), _xcm(c, k.scrn_hi)))
    c.p[2] && c(1420)
    return
end

function _echo_defect(s, rec, idtype::Int, is::Int, wk)                  # opt 119
    c = EchoCard(s, rec); v = s.variant; east = _eastv(v); on = _on(c); met = _met(c); fia = s.control.fia_nvb
    ign = s.control.defect_ignore_input; w = Float32.(wk[1:8]); lk = rpt_echo(s)
    cub = idtype != 2; brd = idtype != 1
    l = is == 0 ? (on ? (11930, 11931) : east ? (11912, 11913) : (11920, 11921)) :
        (on && is > 0) ? (11936, 11937) : (on || east) ? (11932, 11933) : (11934, 11935)
    nm = is == 0 ? () : (_kl(c, 2), is)
    if is < 0
        lk || return
        cub && (fia ? kw!(s, 11940, c.kw) : kw!(s, l[1], c.kw, nm..., w))
        brd && ((fia && east) ? kw!(s, 11941, c.kw) : kw!(s, l[2], c.kw, nm..., w))
        return
    end
    # `IDTYPE.EQ.0 .OR. IDTYPE.EQ.1 .AND. LKECHO`: a card for both volumes prints under NOECHO too (the metric INITREs test LKECHO)
    p1 = met ? lk : (idtype == 0 || lk); p2 = met ? lk : (idtype == 0 || lk || (is > 0 && !east))
    if cub && p1
        if fia; is == 0 ? kw!(s, 11940, c.kw) : kw!(s, 11940)            # the one-species WRITE has no list
        else; kw!(s, l[1], c.kw, nm..., w); ign && kw!(s, 11909)
        end
    end
    if brd && p2
        if fia && east && (is == 0 || idtype == 0); is == 0 ? kw!(s, 11941, c.kw) : kw!(s, 11941)
        else; kw!(s, l[2], c.kw, nm..., w); ign && kw!(s, 11909)
        end
    end
    return
end

# LBSPLR (base/lbsplr.f), LBAGLR (base/lbaglr.f), LBDSET (base/lbdset.f): the set in pieces of 100 characters
_echo_pieces(f, fmt, t) = for i in 1:100:max(1, length(t)); f(fmt, t[i:min(i + 99, length(t))]); end
function _echo_splabel(s, set, kode::Int)
    kode > 1 && return
    ke(s, "(/A8,'   STAND POLICY LABEL SET:')", "SPLABEL ")
    _echo_pieces((f, t) -> ke(s, f, t), "(T12,A)", join(set, ", "))
    kode == 1 && rpt(s, "(/'********   WARNING: THIS LABEL SET IS SHORTER ','THAN THE ONE YOU SPECIFIED.')")
    return
end
function _echo_agplabel(s, set, kode::Int, open::Bool)
    kode > 1 && return
    rpt(s, "(/1X,A8,'   ACTIVITY GROUP LABEL SET: ')", "AGPLABEL")
    _echo_pieces((f, t) -> rpt(s, f, t), "(T13,A)", join(set, ", "))
    kode == 1 && rpt(s, "(/' ********   WARNING: THIS LABEL SET IS SHORTER ','THAN THE ONE YOU SPECIFIED.')")
    open || rpt(s, "(/' ********   ERROR: THIS ACTIVITY GROUP LABEL IS NOT',' PART OF AN ACTIVITY GROUP AND WILL BE IGNORED.')")
    return
end
function rpt_lbdset(s)
    k = s.control; k.lbsets || return
    told(j) = j > 0 && rpt(s, "(/'********   WARNING: ',I2,' ACTIVITY GROUP(S) HAD ','NO LABEL AND WERE ASSIGNED THE STAND POLICY ','LABEL SET.')", j)
    j = count(g -> g === nothing || isempty(g), k.ag_groups)             # LENAGL ≤ 0 (lbdset.f:58-65)
    k.stand_labels === nothing || return told(j)                         # an SPLABEL card: LENSLS ≥ 0
    set = String[]
    for g in k.ag_groups                                                 # LENAGL/AGLSET of every activity group
        g === nothing && continue
        add = [x for x in g if !(x in set)]
        if length(join(vcat(set, add), ", ")) > 250
            rpt(s, "(/'********   ERROR:  DEFAULT STAND LABEL ','SET IS TOO LONG.  THE FOLLOWING ACTIVITY GROUP ','IS NOT INCLUDED.'/'ACTIVITY LABEL:  ',A)", join(g, ", "))
        else
            append!(set, add)
        end
    end
    isempty(set) && return
    ke(s, "(/'SPLABEL',T12,'STAND POLICY LABEL SET: ')")
    _echo_pieces((f, t) -> ke(s, f, t), "(T12,A)", join(set, ", "))
    return told(j)
end

function _echo_open(s, rec, is0::Int, name)                              # opt 84: KEYOPN (base/keyopn.f)
    a = rec.values; iform = a[5] > 0f0 ? 2 : 1; im = Int(_ifx(a[4])); (iform == 1 && im < 150) && (im = 150)
    ke(s, "(/,A8,'   DATA SET REFERENCE NUMBER = ',I5,'; BLANK=',A4,'; STATUS=',A7/T12,'MAXIMUM RECORD LENGTH (IGNORED ON SOME MACHINES) =',I4,'; FILE FORM=',I2,' (1=FORMATTED, 2=UNFORMATTED)',/T12,'DATA SET NAME = ',A)",
       _a8(rec.name), _ifx(a[1]), a[2] == 0f0 ? "ZERO" : "NULL", rpad(("UNKNOWN", "NEW", "OLD", "FRESH")[is0], 7), im, iform, name)
    return
end

function _echo_thinqfa(s, rec, is::Int, pr)                              # opt 141
    c = EchoCard(s, rec); _new!(c, 237, pr); met = _met(c)
    c(41110, c.kw, c.idt, _xcm(c, pr[1]), _xcm(c, pr[2]))
    is != 0 ? c(41114, " SPECIES= ", _kl(c, 4), is, "IS") : c(41114, " ALL", " SPECIES", is, "ARE")
    t = pr[7] == 0f0 ? "TARGET BA=" : pr[7] == 1f0 ? (met ? "TARGET TPH=" : "TARGET TPA=") : "TARGET SDI="
    c.p[7] && (_mrep(s).e[:qfa_x] = c.a[7])                              # ON prints X, which a card with a blank field 7 leaves alone
    c(41117, pr[4], _xcm(c, pr[5]), rpad(t, 11), _on(c) ? get(_mrep(s).e, :qfa_x, 0f0) : pr[6])
    return
end

function _echo_process(s, rec)                                           # opt 1
    rpt_echo(s) || kw!(s, 95, _jrecnt!(s))
    kw!(s, 105, _a8(rec.name)); return
end

# OPNEWC (base/opnewc.f): the PARMS fields as they were read
_echo_opnewc(s, rec, idt) = (ke(s, "(/A8,'   DATE/CYCLE=',I5,';  ',70A1)", _a8(rec.name), idt,
    [string(x) for x in uppercase(join(_a10.(rec.fields[rec.parms_field:7])))]); nothing)

# ALGCMP's messages (base/algcmp.f), written ahead of its caller's ERRGRO 12
const _ALGCMP_MSG = Dict(1 => "'NOT ENOUGH STORAGE TO STORE EXPRESSION.'", 2 => "'MISMATCHED OR OTHER MISUSE OF PARENTHESIS.'",
    4 => "'NOT ENOUGH STORAGE TO COMPILE EXPRESSION.'", 5 => "'A COMMA WAS USED WITHOUT AN OPERATOR THAT',' ALLOWS ONE.'",
    6 => "'A VARIABLE OR NUMBER (TOKEN) IS TOO LONG.'", 7 => "'AN ILLEGAL VARIABLE WAS FOUND.'",
    8 => "'A LOGICAL EXPRESSION WAS EXPECTED BUT NOT FOUND.'", 9 => "'NO EXPRESSION WAS FOUND.'")
_algcmp_rpt(s, irc::Integer) = haskey(_ALGCMP_MSG, irc) ? rpt(s, "(/T12," * _ALGCMP_MSG[irc] * ")") : nothing

# activity code of a PARMS keyword
const _PARMS_CODE = Dict("THINAUTO" => 222, "THINBTA" => 223, "THINATA" => 224, "THINBBA" => 225, "THINABA" => 226, "THINPRSC" => 227,
    "THINDBH" => 228, "THINSDI" => 230, "THINCC" => 231, "THINHT" => 232, "THINMIST" => 233, "THINRDEN" => 234, "THINPT" => 235,
    "THINRDSL" => 236, "THINQFA" => 237, "SETPTHIN" => 248, "SPECPREF" => 201, "MINHARV" => 200, "SPLEAVE" => 206, "TCONDMLT" => 202,
    "YARDLOSS" => 203, "PRUNE" => 249, "BAIMULT" => 91, "HTGMULT" => 92, "REGHMULT" => 93, "REGDMULT" => 96, "MORTMULT" => 94,
    "FIXDG" => 98, "FIXHTG" => 99, "FIXMORT" => 97, "HTGSTOP" => 110, "TOPKILL" => 111, "CRNMULT" => 81, "FIXCW" => 90,
    "FERTILIZ" => 260, "MCDEFECT" => 215, "BFDEFECT" => 216, "SETSITE" => 120, "PRMFROST" => 445, "RESETAGE" => 443, "CCADJ" => 444,
    "SIMFIRE" => 2506, "FMORTMLT" => 2554)
function _parms_code(kw::AbstractString)::Int
    haskey(_PARMS_CODE, kw) && return _PARMS_CODE[kw]
    x = _parms_spec(kw)[2]
    return x isa Integer ? Int(x) : x isa Tuple ? Int(x[2]) : 0
end

# opt 20: the debug requests themselves (DBPRSE, base/dbprse.f) switch nothing on here
function _kw_debug!(s, rec, kr)
    k = Int(_ifx(rec.values[1])); (k < 0 || k > MAXCYC) && (k = 0)
    k == 0 ? ke(s, 3010, _a8(rec.name)) : ke(s, 3020, _a8(rec.name), k)
    e = _mrep(s) === nothing ? Dict{Symbol,Any}() : _mrep(s).e
    rec.present[2] || (k == 0 && (e[:debug] = true); return)                # DBCHK (DEBUG,'INITRE',6,0)
    while true
        eof(kr.io) && (errgro_fatal!(s, 2; irecnt = kr.record_count); return)
        r = rstrip(first(read_raw_line!(kr), 250))
        rpt(s, "(T13,A)", isempty(r) ? " " : r)
        k == 0 && "INITRE" in split(uppercase(r)) && (e[:debug] = true)
        any(t -> startswith(t, '&'), split(r)) || return
    end
end

# ── OPTIONS SELECTED BY DEFAULT: PROCESS after its FVS08 (initre.f:255-553) ─────────────────────────────────────

# ADJUSTL(CPVREF), ADJUSTL(ECOREG); ASPECT, SLOPE in the degrees and percent they were given in
_cpvref(s) = rpad(lstrip(s.plot.pv_ref), 10)
_ecoreg(s) = rpad(lstrip(s.plot.ecoregion), 4)
# ASPECT and SLOPE as read, in degrees and percent ({v}/grinit.f: 0 and 5; KT 45 and 30)
_aspslo(s) = (e = _mrep(s).e; k = s.variant isa Kootenai; (Float32(get(e, :asp, k ? 45f0 : 0f0)), Float32(get(e, :slo, k ? 30f0 : 5f0))))
rpt_aspslo!(s, a, b) = (e = _mrep(s).e; a === nothing || (e[:asp] = Float32(a)); b === nothing || (e[:slo] = Float32(b)); nothing)
_becname(s) = rpad(String(_mrep(s) === nothing ? "ICHmw2/01" : get(_mrep(s).e, :becname, "ICHmw2/01")), 15)
_elevm(s) = s.plot.elevation * 100f0 * 0.3048f0

# the location line after the STDINFO card (l = its FORMATs) and in the default section
function _rpt_stdinfo(s, put, l::NamedTuple, kw)
    p = s.plot; v = s.variant; e = _mrep(s).e; a, b = _aspslo(s); kf = v isa Southern ? p.user_forest_code : get(e, :kodfor, p.user_forest_code); kt = Int(s.control.ev_x.hab_kodtyp)
    t = (p.stand_age, a, b)
    org = isempty(kw) ? () : (p.stand_origin,)
    if v isa BritishColumbia; put(l.bc, kw..., _becname(s), t..., _elevm(s), _cpvref(s))
    elseif v isa Ontario; put(l.on, kw..., kf, kt, t..., _elevm(s), _cpvref(s))
    elseif v isa Union{CentralRockies,Utah,Teton,WestSierra}
        put(l.r4, kw..., kf, _a10(String(get(e, :hab_kard2, ""))), kt, t..., p.elevation, _cpvref(s), _ecoreg(s), org...)
    elseif v isa Southern; put(l.sn, kw..., kf, (isempty(strip(p.eco_unit)) ? "\0"^8 : rpad(first(p.eco_unit, 8), 8)), t..., p.elevation, _cpvref(s), _ecoreg(s), org...)
    else; put(v isa SoutheastAlaska ? l.ak : l.d, kw..., kf, kt, t..., p.elevation, _cpvref(s), _ecoreg(s), org...)
    end
    return
end
_echo_stdinfo(s, rec) = (rec.present[2] || (_mrep(s).e[:hab_kard2] = ""); _rpt_stdinfo(s, (l, x...) -> ke(s, l, x...), (bc = 24101, on = 2414, r4 = 2411, sn = 2413, ak = 2412, d = 2410), (_a8(rec.name),)))

"INITRE from the PROCESS counts to the call of SITSET; `habtyp!` = the FORKOD and HABTYP calls of a stand without STDINFO."
function rpt_default1(s, habtyp!)
    p = s.plot; v = s.variant
    kw!(s, 120); kw!(s, 130)
    f = s.control.tree_format
    v isa Union{LakeStates,Ontario} && !get(_mrep(s).e, :ltrerd, false) && (f = replace(f, "I2,2I3" => "I2,    2I3"))   # their blkdat.f
    f = rpad(f, 160)
    get(_mrep(s).e, :ltrerd, false) || kw!(s, 133, f[1:80], f[81:160])
    b, x, k = _design3(s)
    sw = p.sample_weight < 0f0 ? Float32(p.points_inv) : p.sample_weight
    kw!(s, 2010, "DESIGN", b, x, k, p.points_inv, p.nonstockable, sw, p.gross_space)
    p.gross_space != 1f0 && kw!(s, 134, p.gross_space)
    _mrep(s).e[:hab_kard2] = ""
    habtyp!()
    _rpt_stdinfo(s, (l, z...) -> kw!(s, l, z...), (bc = 132, on = 136, r4 = 139, sn = 135, ak = 131, d = 138), ())
    return
end

# SITSET ({v}/sitset.f) goes on with its own lines: the model type (CR, OP) ahead of everything else …
const _CR_MODTYP = ("SOUTHWEST MIXED CONIFERS  ", "SOUTHWEST PONDEROSA PINE  ", "BLACK HILLS PONDEROSA PINE", "SPRUCE-FIR                ", "LODGEPOLE PINE            ")
function rpt_sitset_model(s)
    v = s.variant; (v isa Union{CentralRockies,Olympic} && rpt_on(s)) || return
    cr = v isa CentralRockies; m = Int(cr ? s.plot.model_type : s.control.org_imodty)          # OP: ORGINFO only (initre.f:3548 MODTYPE sets IMODTY for CR alone)
    (cr && s.control.fia_nvb && s.control.fvb.mrchlmts == 1 && !(1 <= m <= 5)) && (m = _CR_DEFMT[clamp(Int(get(_mrep(s).e, :ifor, 15)), 1, 23)])   # SETCUBICDFLTS ran first (:143)
    lab(k) = cr ? _CR_MODTYP[k] : k == 3 ? "STAND MANAGEMENT COOP     " : "NORTHWEST OREGON          "
    rpt(s, "(/'MODTYPE    KEYWORD NOW BEING PROCESSED')")
    if cr ? 1 <= m <= 5 : 2 <= m <= 3
        rpt(s, "(T12,'MODEL TYPE FOR THIS PROJECTION IS ',I4,'. ',A26)", m, lab(m))
    else
        m = cr ? _CR_DEFMT[clamp(Int(get(_mrep(s).e, :ifor, 15)), 1, 23)] : 2
        rpt(s, "(T12,'MODEL TYPE NOT RECOGNIZED. BEING SET TO',I4,'= ',A26,'  FOR FURTHER PROCESSING')", m, lab(m))
    end
    return
end
# … its warnings about the site species, from inside the variant's site setup …
rpt_site_missing(s) = rpt(s, s.variant isa Ontario ?
    "(/,3(' ***************'/),' WARNING: SITE SPECIES ','AND/OR SITE CODE IS MISSING.  A DEFAULT IS BEING ASSIGNED.',' THIS PROJECTION SHOULD NOT BE TAKEN SERIOUSLY.',/,3(' ***************'/),/)" :
    "('***************WARNING: SITE SPECIES ','AND/OR SITE CODE IS MISSING.  A DEFAULT IS BEING ASSIGNED.')")
rpt_site_range(s, sp) = rpt(s, "('***** WARNING - THE SITE SPECIES (',A4,') SITE INDEX ',' VALUE WAS OUTSIDE OF THE ALLOWABLE RANGE, ','THE VALUE USED WAS ',F5.1)",
    rpad(strip(s.species.alpha[sp]), 4), s.plot.sp_site_index[sp])
# (NTOHI: an SDI maximum was cut down to the forest's, FORMAX)
rpt_ntohi!(s, formax) = (rpt_on(s) && (_mrep(s).e[:ntohi] = Float32(formax)); nothing)

# … and the tables, once the site indices and SDI maximums are set.
_cnsp(s, i) = (a = s.species.alpha[i]; isempty(strip(a)) ? "__" : rpad(first(a, 2), 2))
function rpt_sitset(s)
    p = s.plot; v = s.variant; n = nspecies(v); met = _metric_variant(v); e = _mrep(s).e; co = s.coef
    if v isa BritishColumbia
        b = Float32(e[:bamax]) * 0.2295643f0
        s.control.lbamax ? rpt(s, "(/1X,'MAXIMUM BASAL AREA FOR THIS STAND ' 'HAS BEEN CHANGED BY KEYWORD TO:', F6.1, ' SQ M/HA.')", b) :
            rpt(s, "(/1X,'MAXIMUM BASAL AREA FOR ',A,'IS SET BY DEFAULT TO:', F6.1, ' SQ M/HA.')", _becname(s), b)
    end
    v isa Southern || for j in 1:10:n
        k = j:min(j + 9, n)
        rpt(s, met ? "(/' SPECIES ',5X,10(A2,6X))" : "(/'SPECIES ',5X,10(A2,6X))", [_cnsp(s, i) for i in k])
        met ? rpt(s, "(' SDI MAX ',10F8.0)", [p.sp_sdi_def[i] / 0.4046945f0 for i in k]) :
              rpt(s, "('SDI MAX ',10I8.0)", [_nt(p.sp_sdi_def[i]) for i in k])
    end
    haskey(e, :ntohi) && rpt(s, "(/'*NOTE -- AT LEAST ONE DEFAULT MAXIMUM SDI EXCEEDED THE FOREST DEFAULT MAXIMUM. FOREST DEFAULT MAXIMUM OF ',F5.0,' USED.',/,'          YOU MAY NEED TO SPECIFICALLY RESET VALUES FOR THESE SPECIES USING THE SDIMAX KEYWORD.')", e[:ntohi])
    q = _sitset_copy(s)
    v isa Southern && p.forest_idx == 20 && rpt(s, "(/,T12,'ECOLOGICAL UNIT CODE CHANGED TO 232BQ FOR ','FURTHER PROCESSING OF FORT BRAGG LOCATION.')")
    if get(e, :lfia, false)
        fia(i) = strip(s.species.alpha[i]) == "__" ? " " : rpad(String(_fiajsp3(co.code_fia[i])), 4)
        rpt(s, "(/T12,'ALPHA SPECIES - FIA CODE CROSS REFERENCE:')")
        rpt(s, v isa Ontario ? "((T13,8(A3,'=',A6,:,'; '),A,'=',A6))" : "((T12,8(A3,'=',A6,:,'; '),A,'=',A6))", [(_cnsp(s, i), fia(i)) for i in 1:n])
    end
    v isa Union{LakeStates,Ontario} && count(==(8), view(q.control.sp_methc, 1:n)) == n && return       # METHC8 = MAXSP …
    v isa LakeStates && count(==(8), view(q.control.sp_methb, 1:n)) == n && return                      # … or METHB8 (canada/on counts METHC again)
    rpt(s, met ? "(/T35,'NATIONAL VOLUME ESTIMATOR LIBRARY EQUATION NUMBERS',/,4('SPECIES CUBIC FOOT BOARD FOOT ')/4('------- ---------- ---------- '))" :
                 "(/T35,'NATIONAL VOLUME ESTIMATOR LIBRARY EQUATION NUMBERS'/,4('SPECIES  CUBIC FOOT BOARD FOOT ')/4('------- ----------- ---------- '))")
    rpt(s, v isa BritishColumbia ? "(4(2X,A2,4X,A10,1X,A10))" : v isa Ontario ? "(4(3X,A2,4X,A10,1X,A10))" : "(4(2X,A2,4X,A11,1X,A10,1X))",
        [(_cnsp(s, i), rpad(_veqnn(q, i, false), 11), rpad(_veqnn(q, i, true), 11)) for i in 1:n])
    return
end
# The equation numbers are settled in the engine when the projection starts (setup_growth!): read them off a copy of the stand.
# NVB_REGION_CHECK's ERRGRO is written here, where SITSET has it, and not again by the engine's own call.
function _sitset_copy(s)
    x = s.control.ev_x; m = x.mrep; x.mrep = nothing; q = deepcopy(s); x.mrep = m
    setup_volume_equations!(q)
    isempty(q.control.sp_bf_vol_eq) && (q.control.sp_bf_vol_eq = copy(q.species.vol_eq))
    apply_voleqnum_overrides!(q)
    q.control.merch_init || init_merch_standards!(q)
    q.control.ev_x.mrep = m; fiavbc_sitset!(q); q.control.ev_x.mrep = nothing
    m.e[:fiavbc_told] = true
    return q
end
function _veqnn(q, i::Int, board::Bool)::String
    if q.variant isa BritishColumbia                                     # canada/bc/grinit.f '---', a VOLEQNUM card's number, or blank
        t = "---"
        for (sps, cf, bf, known) in q.control.voleqnum_cards
            x = board ? bf : cf; (isempty(x) || !(i in sps)) && continue
            t = first(voleqnum_check(q.variant, 1, x, known)) ? x : ""
        end
        return t
    end
    board && return _lv_applies(q) && lv_veqnnb_blank(q, i) ? "" : _invref_bf_voleq(q, i)
    c = q.control
    return c.fia_nvb ? c.fvb.nvbeq[i] : _lv_applies(q) && lv_veqnnc_blank(q, i) ? "" : invref_voleq(q, i)
end

"INITRE after SITSET (initre.f:470-553): the site index table, the inventory points and the default label set."
function rpt_default2(s)
    _mrep(s).e[:ctstv5] = Dict{Int,String}(i => String(n) for (i, n) in enumerate(s.control.compute_names))   # CTSTV5, for OPLIST
    p = s.plot; v = s.variant; n = nspecies(v); is = Int(p.site_species); met = _metric_variant(v)
    if get(_mrep(s).e, :ipsi, false) || is > 0
        kw!(s, 210, "SITECODE")
        kw!(s, 211, [(_cnsp(s, i), met ? 0.3048f0 * p.sp_site_index[i] : Float32(_nt(p.sp_site_index[i]))) for i in 1:n])
        is > 0 ? kw!(s, 212, _cnsp(s, is), is) : kw!(s, 213, is)
        v isa Union{Kootenai,BritishColumbia} && kw!(s, 214)
        ns = min(Int(p.n_site_trees), MAXSTR)
        if ns > 0
            kw!(s, 2141); t = p.site_trees
            for i in 1:ns
                sp = Int(_ifx(t[i, 1]))
                kw!(s, 2142, sp, _cnsp(s, sp), t[i, 2], t[i, 3], t[i, 4], t[i, 5] == 1f0 ? "   TOTAL" : t[i, 5] == 2f0 ? "  BREAST" : " "^8,
                    t[i, 6] == 1f0 ? "      ON" : t[i, 6] == 2f0 ? "     OFF" : " "^8)
            end
        end
    end
    kw!(s, 215); 
    old = get(_mrep(s).e, :ipvec, s.control.ipvec); nr = Int(s.control.intree_npts)                     # beyond the points read: as they were
    kw!(s, 216, [(i, (i <= nr ? s.control.ipvec : old)[i]) for i in 1:Int(p.points_inv)])
    rpt_lbdset(s)
    ke(s, 120)
    return
end

# INTREE's note on a code that is not one of the variant's own (base/intree.f:408-428), once per code and read; LFIA = a code of
# the PLANTS list was met.
function rpt_species_note(s, noted::Vector{String}, code, idx::Int, fmt::Int)
    c = uppercase(strip(code)); isempty(c) && !_metric_variant(s.variant) && (c = "OT"); sp = s.species     # base/intree.f:383; metric/base has no such line
    nz(x) = !isempty(x) && all(isdigit, x) ? lstrip(x, '0') : x
    idx in 1:length(sp.alpha) && (c == strip(s.coef.code_alpha[idx]) || nz(c) == nz(strip(sp.fia[idx]))) && return
    if idx in 1:length(sp.alpha) && c == strip(sp.plants[idx])
        _mrep(s).e[:lfia] = true; return
    end
    k = _a8(c); k in noted && return
    isempty(noted) && rpt(s, "(/)")
    push!(noted, k)
    isempty(c) && return                                              # ANOSPC(1) is blank: a blank code (metric) counts as noted already
    rpt(s, _metric_variant(s.variant) ? "(T12,'NOTE: INPUT SPECIES CODE (',A8,') WAS SET TO (',A4,') FOR THIS PROJECTION.')" :
        "(T12,'NOTE: INPUT SPECIES CODE (',A8,')WAS SET TO (',A4,') FOR THIS PROJECTION.')", k, idx > 0 ? rpad(strip(s.coef.code_alpha[idx]), 4) : "    ")
    return
end

"""
    rpt_forkod!(s, kodfor, known)

One FORKOD call as it writes: the mapping of a reservation or former forest, ERRGRO 3 with the default taken for a code it does not
know, then the mapping of the forest number itself. IFOR and KODFOR = JFOR(IFOR) stay in the report's own state.
"""
function rpt_forkod!(s, k::Int, known::Bool)
    v = s.variant; e = _mrep(s).e
    if v isa BritishColumbia; known || errgro!(s, 3); e[:kodfor] = k; return; end
    m = _FORKOD_MSG[v isa OregonCoast ? "ca" : v isa Olympic ? "pn" : lowercase(variant_code(v))]
    get!(e, :ifor, v isa OregonCoast ? 9 : v isa Olympic ? 4 : m.ifor0)
    jfor(i) = 1 <= i <= length(m.jfor) ? m.jfor[i] : 0
    if v isa Southern
        i = div(k, 100); i in (905, 908, 836, 824, 860, 835, 701) && (k = i)
        if haskey(m.code, k); rpt(s, m.code[k][2])
        elseif k in (905, 908); rpt(s, m.miss, k, 1)
        elseif !known; errgro!(s, 3); rpt(s, m.miss, jfor(e[:ifor]), 6)
        end
        return
    elseif v isa Kootenai
        haskey(m.code, k) && ((k, f) = m.code[k]; rpt(s, f))
        k = _kt_forkod_pad(k)
        if k > 0
            j = findfirst(==(div(k, 100000)), m.jfor)
            if j == 12
                rpt(s, "(/,'********',T12,'KANIKSU NF (613) BEING MAPPED ','TO KANIKSU (113) FOR FURTHER PROCESSING.')"); j = 7
            end
            j === nothing ? (errgro!(s, 3); rpt(s, m.miss, jfor(e[:ifor]))) : (e[:ifor] = j)
        end
        e[:kodfor] = jfor(e[:ifor]); return
    end
    if haskey(m.code, k)
        e[:ifor] = m.code[k][1]; rpt(s, m.code[k][2])
    else
        kk = v isa WestSierra && k >= 40000 ? _ifx(Float32(k) / 100f0) : k
        j = findfirst(==(Int(kk)), m.jfor)
        if j !== nothing && kk != 0; e[:ifor] = j
        elseif !known
            errgro!(s, 3)
            if v isa CentralRockies
                t = Int(s.plot.model_type)
                e[:ifor] == 0 && (e[:ifor] = t <= 2 ? 15 : t == 3 ? 2 : 4)
                (t <= 2 && 0 < k < 300) && (e[:ifor] = 10)
                k > 0 && rpt(s, m.miss, jfor(e[:ifor]))
            else
                rpt(s, m.miss, jfor(e[:ifor]))
            end
        end
    end
    haskey(m.ifor, e[:ifor]) && ((j, f) = m.ifor[e[:ifor]]; rpt(s, f); e[:ifor] = j)
    e[:kodfor] = jfor(e[:ifor])
    return
end

# ---- the DATABASE block: dbsqlite/dbsin.f (BC and ON: metric/dbsqlite/dbsin.f, the same text without the VBC options) ----
const _DBS_YN = "INCLUDE REPORT IN OUT FILE: "; const _DBS_SC = "SPECIES CODE OUTPUT FORMAT: "; const _DBS_TX = "CREATE TEXT FILE REPORT: "
const _DBS_TYPE = ("DATABASE TABLE AND STANDARD OUTPUT ARE GENERATED", "ONLY THE DATABASE TABLE IS GENERATED")
const _DBS_PLAIN = Dict(
    "END" => "   END OF DATA BASE OPTIONS.", "CLIMREDB" => "   OUTPUT THE CLIMATE-FVS TABLE TO SPECIFIED DATABASE.",
    "RDSUM" => "   ROOT DISEASE SUMMARY TABLE SENT TO SPECIFIED DATABASE.", "RDDETAIL" => "   ROOT DISEASE DETAIL TABLE SENT TO SPECIFIED DATABASE.",
    "RDBBMORT" => "   ROOT DISEASE BARK BEETLE MORTALITY TABLE SENT TO SPECIFIED DATABASE.",
    "CALBSTDB" => "   CALIBRATION STATISTICS TABLE SENT TO SPECIFIED DATABASE.", "INVSTATS" => "   INVENTORY STATISTICS TABLES SENT TO SPECIFIED DATABASE.",
    "REGREPTS" => "   REGENERATION TABLES SENT TO SPECIFIED DATABASE.",
    "VBCSUMDB" => "   FIAVBC_SUMMARY STATISTICS SENT TO DATABASE (REQUIRES FIAVBC KEYWORD).", "VBCTRLDB" => "   FIAVBC_TREELIST SENT TO DATABASE (REQUIRES FIAVBC KEYWORD).",
    "VBCCUTDB" => "   FIAVBC_CUTLIST SENT TO DATABASE (REQUIRES FIAVBC KEYWORD).", "VBCATRDB" => "   FIAVBC_ATRLIST SENT TO DATABASE (REQUIRES FIAVBC KEYWORD).")
# (text, species code format printed): the FFE tables and STRCLSDB, field 1 > 1 ⇒ the table only
const _DBS_REPORT = Dict(
    "POTFIRDB" => ("   POTFIRE STATISTICS SENT TO SPECIFIED DATABASE.", false), "FUELSOUT" => ("   FUELS STATISTICS SENT TO SPECIFIED DATABASE.", false),
    "FUELREDB" => ("   CONSUMPTION STATS SENT TO SPECIFIED DATABASE.", false), "BURNREDB" => ("   BURN CONDITION STATS SENT TO SPECIFIED DATABASE.", false),
    "MORTREDB" => ("   FFE MORTALITY INFO SENT TO SPECIFIED DATABASE.", true), "SNAGSUDB" => ("   SUMMARY SNAG INFO SENT TO SPECIFIED DATABASE.", false),
    "SNAGOUDB" => ("   DETAILED SNAG INFO SENT TO SPECIFIED DATABASE.", true), "STRCLSDB" => ("   STRUCTURE CLASS INFO SENT TO SPECIFIED DATABASE.", false),
    "CARBREDB" => ("   CARBON REPORTS SENT TO SPECIFIED DATABASE.", false), "DWDVLDB" => ("   DOWN WOOD VOLUME REPORT SENT TO SPECIFIED DATABASE.", false),
    "DWDCVDB" => ("   DOWN WOOD COVER REPORT SENT TO SPECIFIED DATABASE.", false))
# the Westwide pine beetle tables: no build links the model ⇒ the text with DSNOUT, then ERRGRO 11
const _DBS_WWPB = Dict("PPBMMAIN" => "   WWPBM MAIN OUTPUT SENT TO SPECIFIED DATABASE.", "PPBMTREE" => "   WWPBM TREE-LEVEL OUTPUT SENT TO SPECIFIED DATABASE.",
    "PPBMBKP" => "   WWPBM DETAILED BKP OUTPUT SENT TO SPECIFIED DATABASE.", "PPBMVOL" => "   WWPBM DETAILED VOLUME OUTPUT SENT TO SPECIFIED DATABASE.")
_dbs_out(s) = isempty(s.control.dbs_out_file) ? "FVSOut.db" : s.control.dbs_out_file
function rpt_dbs_card(s, r, k)
    rpt_on(s) || return
    w = _a8(r.name); a1, a2 = Float32(r.values[1]), Float32(r.values[2])
    a(i) = i > 0f0 ? _ifx(i) : 0
    yn(i) = i == 2 ? "NO " : i == 1 ? "YES" : ""
    sc = (j = a(a2); j == 1 ? "ALPHA" : j == 2 ? "FIA" : j == 3 ? "PLANTS" : "NORMAL") |> x -> rpad(x, 8)
    if haskey(_DBS_PLAIN, k); ke(s, "(/A8,A)", w, _DBS_PLAIN[k])
    elseif haskey(_DBS_REPORT, k)
        t, sp = _DBS_REPORT[k]; i = a1 > 1f0 ? 2 : 1
        sp ? ke(s, "(/A8,A/T12,A,A/T12,A,A)", w, t, _DBS_SC, sc, _DBS_YN, yn(i)) : ke(s, "(/A8,A/T12,A,A)", w, t, _DBS_YN, yn(i))
        ke(s, "(T12,A)", _DBS_TYPE[i])
    elseif haskey(_DBS_WWPB, k); rpt(s, "(/A8,'" * _DBS_WWPB[k] * "')", w, _dbs_out(s))
    elseif k == "SUMMARY"
        ke(s, "(/A8,A)", w, r.present[1] && a1 == 2f0 ? "   SUMMARY VERSION 2 STATISTICS SENT TO DATABASE." : "   SUMMARY STATISTICS SENT TO DATABASE.")
    elseif k == "COMPUTDB"
        i = a1 > 0f0 ? 2 : 1
        ke(s, "(/A8,'   COMPUTE VARIABLES SENT TO SPECIFIED DATABASE.'/T12,'ADD NEW VARIABLES TO EXISTING TABLE: ',A/T12,'INCLUDE VARIABLES STARTING WITH UNDERSCORE: ',A)", w, rpad(yn(i), 3), rpad(yn(3 - i), 3))
    elseif k == "TREELIDB"
        ke(s, "(/A8,'   TREE INFORMATION FROM OUTPUT SENT ','TO SPECIFIED DATABASE.'/T12,A,A/T12,A,A)", w, _DBS_TX, rpad(yn(max(a(a1), 1)), 3), _DBS_SC, sc)
    elseif k == "CUTLIDB"
        ke(s, "(/A8,T12,'CUTS INFORMATION FROM OUTPUT SENT ','TO SPECIFIED DATABASE.'/T12,A,A/T12,A,A)", w, _DBS_SC, sc, _DBS_TX, yn(max(a(a1), 1)))
    elseif k == "ATRTLIDB"
        ke(s, "(/A8,'   TREE INFORMATION FROM OUTPUT SENT ','TO SPECIFIED DATABASE.'/T12,A,A/T12,A,A)", w, _DBS_SC, sc, _DBS_TX, yn(max(a(a1), 1)))
    elseif k == "MISRPTS"
        ke(s, "(/A8,'   MISTLETOE INFORMATION FROM OUTPUT SENT ','TO SPECIFIED DATABASE.'/T12,'CREATE TEXT FILE REPORTS: ',A)", w, yn(max(a(a1), 1)))
    elseif k == "ECONRPTS"; ke(s, "(/A8,'   ECON REPORTS SENT TO SPECIFIED DATABASE.'/T12,A,A)", w, _DBS_SC, sc)
    elseif k == "DRIVERS"; rpt(s, "(/A8,'   KEYWORD NOT SUPPORTED')", w)
    elseif k == "DSNESTAB"; rpt(s, "(/A8,'   NOT SUPPORTED')", w)
    end
    return
end
rpt_dbs_sqlerr(s, sql, msg) = rpt(s, "(/T12,'SQL=',A/T12,'Error Msg=',A/,'********   ERROR: SQL COMMAND FAILED.')", rstrip(sql), first(msg, 100))
rpt_dbs_subst(s, what, sql) = rpt(s, "('********  ERROR: ',A,' CAN NOT PREFORM',' SUBSTITUTIONS IN SQL COMMAND: ',A)", what, rstrip(sql))

# vdbsqlite/dbsstandin.f (BC and ON: metric/vdbsqlite/dbsstandin.f, which gives the values back in metric units)
_dbl(s, label, fmt, v) = ke(s, "(T12,A," * fmt * ")", label, v)
_dbi(d, k) = (v = _fia_colint(d, k, typemin(Int32)); v == typemin(Int32) ? nothing : v)
_dbr(d, k) = (_fia_present(d, k) && (v = _fia_num(d[k])) !== nothing) ? Float32(v) : nothing
_adjr(t, n) = lpad(rstrip(first(t, n)), n)
# … between the inventory year and FORKOD
function rpt_dbs_stand1(s, d)
    for k in ("REGION", "FOREST", "DISTRICT", "COMPARTMENT")
        v = _dbi(d, k); v === nothing || _dbl(s, k * ": ", "T34,I6", v)
    end
end
# … between FORKOD and the habitat
function rpt_dbs_stand2(s, d)
    for (k, x) in (("LONGITUDE", _dbr(d, "LONGITUDE")), ("LATITUDE", _dbr(d, "LATITUDE")))
        x === nothing || _dbl(s, k * ": ", "T29,F11.4", x)
    end
    if s.variant isa Southern && !isempty(strip(_fia_coltext(d, "ECOREGION", 10))) && !isempty(strip(_fia_coltext(d, "PV_CODE", 10)))
        ke(s, "(T12,' HABITAT/PV_CODE IGNORED.')")
    end
end
# … after HABTYP on PV_CODE (`eco`: on the Southern ECOREGION)
function rpt_dbs_habitat(s, d; eco::Bool = false)
    x = s.control.ev_x; n = _metric_variant(s.variant) ? (eco ? 30 : 11) : 10
    t = _adjr(strip(_fia_coltext(d, eco ? "ECOREGION" : "PV_CODE", n)), n); kod = Int(x.hab_kodtyp)
    ke(s, eco ? "(T12,'ECOLOGICAL UNIT:',T29,A:' CONVERTED TO CODE: ',I4)" : "(T12,'HABITAT/PV_CODE:',T29,A:' CONVERTED TO CODE: ',I4)",
       (kod != Int(x.hab_icl5) ? (t, kod) : (t,))...)
    eco || ke(s, "(T12,'PV REFERENCE CODE:',T30,A)", _adjr(_cpvref(s), 10))
end
function rpt_becname!(s, eco)
    b = bc_habtyp(eco); e = _mrep(s).e; b === nothing && return
    i = findfirst(r -> occursin(r, uppercase(filter(!isspace, String(eco)))), BC_HAB_RGN)
    e[:becname] = b[4]; e[:becrgn] = BC_HAB_RGN[i]
    return
end
function rpt_dbs_bec(s, eco)
    rpt_becname!(s, eco); e = _mrep(s).e
    ke(s, "(T12,'BEC:',T20,A)", lpad(get(e, :becrgn, "KAM") * "-" * rstrip(_becname(s)), 20))
end
const _DBS_PHOTO = ("Fischer INT-96", "Fischer INT-97", "Fischer INT-98", "", "Koski and Fischer INT-46", "Maxwell and Ward PNW-52", "Blonski and Schramel PSW-56",
    "Maxwell and Ward PNW-105", "Ottmar and Hardy PNW-GTR-231", "", "Maxwell A-89-6-82", "Southwestern region compilation", "Maxwell and Ward PNW-51",
    "Ottmar and others Volume I", "Ottmar and others Volume I", "Ottmar and Vihnanek Volume II / IIa", "Ottmar and others Volume III",
    "Ottmar and others Volume V / Va", "Ottmar and others Volume VI / VIa", "Maxwell A-89-1-90", "Ottmar and others Volume IV", "Wright and others PNW-GTR-545",
    "Ottmar and others PNW-GTR-258", "Lynch and Horton NA-FR-25", "Wilcox and others NA-FR-22", "Scholl and Waldrop GTR-SRS-26", "Ottmar and others Volume VII",
    "Maxwell and Ward PNW-95", "Sanders and Van Lear GTR-SE-49", "Wade and others GTR-SE-82", "Blank GTR-NC-77", "Popp and Lundquist RMRS-GTR-172")
# … and everything behind the habitat. hcols/scols: the fuel columns in FUELINIT/FUELSOFT order with the values the stand got.
function rpt_dbs_stand3(s, d, hcols, hard, scols, soft)
    p = s.plot; c = s.control; v = s.variant; met = _metric_variant(v); ac = 0.4046945f0
    i(k, l = k) = (x = _dbi(d, k); x === nothing || _dbl(s, l * ": ", "T34,I6", x); x)
    has(k) = _dbr(d, k) !== nothing
    i("AGE")
    a, b = _dbr(d, "ASPECT"), _dbr(d, "SLOPE"); rpt_aspslo!(s, a, b)
    a === nothing || _dbl(s, "ASPECT: ", "T34,F6.1", a)
    b === nothing || _dbl(s, "SLOPE: ", "T34,F6.2", b)
    has("ELEVATION") && !has("ELEVFT") && _dbl(s, "ELEVATION: ", "T34,F6.1", met ? p.elevation * 0.3048f0 * 100f0 : p.elevation)
    has("ELEVFT") && ke(s, "(T12,'ELEVFT: ',T34,F6.1,' CONVERTED TO: ',F6.1)", _dbr(d, "ELEVFT"), p.elevation)
    has("BASAL_AREA_FACTOR") && _dbl(s, "BASAL_AREA_FACTOR: ", "T34,F6.1", met ? p.baf / ac : p.baf)
    has("INV_PLOT_SIZE") && _dbl(s, "INV_PLOT_SIZE: ", "T34,F6.0", met ? p.fixed_plot_inv / ac : p.fixed_plot_inv)
    has("BRK_DBH") && _dbl(s, "BRK_DBH: ", "T34,F6.1", met ? p.min_dbh_var_plot * 2.54f0 : p.min_dbh_var_plot)
    i("NUM_PLOTS"); i("NONSTK_PLOTS")
    has("SAM_WT") && _dbl(s, "SAM_WT: ", "T24,F16.6", p.sample_weight)
    if has("STK_PCNT")
        g = p.gross_space; q, n = Int(p.points_inv), Int(p.nonstockable)
        g < 0f0 && (g = q > 0 && n > 0 && q - n > 0 ? (Float32(q) - Float32(n)) / Float32(q) : 1f0)
        _dbl(s, "STK_PCNT: ", "T34,F6.3", g)
    end
    for (k, kt, x) in (("DG_MEASURE", "DG_TRANS", c.growth_fint), ("HTG_MEASURE", "HTG_TRANS", c.growth_finth), ("MORT_MEASURE", "", c.growth_fintm))
        isempty(kt) || i(kt)
        has(k) && (met ? _dbl(s, k * ": ", "T34,I6", _ifx(x)) : _dbl(s, k * ": ", "T36,F4.1", x))
    end
    nsp1(j) = first(rpad(s.species.alpha[j], 2), 2); is = Int(p.site_species)
    sc = uppercase(strip(_fia_coltext(d, "SITE_SPECIES", 10)))
    if !isempty(sc)
        length(sc) == 2 && all(isdigit, sc) && (sc = "0" * sc)
        if is > 0; ke(s, "(T12,'SITE_SPECIES: ',T30,A,' MAPPED TO INTERNAL CODE: ',A)", _adjr(sc, 10), nsp1(is))
        else; rpt(s, "(T12,'SITE_SPECIES: ',T30,A,' WAS NOT RECOGNIZED')", _adjr(sc, 10)); end
    end
    if (si = _dbr(d, "SITE_INDEX")) !== nothing
        met && (si *= 3.28084f0); to = is > 0 ? rstrip(nsp1(is)) : "ALL"
        if si <= 7f0
            v isa Union{CentralCalifornia,Klamath,SouthCentralOregon,WestSierra} &&
                ke(s, "(38X,'   SITE INDEX IS GREATER THAN 8 AND ','WILL BE INTERPRETED AS A DUNNING CODE.')")
            _dbl(s, "SITE_INDEX (DUNNING CODE): ", "T34,F6.1", si); to = "ALL"
        end
        ke(s, "(T12,'SITE_INDEX: ',T34,F6.1,' FOR SPECIES: ',A)", met ? si * 0.3048f0 : si, to)
    end
    has("MAX_BA") && _dbl(s, "MAX_BA: ", "T34,F6.1", met ? c.ba_max * 0.2295643f0 : c.ba_max)
    has("MAX_SDI") && _dbl(s, "MAX_SDI: ", "T34,F6.1", met ? p.sp_sdi_def[1] / ac : p.sp_sdi_def[1])
    i("MODEL_TYPE"); i("PHYSIO_REGION")
    _dbi(d, "FOREST_TYPE") === nothing || _dbl(s, "FOREST_TYPE: ", "T34,I6", p.user_forest_type)
    i("STATE"); i("COUNTY")
    fuel(k, x) = _dbl(s, k * ": ", "T32,F8.3", met ? x * 0.90718f0 / ac : x)
    for (cs, x) in zip(hcols, hard)
        any(n -> _fia_present(d, n), cs) && fuel(cs[1] == "FUEL_0_1" || cs[1] == "FUEL_0_25" && length(cs) == 1 ? cs[1] * "_H" : cs[end], x)
    end
    for (n, x) in zip(scols, soft); _fia_present(d, n) && fuel(n, x); end
    fm = i("FUEL_MODEL")
    ref = _dbi(d, "PHOTO_REF"); code = _fia_coltext(d, "PHOTO_CODE", 15); code = lstrip(first(split(code, '\0')), ' ')
    ref === nothing || ke(s, "(T12,'PHOTO_REF: ',T34,I6, ' = ',A)", ref, rpad(ref in 1:32 && ref != 4 && ref != 10 ? _DBS_PHOTO[ref] : "UNKNOWN", 40))
    foto = p.ffe_fuel_photo
    if !isempty(strip(code))
        isempty(foto) && rpt(s, "(/1X,'*** FFE MODEL WARNING: INCORRECT ','PHOTO REFERENCE OR PHOTO CODE ENTERED.',/1X)")
        ref in 1:32 && ref != 4 && ref != 10 && (code = fmphoto_squeeze(code) * (length(code) > 13 ? code[14:end] : ""))      # FMPHOTOCODE rewrites CFOTOCODE(1:13)
        ke(s, "(T12,'PHOTO_CODE:',T26,A:' CONVERTED TO CODE: ',I4)", _adjr(code, 15), isempty(foto) ? -1 : _ifx(foto[2]))
    end
    isempty(foto) ? ((ref !== nothing || !isempty(strip(code))) &&
        rpt(s, "(T12,'MISSING PHOTO ','REFERENCE OR PHOTO CODE, FUELS PHOTO DATA IGNORED.')")) : op_new!(s, 1, 2548, (foto[1], foto[2]))
    isempty(p.ffe_fuel_hard) || op_new!(s, 1, 2521, Tuple(hard))
    isempty(p.ffe_fuel_soft) || op_new!(s, 1, 2553, Tuple(soft))
    fm === nothing || op_new!(s, 1, 2538, (Float32(fm),))
    ke(s, "(T12,'END OF DATA BASE READ.')")
    return
end
# dbsqlite/dbstreesin.f: the columns of the tree query, once
const _DBS_TREECOLS = Set(("PLOT_ID", "TREE_ID", "TREE_COUNT", "HISTORY", "SPECIES", "DBH", "DIAMETER", "DG", "HT", "HTG", "HTTOPK", "CRRATIO", "DAMAGE1",
    "DAMAGE2", "DAMAGE3", "SEVERITY1", "SEVERITY2", "SEVERITY3", "TREEVALUE", "PRESCRIPTION", "SLOPE", "ASPECT", "HABITAT", "PV_CODE", "TOPOCODE", "SITEPREP",
    "AGE", "CULL", "DECAYCD", "WDLND_STEMS"))
rpt_dbs_treecols(s, cols) = for c in cols; ke(s, "(T12,A,T30,' WAS ',A)", c, c in _DBS_TREECOLS ? "USED" : "IGNORED"); end

# FIAVBC (opt 147), after SPDECD(3): the standards in force for the species of the card. KARD(2) — the blank field — is printed.
function _echo_fiavbc(s, rec, isp::Int)
    f = s.control.fvb; c = EchoCard(s, rec)
    isp == 0 && return c(14730, c.kw, c.a[4:9])
    for sp in (isp > 0 ? (isp,) : s.control.sp_groups[-isp])
        v = zeros(Float32, 6)
        for (i, card) in f.merch_cards
            (i == 0 || i == sp || (i < 0 && sp in s.control.sp_groups[-i])) || continue
            for k in 1:6; isnan(card[k]) || (v[k] = card[k]); end
        end
        c(14740, c.kw, _kl(s, rec, 2, isp), sp, v)
    end
    return
end
