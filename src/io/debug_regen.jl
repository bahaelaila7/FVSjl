# =============================================================================
# debug_regen.jl — FORMATs and small helpers of the DEBUG trace of REGENT and of the establishment and sprouting routines
# (docs/testing/DEBUG_TRACE_REGENERATION.md). The WRITE statements themselves stand in the routines.
# =============================================================================

# FORMATs of REGENT's trace, the same text in several variants
const _RG_9980 = "('ENTERING SUBROUTINE REGENT  CYCLE =',I5)"
const _RG_9980F = "('ENTERING SUBROUTINE REGENT  CYCLE =',I5,F10.3)"
const _RG_9995 = "('LEAVING SUBROUTINE REGENT  CYCLE =',I5)"
const _RG_8996 = "('IN REGENT, LESTB = ',L1,', LSKIPH = ',L1,', ITRN = ',I4,', ITRNIN = ',I4,', SCALE2 = ',F6.3,', NPER = ',I3)"
const _RG_8997 = "('UPDATE DENSITY: TREE = ',I4,', D2 = ',F8.4,', BANEXT(J+1) = ',F8.2,', RDNEXT(J+1) = ',F8.2)"
const _RG_9000 = "('IN REGENT LOOP 2, I=',I4,', K=',I4,', ISPC=',I3,', CUR HT=',F7.2,', HT INC=',F7.4/T19,'NEW HT=',F7.2,', CUR DBH=',F7.2,', 10-YR DBH INC=',F7.4)"
const _RG_9001 = "('NPLT=',A26,',  I=',I5,',  ISPC=',I3,',  H=',F6.1,',  DBH=',F5.1,',  ICR',I5,',  PCT=',F6.1,',  RELDEN=',F6.1 / 12X,'RHCON=',F10.3,',  EDH=',F10.3,', TERM=',F10.3)"
const _RG_9010 = "(/'SUMS FOR SPECIES ',I2,':  SNP=',F10.2,';   SNX=',F10.2,';   SNY=',F10.2)"
const _RG_9986 = "('IN REGENT 9986 FORMAT AX,BX,ISPC,HK',' BARK,XRDGRO,DK,DKK= '/T12, F10.3,2X,F10.3,2X,I5,2X,5F10.3)"
const _IE_8999 = "('IN REGENT L1: SUBC=',I2,', KPER=',I2,', SP=',I2,', I=',I4,', H1=',F8.4,', H2=',F8.4,', BCCF=',F8.4/T4,'RDJ=',F8.4,', BBAL=',F8.4,', BAL=',F8.4,', BAJ=',F8.4,', PCT=',F8.4)"
const _FINDAG_50 = "(' LEAVING SUBROUTINE FINDAG I,SITAGE,SITHT =',I5,2F10.3)"
_nplt(s) = rpad(first(String(s.plot.stand_id), 26), 26)               # NPLT*26

# regent.f:218-222 TEMBA, TEMCCF, TEMAHT: GRINCR's stand after the thinning (ATBA, ATCCF, ATAVH), before the first cycle the current BA and RELDEN.
# Only the trace takes them from here; REGENT itself gets them from its caller where it uses them.
function _rg_tem(s, ba::Float32, relden::Float32)
    a = get(_mrep(s).e, :rg_at, (0f0, 0f0, 0f0))::NTuple{3,Float32}
    return a[1] <= 0f0 ? ba : a[1], a[2] <= 0f0 ? relden : a[2], a[3]
end

rg_head(s, ::AbstractVariant, ba, relden) = nothing

# ---- ESNUTR, ESUCKR, ESCPRS ----------------------------------------------------------------------------------------------
# ISPSPE ({v}/blkdat.f): the sprouting species. ESTUMP writes the place in this list, not the species, into ISHOOT.
const _ISPSPE = Dict(
    "AK" => vcat(14:22),
    "BM" => vcat(13, 15, 16),
    "CA" => vcat(24, 26:48, 50),
    "BC" => vcat(11:13, 15),
    "ON" => vcat(15:43, 45:48, 50:68),
    "CI" => vcat(12, 13, 17),
    "CR" => vcat(20:29, 36),
    "CS" => vcat(3, 8:67, 69:77, 79:84, 86:96),
    "EC" => vcat(20:30),
    "EM" => vcat(11:17),
    "IE" => vcat(17:21),
    "LS" => vcat(15:43, 45:48, 50:68),
    "NC" => vcat(5, 7, 8, 12),
    "NE" => vcat(20, 26:70, 72:97, 99:108),
    "OC" => vcat(24, 26:48, 50),
    "OP" => vcat(17, 21:28, 33:37),
    "PN" => vcat(17, 21:28, 33:37),
    "SN" => vcat(5, 15, 16, 18:57, 59:87),
    "SO" => vcat(20:29, 31),
    "TT" => vcat(6, 13:15),
    "UT" => vcat(6, 13, 18, 19, 21, 22),
    "WC" => vcat(17, 21:28, 33:37),
    "WS" => vcat(23, 28:40))
_ispsto(s, sp::Int) = something(findfirst(==(sp), get(_ISPSPE, variant_code(s.variant), Int[])), 0)
# estump.f:52-60: the diameter class of a stump, bounded by the means of neighbouring DBHMID (the same in every blkdat.f)
_estump_icl(d::Float32) = something(findfirst(>=(d), (2f0, 4f0, 6f0, 8f0, 10.5f0, 14f0, 18f0, 22f0, 26f0)), 10)
_estb_build(v) = v isa InlandEmpire || v isa EasternMontana || v isa Kootenai || v isa SoutheastAlaska || v isa CentralIdaho
_metric_estab(v) = v isa BritishColumbia || v isa Ontario

const _ESN_5 = "('IN ESNUTR: OPTS NTODO=',I2)"
const _ESN_70 = "('IN ESNUTR: ITRNRM=',I5,'; LSPRUT=',L2)"
const _ESN_105 = "('IN ESNUTR: NTODO=',I4,'; IDSDAT=',I5)"
const _ESN_130 = "('IN ESNUTR: XTPA XCUF=',2F6.3,'; LONE=',L2)"
const _ESN_150 = "('IN ESNUTR: KDT=',I6,'; IDSDAT=',I6,'; NTALLY=',I5)"
const _ESN_KEEP = "('IN ESNUTR: TALLIES NEXT CYCLE=',I3)"
const _ESN_160 = "('IN ESNUTR: ITRN=',I4,'  ICYC=',I3,'  IY(ICYC+1)=',I5,'  IYRLRM=',I5,'  IDSDAT=',I5)"
const _ESN_170 = "('IN ESNUTR: OPTS NPNATS=',I2)"
const _ESN_220A = "('IN ESNUTR: CALLING ESTAB: IDT=',I5,'; IDSDAT=',I5,'; IYRLRM=',I5,'; LONE=',L2/T12,'NTALLY=',I3,'; KDT=',I5,'; ITRN=',I5,'; NTODO=',I2)"
const _ESN_220B = replace(_ESN_220A, "T12" => "T13")
const _ESPLT2_180 = "(/'IN ESPLT2:  PLOT SITE DATA CODE=',I3,'; 0=NO DATA,1=PLOTINFO,2=TREEDATA,3=MISSMATCHED IDS,4=ALL PLOTS NONSTOCKABLE.'/'PLOT SPECIFIC ATTRIBUTES FOR',I4,' PLOTS',/,'    I IPTIDS IPPREP IPHYS IPHAB PASP   PSLO')"
const _ESGENT_10 = "('IN ESGENT: ITRNIN=',I5,'  ITRN=',I5)"
const _ESGENT_20 = "('IN ESGENT: RECORD#',I5,'  SPECIES=',I3,'  HT=',F5.1,'  HTG=',F5.2,'  DBH=',F5.2,'  DG=',F5.2,'  WK4=',F5.3)"
const _ESCPRS_10 = "('IN ESCPRS: COMPRS: ',I5,' RECS TO',I5,'.  YEAR:',I5)"

# ESNUTR's own variables, followed only while there is a DEBUG card: IDSDAT, NTALLY and IYRLRM keep their values from
# cycle to cycle. IDT (local) has no value in an automatic tally after a removal or a continuation: live prints what is on the stack, other
# numbers in every run; here 0.
mutable struct EsnTrace
    idsdat::Int; ntally::Int; iyrlrm::Int; idt::Int
    ntodo::Int; lone::Bool; call::Bool; passed::Int
end
_esn(s) = get!(() -> EsnTrace(Int(s.estab.idsdat), 0, -9999, 0, 0, false, false, 0), _mrep(s).e, :esn)::EsnTrace

"The trace of ESNUTR up to CALL ESUCKR (esnutr.f:52-111)."
function esn_trace_head!(s)
    dbg_any(s) || return
    q = _esn(s); tr = dbg(s, "ESNUTR"); c = s.control; icyc = Int(c.cycle) + 1; nt = 0; q.idt = 0
    for code in (95, 440, 442), i in _esnutr_opfind(s, Int32(code), icyc)
        nt += 1; q.idt = max(nt == 1 ? typemin(Int) : q.idt, _prep_date(s, c.schedule[i]))
    end
    tr && rpt(s, _ESN_5, nt)
    _mrep(s).e[:estab_ba] = stand_ba(s); _mrep(s).e[:estab_avh] = stand_top_height(s)   # AVH and
                                     # BA: the DENSE ahead of ESNUTR, before ESUCKR's sprouts
    q.idsdat == -9999 && (q.idsdat = Int(cycle_year_at(c, 0)) - 20)
    q.iyrlrm == -9999 && (q.iyrlrm = Int(cycle_year_at(c, 0)) - 20)
    c.total_removal > 0f0 && (q.iyrlrm = Int(current_cycle_year(s)))
    tr && rpt(s, _ESN_70, c.lsprut ? length(c.cut_log) : pop!(_mrep(s).e, :itrnrm, 0), c.lsprut)
    return
end

# ITRNRM without sprouting: ESTUMP counts the removed trees of the sprouting species (estump.f:52), ESNUTR sets it to 0 (esnutr.f:140).
itrnrm_add!(s, sp) = (dbg_any(s) && _ispsto(s, Int(sp)) > 0 && (e = _mrep(s).e; e[:itrnrm] = get(e, :itrnrm, 0) + 1); nothing)

# the variants whose REGENT(LESTB) is in _estab_phase2!, not in a routine of the variant
_phase2_esgent(v) = v isa Southern || v isa Northeast || v isa CentralStates || v isa LakeStates || v isa OregonCoast || v isa Olympic
esgent_head!(s, itrnin::Int) = s.trees.n >= itrnin && dbg(s, "ESGENT") && rpt(s, _ESGENT_10, itrnin, s.trees.n)     # esgent.f:42
function esgent_records!(s, itrnin::Int)                                                                           # esgent.f:72
    dbg(s, "ESGENT") || return
    t = s.trees
    for i in itrnin:t.n; rpt(s, _ESGENT_20, i, t.species[i], t.height[i], t.ht_growth[i], t.dbh[i], t.diam_growth[i], t.htimlt[i]); end
    return
end

"The decision of ESNUTR which call of ESTAB there is (esnutr.f:142-381), with its trace. The engine makes the same decision for itself."
function esn_trace_decide!(s)
    dbg_any(s) || return
    q = _esn(s); tr = dbg(s, "ESNUTR"); c = s.control; est = s.estab; icyc = Int(c.cycle) + 1
    y1 = Int(current_cycle_year(s)); y2 = Int(cycle_year_at(c, icyc)); kdt = y2 - 1
    estb = _estb_build(s.variant); q.lone = false; q.call = false; q.ntodo = 0
    due1 = any(k -> !isempty(_esnutr_opfind(s, Int32(k), icyc)), (428, 429))
    f = due1 ? Int[] : _esnutr_opfind(s, Int32(427), icyc)
    due1 || !tr || rpt(s, _ESN_105, length(f), q.idsdat)
    ut = esnutr_user_tally(s, icyc, kdt)
    call() = (q.iyrlrm < q.idsdat && (q.iyrlrm = q.idsdat); q.call = !estab_ipinfo4(s); nothing)
    if ut.chosen > 0
        q.idsdat = ut.idsdat; q.lone = ut.lone; q.idt = _prep_date(s, c.schedule[due1 ? ut.chosen : f[end]])
        (due1 || !ut.stale) && (q.ntally = ut.ntally)
        ut.stale && return
        if due1 && c.schedule[ut.chosen].icflag == Int32(429)               # OPSTUS(428,…) returns the date of the last TALLYONE
            d1 = maximum((_prep_date(s, a) for a in c.schedule if a.icflag == Int32(428) && ut.idsdat <= _prep_date(s, a) <= kdt); init = -1)
            d1 >= 0 && (q.idt = d1)
        end
        q.ntodo = ut.ntodo
        return call()
    end
    if estb && est.lautal
        xtpa = est.last_xtes > 0f0 ? _esn_xtpa(s) : 0f0; xcuf = est.last_xtes > 0f0 ? est.last_xcuf : 0f0; xtes = max(xtpa, xcuf)
        q.lone = est.thres1 <= xtes < est.thres2
        tr && rpt(s, _ESN_130, xtpa, xcuf, q.lone)
        if q.lone || xtes >= est.thres2
            q.idsdat = y1; q.ntally = 1; _esn_opnew!(s, kdt, (y1,))
            return call()
        end
    end
    tr && rpt(s, _ESN_150, kdt, q.idsdat, q.ntally)
    if kdt - q.idsdat <= 19 && q.ntally > 0
        q.ntally += 1; _esn_opnew!(s, kdt, (q.idsdat, q.ntally))
        return call()
    end
    if estb && est.lingrw
        if y2 - y1 <= 20
            keep = sum(k -> length(_esnutr_opfind(s, Int32(k), icyc + 1)), (427, 428, 429))
            tr && rpt(s, _ESN_KEEP, keep)
            keep > 0 && return
        end
        tr && rpt(s, _ESN_160, s.trees.n, icyc, y2, q.iyrlrm, q.idsdat)
        if (s.trees.n == 0 && icyc == 1) || y2 - q.idsdat >= 40
            q.ntally = 99; q.idsdat = y2 - 20; q.lone = true; q.idt = 0
            return call()
        end
    end
    np = count(a -> (a.icflag == Int32(430) || a.icflag == Int32(431)) && opexpn_due(c, Int(a.year), y1, y2, icyc), c.schedule)
    tr && rpt(s, _ESN_170, np)
    if np > 0
        q.ntally = estb ? 99 : 1; q.idsdat = y2 - 20; q.idt = 0
        return call()
    end
    tr && rpt(s, "('IN ESNUTR: NO ESTAB.')")
    return
end
_esn_xtpa(s) = get(_mrep(s).e, :esn_xtpa, 0f0)::Float32                 # XTPA = ONTREM(7)/ONTCUR(7), kept by cuts! and rd_rdel!

"OPADD of the next tally (esnutr.f:281, :304): OPNEW's text comes ahead of the call of ESTAB, the engine's `esn_op_add!` behind it writes none."
function _esn_opnew!(s, kdt::Int, prms)
    o = _opcom(s); (o === nothing || !dbg(s, "OPNEW")) && return
    k = dbg_parms_ahead(s, "PLANT"); o.impl -= k        # ESTAB, CROWN and CWIDTH come behind it
    n = length(prms); ipend = o.impl + n - 1; dbg_opnew!(s, o, kdt, 427, n, ipend, 0, true)
    if o.imgl <= o.iept + 1 && ipend <= o.itoprm
        o.impl += n; o.imgl += 1                                          # as they are when OPNEW leaves
        dbg_opnew!(s, o, kdt, 427, n, ipend, Int(o.imgl) - 1, false)
        o.impl -= n; o.imgl -= 1
    else
        dbg_opnew!(s, o, kdt, 427, n, ipend, 0, false)
    end
    o.impl += k
    _mrep(s).e[:esn_opnew] = true
    return
end
function esn_op_add!(s, kdt::Integer, prms)
    m = _mrep(s); mute = m !== nothing && pop!(m.e, :esn_opnew, false)::Bool; q = mute ? m.out : nothing
    mute && (m.out = IOBuffer())
    op_add!(s, kdt, 427, kdt, prms)
    mute && (m.out = q)
    return
end

"The line before CALL ESTAB (esnutr.f:393), behind a compression by ESCPRS."
function esn_trace_call!(s)
    dbg_any(s) || return
    q = _esn(s); q.call || return
    dbg(s, "ESNUTR") && rpt(s, _estb_build(s.variant) ? _ESN_220A : _ESN_220B, q.idt, q.idsdat, q.iyrlrm, q.lone, q.ntally,
                            Int(cycle_year_at(s.control, Int(s.control.cycle) + 1)) - 1, s.trees.n, q.ntodo)
    q.passed = q.ntally
    q.lone ? (q.ntally = 0) : q.ntally == 99 && (q.ntally = 1)             # estab.f:256 makes an ingrowth call a first tally
    return
end

# ---- ESTAB: strp/estab.f, ls/estab.f (CS LS NE), metric/strp/estab.f (BC ON) ----
const _ET_7000 = "(/'IN ESTAB; BEGIN DEBUG.  KDT=',I5,' IDSDAT=',I5,' NTALLY=',I2)"
const _ET_7011 = "('AFTER ESETPR: METH=',I2,' IDSDAT=',I5,' KDT=',I5,' ZMECH=',F7.1,' ZBURN=',F7.1,/,4X,'PNONE=',F7.4,' PMECH=',F7.4,' PBURN=',F7.4,3X,'IALN(I)=',3I5)"
const _ET_7014 = "('RANDOM NUMBER SEED=',F9.2)"
const _ET_7051 = "('PNONE=',F8.4,'  PMECH=',F8.4,'  PBURN=',F8.4)"
const _ET_6033 = "(/,72('='),/,'PLOT=',I4,'  NOFSPE=',I4,'  IPREP=',I3,'  NTALLY=',I3,'  ISER=',I3,/,'IFO=',I3,'  SLO=',F5.2,'  BAA=',F7.2,'  ELEV=',F6.1,'  ASPECT=',F7.3)"
const _ET_7010 = "('TIME=',F7.1,'; IEVTYR=',I5)"
const _ET_7020 = "('BWB4=',F7.3,' BWAF=',F7.3,' REGT=',F7.3,' SQREGT=',F7.3,' SQBWAF=',F7.3)"
const _ET_7015 = "('EMSQR=',F10.3)"
const _ET_7048 = "('PTREE=',F6.1,'  SHADE=',F4.1,'  FTEMP=',F6.1,'  DUPNPT=',F4.1,'  BA=',F6.1)"
const _ET_7050 = "('IPNSPE=',I3,'  HHT=',F6.2,'  PTREE=',F7.2,'  ITODO=',I4,'  ITPP=',I4,'  IACTK=',I4,' TIME= ',F6.3, 'DELAY= ',F6.2,' TRAGE= ',F6.2)"
const _ET_6002 = "(/,'PLOT  H.TYPE  ASP  SLO  PREP',2X,'P(STOCK)  TREES PER PLOT    NCOUNT',/,4('-'),2X,6('-'),2X,2(3('-'),2X),4('-'),2X,8('-'),2X,16('-'),2X,6('-'),/,I3,T8,I3,T14,I4,T19,F4.2,T27,I1,T40,I3,' TOTAL,',I3,' NEW',T60,I3,//,T4,'TREE RECORDS:',T19,'TREE#  SPECIES  HEIGHT  BEST?  ASEP#  ESPROB  HTIMLT',/,T19,'-----  -------  ------  -----  -----  ------  ------')"
const _ET_6006 = "(T20,I3,T29,I2,T36,F4.1,T49,I4,2X,F8.4,2X,F6.3)"
const _ET_6018 = "('IN ESTAB (ESPSUM PLOT SUMMARY): '/'     SLOPE ASPECT HAB. TOPO SITE        <------PLOT OVERSTORY DENSITY (SQ.FT./ACRE)----->',/,'PLOT %/100 (DEG.) GRP. POS. PREP  P(S)  TOTAL ',11(A2,2X))"
const _ET_6020 = "(1X,I3,F6.2,I6,2X,I3,1X,1X,A4,5X,A4,F6.0,(/,2X,11F4.0))"
const _MYHABG = (1, 1, 1, 1, 2, 2, 2, 2, 3, 4, 5, 5, 5, 5, 5, 5)          # MYHABG (estab.f DATA)
const _IFORCD_W = (103, 104, 105, 106, 621, 110, 113, 114, 116, 117, 118, 109, 111, 112, 412, 402, 108, 102, 115, 0)     # {v}/blkdat.f
const _IFORST_W = (3, 4, 5, 4, 7, 10, 4, 14, 16, 17, 4, 9, 11, 12, 19, 20, 11, 9, 12, 4)

# IFO (strp/estab.f:131-137): the forest's column in OCURNF, 4 for a forest IFORCD does not have
function _estab_ifo(s)::Int
    v = s.variant; k = stand_kodfor(s)
    fc = v isa Ontario ? (902, 903, 904, 906, 907, 909, 910, 913, 915, 916, 0) : v isa CentralStates ? (905, 908, 911, 0) :
         v isa LakeStates ? (902, 903, 904, 906, 907, 909, 910, 913, 0) : v isa Northeast ? (911, 919, 920, 921, 922, 0) :
         v isa Utah ? (401, 407, 408, 410, 418, 419, 0) :
         v isa CentralRockies ? (202, 203, 204, 206, 207, 209, 210, 211, 212, 213, 214, 215, 301, 302, 303, 304, 305, 306, 307, 308) : ()
    isempty(fc) || return k in fc ? 1 : 4
    v isa Union{CentralCalifornia,OregonCoast,Olympic,PacificNorthwest,WestCascades,BritishColumbia} && return k == 0 ? 0 : 4
    i = findfirst(==(k), _IFORCD_W)
    return i === nothing ? 4 : _IFORST_W[i]
end

# OCURHT(16,sp), OCURNF(20,sp) of {v}/blkdat.f: species 1 to 10 in IE, KT, EM, CI, NC and SO, one value for all species elsewhere
const _OCURHT = ("0000111111011010", "1111111111111010", "1111111111111110", "0000111111111110", "0000000001000000",
                 "0000000011000000", "1111111111111111", "0000111111111111", "0000111011111111", "1111111110000000")
const _OCURNF = ("00011010010001010000", "00111010110001011010", "00111010111101011011", "00111010010001011011", "00011010000001010000",
                 "00011010000001011000", "00111010111101011011", "00111010111101011011", "00111010111101011011", "00111010100001011011")
function _ocur(s, nf::Bool, k::Int)
    v = s.variant; n = Int(nspecies(v)); tab = nf ? _OCURNF : _OCURHT
    v isa Union{Ontario,CentralStates,LakeStates,Northeast} && return ones(Float32, n)
    v isa Union{InlandEmpire,Kootenai,EasternMontana,CentralIdaho,Klamath,SouthCentralOregon} || return zeros(Float32, n)
    return Float32[i > 10 || (v isa EasternMontana && 4 <= i <= 6) ? 0f0 :
                   nf && v isa CentralIdaho && i == 2 && k == 20 ? 1f0 :
                   k == 17 && !nf ? (i < 10 && !(v isa EasternMontana && 3 <= i <= 5) ? tab[i+1][1] - '0' : 0f0) : tab[i][k] - '0' for i in 1:n]
end
_oddseed(x::Float32) = x % 2f0 == 0f0 ? x + 1f0 : x                 # ESRNSD changes its argument (esrann.f:56)
_xesmlt(s) = Float32[get(s.estab.spec_mult, Int32(i), 1f0) for i in 1:Int(nspecies(s.variant))]

# OVER(sp, point) (dense.f:214): the points' basal area from REGNBK up, by species
function estab_dense_over(s)::Matrix{Float32}
    o = zeros(Float32, Int(nspecies(s.variant)), MAXPLT); ord, dbh, tpa, pid, sp = estab_dense_view(s); b = _regnbk(s.variant)
    for i in ord
        d = dbh[i]; (d < b || pid[i] < 1) && continue
        o[sp[i], pid[i]] += 0.005454154f0 * (d * (d * tpa[i])) * s.plot.pi / s.plot.gross_space
    end
    return o
end

# IPREP of plot NCOUNT = k: the site preparations in the order of the plot loop (strp/estab.f:321-337)
_es_iprep(s, k::Int)::Int = (ip = s.estab.es_ipprep; k <= length(ip) && 1 <= ip[k] <= 4 ? Int(ip[k]) : 1)

# The engine makes room in the tree list at the head of a plot, FVS behind the plot's trace: the text in between is held back.
rpt_aside!(s) = (m = _mrep(s); m === nothing ? nothing : (io = m.out; m.out = IOBuffer(); io))
rpt_aside!(s, io) = (m = _mrep(s); m === nothing || io === nothing ? nothing : (x = String(take!(m.out)); m.out = io; x))
rpt_append(s, x::String) = (print(_mrep(s).out, x); nothing)

# The variables of one ESTAB call that only its trace needs. Lead: metric/strp/estab.f writes every text one column to the right.
mutable struct EstabTrace
    p::String; ntally::Int; kdt::Int; idsdat::Int; ifo::Int
    baaa::Vector{Float32}; over::Matrix{Float32}; sum1::Float32; sum2::Float32; ba::Float32; dupnpt::Float32
    mode::Int; ntodo::Int; ncan::Int; fint::Float32; gentim::Float32; first2::Vector{Float32}
    itodo::Int; itpp::Int; time::Float32; ihab::Int; slo::Float32; emsqr::Float32
    rows::Vector{Tuple{Int,Float32,Int,Float32,Float32}}      # ICODE HEIGHT IASEP ESPROB HTIMLT
    estab::Bool; essubh::Bool
    nnew::Int                                                 # records of this plot: their MISPUTZ comes behind the table
end
_ld(T, x::String) = x
_et(T::EstabTrace, f::String) = T.p == "" ? f : replace(f, r"^\((/?,?(?:72\('='\),/,)?)'" => SubstitutionString("(\\1' "))
_ld(T::EstabTrace, x::String) = T.p * x
_et_z(s) = get!(() -> Float32[0, 0], _mrep(s).e, :estab_z)::Vector{Float32}                     # ZMECH, ZBURN: kept from the first tally on

"The trace of ESTAB up to the plot loop (strp/estab.f:82-312); `ntodo` PLANT and NATURAL cards, `mydo` of them with trees and survival."
function estab_trace_open!(s, ntally::Int, per::Int, yr::Int, nptids::Int, idup::Int, ntodo::Int, mydo::Int)
    dbg_any(s) || return nothing
    tr = dbg(s, "ESTAB"); ts = dbg(s, "ESSUBH"); e = s.estab; p = _metric_estab(s.variant) ? " " : ""
    T = EstabTrace(p, ntally, yr + per - 1, Int(e.prep_idsdat), _estab_ifo(s), Float32[], zeros(Float32, 0, 0), 0f0, 0f0, _mrep(s).e[:estab_ba], Float32(nptids * idup),
                   mydo > 0 ? 1 : 0, mydo, 0, Float32(per), max(Float32(per) - 5f0, 0f0), fill(0.1f0, MAXSP), 0, 0, 0f0, 0, 0f0, 0f0, [], tr, ts, 0)
    zh = Float32(T.idsdat); z = _et_z(s)
    tr && rpt(s, _et(T, _ET_7000), T.kdt, T.idsdat, ntally)
    if ntally == 1
        ep = esetpr_current(s); z[1] = max(ep.zmech, zh); z[2] = max(ep.zburn, zh)
        tr && rpt(s, _et(T, _ET_7011), 0, T.idsdat, T.kdt, z[1], z[2], 0f0, ep.pmech, ep.pburn, 0, ep.ialn2, ep.ialn3)
    end
    if tr || dbg(s, "ESPSUM")
        b = estab_dense_baaa(s); T.baaa = Float32[i <= length(b) ? b[i] : 0f0 for i in 1:MAXPLT]; T.over = estab_dense_over(s)
    end
    tr || return T
    rpt(s, _et(T, _ET_7014), _oddseed(e.es_seed))
    if ntally == 1 && !e.load
        a = ep.ialn2 == 1 || ep.ialn3 == 1
        rpt(s, _et(T, _ET_7051), (a ? ie_esetpr_normalize(0f0, ep.pmech, ep.pburn, ep.ialn2, ep.ialn3) : ie_esetpr_normalize(0.75f0, 0.20f0, 0.05f0, 0, 0))...)
    end
    rpt(s, _et(T, "('# OF PLANT & NATURAL=',I4)"), ntodo)
    ids = estab_iptids(s)
    for i in ids; T.sum1 += max(T.baaa[i], 1f0); end
    for i in ids
        t = max(T.baaa[i], 1f0); T.sum2 += T.sum1 / t
        rptl(s, _ld(T, "NNID,BAAA,TBAAA,SUM1,SUM2= "), i, T.baaa[i], t, T.sum1, T.sum2)
    end
    rptl(s, _ld(T, "SUM1,SUM2= "), T.sum1, T.sum2)
    return T
end

"A plot's trace ahead of its PLANT and NATURAL cards (strp/estab.f:361-421); `new`: the first replicate with this site preparation."
function estab_trace_plot!(s, T::EstabTrace, nn::Int, iprep::Int, new::Bool, emsqr::Float32)
    x = s.estab.eshap; id = Int(x.iptids[nn]); T.itodo = 0; T.itpp = 0; T.emsqr = emsqr; empty!(T.rows)
    T.ihab = Int(x.iphab[id]); T.slo = x.pslo[id]
    T.estab || return
    if new
        rpt(s, _et(T, replace(_ET_6033, "'IFO=" => "'" * T.p * "IFO=")), id, Int(nspecies(s.variant)), iprep, T.ntally, _MYHABG[T.ihab], T.ifo, T.slo,
            clamp(T.baaa[id], 1f0, 400f0), s.plot.elevation, s.plot.aspect)
        rptl(s, _ld(T, "OCURHT = "), _ocur(s, false, T.ihab)); rptl(s, _ld(T, "OCURNF = "), _ocur(s, true, max(T.ifo, 1)))
        rptl(s, _ld(T, "XESMLT = "), _xesmlt(s))
    end
    z = _et_z(s); d = iprep == 2 ? z[1] : iprep == 3 ? z[2] : Float32(T.idsdat)
    T.time = Float32(T.kdt) + 1f0 - d; iev = unsafe_trunc(Int, d); w = es_estime(s.estab.bw_hist, iev, T.kdt, T.time < 0f0 ? NaN32 : T.time)      # a disturbance after the tally: FVS stops here (SQRT, estime.f)
    rpt(s, _et(T, _ET_7010), T.time, iev)
    rpt(s, _et(T, _ET_7020), w.bwb4, w.bwaf, w.regt, w.sqregt, w.sqbwaf)
    rpt(s, _et(T, _ET_7015), emsqr)
    T.mode == 1 && rpt(s, _et(T, "('# PLANT & NATURAL 322=',I4)"), T.ntodo)
    return
end

"One PLANT or NATURAL card on a plot (strp/estab.f:437-517): `pt0`, `ptree` trees before and after the shade code, `hs` ESSUBH's height, `hht` the tree's."
function estab_trace_card!(s, T::EstabTrace, nn::Int, a, sp::Int, pt0::Float32, ptree::Float32, delay::Int, trage::Float32, hs::Float32, hht::Float32)
    T.itodo += 1; n = T.itodo; id = Int(s.estab.eshap.iptids[nn]); dl = Float32(clamp(delay, -3, Int(T.fint))); tage = T.fint - dl
    if T.estab
        ish = unsafe_trunc(Int, a.params[6]); f = clamp(T.baaa[id], 1f0, 400f0)
        rptl(s, _ld(T, "ITODO, AGEPL= "), n, trage)
        rpt(s, _et(T, _ET_7048), pt0, ish == 1 ? 1f0 : ish == 2 ? -1f0 : 0f0, f, T.dupnpt, T.ba)
        rptl(s, _ld(T, "NNID,FTEMP,SUM1,SUM2,PTREE= "), id, f, T.sum1, T.sum2, ptree)
    end
    T.essubh && essubh_trace!(s, s.variant, T, sp, hs, Float32(delay), dl, trage)
    T.first2[sp] = sqrt(T.first2[sp])
    T.estab && rpt(s, _et(T, _ET_7050), sp, hht, ptree, n, T.itpp, a.icflag, T.time, dl, tage)
    T.gentim = tage < 5f0 ? 0f0 : tage - 5f0
    push!(T.rows, (sp, hht, a.icflag == Int32(430) ? 3 : 4, ptree, min(tage, T.gentim) / (T.gentim + 0.0001f0)))
    return
end

"The end of a plot's trace (strp/estab.f:519-553, :657)."
function estab_trace_end!(s, T::EstabTrace, nn::Int, iprep::Int, ncount::Int, esave::Float32)
    if T.estab
        rpt(s, _et(T, _ET_7014), _oddseed(esave))
        asp = s.estab.eshap.pasp[Int(s.estab.eshap.iptids[nn])]
        rpt(s, _et(T, _ET_6002), nn, T.ihab, unsafe_trunc(Int, asp * 57.2958f0 + 0.5f0), T.slo, iprep, T.itpp, 0, ncount)
        T.mode == 1 && rpt(s, _ET_6006, ((T.itpp + i, r...) for (i, r) in enumerate(T.rows))...)
    end
    for _ in 1:T.nnew; _tr_misput(s, true); end; T.nnew = 0
    return
end

"Ahead of the closing ESGENT (strp/estab.f:681). The rest of the call's trace waits in `:estab_open` for estab_trace_close! and espsum_trace!."
function estab_trace_booked!(s, T::EstabTrace, itrnin::Int)
    _mrep(s).e[:estab_open] = (T, itrnin)
    T.estab && rpt(s, T.p != "" ? "(36(' ='),/,' ITRNIN=',I6,'  ITRN=',I6)" :
                      s.variant isa Union{CentralStates,LakeStates,Northeast} ? "(36('= '),/,' ITRNIN=',I6,'  ITRN=',I6)" :
                      "(36('= '),/,'ITRNIN=',I6,'  ITRN=',I6)", itrnin, s.trees.n)
    return
end
function estab_trace_close!(s)                                                                          # strp/estab.f:697
    dbg_any(s) || return
    q = get(_mrep(s).e, :estab_open, nothing); q === nothing && return
    dbg(s, "ESTAB") && rptl(s, _ld(q[1], "AFTER CALL TO ESGENT-ITRN,ITRNIN= "), s.trees.n, q[2])
    dbg(s, "CWCALC") && for i in q[2]:s.trees.n; dbg_cwcalc!(s, s.trees.species[i], s.trees.dbh[i]); end         # :690-700
    return
end

"ESTAB's plot summary (strp/estab.f:796-817), DEBUG name ESPSUM, on unit JOREGT."
function espsum_trace!(s)
    dbg_any(s) || return
    q = pop!(_mrep(s).e, :estab_open, nothing); q === nothing && return
    dbg(s, "ESPSUM") || return
    n = Int(nspecies(s.variant)); x = s.estab.eshap; T = q[1]
    T isa EstbTrace && return _espsum_estb(s, T, n, x)
    f = T.p == "" ? _ET_6018 : replace(_ET_6018, "('IN" => "(' IN", "'     SLOPE" => "'      SLOPE", "SQ.FT./ACRE" => "M2/HA  ", "'PLOT %" => "' PLOT %")
    io = _rgt(s); ffmt(io, f, (_nsp2(s, i) for i in 1:n)...)
    idup = Int(T.dupnpt) ÷ Int(x.nptids)
    for i in 1:Int(x.nptids)
        id = Int(x.iptids[i])
        ffmt(io, _ET_6020, id, x.pslo[id], unsafe_trunc(Int, x.pasp[id] * 57.2958f0 + 0.5f0), x.iphab[id], ("BOTM", "LOWR", " MID", "UPPR", "RIDG")[x.iphys[id]],
            ("NONE", "MECH", "BURN", "ROAD")[x.ipprep[i * idup]], T.baaa[id], view(T.over, 1:n, id)...)
    end
    return
end

# ---- ESSUBH ({v}/essubh.f): I, HHT, DELAY before (d0) and after (dl) rounding, TRAGE before; AGE as the routine forms it ----
_es_age(T, dl, trage) = max(T.fint - dl - T.gentim + trage, 1f0)
essubh_trace!(s, v, T, sp, hs, d0, dl, trage) = nothing                     # CA CR NC OC TT UT WS BC ON: no DEBUG in it
essubh_trace!(s, v::Southern, T, sp, hs, d0, dl, trage) = (dbg_htcalc(s, v, 1, sp, _es_age(T, dl, trage), 0f0);
    rptl(s, " IN ESSUBH - TRAGE,AGE,TIME,DELAY,HHT= ", T.fint - dl, _es_age(T, dl, trage), T.fint, dl, hs))
function essubh_trace!(s, v::Union{Northeast,CentralStates,LakeStates}, T, sp, hs, d0, dl, trage)
    si = s.plot.sp_site_index[sp]
    ca = Float32(v isa Northeast ? _NE_ESSUBH_REFAGE[sp] : v isa CentralStates ? _CS_ESSUBH_REFAGE[sp] : _LS_ESSUBH_REFAGE[sp])
    h = v isa Northeast ? ne_htcalc_height(sp, si, ca) : v isa CentralStates ? cs_htcalc_height(sp, si, ca) : ls_htcalc_height(sp, si, ca)
    rpt(s, "(' ENTERING SUBROUTINE ESSUBH  CYCLE =',I5)", dbg_icyc(s))
    dbg_htcalc(s, v, 1, sp, ca, 0f0)
    rptl(s, " IN ESSUBH SI,CARAGE,TRAGE,H,HHT= ", si, ca, trage, h, hs)
    rptl(s, " IN ESSUBH DELAY,TIME,GENTIM,TRAGE= ", d0, T.fint, T.gentim, trage)
    rptl(s, " LEAVING ESSUBH AGE,TRAGE= ", _es_age(T, dl, trage), T.fint - dl)
    return
end
function essubh_trace!(s, v::Union{BlueMountains,EastCascades,SouthCentralOregon}, T, sp, hs, d0, dl, trage)
    ic = dbg_icyc(s); age = _es_age(T, dl, trage); so = v isa SouthCentralOregon
    so ? rptl(s, " ENTERING ESSUBH - ICYC,I,HHT,TRAGE= ", ic, sp, 1f0, trage) : rptl(s, " ENTERING ESSUBH - ICYC, TRAGE= ", ic, trage)
    so && (sp == 9 || sp == 24 || sp == 27) || smhtgf_trace!(s, v, sp, hs, age)
    rptl(s, " LEAVE ESSUBH -ICYC,I,AGE,TRAGE,TIME,DELAY,HHT= ", ic, sp, age, T.fint - dl, T.fint, dl, hs)
    return
end
function essubh_trace!(s, v::Union{Olympic,PacificNorthwest,WestCascades}, T, sp, hs, d0, dl, trage)
    ic = dbg_icyc(s)
    rptl(s, "ENTERING ESSUBH - ICYC,TRAGE= ", ic, trage)
    rptl(s, " I,HHT,EMSQR,DILATE,DELAY,ELEV,IHTSER,", "GENTIM,TRAGE= ", sp, 1f0, T.emsqr, T.first2[sp], d0, s.plot.elevation, _MYHABG[T.ihab], T.gentim, trage)
    sp == 17 || smhgdg_trace!(s, 0, sp, 1f0, 0.1f0, 0, _mrep(s).e[:estab_avh], T.fint)
    sp == 17 ? rptl(s, "LEAVING ESSUBH RW DEBUG", " ISPC=", sp, " HHT=", hs) :
               rptl(s, " LEAVING ESSUBH -ICYC,I,AGE,TRAGE,", "TIME,DELAY,HHT= ", ic, sp, _es_age(T, dl, trage), T.fint - dl, T.fint, dl, hs)
    return
end

# SMHGDG (vwc/smhgdg.f; OP, PN, WC): the lines of one call, with the caller's DEBUG; `mode` 0 from ESSUBH, 1 from REGENT. Without a tree
# (`it` 0) the third line reads ITRE(0) = ISPECL(MAXTRE) = 0 and PTBAA(0), the integer MFLMSB ahead of it in COMMON VARCOM.
function smhgdg_trace!(s, it::Int, sp::Int, h::Float32, d::Float32, mode::Int, avh::Float32, fint::Float32;
                       cr::Float32 = 0.5f0, ptbal::Float32 = 0f0, ptba::Float32 = 0f0, pct::Float32 = 0f0)
    rptl(s, " ENTERING SMHGDG-IT,H,D,", "AVH,FINT= ", it, h, d, avh, fint); itre = it > 0 ? Int(s.trees.plot_id[it]) : 0
    it > 0 && rptl(s, " ICR(IT),PCT(IT),PTBAA(ITRE(IT))= ", Int(s.trees.crown_pct[it]), pct, ptba)
    rptl(s, " IT,ITRE,PTBAA= ", it, itre, it > 0 ? ptba : reinterpret(Float32, Int32(s.control.msb_flag)))
    si = s.plot.sp_site_index[sp]
    if sp == 17
        2.242202f0 * si - h <= 1f0 && return
        a1 = (1f0 / -0.010742f0) * flog(1f0 - fpow((h / 2.242202f0 / si), 1f0 / 0.919076f0)); a2 = a1 + 5f0
        h1 = 2.242202f0 * si * fpow((1f0 - fexp(-0.010742f0 * a1)), 0.919076f0); h2 = 2.242202f0 * si * fpow((1f0 - fexp(-0.010742f0 * a2)), 0.919076f0)
        rptl(s, "RW DEBUG", " H=", h, " AGE1=", a1, " AGE2=", a2, " H1=", h1, " H2=", h2, " SI=", si, " HG5=", h2 - h1)
        return
    end
    avht = it > 0 && mode != 1 ? avh : (5f0 / fint) * avh + ((fint - 5f0) / fint) * s.plot.at_avg_ht
    relht = min(avht > 0f0 ? h / avht : 0f0, 1.5f0)
    sp == 16 && s.variant isa WestCascades && (si = 5.21486f0 + 0.66486f0 * si)
    a = WC_SMH_ALPHA[sp]; b = WC_SMH_BETA[sp]; dmax = WC_SMH_DMAX[sp]; hbh = min(h, 4.5f0)
    boost = ptba < 100f0 ? 1f0 / (1f0 + fexp(-3.1f0 + 0.18f0 * ptba)) : 0f0
    dgs = dmax / (1f0 + fexp(a[1] + a[2] * ptba + a[3] * flog(ptba + 2.71f0) + a[4] * ptbal + a[5] * flog(ptbal + 2.71f0) + a[6] * boost + a[7] * cr +
                             a[8] * relht + a[9] * sqrt(relht) + a[10] * si))
    hg5 = dgs / b; dg5 = h >= 4.5f0 ? dgs : h + hg5 >= 4.5f0 ? b * (h + hg5 - 4.5f0) : 0f0
    rptl(s, "BETA(ISPC),DMAXISPC),(ALPHA(I,ISPC),I=0,6)= ", b, dmax, a[1:7])
    rptl(s, " LEAVING SMHGDG, JCYC,IT,D,DGS,DG5,", "HG5,DBHA,HBH,ISPC= ", dbg_icyc(s), it, d, dgs, dg5, hg5, d + b * hbh, hbh, sp)
    rptl(s, " H,PTBAL,CR,BAS,PTBA,RELHT,AVH,SI= ", h, ptbal, cr, ptba - ptbal, ptba, relht, avht, si)
    return
end

# SMHTGF (bm, ec, so/smhtgf.f): the lines of one call, with the caller's DEBUG
smhtgf_trace!(s, ::Union{BlueMountains,EastCascades}, sp, hht, dtime) =
    rptl(s, s.variant isa BlueMountains ? " LEAVING SMHTGF, ICYC,I,HHT,DTIME,SI= " : " LEAVING SMHTGF, ICYC,ISPC,HHT,DTIME,SI= ",
         dbg_icyc(s), sp, hht, dtime, _smhtgf_si(s, sp))
function _smhtgf_si(s, sp::Int)::Float32
    si = s.plot.sp_site_index[sp]
    s.variant isa BlueMountains && sp == 6 && (si > 75f0 && (si = 75f0); si <= 5f0 && (si = 5.5f0))
    s.variant isa SouthCentralOregon && sp == 11 && (si > 75f0 && (si = 75f0); si <= 5f0 && (si = 5.5f0))
    return si
end
function smhtgf_trace!(s, ::SouthCentralOregon, sp, hht, dtime; h::Float32 = 0f0, cr1::Float32 = 0f0, avh::Float32 = s.plot.avg_height)
    if sp == 7 || sp == 16
        rptl(s, " HHT= ", hht); rptl(s, " HHT= ", hht)                      # so/smhtgf.f:128-129, unit 16
    elseif sp == 9
        si = s.plot.sp_site_index[sp]
        rel = min(avh <= 0f0 ? 1f0 : h / avh, 1.05f0); cr = cr1 / 100f0
        smh = 1.016605f0 * (1f0 - fexp(-4.26558f0 * cr)) * fexp(2.54119f0 * (fpow(rel, 0.250537f0) - 1f0))
        rpt(s, "(' DEBUG-SMHTGF--9900--',3F10.4, 2F6.1,F7.4)", 5f0 * (2.2227f0 + 0.4314f0 * si) / (29f0 - 0.05f0 * si), smh, hht, si, cr, rel)
    elseif sp == 11
        rptl(s, " LEAVING SMHTGF, ICYC,I,HHT,DTIME,SI= ", dbg_icyc(s), sp, hht, dtime, _smhtgf_si(s, sp))
    end
    return
end

# ---- REGENT of SN, NE, CS and LS ({v}/regent.f, one text with small differences) --------------------------------------------------------
const _EA_9982 = "('IN REGENT 9982 FORMAT',3(F10.4,2X),2I7)"
const _EA_9983 = "('IN REGENT 9983 FORMAT',3(F10.4,2X),2I7)"
const _EA_9985 = "('IN REGENT HTGR,HTG(K),I,K,LESTB= '/2(F10.4,2X),2I10,L10)"
const _EA_9987 = "('IN REGENT, I=',I4,',  ISPC=',I3,'  CUR HT=',F7.2,',  HT INC=',F7.4,',  NEW HT=',F7.2,',  CUR DBH=',F10.5,',  DBH INC(I,K)=',2F7.4)"
const _EA_9991 = "('NPLT=',A8,',  I=',I5,',  ISPC=',I3,',  H=',F6.1,',  DBH=',F5.1,',  ICR',I5,',  PCT=',F6.1,',  RELDEN=',F6.1 / 12X,'RHCON=',F10.3,',  EDH=',F10.3,', TERM=',F10.3,' HTGR= ',F10.3,' SCALE3= ',F10.3,' HGADJ(ISPC)= ',F10.3/' ICR= ',I5)"
const _NE_9991 = replace(_EA_9991, "' ICR= '" => "'ICR= '")
const _EA_9992 = "(/'SUMS FOR SPECIES ',I2,':  SNP=',F10.2,';  SNX=',F10.2,';  SNY=',F10.2)"
# FINT is the length of the cycle; before the first cycle the measurement period of the diameter growth (keyword GROWTH)
function rg_head(s, v::_EAST, ba::Float32, relden::Float32, fint::Float32 = s.control.growth_fint)
    m = dbg_statics(s); m[:rg_aget] = 0f0; m[:rg_htg1] = 0f0             # REGENT's AGET and HTG1: live never sets them before the first HTCALC
    rpt(s, _RG_9980F, dbg_icyc(s), fint)
end

"""
The two calls of HTCALC for a record (`part` 0 the age for the height `h`, 9 the increment). Within a foot of HTMAX HTCALC leaves AGET and HTG1 alone: LS sets AGET to
the age of the record and SN to 0 first, CS and NE keep what the call before left. `htg1` = HTGR as the caller passes it to the second call.
"""
function east_rg_htcalc!(s, v, i, sp, h, part::Int; htg1::Float32 = 0f0)
    m = dbg_statics(s)
    if part == 0
        a, _, _, g = dbg_htcalc(s, v, 0, sp, v isa LakeStates ? s.trees.birth_age[i] : get(m, :rg_aget, 0f0), h; htg1 = get(m, :rg_htg1, 0f0))
        m[:rg_aget] = a; m[:rg_htg1] = g
    else
        dbg_htcalc(s, v, 9, sp, m[:rg_aget], h; htg1)
    end
    return
end
function east_rg_htcalc!(s, v::Southern, i, sp, h, part::Int; htg1::Float32 = 0f0)
    sd = s.coef.species; p = s.plot; bc = (sd[:ht_curve_b1], sd[:ht_curve_b2], sd[:ht_curve_b3], sd[:ht_curve_b4], sd[:ht_curve_b5])
    mt = !isempty(p.eco_unit) && p.eco_unit[1] == 'M'; si = p.sp_site_index[sp]
    dbg_htcalc(s, v, part, sp, part == 0 || htcalc_htmax(bc, sp, si, mt) - h <= 1f0 ? 0f0 : htcalc_age(bc, sp, si, h, mt), h)
end
"The site-curve lines of a record (sn/regent.f:204-240): `flat` = within a foot of HTMAX, `htgr` = HTCALC's increment."
function east_rg_site!(s, i, sp, d, h, flat::Bool, htgr, fnt, scale, scale2, ba, ptccf = s.density.point_ccf[Int(s.trees.plot_id[i])])
    v = s.variant; ab = s.trees.birth_age[i]; ip = Int(s.trees.plot_id[i])
    east_rg_htcalc!(s, v, i, sp, h, 0)
    flat && return rptl(s, "HTI>=HTMAX , ABIRTH= ", ab)
    east_rg_htcalc!(s, v, i, sp, h, 9)
    v isa Southern ? rptl(s, "I,ISPC,PTCCF,HGADJ,FNT,ABIRTH= ", i, sp, ptccf, 1f0, fnt, ab) :
                     rptl(s, "I,ISPC,HGADJ,FNT,ABIRTH= ", i, sp, 1f0, fnt, ab)
    rptl(s, "I,SCALE,SCALE2,HTGR,DBH,BA,IPCCF= ", i, scale, scale2, htgr, d, ba, ip)
    return
end
"BALMOD's result and the increment with it (ne/regent.f:232-240): `g0` as BALMOD returns it, `g` with the relative height."
function east_rg_bal!(s, i, sp, d, h, avh, g0, g, htgr; ba = s.plot.basal_area, pct = s.trees.crown_ratio[i], qmd = s.plot.qmd)
    s.variant isa Northeast || dbg_balmod(s, sp, d; ba, bal = (1f0 - pct / 100f0) * ba, qmd)
    rptl(s, "AFTER BALMOD GMOD,HT,AVH= ", g0, h, avh); rptl(s, "I,GMOD,HTGR= ", i, g, htgr)
    return
end
"""
The DBH lines of a record above 4.5 feet (sn/regent.f:300-341, ne/regent.f:300-376): the Wykoff DK and DKK come first even where the inventory equation
replaces them. `dbhk` = DBH(K) at that moment. `dgk` and `xwt` (not SN): the large-tree DG(K) and its weight. `lestb`: ESTAB's call stops there.
"""
function east_rg_dk!(s, i, k, sp, d, h, htg, dbhk, ddum, xrdgro, scale2; lestb::Bool = false, dgk::Float32 = 0f0, xwt::Float32 = 0f0)
    v = s.variant; sn = v isa Southern; hk = h + htg
    lh = s.control.ht_drag_sp[sp]; ib = Int(s.calib.ht_dbh_iabflg[sp]); w1, bx = eastern_wykoff_sp(s, sp)
    ax = ib == 1 ? w1 : s.calib.ht_dbh_aa[sp]
    dkk = (bx / (flog(hk - 4.5f0) - ax)) - 1f0; dk = h <= 4.5f0 ? d : (bx / (flog(h - 4.5f0) - ax)) - 1f0
    sn ? rptl(s, "I,ISPC,DBH,H,HK,DK,DKK,DDUM=             ", i, sp, dbhk, h, hk, dk, dkk, ddum) :
         rptl(s, "I,ISPC,DBH,H,HK,DK,DKK=                  ", i, sp, dbhk, h, hk, dk, dkk)
    if !lh || ib == 1
        dbg_htdbh_dk(s, sp, h, hk)                    # HTDBH's own lines come between the two
        ifor = Int(s.plot.forest_idx); sd = s.coef.species; ifor == 0 && sn && (ifor = Int(s.plot.user_forest_code) ÷ 100 - 800)
        inv(x) = sn ? _htdbh_dbh(sd, sp, x, ifor) : _htdbh_dbh(sd, sp, x, ifor; db_floor = true, isne = v isa Northeast)
        dkk = inv(hk); dk = h <= 4.5f0 ? d : inv(h)
        rptl(s, "INV EQN DUBBING IFOR,ISPC,H,HK,DK,", "DKK= ", ifor, sp, h, hk, dk, dkk)
        rptl(s, "ISPC,LHTDRG,IABFLG= ", sp, lh, ib)
    end
    lestb && return
    bark = bark_ratio(s.calib.bark_a, s.calib.bark_b, sp, d)
    rptl(s, "BARK,XRDGRO= ", bark, xrdgro)
    if dk < 0f0 || dkk < 0f0
        dg = htg * 0.2f0 * bark * xrdgro; dkk = d + dg
    else
        dg = (dkk - dk) * bark * xrdgro
        if !sn
            dg = max(dg, 0f0); dds = dg * (2f0 * bark * d + dg) * scale2; dg = max(sqrt(fpow(d * bark, 2f0) + dds) - bark * d, 0f0)
            rpt(s, _EA_9983, xwt, dg, dgk, i, k); dg = max(dg * (1f0 - xwt) + xwt * dgk, 0.1f0)
        end
    end
    rptl(s, "K,DK,DKK,DG= ", k, dk, dkk, dg)
    return
end
"Line 9987 (sn/regent.f:365): record `i` as it stands, and DG(K)."
function east_rg_end!(s, i, sp, h, dgk)
    t = s.trees
    rpt(s, _EA_9987, i, sp, h, t.ht_growth[i], h + t.ht_growth[i], t.dbh[i], t.diam_growth[i], dgk)
end
"The calibration line of a record (sn/regent.f:466-470): `h` as the routine holds it, `edh`, `term`, `htgr`."
function east_rg_cal!(s, i, sp, h, edh, term, htgr, scale3, d = s.trees.dbh[i])
    t = s.trees; rh = s.control.regh_cor2_on && s.control.regh_cor2[sp] > 0f0 ? s.control.regh_cor2[sp] : 1f0
    rpt(s, s.variant isa Northeast ? _NE_9991 : _EA_9991, first(_nplt(s), 8), i, sp, h, d, Int(t.crown_pct[i]), _rg_past(s)[2][i], _rg_past(s)[1], rh, edh, term,
        htgr, scale3, 1f0, Int(t.crown_pct[i]))
end

"""
REGENT(LESTB) for the record `i` ESTAB made (`per` = FINT; `ba`, `avh` as REGENT finds them): `htgr` HTCALC's increment, `hs` with the multipliers and
BALMOD, `g0`, `g` BALMOD's result without and with the relative height, `hr` the drawn increment, `htg` HTG(K). A period of at most five years goes straight
to the DBH lines (LSKIPH).
"""
function east_rg_estab!(s, i::Int, per::Int, h::Float32, d::Float32, dg0::Float32, ba::Float32, avh::Float32, flat::Bool, htgr::Float32, ht1::Float32, g0::Float32, g::Float32, hs::Float32, hr::Float32,
                        htg::Float32, ptccf::Float32; qmd::Float32 = 0f0)
    sp = Int(s.trees.species[i]); fnt = Float32(per - 5); yr = s.variant isa Southern ? 5f0 : 10f0
    if per > 5
        east_rg_site!(s, i, sp, d, h, flat, htgr, fnt, fnt / yr, yr / fnt, ba, ptccf)
        s.variant isa Southern || east_rg_bal!(s, i, sp, d, h, avh, g0, g, ht1; ba, pct = 0f0, qmd)
        rpt(s, _EA_9982, 0f0, hs, 0f0, i, i); rpt(s, _EA_9985, hr, max(hr, 0.1f0), i, i, true)
    end
    h + htg > 4.5f0 && east_rg_dk!(s, i, i, sp, d, h, htg, d, 1f0, 0f0, 0f0; lestb = true)
    return
end

# ---- REGENT of the western variants: FORMATs that several of them share, and the line that opens it ---------------------------------------
const _RW_9981 = "('IN REGENT SI,RELSI,X,ISPC,J,POTHTG = ',F7.2,F10.3,F10.4,2I6,F10.3)"
const _RW_9982 = "('IN REGENT AVHT,CCF,X,PCTRED = ',4F10.4)"
const _RW_9989 = "('IN REGENT AVH,RELDEN,X,PCTRED = ',4F10.4)"
const _RW_9983 = "('IN REGENT X,VIGOR,HTGR,CON = ',4F10.4)"
const _RW_9984 = "('IN REGENT 9984 FORMAT',4(F10.4,2X))"
const _RW_9984E = "('IN REGENT 9984 FORMAT',5(F10.4,2X))"
const _RW_9985 = "('IN REGENT 9985 FORMAT',3(F10.4,2X),2I7)"
const _RW_9987 = "('IN REGENT, I=',I4,',  ISPC=',I3,'  CUR HT=',F7.2,',  HT INC=',F7.4,',  NEW HT=',F7.2,',  CUR DBH=',F10.5,',  DBH INC=',F7.4)"
const _RW_9990 = "('IN REGENT X,VIGOR,EDH = ',3F10.4)"
const _HTGRR = "('IN REGENT HTGR,HTGRR,CON = ',3F10.4)"
const _EDHRH = "('IN REGENT I,ISPC,EDH,RHCON = ',2I5,2F10.4)"
rg_head(s, ::Union{SoutheastAlaska,BlueMountains,CentralCalifornia,CentralRockies,EastCascades,Olympic,OregonCoast,SouthCentralOregon,Utah,WestCascades,
                   PacificNorthwest,WestSierra}, ba::Float32, relden::Float32) = rpt(s, _RG_9980, dbg_icyc(s))
"The line of a record at the end of its turn (cr/regent.f:437 and the others)."
function rw_end!(s, i, h = s.trees.height[i])
    t = s.trees
    rpt(s, _RW_9987, i, Int(t.species[i]), h, t.ht_growth[i], h + t.ht_growth[i], t.dbh[i], t.diam_growth[i])
end
"The line of a calibration record (FORMAT 9991; `rd` what the variant prints as RELDEN, `dbh` the current diameter where trees.dbh is still backdated)."
rw_cal!(s, i, sp, h, rd, edh, term; pct = _rg_past(s)[2][i], dbh = s.trees.dbh[i]) = rpt(s, _RG_9001, _nplt(s), i, sp, h, dbh, Int(s.trees.crown_pct[i]), pct, rd, _rhcon(s, sp), edh, term)
_rhcon(s, sp) = s.control.regh_cor2_on && s.control.regh_cor2[sp] > 0f0 ? s.control.regh_cor2[sp] : 1f0

# REGENT works through the species in turn, the port often through one list of records. These lines stand at the head of a species that has records, also
# when none of them is small: `_rg_sp!(f, s, last, sp, args...)` calls f(s, q, args...) for each such species after `last` up to `sp`, and returns `sp`.
function _rg_sp!(f::F, s, last::Int, sp::Int, args...) where {F}
    t = s.trees
    for q in last+1:sp; any(i -> Int(t.species[i]) == q, 1:t.n) && f(s, q, args...); end
    return sp
end

# cr/regent.f
const _CR_MPCC = (2, 2, 1, 2, 2, 2, 1, 1, 4, 4, 3, 4, 4, 4, 4, 4, 5, 5, 5, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4)
function cr_rg_species!(s, sp::Int)                                    # 9981 and, before the first cycle, 9988
    sd = s.coef.species; lo = sd[:site_lo][sp]; hi = sd[:site_hi][sp]; site = s.plot.sp_site_index[sp]
    si = min(site, hi); si <= lo && (si = lo + 0.5f0); rel = (si - lo) / (hi - lo)
    rpt(s, _RW_9981, si, rel, rel * 100f0, sp, _CR_MPCC[sp], site / (15f0 - 4f0 * rel) * sd[:st_htadj][sp])
end
"The lines of one record or copy, before it is grown; the arguments as REGENT's variables hold them."
function cr_rg_tree!(s, i, k, sp, d, h, lestb::Bool, lskiph::Bool, rsimod, pothtg, pctred, con, xrhgro, xrdgro, scale, wk4, zzran, htgk, xmn, xmx, brk, bark, ivf, ax, bx, htg)
    t = s.trees
    if !lskiph
        if sp == 20 || sp == 28
            ag1 = max(t.birth_age[i], 5f0); htgr = (26.9825f0 * fpow(ag1 + 10f0, 1.1752f0) - 26.9825f0 * fpow(ag1, 1.1752f0)) / (2.54f0 * 12f0) * rsimod * con * 0.75f0
        else
            x = Float32(t.crown_pct[i]) / 100f0; vigor = min(150f0 * fpow(x, 3f0) * fexp(-6f0 * x) + 0.3f0, 1f0); ivf && (vigor = 1f0 - (1f0 - vigor) / 3f0)
            htgr = pothtg * pctred * vigor * con
            rptl(s, "POTHTG,PCTRED,VIGOR,CON,X,HTGR= ", pothtg, pctred, vigor, con, x, htgr)
        end
        rpt(s, _RW_9984E, htgr, zzran, xrhgro, scale, wk4)
        xwt = d <= xmn || lestb ? 0f0 : (d - xmn) / (xmx - xmn)
        rpt(s, _RW_9985, xwt, (htgr + zzran * 0.2f0) * xrhgro * scale * wk4, htgk, i, k)
    end
    hk = h + htg
    (d >= brk || hk <= 4.5f0 || sp == 13 || sp == 36 || ivf) && return
    dk = max((bx / (flog(hk - 4.5f0) - ax)) - 1f0, 0.1f0); dkk = h <= 4.5f0 ? d : (bx / (flog(h - 4.5f0) - ax)) - 1f0
    rpt(s, _RG_9986, ax, bx, sp, hk, bark, xrdgro, dk, dkk)
    return
end
"The same for a record that ESTAB made (REGENT(.TRUE.,ITRNIN)): WK4 = HTIMLT, HTG(K) = 0."
function cr_rg_estab!(s, i, sp, d, h, lskiph, pctred, scale, zzran, bark, htg)
    sd = s.coef.species; c = s.calib; lo = sd[:site_lo][sp]; hi = sd[:site_hi][sp]; site = s.plot.sp_site_index[sp]; yr = Int(current_cycle_year(s))
    si = min(site, hi); si <= lo && (si = lo + 0.5f0); rel = (si - lo) / (hi - lo)
    cr_rg_tree!(s, i, i, sp, d, h, true, lskiph, 0.5f0 * (1f0 + rel), site / (15f0 - 4f0 * rel) * sd[:st_htadj][sp], pctred, fexp(c.htg_cor_small[sp]), active_multiplier(s.control, :regh, sp, yr),
        active_multiplier(s.control, :regd, sp, yr), scale, s.trees.htimlt[i], zzran, 0f0, 0f0, 1f0, sd[:st_break][sp], bark, sp in _CR_IVFLAG,
        c.ht_dbh_iabflg[sp] == 0 ? c.ht_dbh_aa[sp] : sd[:ht1][sp], sd[:ht2][sp], htg)
end
"Line 9990 of the calibration (cr/regent.f:552): X = the crown ratio, its VIGOR and EDH."
function rw_vigor!(s, i, cut::Bool, edh)
    x = Float32(s.trees.crown_pct[i]) / 100f0; v = min(150f0 * fpow(x, 3f0) * fexp(-6f0 * x) + 0.3f0, 1f0)
    rpt(s, _RW_9990, x, cut ? 1f0 - (1f0 - v) / 3f0 : v, edh)
end

# The line that closes REGENT's calibration stands after its two rows of the report (mr_calibration_htg!); IE, EM, KT, TT, NC, BC and ON have none.
_rg_9995(v) = !(v isa InlandEmpire || v isa EasternMontana || v isa Kootenai || v isa Teton || v isa Klamath || v isa BritishColumbia)
function rg_lstart_end!(s)
    (_rg_9995(s.variant) && dbg(s, "REGENT")) || return
    s.variant isa CentralIdaho && s.trees.n == 0 && return                 # ci/regent.f:1311 returns before label 91
    rpt(s, s.variant isa Ontario ? _ON_9995 : _RG_9995, dbg_icyc(s))
    (s.variant isa OregonCoast || s.variant isa Olympic) && (oc_rg_start!(s); oc_rg_list!(s, s.calib.op_iorg, true))
end

# RELDM1 and PCT as REGENT's calibration prints them: what the backdating DENSE of CRATET left, live and dead (dense.f:239-262).
function rg_density_now!(s)
    t = s.trees; n = t.n; t.n = n + t.ndead; _mrep(s).e[:rg_now] = stand_ccf(s); t.n = n
end
function rg_density_past!(s)
    c = s.control; past = s.plot.relative_density; now = _mrep(s).e[:rg_now]::Float32
    rat = (c.growth_finth > 0f0 ? c.growth_finth : 5f0) / (c.growth_fint > 0f0 ? c.growth_fint : 10f0)
    _mrep(s).e[:rg_past] = (_lbkden(s) ? (now - past) * rat + past : now, s.trees.crown_ratio[1:s.trees.n])
end
_rg_past(s) = _mrep(s).e[:rg_past]::Tuple{Float32,Vector{Float32}}

# ut/regent.f
const _UT_9983 = "('IN REGENT X,VIGOR,HTGR,CON,POTHTG = ',5F10.4)"
const _UT_9988 = "('IN REGENT SI,RELSI,X,ISPC,J = ',F7.2,F10.3,F10.4,2I6)"
_site_rng(s, ::AbstractVariant, sp) = (sd = s.coef.species; (sd[:site_lo][sp], sd[:site_hi][sp]))
_site_rng(s, ::Teton, sp) = (TT_SITELO[sp], TT_SITEHI[sp])
function _site_rel(s, sp)
    lo, hi = _site_rng(s, s.variant, sp)
    si = min(s.plot.sp_site_index[sp], hi); si <= lo && (si = lo + 0.5f0)
    return si, (si - lo) / (hi - lo)
end
function ut_rg_species!(s, sp::Int, lstart::Bool)
    si, rel = _site_rel(s, sp)
    lstart ? rpt(s, _UT_9988, si, rel, rel * 100f0, sp, Int(s.trees.species[s.trees.n])) :    # J has no value in UT; in every run the memory held the last record's species
             rpt(s, "('IN REGENT SI,RELSI,X,ISPC = ',F7.2,F10.3,F10.4,I6,F10.3)", si, rel, rel * 100f0, sp)
end
_rg_vigor(icr) = (x = Float32(icr) / 100f0; min(150f0 * fpow(x, 3f0) * fexp(-6f0 * x) + 0.3f0, 1f0))
_ut_cut(sp) = 11 <= sp <= 17 || sp == 24
"The lines of one record or copy; HTG(K) before and after the turn in `htgk` and `htg`. X and VIGOR of an aspen are the species' X and the VIGOR of an earlier record."
function ut_rg_tree!(s, i, k, sp, d, h, lestb::Bool, lskiph::Bool, pctred, con, xrhgro, xrdgro, scale, wk4, zzran, htgk, bark, htg)
    t = s.trees; c = s.calib; sd = s.coef.species; e = _mrep(s).e; sj = s.plot.sp_site_index[sp]; m = sp == 20 || sp == 21
    if !lskiph
        si, rel = _site_rel(s, sp)
        if sp == 6
            if k == i
                rptl(s, "IN HTGF, CALLING FINDAG I= ", i); dbg_findag(s, s.variant, i, sp, d, 0f0, h)
            end
            age = lestb ? t.birth_age[i] : fpow(h * 2.54f0 * 12f0 / 26.9825f0, 1f0 / 1.1752f0)
            pot = (26.9825f0 * fpow(age + 10f0, 1.1752f0) - 26.9825f0 * fpow(age, 1.1752f0)) / (2.54f0 * 12f0) * (0.5f0 * (1f0 + rel)) * con * 0.75f0
            x = rel * 100f0; htgr = pot; vigor = get(e, :ut_vigor, 0f0)
        else
            pot = _ut_rg_conifer(sp) ? sj / 5f0 : (sj / 5f0) * (sj * 1.5f0 - h) / (sj * 1.5f0) * 0.83f0
            x = Float32(t.crown_pct[i]) / 100f0; vigor = _rg_vigor(t.crown_pct[i]); _ut_cut(sp) && (vigor = 1f0 - (1f0 - vigor) / 3f0)
            htgr = pot * pctred * vigor * con; e[:ut_vigor] = vigor
        end
        rpt(s, _UT_9983, x, vigor, htgr, con, pot); rpt(s, _RW_9984E, htgr, zzran, xrhgro, scale, wk4)
        w = 17 <= sp <= 19 || sp == 22; h1 = w ? (htgr + zzran * 0.2f0) * xrhgro * scale * wk4 : (htgr + zzran * 0.1f0) * xrhgro * scale
        xwt = d <= UT_RG_XMIN[sp] || lestb ? 0f0 : (d - UT_RG_XMIN[sp]) / (UT_RG_XMAX[sp] - UT_RG_XMIN[sp])
        rpt(s, _RW_9985, xwt, h1, htgk, i, k)
    end
    hk = h + htg
    (d >= UT_RG_BREAK[sp] || hk <= 4.5f0) && return
    lh = s.control.ht_drag_sp[sp]; ib = Int(c.ht_dbh_iabflg[sp])
    if sp == 10
        dk = (hk - 8.31485f0 + 0.59200f0 * 7f0) / 3.03659f0; dkk = h < 4.5f0 ? d : (h - 8.31485f0 + 0.59200f0 * 7f0) / 3.03659f0
    elseif _ut_cut(sp)
        dk = max((hk - 4.5f0) * 10f0 / (sj - 4.5f0), 0.1f0); dkk = h < 4.5f0 ? d : max((h - 4.5f0) * 10f0 / (sj - 4.5f0), 0.1f0)
    elseif m
        dkk = 3.1020f0 + 0.0210f0 * h; dkk < 0f0 && (dkk = d); dk = 3.1020f0 + 0.0210f0 * hk; dk < dkk && (dk = dkk + 0.01f0)
        rptl(s, "I,ISPC,DBH,H,HK,DK,DKK,CRCODE,", "= ", i, sp, t.dbh[i], h, hk, dk, dkk, Float32(_rg_icr(s, i, k)) / 10f0)
        if !lh || ib == 1
            p2, p3, p4 = sp == 20 ? (1709.7229f0, 5.8887f0, -0.2286f0) : (76.5170f0, 2.2107f0, -0.6365f0); h3 = 4.5f0 + p2 * fexp(-1f0 * p3 * fpow(3f0, p4))
            inv(x) = x >= h3 ? curtis_arney_dbh(x - 4.5f0, p2, p3, p4) : ((x - 4.51f0) * 2.7f0) / (4.5f0 + p2 * fexp(-1f0 * p3 * fpow(3f0, p4)) - 4.51f0) + 0.3f0
            dk = inv(hk); dkk = h <= 4.5f0 ? d : inv(h)
            rptl(s, "INV EQN DUBBING ISPC,H,HK,DK,", "DKK= ", sp, h, hk, dk, dkk); rptl(s, "ISPC,LHTDRG,IABFLG= ", sp, lh, ib)
        end
    else
        ax = ib == 1 ? sd[:ht1][sp] : c.ht_dbh_aa[sp]; bx = sd[:ht2][sp]
        dk = max(bx / (flog(hk - 4.5f0) - ax) - 1f0, 0.1f0); dkk = h <= 4.5f0 ? d : bx / (flog(h - 4.5f0) - ax) - 1f0
        rpt(s, _RG_9986, ax, bx, sp, hk, bark, xrdgro, dk, dkk)
    end
    lestb && return
    m && (h < 4.5f0 && (dkk = d); rptl(s, "BARK,XRDGRO= ", bark, xrdgro))
    if !m
        if dk < 0f0 || dkk < 0f0; dg = htg * 0.2f0 * bark * xrdgro; dk = d + dg
        else dg = (dk - dkk) * bark * xrdgro
        end
        return rptl(s, "K,DK,DKK,DG= ", k, dk, dkk, dg)
    end
    rw_hardwood!(s, k, d, dk, dkk, htg, bark, xrdgro, UT_RG_DGMAX[sp] * scale, lh, ib)
    return
end

# ICR(K) of a copy is what its slot held before TRIPLE fills it.
_rg_icr(s, i, k) = k == i ? Int(s.trees.crown_pct[i]) : Int(s.trees.stale_icr[k])
"DK and DKK where the inventory equation replaces them (bm/regent.f:522-533 and the others)."
function rw_inv!(s, sp, h, hk, dk, dkk)
    rptl(s, "INV EQN DUBBING IFOR,ISPC,H,HK,DK,", "DKK= ", Int(s.plot.forest_idx), sp, h, hk, dk, dkk)
    rptl(s, "ISPC,LHTDRG,IABFLG= ", sp, s.control.ht_drag_sp[sp], Int(s.calib.ht_dbh_iabflg[sp]))
end

# bm/regent.f
"SMHTGF and the two lines after its call; the calibration has only SMHTGF's own."
function bm_smhtgf_trace!(s, sp, h, call::Bool)
    si = s.plot.sp_site_index[sp]; g = bm_smhtgf(sp, si, h, 10f0)
    rptl(s, " LEAVING SMHTGF, ICYC,I,HHT,DTIME,SI= ", dbg_icyc(s), sp, g, 10f0, sp == 6 ? clamp(si, 5.5f0, 75f0) : si)
    call && (rptl(s, "SMHTGF-ICYC,ISPC,H,TEMT,POTHTG= "); rptl(s, dbg_icyc(s), sp, h, 10f0, g))
    return g
end
function bm_rg_tree!(s, i, k, sp, d, h, lestb::Bool, lskiph::Bool, pctred, vigor, con, xrhgro, xrdgro, scale, fint, zzran, htgr, h1, htgk, pccf, bark, htg)
    t = s.trees; c = s.calib; site = s.plot.sp_site_index[sp]; hw = sp in (13, 14, 16, 18)
    if !lskiph
        if sp == 15; lestb || dbg_findag(s, s.variant, i, sp, d, 0f0, h)
        else
            sp == 12 || bm_smhtgf_trace!(s, sp, h, true)
            rpt(s, _RW_9983, Float32(t.crown_pct[i]) / 100f0, vigor, htgr, con)
        end
        rpt(s, _RW_9984, htgr, zzran, xrhgro, scale)
        xwt = d <= BM_RG_XMIN[sp] || lestb ? 0f0 : (d - BM_RG_XMIN[sp]) / (BM_RG_XMAX[sp] - BM_RG_XMIN[sp])
        rpt(s, _RW_9985, xwt, h1, htgk, i, k)
    end
    hk = h + htg
    (d >= (sp == 6 ? 99f0 : 3f0) || hk <= 4.5f0) && return
    lh = s.control.ht_drag_sp[sp]; ib = Int(c.ht_dbh_iabflg[sp]); icr = Float32(s.trees.crown_pct[i])
    if sp == 6
        dk = max((hk - 4.5f0) * 10f0 / (site - 4.5f0), 0.1f0); dkk = h < 4.5f0 ? d : max((h - 4.5f0) * 10f0 / (site - 4.5f0), 0.1f0)
    elseif sp == 11
        tp = clamp(pccf, 25f0, 300f0); f(l) = 0.000231f0*l*icr - 0.00005f0*l*tp + 0.001711f0*icr + 0.17023f0*l + 0.3f0
        dkk = f(h - 4.5f0); dk = f(hk - 4.5f0)
        rptl(s, "SMDGF CALL PARMS- ,I,ISPC,H,CR,", "TPCCF,DKK= ", i, sp, h, icr, tp, dkk); rptl(s, "SMDGF CALL PARMS- ,I,ISPC,HK,CR,", "PCCF(IPCCF),DKK= ", i, sp, hk, icr, pccf, dk)
    elseif hw || sp in (7, 10, 17)
        dk, dkk = _bm_calibrated_dk_dkk(s, sp, d, h, hk)
        hw && rptl(s, "I,INDX,DBH,H,HK,DK,DKK,CRCODE,DDUM=      ", i, sp < 15 ? sp - 12 : 3, t.dbh[i], h, hk, dk, dkk, icr / 10f0, lestb || s.plot.managed == 1 ? 1f0 : 0f0)
    else
        ax = ib == 1 ? BM_BLK_HT1[sp] : c.ht_dbh_aa[sp]; bx = BM_BLK_HT2[sp]
        dk = bx / (flog(hk - 4.5f0) - ax) - 1f0; dkk = h <= 4.5f0 ? d : bx / (flog(h - 4.5f0) - ax) - 1f0
        rpt(s, _RG_9986, ax, bx, sp, hk, bark, xrdgro, dk, dkk)
    end
    if !(sp in (6, 11, 12, 15)) && (!lh || ib == 1)
        fi = Int(s.plot.forest_idx); dk = bm_htdbh(fi, sp, hk); dkk = h <= 4.5f0 ? d : bm_htdbh(fi, sp, h)
        rw_inv!(s, sp, h, hk, dk, dkk)
    end
    lestb && return
    h < 4.5f0 && (dkk = d)
    rptl(s, "BARK,XRDGRO= ", bark, xrdgro)
    hw && rw_hardwood!(s, k, d, dk, dkk, htg, bark, xrdgro, BM_RG_DGMAX[sp] * scale, lh, ib)
    return
end
"The three lines of the species with a linear height-diameter equation (bm/regent.f:577-592, so/regent.f)."
function rw_hardwood!(s, k, d, dk, dkk, htg, bark, xrdgro, dgmx, lh, ib)
    if dk < 0f0 || dkk < 0f0; dg = htg * 0.2f0 * bark * xrdgro; dk = d + dg
    else dg = (dk - dkk) * bark * xrdgro
    end
    rptl(s, "K,DK,DKK,DG,BARK,XRDGRO= ", k, dk, dkk, dg, bark, xrdgro)
    lh && ib == 0 && (dg = 0.1f0 * htg * xrdgro)
    dg < 0f0 && (dg = 0.1f0)
    rptl(s, "HARDWOOD EQU DG(K),DGMX,LHTDRG= "); rptl(s, min(dg, dgmx), dgmx, lh)
end

# ec/regent.f
ec_smhtgf_trace!(s, sp, g) = rptl(s, " LEAVING SMHTGF, ICYC,ISPC,HHT,DTIME,SI= ", dbg_icyc(s), sp, g, 10f0, s.plot.sp_site_index[sp])
ec_rg_end!(s, i, sp, h, hg, d, dg) = rpt(s, _RW_9987, i, sp, h, hg, h + hg, d, dg)          # inside the loop over the copies, before DGBND
function ec_rg_tree!(s, i, k, sp, d, h, lestb::Bool, lskiph::Bool, pot, vigor, htgr, con, xrhgro, xrdgro, scale, wk4, zzran, h1, htgk, bark, htg)
    t = s.trees; c = s.calib; lh = s.control.ht_drag_sp[sp]; ib = Int(c.ht_dbh_iabflg[sp]); sd = s.coef.species
    if !lskiph
        rptl(s, "ABIRTH(I)= ", t.birth_age[i]); ec_smhtgf_trace!(s, sp, pot)
        rpt(s, _RW_9983, Float32(t.crown_pct[i]) / 100f0, vigor, htgr, con); rpt(s, _RW_9984E, htgr, zzran, xrhgro, scale, wk4)
        xwt = d <= EC_RG_XMIN[sp] || lestb ? 0f0 : (d - EC_RG_XMIN[sp]) / (EC_RG_XMAX[sp] - EC_RG_XMIN[sp])
        rpt(s, _RW_9985, xwt, h1, htgk, i, k)
    end
    hk = h + htg
    (d >= 3f0 || hk <= 4.5f0) && return
    dk, dkk = _ec_form_dk_dkk(s, sp, d, h, hk)
    if sp in EC_HT_WCFORM; rptl(s, "I,ISPC,DBH,H,HK,DKK,DK= ", i, sp, t.dbh[i], h, hk, dkk, dk)
    elseif sp != 10; rpt(s, _RG_9986, ib == 1 ? sd[:ht1][sp] : c.ht_dbh_aa[sp], sd[:ht2][sp], sp, hk, bark, xrdgro, dk, dkk)
    end
    if !lh || ib == 1
        dk, dkk = _ec_regent_dk_dkk(s, ec_htdbh_ifor(s.plot), sp, d, h, hk)
        rptl(s, "INV EQN DUBBING I,IFOR,ISPC,H,HK,DK,", "DKK= ", i, Int(s.plot.forest_idx), sp, h, hk, dk, dkk); rptl(s, "ISPC,LHTDRG,IABFLG= ", sp, lh, ib)
    end
    lestb && return
    rptl(s, "BARK,XRDGRO= ", bark, xrdgro)
    if dk < 0f0 || dkk < 0f0; dg = htg * 0.2f0 * bark * xrdgro; dk = d + dg
    else dg = (dk - dkk) * bark * xrdgro
    end
    (20 <= sp <= 30 || sp == 32) && lh && ib == 0 && (dg = 0.1f0 * htg * xrdgro)
    dgmx = EC_RG_DGMAX[sp] * scale
    rptl(s, "K,DKK,DK,DG,DGMX= ", k, dkk, dk, min(max(dg, 0f0), dgmx), dgmx)
    return
end

"AX, BX, DK and DKK of the Wykoff equation: HT1 or, where the inventory gave one, AA; DKK = D up to 4.5 feet."
function wyk_dk_dkk(s, sp, d, h, hk)
    h1, h2 = inventory_wykoff_ht12(s); ax = Int(s.calib.ht_dbh_iabflg[sp]) == 1 ? h1[sp] : s.calib.ht_dbh_aa[sp]; bx = h2[sp]
    return ax, bx, bx / (flog(hk - 4.5f0) - ax) - 1f0, h <= 4.5f0 ? d : bx / (flog(h - 4.5f0) - ax) - 1f0
end

# ca/regent.f and oc/regent.f with ca/smhtgf.f
"SMHTGF's own lines (firs 9900, redwood) and the line after its call; SMHTGF divides CR by 10 for the firs, and the caller's CR with it."
function ca_smhtgf_trace!(s, sp, d, h, cr, ba, bal, si, relht, htgr, cal::Bool)
    grp = CA_SMH_MAPSP[sp]
    if grp == 2
        dom = 5f0 * (2.2227f0 + 0.4314f0 * si) / (29.0f0 - 0.05f0 * si); cr = cr / 10f0
        smh = 1.016605f0 * (1f0 - fexp(-4.26558f0 * cr)) * fexp(2.54119f0 * (fpow(relht, 0.250537f0) - 1f0))
        rpt(s, "(' DEBUG-SMHTGF--9900--',3F10.4, 2F6.1,F7.4)", dom, smh, dom * smh, si, cr, relht)
    elseif grp == 5 && 2.242202f0 * si - h > 1f0
        a1 = 1f0 / -0.010742f0 * flog(1f0 - fpow(h / 2.242202f0 / si, 1f0 / 0.919076f0)); a2 = a1 + 5f0
        h1 = 2.242202f0 * si * fpow(1f0 - fexp(-0.010742f0 * a1), 0.919076f0); h2 = 2.242202f0 * si * fpow(1f0 - fexp(-0.010742f0 * a2), 0.919076f0)
        rptl(s, "RW DEBUG", " H=", h, " AGE1=", a1, " AGE2=", a2, " H1=", h1, " H2=", h2, " SI=", si, " HTGR=", h2 - h1)
    end
    n = cal ? "EDH =" : "HTGRR ="
    s.variant isa OregonCoast ? rptl(s, "AFTER CALL SMHTGF D,CR,BA,BAL,SI,", n, d, cr, ba, bal, si, htgr) :
                                rptl(s, "AFTER CALL SMHTGF D,H,CR,BA,BAL,SI,", n, d, h, cr, ba, bal, si, htgr)
end
"FNT, REGYR, YR, SCALE, SCALE2 (ca/regent.f:134)."
ca_rg_scale!(s, fnt, yr) = rptl(s, "FNT,REGYR,YR,SCALE,SCALE2= ", fnt, 5f0, yr, fnt / 5f0, yr / fnt)
"The lines of a record or copy after SMHTGF; `lthg`, `dglt` HTG(K) and DG(K) before, `htg` HTG(K) after. A valid ORGANON tree (`org`) has XWT = XDWT = 1."
function ca_rg_tree!(s, i, k, sp, d, h, lestb::Bool, lskiph::Bool, htgrr, con, zzran, xrhgro, xrdgro, scale, scale2, xwt, lthg, dglt, bark, htg, org::Bool = false)
    rw = sp == 23 || sp == 50; oc = s.variant isa OregonCoast
    if !lskiph
        org && (xwt = 1f0); lestb && !org && (xwt = 0f0)
        rpt(s, _HTGRR, htgrr * con, htgrr, con); rpt(s, _RW_9984, htgrr * con, zzran, xrhgro, scale)
        h1 = (htgrr * con + zzran * 0.1f0) * xrhgro * scale
        rpt(s, _RW_9985, xwt, h1, lthg, i, k)
        if rw
            lestb || (h1 = (h1 + lthg) / 2f0)
            rptl(s, "IN REGENT - RW/GS DEBUG: ", " LESTB=", lestb, " D=", d, " XWT=", xwt, " HTGR=", h1, " LTHG=", lthg, " HTG FINAL=", h1 * (1f0 - xwt) + xwt * lthg)
        end
    end
    hk = h + htg
    (d >= CA_RG_DGMIN[sp] || hk <= 4.5f0) && return
    lh = s.control.ht_drag_sp[sp]; ib = Int(s.calib.ht_dbh_iabflg[sp])
    ax, bx, dk, dkk = wyk_dk_dkk(s, sp, d, h, hk)
    rpt(s, _RG_9986, ax, bx, sp, hk, bark, xrdgro, dk, dkk)
    if !lh || ib == 1
        dk = oc ? oc_hd_diam(sp, hk) : ca_htdbh_dbh(sp, hk); dkk = h <= 4.5f0 ? d : oc ? oc_hd_diam(sp, h) : ca_htdbh_dbh(sp, h)
        rw_inv!(s, sp, h, hk, dk, dkk)
    end
    lestb && return
    xmn = CA_RG_XMIN[sp]
    xd = rw ? (d <= xmn ? 0f0 : (d - xmn) / (CA_RG_DGMIN[sp] - xmn)) : d <= 1.5f0 ? 0f0 : d >= 3f0 ? 1f0 : (d - 1.5f0) / 1.5f0
    org && (xd = 1f0)
    dgsm = max((dk - dkk) * bark * xrdgro, 0f0)
    dgsm = max(sqrt(fpow(d * bark, 2f0) + dgsm * (2f0 * bark * d + dgsm) * scale2) - bark * d, 0f0)
    rptl(s, "IN REGENT", " ISPC=", sp, " D=", d, " XDWT=", xd, " DKK=", dkk, " DK=", dk, " BARK=", bark, " DGSM=", dgsm, " DGLT=", dglt, " DGSM FINAL=", dgsm * (1f0 - xd) + dglt * xd)
    return
end

# In OC the growth of a record is one pass (organon_apply_growth!), REGENT's part of it is kept and printed afterwards in REGENT's order.
oc_rg_start!(s) = (_mrep(s).e[:oc_rg] = Dict{Int,NTuple{10,Any}}(); nothing)
oc_rg_keep!(s, i, d, h, htg0, dg0, htg, dg, dbh, org, small) = (_mrep(s).e[:oc_rg][i] = (d, h, htg0, dg0, htg, dg, dbh, org, small, Int(s.trees.crown_pct[i])); nothing)
function oc_rg_flush!(s, iorg, fint, zz = nothing)
    r = _mrep(s).e[:oc_rg]; t = s.trees; yr = current_cycle_year(s); cr0 = s.calib.oc_cr0
    rg_head(s, s.variant, 0f0, 0f0)
    t.n == 0 && return rpt(s, _RG_9995, dbg_icyc(s))
    ca_rg_scale!(s, fint, 5f0)
    for i in _ind1_order(s)
        haskey(r, i) || continue
        d, h, htg0, dg0, htg, dg, dbh, org, small = r[i]
        small || continue
        sp = Int(t.species[i]); cr = Float32(isempty(cr0) ? t.crown_pct[i] : cr0[i]) / 10f0; ba = s.plot.basal_area; bal = ((100f0 - t.crown_ratio[i]) / 100f0) * ba; avh = s.plot.avg_height
        relht = avh <= 0f0 ? 1f0 : min(h / avh, 1.05f0); si = s.plot.sp_site_index[sp]; g = oc_smhtgf(sp, d, h, cr, ba, bal, si, relht)
        ca_smhtgf_trace!(s, sp, d, h, cr, ba, bal, si, relht, g, false)
        xwt = d <= CA_RG_XMIN[sp] ? 0f0 : (d - CA_RG_XMIN[sp]) / (CA_RG_XMAX[sp] - CA_RG_XMIN[sp])
        for (l, k) in enumerate((i, t.n + 2i - 1, t.n + 2i))                       # the copies too, if they are there; 9987 is the record's alone
            haskey(r, k) || continue
            ca_rg_tree!(s, i, k, sp, d, h, false, false, g, fexp(s.calib.htg_cor_small[sp]), zz === nothing ? 0f0 : zz[l, i], active_multiplier(s.control, :regh, sp, yr), active_multiplier(s.control, :regd, sp, yr),
                        fint / 5f0, 5f0 / fint, xwt, r[k][3], r[k][4], oc_bratio(sp, d), r[k][5], org)
        end
        rpt(s, _RW_9987, i, sp, h, htg, h + htg, dbh, dg)
    end
    rpt(s, _RG_9995, dbg_icyc(s)); oc_rg_list!(s, iorg)
end
"The list at REGENT's end, over all records (oc/regent.f:583-588)."
function oc_rg_list!(s, iorg, lstart::Bool = false)
    r = _mrep(s).e[:oc_rg]; t = s.trees
    for i in 1:t.n
        d, dg, h, hg = t.dbh[i], t.diam_growth[i], t.height[i], t.ht_growth[i]
        haskey(r, i) && ((_, h, _, _, hg, dg, d) = r[i])
        lstart && (dg = something(_cycle1_do220_dg(s, i), dg))
        rptl(s, " LEAVING REGENT I,ISP,DBH,DG,HT,HTG,IORG= ", i, Int(t.species[i]), d, dg, h, hg, i <= length(iorg) ? Int(iorg[i]) : 0)
    end
end

# wc/regent.f (WC, PN) and op/regent.f with vwc/smhgdg.f
"The ZZRAN the next slot will draw; the stream is left where it was."
function _rg_peek_zz(s)
    s.control.dg_sd >= 1f0 || return 0f0
    r = deepcopy(s.rng)
    while true; z = bachlo(r, 0f0, 1f0); -2f0 <= z <= 0.5f0 && return z; end
end
"The SMHGDG calls of one slot and the line after each; returns their sums (HTGR, DGR). `scale3` < 0: not the calibration."
function wc_rg_smhgdg!(s, i, k, sp, h, d, cr, ptbal, ptba, avh, avht, fint, pct, scale3)
    v = s.variant; si = s.plot.sp_site_index[sp]; op = v isa Olympic && scale3 < 0f0; hg = dg = 0f0
    for l in 1:(op ? 1 : 2)
        smhgdg_trace!(s, i, sp, h + hg, d + dg, 1, avh, fint; cr = cr, ptbal = ptbal, ptba = ptba, pct = pct)
        a, b = _rg_smhgdg(v, sp, h + hg, d + dg, cr, ptbal, ptba, si, avht); l == 1 ? ((hg, dg) = (a, b)) : (hg += a; dg += b)
        if op; rptl(s, " AFTER SMHGDG K,ISPC,D,H,HTGR,DGR,", "HK,DK = ", k, sp, d, h, hg, dg, h + hg, d + dg)
        elseif l == 1
            rptl(s, "1ST-K = ", k, ",    ISPC = ", sp, ",    HK = ", h + hg, ",    DK = ", d + dg, ",    HTGR = ", hg, ",    DGR = ", dg, ",    FINT = ", fint)
        elseif scale3 < 0f0
            rptl(s, " 2ND-K = ", k, ",    ISPC = ", sp, ",    HK = ", h + hg, ",    DK = ", d + dg, ",    HTGR = ", hg, ",    DGR = ", dg)
        else
            rptl(s, "2ND-K = ", k, ",    ISPC = ", sp, ",    HK = ", h + hg, ",    DK = ", d + dg, ",    HTGR = ", hg, ",    DGR = ", dg, ",    SCALE3 = ", scale3)
        end
    end
    return hg, dg
end
"All lines of one slot; `lh` and `dg0` are HTG(K) and DG(K) before it, `avht` the mean top height SMHGDG works with, `htk` HT(K)."
function wc_rg_tree!(s, i, k, sp, d, h, lestb::Bool, lskiph::Bool, ptbal, ptba, avh, avht, fint, fnt, con, wk4, xrhgro, xrdgro, lh, dg0, zz, htk; org::Bool = false, pct = s.trees.crown_ratio[i])
    v = s.variant; op = v isa Olympic; yr = _rg_regyr(v); scale = fnt / yr; scale2 = yr / fnt; sd = s.coef.species; rw = sp == 17
    xmn = WC_RG_XMIN[sp]; dgr = htg = 0f0
    if !lskiph
        hg, dgr = wc_rg_smhgdg!(s, i, k, sp, h, d, Float32(s.trees.crown_pct[i]) * 0.01f0, ptbal, ptba, avh, avht, fint, pct, -1f0)
        op ? rptl(s, " ZZRAN,XRHGRO,SCALE,FNT,CON,WK4(I)= ", zz, xrhgro, scale, fnt, con, wk4) :
             rptl(s, " ZZRAN = ", zz, ",    XRHGRO = ", xrhgro, ",    SCALE = ", scale, ",    FNT = ", fnt, ",    CON = ", con, ",    WK4(I)= ", wk4)
        htgr = max((hg + zz * 0.1f0) * xrhgro * scale * con * wk4, 0.1f0)
        xwt = d <= xmn || lestb ? 0f0 : (d - xmn) / (WC_RG_XMAX[sp] - xmn); org && (xwt = 1f0)
        htg = lh
        if rw
            lestb || (htgr = (htgr + lh) / 2f0)
            htg = htgr * (1f0 - xwt) + xwt * lh
            rptl(s, "IN REGENT - RW DEBUG: ", " LESTB=", lestb, " D=", d, " XWT=", xwt, " HTGR=", htgr, " LTHG=", lh, " HTG FINAL=", htg)
        end
        htg = max(htgr * (1f0 - xwt) + xwt * htg, 0.1f0)
        rptl(s, " XWT = ", xwt, ",    HTGR = ", htgr, ",    HTG(K) = ", htg, ",    I = ", i, ",    K = ", k)
        cap = s.control.sp_size_cap[sp, 4]; h + htg > cap && (htg = max(cap - h, 0.1f0))
    end
    (d >= WC_RG_DGMIN[sp] || org) && return
    hk = h + htg; dbh = d; dg = 0f0
    rptl(s, " K = ", k, ",    HK = ", hk, ",    H = ", h, ",    HTG(K)= ", htg)
    if hk < 4.5f0; dbh = d + 0.001f0 * hk
    else
        dk = dkk = 0f0
        if rw
            lhd = s.control.ht_drag_sp[sp]; ib = Int(s.calib.ht_dbh_iabflg[sp])
            _, _, dk, dkk = wyk_dk_dkk(s, sp, d, h, hk)
            rptl(s, "WKY EQN DUBBING: ISPC = ", sp, ",    H = ", h, ",    HK = ", hk, ",    DK = ", dk, ",    DKK= ", dkk)
            rptl(s, "ISPC = ", sp, ",    LHTDRG = ", lhd, ",    IABFLG= ", ib)
            if !lhd || ib == 1
                fi = op ? clamp(Int(s.plot.forest_idx), 1, 6) : _rg_ifor(v, Int(s.plot.forest_idx))
                dk = _rg_htdbh_dbh(v, fi, sp, hk); dkk = h <= 4.5f0 ? d : _rg_htdbh_dbh(v, fi, sp, h)
                rptl(s, "INVCA EQN DUBBING: IFOR = ", Int(s.plot.forest_idx), ",    ISPC = ", sp, ",    H = ", h, ",    HK = ", hk, ",    DK = ", dk, ",    DKK = ", dkk)
                rptl(s, "ISPC = ", sp, ",    LHTDRG = ", lhd, ",    IABFLG= ", ib)
            end
        else; dg = dgr * scale * wk4
        end
        if lestb
            dbh = rw ? max(dk, WC_RG_DIAM[sp]) + 0.001f0 * hk : max(dg, WC_RG_DIAM[sp]); rw && (dg = dbh)
        else
            bark = _rg_bratio(v, sd, sp, d); rptl(s, " BARK = ", bark, ",    XRDGRO = ", xrdgro)
            neg = d < 0f0 || (rw ? dg0 : dg) < 0f0
            if neg; dg = htg * 0.2f0 * bark * xrdgro; dbh = d + dg
            elseif rw
                xd = d <= xmn ? 0f0 : (d - xmn) / (7f0 - xmn); sm = max((dk - dkk) * bark * xrdgro, 0f0)
                sm = sqrt(fpow(d * bark, 2f0) + sm * (2f0 * bark * d + sm) * scale2) - bark * d
                rptl(s, "IN REGENT - RW/GS DEBUG", " D=", d, " XDWT=", xd, " DKK=", dkk, " DK=", dk, " BARK=", bark, " DGSM=", sm, " LTDG=", dg0)
                dg = sm * (1f0 - xd) + dg0 * xd; rptl(s, "IN REGENT - RW/GS DEBUG", " DGSM FINAL=", dg)
            else; dg = dg * bark * xrdgro
            end
            if neg || !rw
                rptl(s, " K = ", k, ",    DBH(K) = ", dbh, ",    DG(K) = ", dg)
                dg < 0f0 && (dg = 0.1f0); dg = min(dg, WC_RG_DGMAX[sp] * scale)
                dg = sqrt(fpow(d * bark, 2f0) + dg * (2f0 * bark * d + dg) * scale2) - bark * d
            end
        end
        dbh + dg < WC_RG_DIAM[sp] && (dg = WC_RG_DIAM[sp] - dbh)
    end
    rptl(s, " SCALE2 = ", scale2, ",    SCALE = ", scale, ",    YR = ", yr, ",    FNT = ", fnt, ",    FINT = ", fint)
    rpt(s, "(' IN REGENT, K=',I4,',  ISPC=',I3,'  CUR HT=',F7.2,',  HT INC=',F7.4,',  NEW HT=',F7.2,',  CUR DBH=',F10.5,',  DBH INC=',F7.4)", k, sp, htk, htg, htk + htg, dbh, dg)
    return
end
"The lines of a calibration record: EDH, and FORMAT 9991, which prints ATCCF (0 before the first cycle) as RELDEN and ends with SCALE3 and FINTH."
wc_rg_edh!(s, edh) = rpt(s, "(' IN REGENT-EDH = ',2F10.4)", edh)
wc_rg_cal!(s, i, sp, h, dbh, edh, term, scale3, finth) =
    rpt(s, "('NPLT=',A26,',  I=',I5,',  ISPC=',I3,',  H=',F6.1,',  DBH=',F5.1,',  ICR',I5,',  PCT=',F6.1,',  RELDEN=',F6.1 / 13X,'RHCON=',F10.3,',  EDH=',F10.3,', TERM=',F10.3,' SCALE3= ',F6.1,' FINTH= ',F6.1)",
        _nplt(s), i, sp, h, dbh, Int(s.trees.crown_pct[i]), _rg_past(s)[2][i], 0f0, _rhcon(s, sp), edh, term, scale3, finth)
"op/regent.f: the lines of REGENT's pass over the records, printed before it."
function op_rg_growth!(s, stash, fint, cw, org_ran::Bool, zz)
    t = s.trees; p = s.plot; c = s.calib; dens = s.density; yr = current_cycle_year(s)
    avht = (5f0 / fint) * p.avg_height + ((fint - 5f0) / fint) * p.at_avg_ht
    for i in species_major_order(s)
        sp = Int(t.species[i]); d = t.dbh[i]
        d >= WC_RG_XMAX[sp] && continue
        for l in 0:(stash === nothing ? 0 : 2)                # the record and the slots of its copies, whose HT(K) is an earlier tree's
            k = l == 0 ? i : t.n + 2i - 2 + l; hc = l > 0 && stash.htg_copy[i]
            wc_rg_tree!(s, i, k, sp, d, t.height[i], false, false, dens.point_bal[i], dens.point_ba[Int(t.plot_id[i])], p.avg_height, avht, fint, fint, _rhcon(s, sp) * fexp(c.htg_cor_small[sp]),
                        cw === nothing ? 1f0 : cw[i], active_multiplier(s.control, :regh, sp, yr), active_multiplier(s.control, :regd, sp, yr),
                        hc ? (l == 1 ? stash.htgU[i] : stash.htgL[i]) : t.ht_growth[i], l == 0 ? t.diam_growth[i] : l == 1 ? stash.dgU[i] : stash.dgL[i], zz === nothing ? 0f0 : zz[l+1, i],
                        l == 0 ? t.height[i] : t.stale_ht[k]; org = org_ran && c.op_iorg[i] == 1)
        end
    end
end

# so/regent.f
const _SO_HTT1 = Dict(1 => (4.8898f0, 4.8898f0, 4.8898f0, 4.8898f0, 4.8898f0, 4.8898f0, 4.7886f0), 2 => ntuple(_ -> 5.0176f0, 7),          # so/blkdat.f HTT1(ISPC,1..7)
    3 => (5.0796f0, 5.0796f0, 5.0796f0, 5.1560f0, 5.1560f0, 5.1560f0, 5.0594f0), 4 => (4.7835f0, 4.7835f0, 4.7835f0, 4.9516f0, 4.9516f0, 4.9516f0, 4.9516f0),
    5 => ntuple(_ -> 4.8901f0, 7), 6 => (4.5214f0, 4.5214f0, 4.5214f0, 4.7459f0, 4.7459f0, 4.7459f0, 4.7459f0), 7 => (4.6409f0, 4.6409f0, 4.6900f0, 4.6900f0, 4.6900f0, 4.6900f0, 4.6312f0),
    8 => ntuple(_ -> 5.2149f0, 7), 10 => (4.6267f0, 4.6267f0, 4.7790f0, 4.7790f0, 4.7790f0, 4.7790f0, 4.5112f0), 13 => (5.1088f0, 5.1088f0, 5.1088f0, 5.0964f0, 5.0964f0, 5.0964f0, 5.0146f0))
"The lines of one slot; `pot` SMHTGF's result, `htgr0` HTGR before ZZRAN, `lthg`, `dglt` HTG(K) and DG(K) before, `htg` HTG(K) after, `avh` AVH as SMHTGF finds it."
function so_rg_tree!(s, i, k, sp, d, h, lestb::Bool, lskiph::Bool, pot, htgr0, con, xrhgro, xrdgro, fnt, zz, lthg, dglt, htg, pccf, avh)
    t = s.trees; c = s.calib; sd = s.coef.species; sj = s.plot.sp_site_index[sp]; icr = Int(t.crown_pct[i]); jcr = trunc(Int, Float32(icr) / 10f0)
    scale = fnt / (sp == 9 || sp == 27 ? 5f0 : 10f0); scale2 = 10f0 / fnt; dgmx = sp == 16 ? fnt * 0.2f0 : SO_RG_DGMAX[sp] * scale
    if !lskiph
        if sp == 24
            lestb || (rptl(s, "IN REGENT, CALLING FINDAG I= ", i); dbg_findag(s, s.variant, i, sp, d, 0f0, h))
        else
            smhtgf_trace!(s, s.variant, sp, pot, 10f0; h = h, cr1 = Float32(icr), avh = avh)
            rptl(s, "SMHTGF-ICYC,ISPC,H,CR,TEMT,POTHTG= "); rptl(s, dbg_icyc(s), sp, h, Float32(icr), 10f0, pot)
            v = _rg_vigor(icr); rpt(s, _RW_9983, Float32(icr) / 100f0, sp == 11 ? 1f0 - (1f0 - v) / 3f0 : v, htgr0, con)
        end
        rpt(s, _RW_9984, htgr0, zz, xrhgro, scale)
        xwt = d <= SO_RG_XMIN[sp] || lestb ? 0f0 : (d - SO_RG_XMIN[sp]) / (SO_RG_XMAX[sp] - SO_RG_XMIN[sp])
        rpt(s, _RW_9985, xwt, (htgr0 + zz * 0.1f0) * xrhgro * scale, lthg, i, k)
    end
    hk = h + htg
    (d >= (sp == 11 ? 99f0 : 3f0) || hk <= 4.5f0) && return
    lh = s.control.ht_drag_sp[sp]; ib = Int(c.ht_dbh_iabflg[sp]); crk = Float32(s.trees.crown_pct[i]); hw = sp in SO_RG_HARDWOOD; bark = so_bratio(sd, sp, d)
    if sp == 10
        dk = (hk - 8.31485f0 + 0.59200f0 * 7f0) / 3.03659f0; dkk = (h - 8.31485f0 + 0.59200f0 * 7f0) / 3.03659f0
    elseif sp == 11
        dk = max((hk - 4.5f0) * 10f0 / (sj - 4.5f0), 0.1f0); dkk = h < 4.5f0 ? d : max((h - 4.5f0) * 10f0 / (sj - 4.5f0), 0.1f0)
    elseif sp == 16
        tp = clamp(pccf, 25f0, 300f0); f(l) = 0.000231f0*l*crk - 0.00005f0*l*tp + 0.001711f0*crk + 0.17023f0*l + 0.3f0
        dkk = f(h - 4.5f0); dk = f(hk - 4.5f0)
        rptl(s, "I,ISPC,H,CR,TPCCF,DKK= ", i, sp, h, crk, tp, dkk); rptl(s, "SMDGF CALL PARMS- ,I,ISPC,HK,CR,         PCCF(IPCCF),DKK= ", i, sp, hk, crk, pccf, dk)
    elseif hw
        dkk = _so_wc_dia(sp, h); dkk < 0f0 && (dkk = d); dk = _so_wc_dia(sp, hk); dk < dkk && (dk = dkk + 0.01f0)
        rptl(s, "I,ISPC,DBH,H,HK,DK,DKK,CRCODE,DDUM=      ", i, sp, t.dbh[i], h, hk, dk, dkk, crk / 10f0, lestb || s.plot.managed == 1 ? 1f0 : 0f0)
    else
        if haskey(_SO_HTT2_SP, sp)
            jcr = clamp(jcr, 1, 7); bx = so_htt2(sp, jcr); ax = ib == 1 ? _SO_HTT1[sp == 32 ? 3 : sp == 12 ? 4 : sp][jcr] : c.ht_dbh_aa[sp]
            dk = bx / (flog(hk - 4.5f0) - ax) - 1f0; dkk = h <= 4.5f0 ? d : bx / (flog(h - 4.5f0) - ax) - 1f0
        else; ax, bx, dk, dkk = wyk_dk_dkk(s, sp, d, h, hk)
        end
        rpt(s, "('IN REGENT 9986 FORMAT AX,BX,ISPC,JCR,HK',' BARK,XRDGRO,DK,DKK= '/T12, F10.3,2X,F10.3,2X,I5,2X,I7,5F10.3)", ax, bx, sp, jcr, hk, bark, xrdgro, dk, dkk)
    end
    if !(sp == 11 || sp == 16 || sp == 24) && (!lh || ib == 1)
        fi = Int(s.plot.forest_idx); dk = so_htdbh_dbh(fi, sp, hk); dkk = h <= 4.5f0 ? d : so_htdbh_dbh(fi, sp, h); rw_inv!(s, sp, h, hk, dk, dkk)
    end
    lestb && return
    h < 4.5f0 && (dkk = d)
    rptl(s, "BARK,XRDGRO= ", bark, xrdgro)
    ib2(g) = sqrt(fpow(d * bark, 2f0) + g * (2f0 * bark * d + g) * scale2) - bark * d
    if sp == 9 || sp == 27
        xd = d <= 1.5f0 ? 0f0 : d >= 3f0 ? 1f0 : (d - 1.5f0) / 1.5f0
        g = max((dk - dkk) * bark * xrdgro, 0f0); dds = g * (2f0 * bark * d + g) * scale2; g = max(ib2(g), 0f0); dg = g * (1f0 - xd) + dglt * xd
        rptl(s, "XDWT,D,DDS,DG(K),DK,DKK,DGSM= "); rptl(s, xd, d, dds, dg, dk, dkk, g)
        d + dg < SO_RG_DIAM[sp] && (dg = SO_RG_DIAM[sp] - d)
        rptl(s, "K,D,DBH,DG,DK,DKK,DGSM,XDWT="); rptl(s, k, d, d, dg, dk, dkk, g, xd)
        return
    end
    if dk < 0f0 || dkk < 0f0; dg = htg * 0.2f0 * bark * xrdgro; dk = d + dg
    else dg = (dk - dkk) * bark * xrdgro
    end
    hw || return rptl(s, "K,DK,DKK,DG= ", k, dk, dkk, dg)
    rptl(s, "K,DK,DKK,DG,BARK,XRDGRO= ", k, dk, dkk, dg, bark, xrdgro)
    lh && ib == 0 && (dg = 0.1f0 * htg * xrdgro)
    dg < 0f0 && (dg = 0.1f0)
    rptl(s, "HARDWOOD EQU DG(K),DGMX,LHTDRG= "); rptl(s, min(dg, dgmx), dgmx, lh)
    return
end

# ws/regent.f, ws/smhtgf.f
const _WS_9981 = "('IN REGENT I,X,VIGOR,POTHTG,PCTRED,HTGRR= ',I5,5F10.4)"
const _WS_9989 = "('IN REGENT I,X,VIGOR,POTHTG,PCTRED,EDH= ',I5,5F10.4)"
"SMHTGF's line of RW and GS and the line after its call. AGE1, AGE2, H1 and H2 keep their last values when the tree is at its height limit."
function ws_smhtgf_trace!(s, sp, d, h, cr, ba, bal, g, cal::Bool)
    si = s.plot.sp_site_index[sp]
    if sp == 4 || sp == 23
        v = get(_mrep(s).e, :ws_rw, (0f0, 0f0, 0f0, 0f0))::NTuple{4,Float32}; r = 0f0
        if 2.242202f0 * si - h > 1f0
            a1 = (1f0 / -0.010742f0) * flog(1f0 - fpow(h / 2.242202f0 / si, 1f0 / 0.919076f0)); a2 = a1 + 5f0
            v = (a1, a2, 2.242202f0*si*fpow(1f0 - fexp(-0.010742f0*a1), 0.919076f0), 2.242202f0*si*fpow(1f0 - fexp(-0.010742f0*a2), 0.919076f0))
            r = v[4] - v[3]; _mrep(s).e[:ws_rw] = v
        end
        rptl(s, "RW DEBUG", " H=", h, " AGE1=", v[1], " AGE2=", v[2], " H1=", v[3], " H2=", v[4], " SI=", si, " HTGR=", r)
    end
    rptl(s, cal ? "AFTER CALL SMHTGF MSP,D,CR,BA,BAL," : "AFTER CALL SMHTGF MSP,D,CR,BA,BAL,SI,", cal ? "SI,EDH =" : "HTGRR =", WS_RG_SMTMAP[sp], d, cr, ba, bal, si, g)
end
"The lines of MC and GB (X, VIGOR, POTHTG) or of SMHTGF, before HTGR."
function ws_rg_pot!(s, i, sp, d, h, ba, bal, pctred, g, cal::Bool)
    x = Float32(s.trees.crown_pct[i]) / 100f0; si = s.plot.sp_site_index[sp]; v = _rg_vigor(s.trees.crown_pct[i])
    if sp == 41
        rpt(s, cal ? _WS_9989 : _WS_9981, i, x, v, ((1.47043f0 + 0.23317f0*si) / (31.56252f0 - 0.05586f0*si)) * 10f0, pctred, g)
    elseif sp == 21
        cal || rpt(s, _WS_9981, i, x, 1f0 - (1f0 - v) / 3f0, ((si/5f0) * (si*1.5f0 - h)/(si*1.5f0)) * 0.83f0, pctred, g)
    else
        ws_smhtgf_trace!(s, sp, d, h, Float32(s.trees.crown_pct[i]) / 10f0, ba, bal, g, cal)
    end
end
"The lines of one slot from label 2 on; `lthg`, `dglt` HTG(K) and DG(K) before, `htg` HTG(K) after, `htgrr` the increment before CON."
function ws_rg_tree!(s, i, k, sp, d, h, lestb::Bool, lskiph::Bool, htgrr, con, xrhgro, xrdgro, fnt, zz, wk4, lthg, dglt, htg)
    t = s.trees; c = s.calib; si = s.plot.sp_site_index[sp]; scale = fnt / (sp == 21 || sp == 41 ? 10f0 : 5f0); scale2 = 10f0 / fnt; rw = sp == 4 || sp == 23
    xmn = WS_RG_XMIN[sp]; bkpt = sp == 21 ? 99f0 : rw ? 7f0 : 3f0
    if !lskiph
        g = htgrr * con; xwt = d <= xmn || lestb ? 0f0 : (d - xmn) / (WS_RG_XMAX[sp] - xmn)
        rpt(s, _HTGRR, g, htgrr, con); rpt(s, _RW_9984E, g, zz, xrhgro, scale, wk4)
        g = sp == 21 ? (g + zz * 0.2f0) * xrhgro * scale * wk4 : (g + zz * 0.1f0) * xrhgro * scale
        rpt(s, _RW_9985, xwt, g, lthg, i, k)
        if rw
            lestb || (g = (g + lthg) / 2f0)
            rptl(s, "IN REGENT - RW/GS DEBUG: ", " LESTB=", lestb, " D=", d, " XWT=", xwt, " HTGR=", g, " LTHG=", lthg, " HTG FINAL=", g * (1f0 - xwt) + xwt * lthg)
        end
    end
    hk = h + htg
    (d >= bkpt || hk <= 4.5f0) && return
    lh = s.control.ht_drag_sp[sp]; ib = Int(c.ht_dbh_iabflg[sp]); msp = WS_RG_SMTMAP[sp]; bark = ws_bratio(s.coef.species, sp, d); own = sp in WS_RG_CASURR || sp == 41
    ax, bx = own ? (ib == 1 ? WS_BLK_HT1[sp] : c.ht_dbh_aa[sp], WS_BLK_HT2[sp]) : sp == 21 ? get(_mrep(s).e, :ws_ax, (0f0, 0f0))::NTuple{2,Float32} :
             msp == 1 ? (-0.6197f0, 0.2626f0) : msp == 2 ? (-0.6096f0, 0.2433f0) : (4.80420f0, -9.92422f0)
    _mrep(s).e[:ws_ax] = (ax, bx)
    if sp == 41
        dkk = 3.1020f0 + 0.0210f0 * h; dkk < 0f0 && (dkk = d)
        dk = 3.1020f0 + 0.0210f0 * hk; dk < dkk && (dk = dkk + 0.01f0)
        rptl(s, "I,ISPC,DBH,H,HK,DK,DKK,= ", i, sp, t.dbh[i], h, hk, dk, dkk)
    elseif sp == 21
        dk = max((hk - 4.5f0) * 10f0 / (si - 4.5f0), 0.1f0); dkk = h < 4.5f0 ? d : max((h - 4.5f0) * 10f0 / (si - 4.5f0), 0.1f0)
        rptl(s, "I,ISPC,DBH,H,HK,DK,DKK= ", i, sp, t.dbh[i], h, hk, dk, dkk)
    elseif own || msp >= 3
        dk = bx / (flog(hk - 4.5f0) - ax) - 1f0; dkk = h <= 4.5f0 ? d : bx / (flog(h - 4.5f0) - ax) - 1f0
    else
        dk = ax + bx * hk; dkk = h <= 4.5f0 ? d : ax + bx * h
    end
    rpt(s, "('IN REGENT 9986 FORMAT AX,BX,ISPC,HK',' BARK,XRDGRO,DK,DKK= ',/,T12, F10.3,2X,F10.3,2X,I5,2X,5F10.3)", ax, bx, sp, hk, bark, xrdgro, dk, dkk)
    if own && (!lh || ib == 1)
        fi = Int(s.plot.forest_idx); dk = ws_htdbh_dbh(fi, sp, hk); dkk = h <= 4.5f0 ? d : ws_htdbh_dbh(fi, sp, h)
        rptl(s, "INV EQN DUBBING IFOR,ISPC,H,HK,", "DK,DKK= ", fi, sp, h, hk, dk, dkk); rptl(s, "ISPC,LHTDRG,IABFLG= ", sp, lh, ib)
    end
    lestb && return
    ib2(g) = sqrt(fpow(d * bark, 2f0) + g * (2f0 * bark * d + g) * scale2) - bark * d
    if sp == 21 || sp == 41
        sp == 41 && h < 4.5f0 && (dkk = d)
        dgmx = (sp == 21 ? 2f0 : 5f0) * scale; sp == 41 && rptl(s, "BARK,XRDGRO,DGMX= ", bark, xrdgro, dgmx)
        if dk < 0f0 || dkk < 0f0; dg = htg * 0.2f0 * bark * xrdgro; dk = d + dg
        else dg = (dk - dkk) * bark * xrdgro
        end
        if sp == 21
            rptl(s, "K,D,DK,DKK,DG= ", k, d, dk, dkk, dg); rptl(s, "K,DG= ", k, ib2(min(max(dg, 0f0), dgmx)))
        else
            rptl(s, "K,DK,DKK,DG,BARK,XRDGRO= ", k, dk, dkk, dg, bark, xrdgro)
            lh && ib == 0 && (dg = 0.1f0 * htg * xrdgro)
            dg < 0f0 && (dg = 0.1f0)
            rptl(s, "HARDWOOD EQU DG(K),DGMX,LHTDRG= "); rptl(s, min(dg, dgmx), dgmx, lh)
        end
    else
        xd = rw ? (d <= xmn ? 0f0 : (d - xmn) / (bkpt - xmn)) : d <= 1.5f0 ? 0f0 : d >= 3f0 ? 1f0 : (d - 1.5f0) / 1.5f0
        g = max(ib2(max((dk - dkk) * bark * xrdgro, 0f0)), 0f0)
        rptl(s, "IN REGENT", " ISPC=", sp, " D=", d, " XDWT=", xd, " DKK=", dkk, " DK=", dk, " BARK=", bark, " DGSM=", g, " DGLT=", dglt, " DGSM FINAL=", g * (1f0 - xd) + dglt * xd)
    end
    return
end

# ak/regent.f
const _AK_9985 = "(' IN REGENT 9985 FORMAT',' LESTB=',L3,'  ISPC=',I3,'  D=',F7.2,'  XWT=',F7.2,'  HTGR=',F7.4,'  LTHG=',F7.4,'  HTG=',F7.4,'  I=',I4, '  K=',I4)"
"The height potential: HTCALC for the age, then the line of a tree at its height limit or HTCALC for the growth."
function ak_rg_htcalc!(s, i, sp, h)
    si = s.plot.sp_site_index[sp]; hm = ak_htcalc_htmax(sp, si)
    dbg_htcalc(s, s.variant, 0, sp, 0f0, h)
    hm - h <= 1f0 && return rptl(s, "HTI>=HTMAX , HTMAX ", hm)
    dbg_htcalc(s, s.variant, 2, sp, ak_htcalc_age(sp, si, h), h)
    return
end
function ak_rg_htg!(s, i, sp, h, htgr0, zz, xrhgro, scale1, htgr)
    ak_rg_htcalc!(s, i, sp, h); rpt(s, _RW_9984, htgr0, zz, xrhgro, scale1); rptl(s, "IN REGENT AFTER 9984", " HTGR=", htgr)
end

# nc/regent.f, nc/htgr5.f
const _NC_8996 = "('IN REGENT, LESTB = ',L1,', LSKIPH = ',L1,', ITRN = ',I4,', ITRNIN = ',I4,', SCALE = ',F6.3,', SCALE2 = ',F6.3)"
const _NC_9000 = "('IN REGENT LOOP 2, I=',I4,', K=',I4,', ISPC=',I3,', CUR HT=',F7.2,', HT INC=',F7.4/T19,', CUR DBH=',F7.2,', 10-YR DBH INC=',F7.4)"
const _NC_9001 = "('NPLT=',A26,',  I=',I5,',  ISPC=',I3,',  H=',F6.1,',  DBH=',F5.1,',  ICR',I5,',  PCT=',F6.1,',  XHTGR=',F6.1 / 12X,'RHCON=',F10.3,',  EDH=',F10.3,', TERM=',F10.3)"
"HTGR5's line for redwood; AGE1, AGE2, H1 and H2 keep their last values when the tree is at its height limit."
function nc_rw_line!(s, sp, h)
    sp == 12 || return
    si = s.plot.sp_site_index[sp]; v = get(_mrep(s).e, :nc_rw, (0f0, 0f0, 0f0, 0f0))::NTuple{4,Float32}; r = 0f0
    if 2.242202f0 * si - h > 1f0
        a1 = (1f0 / -0.010742f0) * flog(1f0 - fpow(h / 2.242202f0 / si, 1f0 / 0.919076f0)); a2 = a1 + 5f0
        v = (a1, a2, 2.242202f0*si*fpow(1f0 - fexp(-0.010742f0*a1), 0.919076f0), 2.242202f0*si*fpow(1f0 - fexp(-0.010742f0*a2), 0.919076f0))
        r = v[4] - v[3]; _mrep(s).e[:nc_rw] = v
    end
    rptl(s, "RW DEBUG", " H=", h, " AGE1=", v[1], " AGE2=", v[2], " H1=", v[3], " H2=", v[4], " SI=", si, " HTGR=", r)
end
function nc_rg_htg!(s, i, sp, h, ba, relht, cr, con, xrhgro)
    si = s.plot.sp_site_index[sp]; xba = ba <= 0f0 ? 0.1f0 : ba; nc_rw_line!(s, sp, h)
    NC_HG_IMETH[sp] == 2 && (xba = max(xba, 5f0))                          # htgr5.f:39 raises its argument
    rptl(s, "AFTER HTGR5 I,ISPC,XSITE,XBA,HTGR,", "RELHT,CR,CON,XRHGRO=", i, sp, si, xba, nc_htgr5(sp, si, ba, relht, cr, h), relht, cr, h, con, xrhgro)
end

# kt/regent.f
const _KT_8999 = "('IN REGENT L1: SUBC=',I2,', KPER=',I2,', SP=',I2,', I=',I4,', H1=',F8.4,', H2=',F8.4,/T4,'RDJ=',F8.4,', BBAL=',F8.4,', BAL=',F8.4,', BAJ=',F8.4,', PCT=',F8.4)"
function kt_rg_head!(s, fint, lestb, itrnin)
    n5 = trunc(Int, fint) - (lestb ? 5 : 0)
    rptl(s, "ENTERING REGENT", "NPER=", n5 ÷ 5)
    rpt(s, "('IN REGENT, LESTB = ',L1,', LSKIPH = ',L1,', ITRN = ',I4,', ITRNIN = ',I4,', SCALE = ',F6.3)", lestb, lestb && n5 <= 0, s.trees.n, itrnin, 10f0 / fint)
end
kt_rg_cr!(s, sp, cr, baj, bal, rhc, h1, htpc1, pccf1, alba) =
    rptl(s, "CR=", cr, " BAJ=", baj, " BAL=", bal, " RHCONS=", rhc, " BH=", KT_RG_RHLH[sp], " H1=", h1, " HTHS2=", KT_RG_HTH2[sp] * KT_RG_HT2MOD[sp], " BBAL=",
         sp == 11 ? 0f0 : KT_RG_RHBAL[sp], " BBA=", KT_RG_RHBA[sp], " BAJ=", baj, " HTPC1=", htpc1, " PCCF1=", pccf1, " HTCRS=", KT_RG_HTCR[sp], " HTCRS2=", KT_RG_HTCR2[sp], " ALBA=", alba)
kt_rg_d1(sp, h, dadj) = h <= 4.5f0 ? KT_RG_DIAM[sp] + dadj : sp == 11 ? 0.0729f0*fpow(h - 4.5f0, 1.1988f0) + dadj : KT_RG_HCON[sp]*h + KT_RG_DCON[sp] + dadj
"The two lines of a tree that passes 3 inches; a copy's slot still holds an older HT(K) and ICR(K)."
function kt_rg_dubscr!(s, i, k, sp, dnew, h, htg, cr)
    ic = _rg_icr(s, i, k); ht = k == i ? h : s.trees.stale_ht[k]; tem = cr * 100f0 + 0.5f0
    if ic != 0
        crln = ht * Float32(ic) / 100f0; crmax = (crln + htg) / (ht + htg) * 100f0
        rptl(s, "K,HT,HTG,ICR,CRLN,CRMAX= ", k, ht, htg, ic, crln, crmax)
        tem > crmax && (tem = crmax)
    end
    rptl(s, "AFTER DUBSCR K,ISPC,DNEW,HK,BA,CR,IC     R= ", k, sp, dnew, h + htg, s.plot.basal_area, cr, trunc(Int, tem))
end

# em/regent.f (kinds 1 EM, 2 NI, 3 TT, 4 CR, 5 UT; TT and CI use the same order of the flags)
const _RG_8995 = "('R = ',F10.4,', AH = ',F10.4,', DELMAX = ',F10.4)"
const _RG_9988 = "('IN REGENT SI,RELSI,X,ISPC,J,POTHTG = ',F7.2,F10.3,F10.4,2I6,F10.3)"
rg_head(s, ::EasternMontana, ba::Float32, relden::Float32) = rpt(s, _RG_9980, dbg_icyc(s))
_rg_kinds(k::Int) = (k == 2, k == 3, k == 5, k == 4)
function em_rg_head!(s, fint, lestb, itrnin)
    rg_head(s, s.variant, 0f0, 0f0); n5 = trunc(Int, fint) - (lestb ? 5 : 0)
    rpt(s, "('IN REGENT, LESTB = ',L1,', LSKIPH = ',L1,', ITRN = ',I4,', ITRNIN = ',I4,', SCALE = ',F6.3,', NPER = ',I3)", lestb, lestb && n5 <= 0, s.trees.n, itrnin, 10f0 / fint, cld(n5, 5))
end
"8997 and 8999, the last two lines of a record in the loop over the sub-periods."
rg_upd!(s, i, d2, ban, rdn, l1) = (rpt(s, _RG_8997, i, d2, ban, rdn); rpt(s, _IE_8999, l1...))

# tt/regent.f
const _TT_9000 = "('IN REGENT LOOP 2, I=',I4,', K=',I4,', ISPC=',I3,', CUR HT=',F7.2,', HT INC=',F7.4/T20,'NEW HT=',F7.2,', CUR DBH=',F7.2,', 10-YR DBH INC=',F7.4)"
const _TT_8996 = "('IN REGENT, LESTB = ',L1,', LSKIPH = ',L1,', ITRN = ',I4,', ITRNIN = ',I4,', NPER = ',I3)"
const _TT_8999 = "('IN REGENT L1: SUBC=',I2,', KPER=',I2,', SP=',I2,', I=',I4,', H1=',F8.4,', H2=',F8.4,/T4,'RDJ=',F8.4,', BAL=',F8.4,', BAJ=',F8.4,', PCT=',F8.4)"
function tt_rg_head!(s, nf::Int, lestb::Bool, itrnin::Int)
    rpt(s, _RG_9980, dbg_icyc(s)); n5 = nf - (lestb ? 5 : 0)
    rpt(s, _TT_8996, lestb, lestb && n5 <= 0, s.trees.n, itrnin, cld(n5, 5))
end
tt_rg_pctred!(s, ah, r, x, pctred) = (rpt(s, _RW_9982, ah, r, x, pctred); rpt(s, _RG_8995, r, ah, min((ah / 36f0) * (0.01232f0 * r - 1.75f0), 0f0)))
"The heading of a species in the loop over the sub-periods (`last` false) and in the loop over the records."
function tt_rg_kinds!(s, sp::Int, last::Bool, ntyr::Int, kp::Int, fint, lskiph::Bool)
    f = (sp == 10, _tt_rg_default(sp), _tt_rg_utvar(sp)); _mrep(s).e[:tt_f] = f
    sc = f[1] ? Float32(ntyr) / 5f0 : f[3] ? Float32(ntyr) / 10f0 : last ? 10f0 / fint : Float32(kp) / 5f0
    sc2 = lskiph ? 1f0 : 10f0 / Float32(ntyr)
    last || return rptl(s, "CIVAR,TTVAR,UTVAR,LSKIPH,SCALE,", "SCALE2= ", f..., lskiph, sc, sc2)
    rptl(s, "ENTERING 25 LOOP, CIVAR,TTVAR,UTVAR,", "XMX,XMN,DGMX,LSKIPH,SCALE,SCALE2= ", f..., TT_RG_XMAX[sp], TT_RG_XMIN[sp], f[2] ? fint * TT_RG_DGMAX_RAW[sp] : TT_RG_DGMAX_RAW[sp], lskiph, sc, sc2)
end
tt_rg_after16!(s) = rptl(s, "AFTER 16 CIVAR,TTVAR,UTVAR= ", _mrep(s).e[:tt_f]...)
tt_rg_species!(s, sp) = ((si, rel) = _site_rel(s, sp); rpt(s, "('IN REGENT SI,RELSI,X,ISPC = ',F7.2,F10.3,F10.4,I6,F10.3)", si, rel, rel * 100f0, sp))
"tt/smhtgf.f: g is the increment it returns, before the aspen site factor of REGENT."
function tt_smhtgf_trace!(s, i, sp, g, d, h)
    sp == 6 && (rptl(s, " IN HTGF, CALLING FINDAG I= ", i); dbg_findag(s, s.variant, i, sp, d, 0f0, h))
    rptl(s, " SMHTGF-I,ISPC,HTGRTH,D,ZRAND=", i, sp, g, d, s.trees.zrand[i])
end
"The lines of a woodland or hardwood record (UTVAR) up to its increment HTGRL."
function tt_rg_ut!(s, i, sp, d, h, cr, rsimod, con, pctred, htgrl, lestb::Bool)
    sj = s.plot.sp_site_index[sp]; e = _mrep(s).e
    if sp == 14
        rptl(s, "IN HTGF, CALLING FINDAG I= ", i); dbg_findag(s, s.variant, i, sp, d, 0f0, h)
        age = lestb ? s.trees.birth_age[i] : fpow(h * 2.54f0 * 12f0 / 26.9825f0, 1f0 / 1.1752f0)
        rptl(s, "I,SITAGE,AG2,HITE1,HITE2,HTGRL,", "RSIMOD,CON= ", i, age, age + 10f0, 26.9825f0 * fpow(age, 1.1752f0), 26.9825f0 * fpow(age + 10f0, 1.1752f0), htgrl, rsimod, con)
    else
        e[:tt_pot] = ((sj / 5f0) * (sj * 1.5f0 - h) / (sj * 1.5f0)) * 0.83f0
        rptl(s, "I,SJ,H,POTHTG= ", i, sj, h, e[:tt_pot])
    end
    x = cr / 100f0; vigor = min((150f0 * fpow(x, 3f0) * fexp(-6f0 * x)) + 0.3f0, 1f0)
    sp in (4, 11, 12) && (vigor = 1f0 - ((1f0 - vigor) / 3f0))
    rptl(s, "UT SECTION, I,POTHTG,PCTRED,", "VIGOR,CON,X,HTGRL= ", i, get(e, :tt_pot, 0f0), pctred, vigor, con, x, htgrl)
end
tt_rg_h2!(s, i, h1, g, h2, kp, xrh, con, wk4) = rptl(s, "I,H1,HTGRL,H2,KPER,REGYR,", "XRHGRO,WK4,CON= ", i, h1, g, h2, kp, 5f0, xrh, con, wk4)
tt_rg_8999!(s, i, sp, j, kp, h1, h2, rdj, baj, pct) = rpt(s, _TT_8999, j, kp, sp, i, h1, h2, rdj, baj * (100f0 - pct) * 0.0001f0, baj, pct)
function tt_rg_l1!(s, i, sp, j, kp, d, d2, h1, h2, ban, rdn, rdj, baj, pct)
    rptl(s, "I,D,D2,H2,SITEAR= ", i, d, d2, h2, s.plot.sp_site_index[sp])
    rpt(s, _RG_8997, i, d2, ban, rdn); tt_rg_8999!(s, i, sp, j, kp, h1, h2, rdj, baj, pct)
end
function tt_rg_dg!(s, i, sp, d, h, dk, pccf, scale2)
    cr = Float32(s.trees.crown_pct[i]); dkk = _tt_smdgf(sp, h, cr, pccf); bark = tt_bratio(sp, d); dg = (dk - dkk) * bark
    rptl(s, "SMDGF CALL PARMS = ", i, sp, h, cr, pccf, dkk)
    rptl(s, "K,D,DKK,DK,BARK,DDS,DG(K)= ", i, d, dkk, dk, bark, dg * (2f0 * bark * d + dg) * scale2, dg)
end
function tt_rg_con!(s, i, sp, d, h, htgr, htg, xwt, dk, pccf, scale2, dbh, dg)
    rptl(s, "WEIGHTING K,HTGR,HTG,XWT= ", i, htgr, 0f0, xwt)
    d < TT_RG_BREAK[sp] && h + htg >= 4.5f0 && tt_rg_dg!(s, i, sp, d, h, dk, pccf, scale2)
    rpt(s, _TT_9000, i, i, sp, h, htg, h + htg, dbh, dg)
end
"The random step of ponderosa pine (CIVAR) and of the woodland and hardwood species; `raw` is HTGR before its floor."
function tt_rg_ran!(s, k, civar::Bool, htgr0, zz, xrh, con, wk4, scale, htgr, raw, htg, xwt)
    if civar
        rptl(s, "CI SECTION K,ZZRAN,XRHGRO,SCALE,", "CON,HTGR= ", k, zz, xrh, scale, con, raw)
    else
        rpt(s, _RW_9984, htgr0, zz, xrh, wk4); rptl(s, "UT SECTION K,ZZRAN,XRHGRO,", "HTGR= ", k, zz, xrh, raw)
    end
    raw < 0.1f0 && rptl(s, "CR/UT RESETTING HTGR ", "TO 0.1 FOOT")
    rptl(s, "WEIGHTING K,HTGR,HTG,XWT= ", k, htgr, htg, xwt)
end
function tt_rg_cu!(s, i, k, sp, civar::Bool, d, h, hk, htg, bark, xrdgro, dgmx, lestb::Bool, icrk)
    c = s.calib; lh = s.control.ht_drag_sp[sp]; ib = Int(c.ht_dbh_iabflg[sp])
    dk, dkk = _tt_rg_cu_dk(sp, civar, d, h, hk, s.plot.sp_site_index[sp], lh, ib, c.ht_dbh_aa[sp])
    if civar
        rptl(s, "I,ISPC,H,HK,DK,DKK,XRDGRO= ", i, sp, h, hk, dk, dkk, xrdgro)
    elseif sp == 13 || sp == 16
        d0 = 3.1020f0 + 0.0210f0 * h; d0 < 0f0 && (d0 = d); d1 = 3.1020f0 + 0.0210f0 * hk; d1 < d0 && (d1 = d0 + 0.01f0)
        rptl(s, "I,ISPC,DBH,H,HK,DK,DKK,CRCODE,", "= ", i, sp, s.trees.dbh[i], h, hk, d1, d0, Float32(icrk) / 10f0)
        if !lh || ib == 1
            rptl(s, "INV EQN DUBBING ISPC,H,HK,DK,", "DKK= ", sp, h, hk, dk, dkk); rptl(s, "ISPC,LHTDRG,IABFLG= ", sp, lh, ib)
        end
        lestb && return
        bark = tt_bratio(sp, d); rptl(s, "BARK,XRDGRO= ", bark, xrdgro)
        rw_hardwood!(s, k, d, dk, h < 4.5f0 ? d : dkk, htg, bark, xrdgro, dgmx, lh, ib)
    else
        sp in (14, 15, 18) && rpt(s, _RG_9986, ib == 1 ? TT_HT1[sp] : c.ht_dbh_aa[sp], TT_HT2[sp], sp, hk, bark, xrdgro, dk, dkk)
        lestb && return
        dg = (dk - dkk) * bark * xrdgro
        (dk < 0f0 || dkk < 0f0) && (dg = htg * 0.2f0 * bark * xrdgro; dk = d + dg)
        rptl(s, "K,DK,DKK,DG= ", k, dk, dkk, dg)
    end
    return
end

# ci/regent.f
const _CI_8999 = replace(_TT_8999, "', BAL='" => "', ZBAL='")
_ci_rg_kinds(sp::Int) = (!(_ci_ttvar(sp) || _ci_ut_species(sp)), _ci_ttvar(sp), _ci_ut_species(sp))
function ci_rg_head!(s, nf::Int, lestb::Bool, itrnin::Int, tba, tccf, tah, ba, relden)
    n5 = nf - (lestb ? 5 : 0); rpt(s, _RG_9980, dbg_icyc(s))
    rptl(s, "TEMBA,TEMCCF,TEMAHT,BA,RELDEN= ", tba <= 0f0 ? ba : tba, tccf <= 0f0 ? relden : tccf, tah, ba, relden)
    rpt(s, _TT_8996, lestb, lestb && n5 <= 0, s.trees.n, itrnin, cld(n5, 5))
end
"The heading of a species in the loop over the sub-periods; CON of the last one stays for the lines of the second loop."
function ci_rg_species!(s, sp::Int, j::Int, ntyr::Int, kp::Int, lskiph::Bool)
    f = _ci_rg_kinds(sp); e = _mrep(s).e
    rptl(s, "CIVAR,TTVAR,UTVAR,LSKIPH,SCALE,", "SCALE2= ", f..., lskiph, f[2] ? Float32(kp) / 5f0 : f[3] ? Float32(ntyr) / 10f0 : Float32(ntyr) / 5f0, lskiph ? 1f0 : 10f0 / Float32(ntyr))
    (f[2] ? lskiph : j > 1) && return
    rh = _rhcon(s, sp); hc = s.calib.htg_cor_small[sp]; e[:ci_con] = rh * fexp(hc); si, rel = _site_rel(s, sp)
    rptl(s, "ISPC,RHCON,HCOR,CON,XMX,XMN= ", sp, rh, hc, e[:ci_con], CI_RG_XMAX[sp], CI_RG_XMIN[sp])
    rpt(s, "('IN REGENT ISPC,SI,RELSI,X = ',I6,F7.2,F10.3,F10.4)", sp, si, rel, rel * 100f0)
end
"The lines of a record up to its increment HTGRL."
function ci_rg_htg!(s, i, sp, d, h, cri, tpccf, con, pctred, htgrl, lestb::Bool)
    f = _ci_rg_kinds(sp); sj = s.plot.sp_site_index[sp]; pot = ((sj / 5f0) * (sj * 1.5f0 - h) / (sj * 1.5f0)) * 0.83f0
    f[1] && return rptl(s, "CI SECTION, I,HTGRL= ", i, htgrl)
    f[2] && return (rptl(s, " SMHTGF-I,ISPC,HTGRTH,D=", i, sp, htgrl, d); rptl(s, "AFTER SMHTGF,I,HTGRL,CRI,TPCCF= ", i, htgrl, cri, tpccf))
    rptl(s, "I,SJ,H,POTHTG= ", i, sj, h, pot)
    if sp == 13
        rptl(s, "IN HTGF, CALLING FINDAG I= ", i); dbg_findag(s, s.variant, i, sp, d, 0f0, h)
        age = lestb ? s.trees.birth_age[i] : fpow(h * 2.54f0 * 12f0 / 26.9825f0, 1f0 / 1.1752f0)
        a = 26.9825f0 * fpow(age, 1.1752f0); b = 26.9825f0 * fpow(age + 10f0, 1.1752f0); r = 0.5f0 * (1f0 + _site_rel(s, sp)[2])
        return rptl(s, "I,HITE1,HITE2,RSIMOD,CON,HTGR,HTGRL= ", i, a, b, r, con, (b - a) / (2.54f0 * 12f0) * r * con, htgrl)
    end
    x = cri / 100f0; vigor = min(150f0 * fpow(x, 3f0) * fexp(-6f0 * x) + 0.3f0, 1f0); sp == 14 && (vigor = 1f0 - (1f0 - vigor) / 3f0)
    rptl(s, "UT SECTION, I,POTHTG,PCTRED,", "VIGOR,CON,X,HTGRL= ", i, pot, pctred, vigor, con, x, htgrl)
end
function ci_rg_ran!(s, i, k, sp, h1, zz, scale, htgr, ntyr, wk4)
    xrh = active_multiplier(s.control, :regh, sp, current_cycle_year(s))
    _ci_ut_species(sp) || return rptl(s, "CI SECTION K,ZZRAN,XRHGRO,SCALE,", "CON,HTGR,HTGR1= ", k, zz, xrh, scale, get(_mrep(s).e, :ci_con, 0f0), htgr, h1)
    rpt(s, _RW_9984, h1, zz, xrh, wk4)
    sp == 13 && rptl(s, "I,HTGR,ZZRAN,NTYR,XRHGRO= ", i, htgr, zz, ntyr, xrh)
    rptl(s, "UT SECTION K,ZZRAN,XRHGRO,", "HTGR= ", k, zz, xrh, htgr)
end
function ci_rg_dbh!(s, i, k, sp, d, h, hk, htg, dk, dkk, rd, bark9, xrdgro, dgmx, scale2, lestb::Bool, icrk, rcr)
    c = s.calib; lh = s.control.ht_drag_sp[sp]; ib = Int(c.ht_dbh_iabflg[sp]); f = _ci_rg_kinds(sp); sd = s.coef.species
    if f[1]
        rptl(s, "I,ISPC,H,HK,DK,DKK,XRDGRO= ", i, sp, h, hk, dk, dkk, xrdgro)
    elseif f[2]
        hk >= 4.5f0 || return
        bark = ci_bratio(sd, sp, d); dg = (dk - dkk) * bark
        rptl(s, "I,ISPC,HT,CRI,RD,DKK = ", i, sp, h, Float32(s.trees.crown_pct[i]), rd, dkk)
        rptl(s, "K,D,DKK,DK,BARK,DDS,DG(K)= ", k, d, dkk, dk, bark, dg * (2f0 * bark * d + dg) * scale2, dg)
    else
        bark = ci_bratio(sd, sp, d)
        if sp == 15
            d0 = 3.1020f0 + 0.0210f0 * h; d0 < 0f0 && (d0 = d); d1 = 3.1020f0 + 0.0210f0 * hk; d1 < d0 && (d1 = d0 + 0.01f0)
            rptl(s, "I,ISPC,DBH,H,HK,DK,DKK,CRCODE,", "= ", i, sp, s.trees.dbh[i], h, hk, d1, d0, Float32(icrk) / 10f0)
            if !lh || ib == 1
                rptl(s, "INV EQN DUBBING ISPC,H,HK,DK,", "DKK= ", sp, h, hk, dk, dkk); rptl(s, "ISPC,LHTDRG,IABFLG= ", sp, lh, ib)
            end
            lestb && return
            rptl(s, "BARK,XRDGRO= ", bark, xrdgro); return rw_hardwood!(s, k, d, dk, h < 4.5f0 ? d : dkk, htg, bark, xrdgro, dgmx, lh, ib)
        end
        sp == 14 || rpt(s, _RG_9986, ib == 1 ? CI_BLK_HT1[sp] : c.ht_dbh_aa[sp], CI_BLK_HT2[sp], sp, hk, bark9, xrdgro, dk, dkk)
        lestb && return
        dg = (dk - dkk) * bark * xrdgro; (dk < 0f0 || dkk < 0f0) && (dg = htg * 0.2f0 * bark * xrdgro; dk = d + dg)
        rptl(s, "K,DK,DKK,DG= ", k, dk, dkk, min(dg, dgmx))
    end
    return
end

# canada/bc/regent.f; SEISTHG always returns LSPPOK false, so the statements of its branch are never reached
const _BC_8995 = "(' R = ',F10.4,', AH = ',F10.4,', DELMAX = ',F10.4)"
const _BC_8997 = "(' UPDATE DENSITY: TREE = ',I4,', D2 = ',F8.4,', BANEXT(J+1) = ',F8.2,', RDNEXT(J+1) = ',F8.2)"
const _BC_9000 = "(' IN REGENT LOOP 2, I=',I4,', K=',I4,', ISPC=',I3,', CUR HT=',F7.2,', HT INC=',F7.4/T20,'NEW HT=',F7.2,', CUR DBH=',F7.2,', 10-YR DBH INC=',F7.4)"
const _BC_9001 = "(' NPLT=',A26,',  I=',I5,',  ISPC=',I3,',  H=',F6.1,',  DBH=',F5.1,',  ICR',I5,',  PCT=',F6.1,',  RELDEN=',F6.1 / 12X,'RHCON=',F10.3,',  EDH=',F10.3,', TERM=',F10.3)"
const _BC_9010 = "(/' SUMS FOR SPECIES ',I2,':  SNP=',F10.2,';   SNX=',F10.2,';   SNY=',F10.2)"
function bc_rg_start!(s, tba, tccf, tah, ba, relden, lstart::Bool)
    rptl(s, "REGENT: TEMBA,TEMCCF,TEMAHT,BA,RELDEN= ", tba <= 0f0 ? ba : tba, tccf <= 0f0 ? relden : tccf, tah, ba, relden)
    rptl(s, "REGENT: LSTART= ", lstart)
end
function bc_rg_head!(s, nf::Int, lestb::Bool, itrnin::Int, tba, tccf, tah, ba, relden)
    bc_rg_start!(s, tba, tccf, tah, ba, relden, false); n5 = nf - (lestb ? 5 : 0)
    rpt(s, _RG_8996, lestb, lestb && n5 <= 0, s.trees.n, itrnin, 1f0, cld(n5, 5))
end
"The three lines of every record of a species, with the range I1,I2 of IND1."
function bc_rg_rec!(s, ord, i3::Int, i, sp, d, v2::Bool, lestb::Bool, itrnin::Int)
    t = s.trees; i1 = 1; i2 = 0
    for k in 1:t.n; q = Int(t.species[k]); q < sp && (i1 += 1); q <= sp && (i2 += 1); end
    rptl(s, "REGENT: I3,i1,i2= ", i3, i1, i2); rptl(s, "REGENT: I,D,H= ", i, d, t.height[i])
    rptl(s, "REGENT: ISPC,I,D,XMX,LESTB,ITRNIN= ", sp, i, d, v2 ? BC_RG_V2_XMAX[sp] : BC_RG_XMAX[sp], lestb, itrnin)
end
_bc_dadj(h, ah, dm) = (r = abs(ah - 4.5f0) < 0.01f0 ? 0f0 : clamp((h - 4.5f0) / (ah - 4.5f0), 0f0, 1f0); dm * r * r - 2f0 * dm * r + 0.65f0)
function bc_rg_h2!(s, i, sp, j, kp, d, h1, h2, htgrl, v2::Bool, xrh, ah, dm)
    v2 && (rptl(s, "CALLING CCFCAL V2"); rptl(s, "BACK FROM CCFCAL V2"))
    rptl(s, "REGENT: CALLING SEISTHG, LV2ATV", v2)
    v2 || bc_logistic(bc_resolve_stcoef(sp, reverse(bc_stand_zone(s))...)) || (rptl(s, "REGENT: PRE-HTGRL"); rptl(s, "REGENT: POST-HTGRL"))
    rptl(s, "REGENT: LV2ATV", v2); rptl(s, "REGENT: LSPPOK", false); rptl(s, "REGENT: HTGRL", htgrl); rptl(s, "REGENT: KPER(J)", kp)
    rptl(s, "REGENT: REGYR", 5f0); rptl(s, "REGENT: XRHGRO", xrh); rptl(s, "REGENT: H1", h1); rptl(s, "REGENT: H2", h2); rptl(s, "REGENT: POST-H2")
    rptl(s, "REGENT PRE-D2: D2,J,H2,BB,AA,DADJ", d, j, h2, BC_RG_HHT2[sp], BC_RG_HHT1[sp], _bc_dadj(h1, ah, dm))
end
function bc_rg_upd!(s, i, sp, dadj, h1, d1, h2, d2, dgj, dn, ban, rdn)
    rptl(s, " I,ISPC,AA,BB,DADJ,H1,D1,H2,D2,DGJ=", i, sp, BC_RG_HHT1[sp], BC_RG_HHT2[sp], dadj, h1, d1, h2, d2, dgj)
    rpt(s, _BC_8997, i, dn, ban, rdn)
end
function bc_rg_l1!(s, i, sp, j, kp, h1, h2, v2::Bool, rdj, bal, baj, pct)
    bb = BC_RG_V2_RHBAL[sp]; rptl(s, "REGENT: AFTER 14 CONTINUE", true)
    rptl(s, "REGENT: RDJ", rdj); rptl(s, "REGENT: BAL", bal); rptl(s, "REGENT: BAJ", baj); rptl(s, "REGENT: PCT(I)", pct); rptl(s, "REGENT: BBAL", bb)
    rpt(s, _IE_8999, j, kp, sp, i, h1, h2, v2 ? BC_RG_V2_RHCCF[sp] : 0f0, rdj, bb, bal, baj, pct)
end
bc_rg_db!(s, i, sp, h, hk, ah, dm) = (a = _bc_dadj(h, ah, dm); bc_rg_d!(s, i, sp, a, h, bc_st_dbh(sp, h, a), hk))
function bc_rg_d!(s, i, sp, dadj, h, d1, hk)
    a = BC_RG_HHT1[sp]; b = BC_RG_HHT2[sp]
    rptl(s, " I,ISPC,AA,BB,DADJ,H,D1= ", i, sp, a, b, dadj, h, d1)
    hk < 4.5f0 || rptl(s, " I,ISPC,AA,BB,DADJ,HK,DK= ", i, sp, a, b, dadj, hk, a * fpow(hk - 4.5f0, b) + dadj)
end
bc_rg_dub!(s, i, k, sp, dnew, hk, v2::Bool, ba) =
    dnew >= (v2 ? 3f0 : 2f0 * 0.3937f0) && rptl(s, " AFTER DUBSCR K,ISPC,DNEW,", "HK,BA,ICR= ", k, sp, dnew, hk, ba, Int(s.trees.crown_pct[i]))
function bc_rg_cal!(s, ba, relden, nper::Int)
    n = s.trees.n; ih = Int(s.control.growth_ifinth); zone, = bc_stand_zone(s)
    bc_rg_start!(s, ba, relden, 0f0, ba, relden, true); rptl(s, "REGENT: ITRN,IFINTH,REGYR", n, ih, 5f0)
    (n == 0 || ih == 0) && return
    rptl(s, "REGENT: TEMBA,TEMCCF,NPER= ", ba, relden, nper)
    if nper > 1
        rptl(s, "REGENT: ABOVE DO 49 LOOP")
        for _ in 1:n; rptl(s, "REGENT: CALLING CCFCAL"); rptl(s, "REGENT: BACK FROM CCFCAL"); end
    end
    rptl(s, "REGENT: LV2ATV, BEC%Zone", bc_lv2atv(zone), rpad(zone, 4)); rptl(s, "REGENT: After LV2ATV, BEC%Zone")
end
bc_rg_cal_rec!(s, i, hk) = (rptl(s, "REGENT: HK= ", hk); rptl(s, "REGENT: D= ", s.trees.dbh[i]); rptl(s, "REGENT: CR= ", Float32(s.trees.crown_pct[i])))
function bc_rg_cal_edh!(s, sp, ip, h, baj, rdj, bal, rh, sbs)
    rptl(s, "REGENT: BAJ= ", baj); rptl(s, "REGENT: RDJ= ", rdj); rptl(s, "REGENT: BAL2= ", bal)
    sbs === nothing || return rptl(s, "REGENT: EDH2= ", sbs)
    b = BC_STCOEF[ip]; asp = s.plot.aspect; slp = s.plot.slope
    rptl(s, "R: BEFORE EDH3 "); rptl(s, "R: STG%CON(ISPC)= ", bc_stcon(ip, asp, slp)); rptl(s, "R: RHCON(ISPC)= ", rh); rptl(s, "R: STG%LNHT(ISPC)= ", b.LNHT)
    rptl(s, "R: H= ", h); rptl(s, "R: STG%HT(ISPC)= ", b.HT); rptl(s, "R: STG%BAL(ISPC)= ", b.BAL); rptl(s, "R: BAL= ", bal)
    rptl(s, "R: STG%CCF(ISPC)= ", b.CCF); rptl(s, "R: RDJ= ", rdj); rptl(s, "R: EDH-a= ", rdj); rptl(s, "R: EDH-b= ", rdj)
    rptl(s, "REGENT: EDH3= ", bc_v3_sthg(sp, ip, h, bal, rdj, rh, asp, slp; guard = false))
end

# canada/on/regent.f; its FORMATs keep the blank in column 1
const _ON_9980 = "(' ENTERING SUBROUTINE REGENT  CYCLE =',I5,F10.3)"
const _ON_9995 = "(' LEAVING SUBROUTINE REGENT  CYCLE =',I5)"
const _ON_9982 = "(' IN REGENT 9982 FORMAT',3(F10.4,2X),2I7)"
const _ON_9983 = "(' IN REGENT 9983 FORMAT',3(F10.4,2X),2I7)"
const _ON_9985 = "(' IN REGENT HTGR,HTG(K),I,K,LESTB= '/2(F10.4,2X),2I10,L10)"
const _ON_9987 = "(' IN REGENT, I=',I4,',  ISPC=',I3,'  CUR HT=',F7.2,',  HT INC=',F7.4,',  NEW HT=',F7.2,',  CUR DBH=',F10.5,',  DBH INC(I,K)=',2F7.4)"
const _ON_9991 = "(' NPLT=',A8,',  I=',I5,',  ISPC=',I3,',  H=',F6.1,',  DBH=',F5.1,',  ICR',I5,',  PCT=',F6.1,',  RELDEN=',F6.1 / 13X,'RHCON=',F10.3,',  EDH=',F10.3,', TERM=',F10.3,' HTGR= ',F10.3,' SCALE3= ',F10.3,' HGADJ(ISPC)= ',F10.3/' ICR= ',I5)"
const _ON_9992 = "(/' SUMS FOR SPECIES ',I2,':  SNP=',F10.2,';  SNX=',F10.2,';  SNY=',F10.2)"
"HTCALC's MODE 0 leaves AGET alone within a foot of HTMAX (htcalc.f:362-369); the caller keeps both values for the next record's lines."
function _on_age!(s, sp, h, htmax)
    e = _mrep(s).e; e[:on_htmax] = htmax
    htmax - h <= 1f0 || (e[:on_aget] = _on_htcalc_age(sp, h, s.plot.sp_site_index[sp]))
    return e[:on_aget]::Float32
end
function on_rg_head!(s, fint)
    e = _mrep(s).e; e[:on_aget] = 0f0; e[:on_htmax] = 0f0
    rpt(s, _ON_9980, dbg_icyc(s), fint)
end
"canada/on/regent.f:182-255 for record or copy `k`: `bal` for HTCALC, `htgr` with the multipliers, before its floor; `htgk` = HTG(K)."
function on_rg_site!(s, i, k, sp, d, h, htmax, si, ba, pct, fnt, scale, scale2, avh, bal, htgr, xwt, htgk)
    e = _mrep(s).e; v = s.variant; ab = s.trees.birth_age[i]
    rptl(s, " IN REGENT 4 CALLING HTCALC"); rptl(s, " MODE0", 0); rptl(s, " IVAR", 3); rptl(s, " ISPC", sp); rptl(s, " SITEAR(ISPC)", si); rptl(s, " BA", ba)
    rptl(s, " YRS", 10f0); rptl(s, " H", h); rptl(s, " AGET", e[:on_aget]); rptl(s, " HTMAX", e[:on_htmax]); rptl(s, " HTMAX", e[:on_htmax])
    rptl(s, " JOSTND", 16); rptl(s, " DEBUG", true); rptl(s, " D2", s.trees.dbh[i]); rptl(s, " P2", pct)
    dbg_htcalc(s, v, 0, sp, e[:on_aget], h; ivar = 3); ag = _on_age!(s, sp, h, htmax)
    if htmax - h <= 1f0
        rptl(s, " HTI>=HTMAX , ABIRTH= ", ab)
    else
        dbg_htcalc(s, v, 9, sp, ag, h; ivar = 3)
        rptl(s, " I,ISPC,HGADJ,FNT,ABIRTH= ", i, sp, 1f0, fnt, ab)
        rptl(s, " I,SCALE,SCALE2,HTGR,DBH,BA,IPCCF= ", i, scale, scale2, _on_onsthg(sp, d, h, si, bal) * 10f0, d, ba, Int(s.trees.plot_id[i]))
    end
    rptl(s, " AFTER BALMOD GMOD,HT,AVH= ", 1f0, h, avh); rptl(s, " I,GMOD,HTGR= ", i, 1f0, htgr)
    rpt(s, _ON_9982, xwt, max(htgr, 0.1f0), htgk, i, k)
end
"The DBH lines above 4.5 feet (:316-334): the Wykoff DK and DKK come first even where HTDBH replaces them (`dk`, `dkk`)."
function on_rg_dk!(s, i, sp, d, h, hk, dbhk, dk, dkk)
    ib = Int(s.calib.ht_dbh_iabflg[sp]); lh = s.control.ht_drag_sp[sp]; bx = ON_REG_HT2[sp]; ax = ib == 1 ? ON_REG_HT1[sp] : s.calib.ht_dbh_aa[sp]
    rptl(s, " I,ISPC,DBH,H,HK,DK,DKK=                 ", i, sp, dbhk, h, hk, h <= 4.5f0 ? d : bx / (flog(h - 4.5f0) - ax) - 1f0, bx / (flog(hk - 4.5f0) - ax) - 1f0)
    lh && ib != 1 && return
    dbg_htdbh_dk(s, sp, h, hk)
    rptl(s, " INV EQN DUBBING IFOR,ISPC,H,HK,DK,", "DKK= ", Int(s.plot.forest_idx), sp, h, hk, dk, dkk)
    rptl(s, "ISPC,LHTDRG,IABFLG= ", sp, lh, ib)
end
"A record of the calibration (:459-500): `hb` the height at the start of the period, `h` = HT(I), `htgr` before its floor."
function on_rg_cal!(s, i, sp, hb, h, avh, htgr, htmax)
    e = _mrep(s).e; v = s.variant; rptl(s, " IN REGENT 8900 H =", hb)
    for m in (0, 9); dbg_htcalc(s, v, m, sp, e[:on_aget], h; ivar = 3); _on_age!(s, sp, h, htmax); end
    rptl(s, " AFTER BALMOD GMOD,HT,AVH= ", 1f0, h, avh); rptl(s, " I,GMOD,HTGR= ", i, 1f0, htgr)
end
