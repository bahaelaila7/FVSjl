# =============================================================================
# wwpb_ppin.jl — the MULTI-STAND Westwide Pine Beetle option processor (wwpb/bmppin.f,
# "BMPPIN ... END" in a PPE master keyword file) + the PPE global-option list machinery it
# schedules into (ppbase/src gpnew.f gpadd.f gpadsd.f gpclos.f gpcset.f gpcycl.f gpget.f gpget2.f).
#
# Source: the historical PPE tree (bc6e2377^, /workspace/.ppework). Live oracle: FVSppbmp — the
# bin/oldmakefile:12431 FVSppbmp link (PPE + Blue Mountains + WWPB), built from that tree by
# test/fixtures/wwpb_ppin/build_fvsppbmp.sh. Parse semantics are validated by a state DUMP
# instrumented at bmppin.f label 900 (bmpdmp.f): `wwpb_ppin_dump` reproduces that dump byte-for-byte.
#
# FVS quirks reproduced on purpose (all MEASURED on FVSppbmp_dmp, test/fixtures/wwpb_ppin):
#  * the local PRMS(8)/TEMP/TEMP1/TEMP2/SUPLRECS are SAVEd (-fno-automatic): a blank field leaves the
#    previous keyword's value (SPRAY field 3, OTHERBB PRMS(6), BKPKILL PBSPEC=4 PRMS(3));
#  * gpclos.f tests MIACT(1,MIMGL) (the LAST list's action) not MIACT(1,I): a GPCLOS after an open
#    DISPERSE list closes it too (so LIGHTN after DISPERSE leaves DISPERSE with no stands);
#  * BMPARM PBSPEC=4 writes HSPEC(4,JSP) — column-major aliasing onto HSPEC(1,JSP+1) / IBADBB;
#  * ATTRACT re-squares USERC on every call (the conversion is outside the LNOTBK(4) test);
#  * OWTYPE divides STOCKO by 100 on each call with the outside world on (BMINIT leaves it 100);
#  * IPSDV's max-size loop falls back with `IF (IPSMAX.EQ.0)` (never true) — IPSMAX keeps its value;
#  * SPRAY reads its list into KEYWRD but tests the stale SUPLRECS (bmppin.f:1724-1728);
#  * supplemental records on the keyword unit are read BLANK='ZERO' (I10 "    6     " = 600000);
#    list-directed stand-id lists take the first blank/comma-delimited token, skip empty records.
# Two FVS source bugs crash the live oracle and are fixed in the private patched build (docs/patches/
# livecrash_bmppin_*.patch, docs/FVS_SOURCE_BUGS.md): OWIPSDV's echo writes PRMS(1..6) through a
# 4-F format (reversion onto I5 ⇒ runtime abort) and WETSCORE reads SUPLRECS,ARRAY (7 items through a
# one-F format ⇒ 4 records per entry, "Bad value" abort) — fixed to ARRAY(1). jl ports the fixed form.
#
# jl writes no main output listing, so the BMPPIN echo/KEYDMP/ERRGRO text is not produced; the parsed
# state (and the GP schedule) is what the consumers read and what the dump test locks.
# =============================================================================

const WWPB_MXSTND = 10000          # PPEPRM MXSTND
const WWPB_MGPMAX = 300            # gpinit.f MGPMAX
const WWPB_MXGPRM = 300            # gpinit.f MXGPRM
const WWPB_DEFYRS = 20.0f0         # bmppin.f DATA DEFYRS/20/
const WWPB_MXDWHZ = 3              # BMPRM MXDWHZ
const WWPB_MXDWSZ = 2              # BMPRM MXDWSZ

"One PPE global-option list (PPGPCM slot): date, action code, parameters, stand list."
mutable struct WwpbGPList
    date::Int32                    # MIDATE
    actk::Int32                    # MIACT(1,·)
    prms::Vector{Float32}          # GPARMS(MIACT(2,·):MIACT(3,·))
    stands::Vector{Int32}          # the LL list MIACT(4,·)..(5,·)
    open::Bool                     # LMOPEN
    done::Bool                     # MIACT(6,·)=1 once GPGET has returned it
    seq::Int32                     # IGPSEQ
end

"The PPE global-option store (PPGPCM)."
mutable struct WwpbGP
    lists::Vector{WwpbGPList}
    mlparm::Int                    # MLPARM — parameters used so far
    cur::Vector{Int}               # MGPCYC(1:MGPCUR) — this master cycle's lists (gpcycl.f)
end
WwpbGP() = WwpbGP(WwpbGPList[], 0, Int[])

# gpnew.f — KODE 0 ok; 1 no list slot; 3 no parameter room; 2 IDATE<=0. MIMGL is incremented
# BEFORE the parameter/date checks, so the failed slot stays allocated with zero contents.
function gp_new!(gp::WwpbGP, idate::Integer, actk::Integer, prms::AbstractVector{Float32})::Int
    length(gp.lists) < WWPB_MGPMAX || return 1
    slot = WwpbGPList(Int32(0), Int32(0), Float32[], Int32[], false, false, Int32(0))
    push!(gp.lists, slot)
    gp.mlparm + length(prms) > WWPB_MXGPRM && return 3
    idate <= 0 && return 2
    slot.date = Int32(idate); slot.seq = Int32(length(gp.lists)); slot.open = true
    slot.actk = Int32(actk); slot.prms = Float32.(prms)
    gp.mlparm += length(prms)
    return 0
end

# gpadd.f — nothing at all (KODE untouched ⇒ `nothing`) when the stand list is empty.
function gp_add!(gp::WwpbGP, idate::Integer, actk::Integer, prms::AbstractVector{Float32},
                 stands::AbstractVector{<:Integer})
    isempty(stands) && return nothing
    kode = gp_new!(gp, idate, actk, prms)
    kode > 0 && return kode
    append!(gp.lists[end].stands, Int32.(stands))
    return kode
end

# gpadsd.f — append a stand to every OPEN list.
function gp_adsd!(gp::WwpbGP, istnd::Integer)
    for l in gp.lists
        l.open && push!(l.stands, Int32(istnd))
    end
    return gp
end

# gpclos.f — note the FVS test is on the LAST list's action, MIACT(1,MIMGL), for every I.
function gp_clos!(gp::WwpbGP, actk::Integer)
    isempty(gp.lists) && return gp
    hit = gp.lists[end].actk == actk || actk == 0
    hit && for l in gp.lists; l.open = false; end
    return gp
end

# gpcset.f — option dates <= MNCYC are cycle numbers: convert to the master-cycle year MIY.
function gp_cset!(gp::WwpbGP, miy::AbstractVector{<:Integer}, mncyc::Integer)
    for l in gp.lists
        l.date <= mncyc && (l.date = Int32(miy[l.date]))
    end
    return gp
end

# gpcycl.f — the lists dated in [MIY(MICYC-1), MIY(MICYC)), sorted by (date, seq) (OPSORT).
function gp_cycl!(gp::WwpbGP, idt1::Integer, idt2::Integer)
    empty!(gp.cur)
    for (i, l) in enumerate(gp.lists)
        (l.date < idt1 || l.date >= idt2) && continue
        push!(gp.cur, i)
    end
    sort!(gp.cur; by = i -> (gp.lists[i].date, gp.lists[i].seq))
    return gp
end

# gpget.f — every not-yet-taken current list with action `actk`; the LAST one wins (the DO loop
# overwrites PRMS/ISDATE/list on each hit). Returns (date, prms, stands) or nothing.
function gp_get!(gp::WwpbGP, actk::Integer)
    res = nothing
    for i in gp.cur
        l = gp.lists[i]
        (l.actk != actk || l.done) && continue
        res = (date = Int(l.date), prms = copy(l.prms), stands = copy(l.stands))
        l.done = true
    end
    return res
end

# gpget2.f — as gpget but only lists dated exactly `isdate` (LOK=.TRUE. when any found).
function gp_get2!(gp::WwpbGP, actk::Integer, isdate::Integer)
    res = nothing
    for i in gp.cur
        l = gp.lists[i]
        l.date == isdate || continue
        (l.actk != actk || l.done) && continue
        res = (date = Int(l.date), prms = copy(l.prms), stands = copy(l.stands))
        l.done = true
    end
    return res
end

"""
    WwpbPpe

The landscape-level WWPB state a PPE run carries: the BLOCK DATA (bmblkd<var>.f) + BMINIT
(bminit.f) defaults, everything BMPPIN sets, and the GP option store. Field names follow the
Fortran (BMCOM / BMRRCM / BMPCOM / BMRCOM); `hspec` and `bmini` are full-size so the column-
major out-of-range writes FVS performs (BMPARM PBSPEC=4) land where they do in Fortran.
"""
mutable struct WwpbPpe
    maxsp::Int
    # BLOCK DATA
    lbmint::Bool; nbgen::Int32; nibgen::Int32; ipson::Bool; ipsmin::Int32; ipsmax::Int32
    pfslsh::Float32; hspec::Matrix{Int32}; ibadbb::Int32
    upsiz::Vector{Int32}; wpsiz::Vector{Int32}; ispfll::Vector{Int32}; fallrt::Vector{Float32}
    iscmin::Vector{Int32}; pbspec::Int32
    rng_s0::Float64; rng_ss::Float32
    # BMINIT
    msba::Vector{Float32}; upba::Vector{Float32}; inc::Matrix{Float32}
    rslope::Float32; repmax::Float32; dbhmax::Float32; replac::Float32
    wpba::Vector{Float32}; l2d::Vector{Int32}; sdecrt::Vector{Float32}; ddecrt::Vector{Float32}
    dens::Float32; dedyrs::Int32; linvon::Bool; bmrrsr::Float32; bmsrsr::Float32
    lrron::Bool; lsron::Bool; wthrsh::Float32; crash::Float32; wasdry::Bool; acdone::Bool
    ufloat::Float32; urmax::Vector{Float32}; stocko::Float32; rvond::Float32; rvod::Float32
    outoff::Bool; cbao::Float32; crvond::Float32; cbkpo::Vector{Float32}; cbaho::Vector{Float32}
    cbaspo::Vector{Float32}; cspo::Vector{Float32}
    userc::Vector{Float32}; selfa::Vector{Float32}; usera::Vector{Float32}
    lbmdeb::Bool; lbmcyc::Bool; lbmlpy::Bool; lbmain::Bool; lbmtre::Bool; lbmbkp::Bool; lbmvol::Bool
    lbmspr::Bool; lbmsetp::Bool; bmstnd::Int32; nsstnd::Int32; ibmyr1::Int32; ibmyr2::Int32
    lcdens::Bool
    # set only by BMPPIN
    lfdbk::Bool; tfdbk::Float32
    bmcnt::Int32; bmstds::Vector{String}; bmini::Array{Float32,3}
    wtcnt::Int32; wtstds::Vector{String}; wtsc::Vector{Float32}
    nsstds::Vector{String}
    # bmppin.f SAVEd locals (stale-value semantics)
    prms::Vector{Float32}; temp::Float32; temp1::Float32; temp2::Float32; suplrecs::String
    gp::WwpbGP
end

_pad26(s::AbstractString) = rpad(first(s, 26), 26)

"""
    wwpb_ppe_init(v::AbstractVariant) -> WwpbPpe

BLOCK DATA bmblkd<var>.f (no default hosts; HSPEC is set only by BMPARM) followed by BMINIT (bminit.f:57-206, called
from BMPPIN on its first call). The seven files differ only in ISPFLL, the snag fall class of each species, and only the
variants that have one were ever linked with the beetle (`wwpb_ppe_linked`). They were written for the species lists of their
time: CR's has 24 values, NC's 11 and CA's 49, and NI's 11 species are the first of today's IE. A species without a value
gets class 2 (medium), the class of every species for which the files name no rate of its own.
"""
function wwpb_ppe_init(v::AbstractVariant)
    fall = _wwpb_ispfll(v); maxsp = nspecies(v)
    fall === nothing && error("WWPB PPE: no BLOCK DATA for variant $(variant_code(v))")
    upsiz = Int32[3, 6, 9, 12, 15, 18, 21, 25, 30, 50]          # bmblkdbm.f:74
    wpsiz = Int32[10, 20, 60]                                    # bmblkdbm.f:78
    p = WwpbPpe(Int(maxsp),
        true, Int32(1), Int32(2), false, Int32(2), Int32(5),     # LBMINT NBGEN NIBGEN IPSON IPSMIN IPSMAX
        0.9f0, zeros(Int32, 3, maxsp), Int32(0),                 # PFSLSH HSPEC IBADBB
        upsiz, wpsiz, Int32[get(fall, i, 2) for i in 1:maxsp],   # bmblkdbm.f:84 ISPFLL
        Float32[0.2, 0.1, 0.05], Int32[3, 3, 2], Int32(0),       # FALLRT ISCMIN PBSPEC (bmblkdbm.f DATA PBSPEC commented out ⇒ 0 until BMPARM)
        55329.0, 55329.0f0,                                      # BMS0 BMSS
        zeros(Float32, WWPB_NSCL), zeros(Float32, WWPB_NSCL), zeros(Float32, 3, WWPB_NSCL),
        0f0, 0f0, 0f0, 0f0,
        zeros(Float32, WWPB_MXDWSZ), zeros(Int32, WWPB_NSCL), zeros(Float32, 2), zeros(Float32, 2),
        0f0, Int32(0), false, 0f0, 0f0, false, false, 0f0, 0f0, false, false,
        0f0, zeros(Float32, 3), 0f0, 0f0, 0f0, false, 0f0, 0f0,
        zeros(Float32, 2), zeros(Float32, 2), zeros(Float32, 2), zeros(Float32, 2),
        zeros(Float32, 3), zeros(Float32, 3), zeros(Float32, 3),
        false, false, false, false, false, false, false, false, false, Int32(0), Int32(0), Int32(0), Int32(0),
        true,
        false, 0f0,
        Int32(0), fill("\0"^26, WWPB_MXSTND), zeros(Float32, WWPB_MXSTND, 3, 2),   # BMSTDS: COMMON, never initialized ⇒ NUL bytes
        Int32(0), String[], Float32[], String[],
        zeros(Float32, 8), 0f0, 0f0, 0f0, " "^26,
        WwpbGP())
    return p
end

# DATA ISPFLL of bmblkd{bm,ca,cr,nc,ni,so,wc}.f: 1 slow, 2 medium, 3 fast.
_wwpb_ispfll(::BlueMountains) = Int32[2, 3, 2, 1, 2, 3, 2, 1, 2, 1, 2, 2, 3, 3, 2, 2, 3, 2]
_wwpb_ispfll(::CentralCalifornia) = Int32[2, 3, 2, 3, 3, 3, 3, 2, 2, 2, 2, fill(2, 9)..., 3, 3, 3, 3, fill(2, 25)...]
_wwpb_ispfll(::CentralRockies) = Int32[2, 2, 2, 2, 2, 1, 2, 1, 1, 2, 2, 2, fill(2, 12)...]
_wwpb_ispfll(::Klamath) = Int32[3, 2, 3, 3, 2, 3, 2, 2, 3, 2, 2]
_wwpb_ispfll(::InlandEmpire) = Int32[2, 3, 2, 1, 2, 3, 2, 1, 2, 1, 2]
_wwpb_ispfll(::SouthCentralOregon) = Int32[2, 2, 3, 3, 2, 3, 2, 3, 3, 2, 3, 3, 3, 3, 3, 2, 3, 3, 2, 3, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 3, 2]
_wwpb_ispfll(::WestCascades) = Int32[3, 2, 2, 2, 2, 2, 2, 3, 2, 2, 2, 3, 3, 3, 3, 3, 3, 3, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 3, 3, 2, 2, 3, 3, 2, 2, 2, 2, 2]
_wwpb_ispfll(::AbstractVariant) = nothing
"Was a landscape program with the pine beetle ever made for the variant (FVSppbmp, FVSppcap, FVSppcrp, FVSppncp, FVSppnip, FVSppsop, FVSppwcp)?"
wwpb_ppe_linked(v::AbstractVariant) = _wwpb_ispfll(v) !== nothing

# BMINIT (bminit.f:57-206). Float32 arithmetic in Fortran statement order.
function wwpb_bminit!(p::WwpbPpe)
    p.lbmint = false
    x = Float32(3.14159f0 / (24.0f0 * 24.0f0))                   # X= PIE / (24. * 24.)
    for isiz in 1:WWPB_NSCL
        low = isiz == 1 ? Int32(0) : p.upsiz[isiz-1]
        mid = Float32(p.upsiz[isiz] + low) * 0.5f0
        p.msba[isiz] = mid * mid * x
        p.upba[isiz] = Float32(p.upsiz[isiz]) * Float32(p.upsiz[isiz]) * x   # INTEGER*INTEGER, then *X
    end
    p.rslope = 1.0f0 / 10.0f0; p.repmax = 4.0f0; p.dbhmax = 36.0f0; p.replac = 6.0f0
    b = 1.0f0 - (p.rslope * p.replac)
    for i in 1:WWPB_NSCL
        low = i > 1 ? p.upsiz[i-1] : Int32(0)
        dbhmid = Float32(p.upsiz[i] + low) / 2.0f0
        p.inc[1, i] = dbhmid < p.dbhmax ? (p.rslope * dbhmid) + b : p.repmax
        p.inc[2, i] = p.inc[1, i]
        p.inc[3, i] = p.inc[1, 1] * 0.1f0
    end
    for isiz in 1:WWPB_MXDWSZ
        low = isiz == 1 ? Int32(3) : p.wpsiz[isiz-1]
        mid = Float32(p.wpsiz[isiz] + low) * 0.5f0
        p.wpba[isiz] = mid * mid * x
    end
    jsiz = 1
    for isiz in 1:WWPB_NSCL                                      # bminit.f:145-162 L2D
        if p.upsiz[isiz] <= 3
            p.l2d[isiz] = 0
        else
            dif = (p.upsiz[isiz] - p.wpsiz[jsiz]) + (p.upsiz[isiz-1] - p.wpsiz[jsiz])
            if p.upsiz[isiz] <= p.wpsiz[jsiz]
                p.l2d[isiz] = jsiz
            elseif dif <= 0
                p.l2d[isiz] = jsiz
            else
                jsiz += 1
                p.l2d[isiz] = jsiz
            end
        end
    end
    p.sdecrt[1] = _wwpb_expf(-0.08f0); p.sdecrt[2] = _wwpb_expf(-0.05f0)
    p.ddecrt[1] = _wwpb_expf(-0.06f0); p.ddecrt[2] = _wwpb_expf(-0.03f0)
    p.dens = 0.002f0; p.dedyrs = 2; p.linvon = false
    p.bmrrsr = 0.10f0; p.bmsrsr = 0.001f0; p.lrron = false; p.lsron = false
    p.wthrsh = 1.0f0; p.crash = 0.4f0; p.wasdry = false; p.acdone = false
    p.ufloat = 1.0f0; p.urmax .= 15.0f0; p.stocko = 100.0f0; p.rvond = 1.0f0; p.rvod = 1.0f0
    p.outoff = false; p.cbao = -1.0f0; p.crvond = -1.0f0
    p.cbkpo .= -1.0f0; p.cbaho .= -1.0f0; p.cbaspo .= -1.0f0; p.cspo .= -1.0f0
    p.userc .= 100.0f0; p.selfa .= 1.0f0; p.usera .= 1.0f0
    p.lbmdeb = false; p.lbmcyc = false; p.lbmlpy = false; p.lbmain = false; p.lbmtre = false
    p.lbmbkp = false; p.lbmvol = false; p.lbmspr = false; p.lbmsetp = false
    p.bmstnd = 0; p.nsstnd = 0; p.ibmyr1 = 0; p.ibmyr2 = 0; p.lcdens = true
    return p
end

# ---- Fortran formatted / list-directed READ of a supplemental record --------------------------
# Formatted numeric input on the keyword unit is BLANK='ZERO' (measured: p09 BMHIST I10). Leading
# blanks are skipped; the remaining blanks count as zeros. F w.d without a '.' implies d decimals.
function _wwpb_fnum(field::AbstractString, d::Int; integer::Bool = false)
    t = lstrip(field)
    isempty(t) && return 0.0
    t = replace(t, ' ' => '0')
    m = match(r"^([+-]?)(\d*)(?:\.(\d*))?(?:[EeDd]?([+-]?\d+))?$", t)
    (m === nothing || (isempty(m.captures[2]) && (m.captures[3] === nothing || isempty(m.captures[3])))) &&
        error("WWPB BMPPIN: Fortran runtime error: Bad value during formatted read: \"$field\"")
    integer && m.captures[3] !== nothing && error("WWPB BMPPIN: Bad integer \"$field\"")
    ip = m.captures[2]; fp = m.captures[3]; ex = m.captures[4]
    s = m.captures[1] == "-" ? -1 : 1
    if fp === nothing
        v = isempty(ip) ? 0.0 : parse(Float64, ip)
        integer || (v /= 10.0^d)
    else
        v = parse(Float64, (isempty(ip) ? "0" : ip) * "." * (isempty(fp) ? "0" : fp))
    end
    ex === nothing || (v *= 10.0^parse(Int, ex))
    return s * v
end
_wwpb_col(line::AbstractString, c1::Int, w::Int) = rpad(line, c1 + w - 1)[c1:c1+w-1]

# List-directed READ(IUNIT,*) of one CHARACTER*26 item. Returns (status, value): :value, or
# :null (a leading ',' or '/' — the variable is left unchanged), or :eof. Empty records are skipped.
function _wwpb_ld_char!(kr::KeywordReader)
    while true
        eof(kr.io) && return (:eof, "")
        line = readline(kr.io); kr.record_count += 1
        t = lstrip(line)
        isempty(t) && continue                                   # a blank record supplies no value
        c = t[1]
        (c == ',' || c == '/') && return (:null, "")
        if c == '\'' || c == '"'
            buf = IOBuffer(); i = 2
            while i <= lastindex(t)
                if t[i] == c
                    if i < lastindex(t) && t[i+1] == c
                        write(buf, c); i += 2; continue
                    end
                    break
                end
                write(buf, t[i]); i += 1
            end
            return (:value, _pad26(String(take!(buf))))
        end
        k = findfirst(ch -> ch == ' ' || ch == ',' || ch == '/' || ch == '\t', t)
        return (:value, _pad26(k === nothing ? t : t[1:k-1]))
    end
end

# A supplemental record from the keyword unit (the only IUNIT jl supports: IREAD, the PPE master
# keyfile, as every fixture). Returns nothing at EOF (the READ's END= branch).
function _wwpb_next_line!(kr::KeywordReader)
    eof(kr.io) && return nothing
    kr.record_count += 1
    return readline(kr.io)
end

# A stand-id list (RPHERO/APHERO/SALVAGE/SANITIZE/SLASHMGT): '*' skip, '-999' end, C26BSR lookup
# against the sorted STDIDS, keep the found positions (bmppin.f:3520-3530 and its siblings).
function _wwpb_stand_list!(p::WwpbPpe, kr::KeywordReader, stdids::Vector{String}, iord::Vector{Int};
                          spray::Bool = false)
    lst = Int32[]
    while true
        st, v = _wwpb_ld_char!(kr)
        st === :eof && break
        # SPRAY (bmppin.f:1724): the token goes to KEYWRD; SUPLRECS (tested below) stays stale.
        st === :value && !spray && (p.suplrecs = v)
        p.suplrecs[1] == '*' && continue
        occursin("-999", p.suplrecs) && break
        ip = isempty(stdids) ? 0 : ppe_c26bsr(stdids, iord, p.suplrecs)
        if ip > 0
            length(lst) < WWPB_MXSTND && push!(lst, Int32(ip))
        end
    end
    return lst
end

# HSPEC(i,j) = v with FVS's column-major storage: an out-of-range row (PBSPEC=4) aliases into the
# next column; one past the end is IBADBB (the next PPBMCOM member).
function _wwpb_set_hspec!(p::WwpbPpe, i::Integer, j::Integer, v::Integer)
    flat = Int(i) + 3 * (Int(j) - 1)
    if 1 <= flat <= 3 * p.maxsp
        p.hspec[flat] = Int32(v)
    elseif flat == 3 * p.maxsp + 1
        p.ibadbb = Int32(v)
    else
        error("WWPB BMPPIN: HSPEC($i,$j) is outside the PPBMCOM block (FVS out-of-bounds write)")
    end
    return p
end

# size class of a DBH for the "first class whose upper bound UPSIZ >= dbh" searches (OTHERBB,
# QMORT, QDEFOL, SANITIZE): stop on the first hit; NSCL when none.
const WWPB_PPIN_TABLE = ("DISPERSE","RVDENSE","BMTOTALS","BMDETAIL","DEBUG","NODEBUG","RANNSEED",
    "END","NOTOTAL","BMDVOUT","BMHIST","BMPARM","VARYRAIN","ATTRACT","WETSCORE","REPRODN","BKPKILL",
    "LIGHTN","IPSDV","QWINDTH","QRROT","QSRUST","OTHERBB","QMORT","RPHERO","APHERO","SPRAY","SALVAGE",
    "SANITIZE","OWVALUES","OWTYPE","OWIPSDV","QFIRE","QDEFOL","SLASHMGT","NONSTOCK","BMDAMAGE",
    "BMFDBK","COMMENT","BMOUT")

# IFIX: _ifix (svs.jl) — truncation toward zero.

"""
    kw_bmppin!(p, kr; stdids) -> p

The BMPPIN option processor (wwpb/bmppin.f). Reads keyword records from `kr` (the PPE master
keyfile) through END, updating `p` and its GP option store. `stdids` are the 26-char ids of the
stands ADDSTANDed so far (NOSTND = length) — RPHERO/APHERO/SPRAY/SALVAGE/SANITIZE/SLASHMGT need
them (bmppin.f "Keyword MUST follow inventory"). BMINIT runs on the first call (LBMINT).
"""
function kw_bmppin!(p::WwpbPpe, kr::KeywordReader; stdids::Vector{String} = String[])
    p.lbmint && wwpb_bminit!(p)                                  # bmppin.f:150
    nostnd = length(stdids)
    sids = [_pad26(s) for s in stdids]
    srt() = (iord = collect(1:nostnd); nostnd > 0 && ppe_index_qsort!(iord, sids; lseq = true); iord)
    pr = p.prms
    while true
        r = read_keyword!(kr)
        r.status == KW_EOF && error("WWPB BMPPIN: end of file inside a BMPPIN block (ERRGRO 2)")
        r.status == KW_STOP && error("WWPB BMPPIN: STOP inside a BMPPIN block")
        k = strip(r.name)
        isempty(k) && continue                                   # KODE=1 column-1 blank: ERRGRO 6
        number = findfirst(==(k), WWPB_PPIN_TABLE)
        number === nothing && continue                           # FNDKEY miss: ERRGRO(.TRUE.,1)
        lnb = r.present; a = r.values
        if k == "BMTOTALS"                                       # opt 3 → BMOUT with both fields blank
            lnb = falses(length(lnb)); k = "BMOUT"
        end
        if k == "DISPERSE"                                       # opt 1 (bmppin.f:181-195)
            i = lnb[1] ? _ifix(a[1]) : 1
            a2 = lnb[2] ? a[2] : 50.0f0
            gp_new!(p.gp, i, 301, Float32[a2])
        elseif k == "RVDENSE"                                    # opt 2
            p.lcdens = false
        elseif k == "BMDETAIL" || k == "BMDVOUT"                 # opts 4/10: obsolete (warning only)
        elseif k == "DEBUG"
            p.lbmdeb = true
        elseif k == "NODEBUG"
            p.lbmdeb = false
        elseif k == "RANNSEED"                                   # opt 7 → BMRNSD (bmrann.f:40-52)
            if lnb[1]
                seed = a[1]
                rem(seed, 2.0f0) == 0.0f0 && (seed += 1.0f0)
                p.rng_ss = seed; p.rng_s0 = Float64(seed)
            else
                p.rng_s0 = Float64(p.rng_ss)
            end
        elseif k == "END"
            break
        elseif k == "NOTOTAL"                                    # opt 9
            p.lbmvol = false
        elseif k == "BMHIST"                                     # opt 11 (bmppin.f:396-459)
            bspec = Int(p.pbspec)
            lnb[2] && (bspec = _ifix(a[2]))
            p.bmcnt = 0
            while true
                line = _wwpb_next_line!(kr)
                line === nothing && break
                sup = _wwpb_col(line, 1, 26)
                histsz = Int(_wwpb_fnum(_wwpb_col(line, 31, 10), 0; integer = true))
                histnum = Float32(_wwpb_fnum(_wwpb_col(line, 41, 10), 0))
                p.suplrecs = sup
                sup[1] == '*' && continue
                occursin("-999", sup) && break
                p.bmcnt += 1
                if p.bmcnt > WWPB_MXSTND
                    p.bmcnt = WWPB_MXSTND; continue
                end
                p.bmstds[p.bmcnt] = sup
                if 1 <= histsz <= WWPB_NSCL
                    _wwpb_set_bmini!(p, p.bmcnt, bspec, 1, Float32(histsz))
                    _wwpb_set_bmini!(p, p.bmcnt, bspec, 2, max(histnum, 0.0f0))
                else
                    _wwpb_set_bmini!(p, p.bmcnt, bspec, 1, -999.0f0)
                    _wwpb_set_bmini!(p, p.bmcnt, bspec, 2, -999.0f0)
                end
            end
        elseif k == "BMPARM"                                     # opt 12 (bmppin.f:463-501)
            lnb[1] && (p.pbspec = Int32(_ifix(a[1])))
            p.pbspec <= 1 && (p.pbspec = 1)
            p.pbspec > 4 && (p.pbspec = 4)
            lnb[2] && (p.nbgen = Int32(_ifix(a[2])))
            p.nbgen <= 1 && (p.nbgen = 1)
            p.nbgen >= 5 && (p.nbgen = 5)
            p.pbspec == 3 && (p.nibgen = p.nbgen)
            lnb[3] && _wwpb_set_hspec!(p, p.pbspec, 7, 0)
            for i in 3:7
                lnb[i] && _wwpb_set_hspec!(p, p.pbspec, _ifix(a[i]), 1)
            end
            (p.ipson && p.pbspec == 3) && (p.ipson = false)
        elseif k == "VARYRAIN"                                   # opt 13 (bmppin.f:505-567)
            idt = lnb[1] ? _ifix(a[1]) : 1
            pr[1] = lnb[2] ? a[2] : 0.0f0
            pr[2] = 3.0f0
            if pr[1] == 0.0f0
                lnb[3] && (pr[2] = max(0.01f0, a[3]))
            else
                lnb[3] && (pr[2] = a[3])
            end
            pr[3] = lnb[4] ? a[4] : 0.0f0
            pr[4] = lnb[5] ? a[5] : 0.0f0
            pr[5] = lnb[6] ? a[6] : -1.0f0
            pr[6] = lnb[7] ? a[7] : 0.0f0
            _wwpb_gp_landscape!(p, idt, 309, pr[1:6])
        elseif k == "ATTRACT"                                    # opt 14 (bmppin.f:571-648)
            ibsp = Int(p.pbspec)
            lnb[1] && (ibsp = trunc(Int, a[1]))
            ibsp < 1 && (ibsp = 1); ibsp > 3 && (ibsp = 3)
            if lnb[2]
                minsz = _ifix(a[2])
                for i in 1:WWPB_NSCL
                    if minsz <= p.upsiz[i]
                        p.iscmin[ibsp] = i; break
                    end
                    i == WWPB_NSCL && (p.iscmin[ibsp] = i)
                end
            end
            lnb[3] && (p.usera[ibsp] = a[3])
            lnb[4] && (p.userc[ibsp] = max(1.0f-5, a[4]))
            p.userc[ibsp] = p.userc[ibsp] * p.userc[ibsp] * 259.0f0 * 10000.0f0
            lnb[5] && (p.selfa[ibsp] = max(1.0f-5, a[5]))
            lnb[6] && (p.urmax[ibsp] = a[6])
            p.urmax[ibsp] = max(p.urmax[ibsp], 0.1f0)
        elseif k == "WETSCORE"                                   # opt 15 (bmppin.f:652-717; patched ARRAY(1))
            p.wtcnt = 0; empty!(p.wtstds); empty!(p.wtsc)
            while true
                line = _wwpb_next_line!(kr)
                line === nothing && break
                sup = _wwpb_col(line, 1, 26)
                v = Float32(_wwpb_fnum(_wwpb_col(line, 31, 10), 3))
                p.suplrecs = sup
                sup[1] == '*' && continue
                occursin("-999", sup) && break
                p.wtcnt += 1
                if p.wtcnt > WWPB_MXSTND
                    p.wtcnt = WWPB_MXSTND; continue
                end
                push!(p.wtstds, sup); push!(p.wtsc, v)
            end
        elseif k == "REPRODN"                                    # opt 16 (bmppin.f:721-760)
            ibsp = Int(p.pbspec)
            lnb[1] && (ibsp = trunc(Int, a[1]))
            lnb[2] && (p.replac = a[2])
            lnb[3] && (p.repmax = a[3])
            lnb[4] && (p.dbhmax = a[4])
            p.rslope = (p.repmax - 1.0f0) / (p.dbhmax - p.replac)
            b = 1.0f0 - (p.replac * p.rslope)
            1 <= ibsp <= 3 || error("WWPB REPRODN: beetle type $ibsp writes INC outside INC(3,NSCL) (FVS out-of-bounds)")
            low = Int32(0)
            for i in 1:WWPB_NSCL
                i > 1 && (low = p.upsiz[i-1])
                dbhmid = Float32(p.upsiz[i] + low) / 2.0f0
                p.inc[ibsp, i] = dbhmid < p.dbhmax ? (p.rslope * dbhmid) + b : p.repmax
                p.inc[ibsp, i] < 0.01f0 && (p.inc[ibsp, i] = 0.01f0)
            end
        elseif k == "BKPKILL"                                    # opt 17 (bmppin.f:764-807)
            idt = lnb[1] ? _ifix(a[1]) : 1
            pr[1] = 1.0f0; pr[2] = Float32(p.pbspec)
            p.pbspec < 3 && (pr[3] = 0.35f0)
            p.pbspec == 3 && (pr[3] = 0.035f0)
            pr[4] = 0.035f0
            lnb[2] && (pr[1] = a[2]); lnb[3] && (pr[2] = a[3])
            lnb[4] && (pr[3] = a[4]); lnb[5] && (pr[4] = a[5])
            _wwpb_gp_landscape!(p, idt, 317, pr[1:4])
        elseif k == "LIGHTN"                                     # opt 18 (bmppin.f:811-848)
            idt = lnb[1] ? _ifix(a[1]) : 1
            pr[1] = 1.0f0; pr[2] = p.dens
            lnb[2] && (pr[2] = max(0.0f0, a[2]))
            _wwpb_gp_landscape!(p, idt, 306, pr[1:2])
        elseif k == "IPSDV"                                      # opt 19 (bmppin.f:852-899)
            p.pbspec != 3 && (p.ipson = true)
            if lnb[1]
                minsz = _ifix(a[1])
                for i in 1:WWPB_NSCL
                    if minsz < p.upsiz[i]
                        p.ipsmin = i; break
                    end
                    i == WWPB_NSCL && (p.ipsmin = WWPB_NSCL)
                end
            end
            if lnb[2]
                maxsz = _ifix(a[2])
                for i in 1:WWPB_NSCL
                    if maxsz < p.upsiz[i]
                        p.ipsmax = i; break
                    end
                    p.ipsmax == 0 && (p.ipsmax = WWPB_NSCL)       # bmppin.f:878 (never true: IPSMAX>=1)
                end
            end
            lnb[3] && (p.nibgen = Int32(_ifix(a[3])))
            lnb[4] && (p.pfslsh = a[4])
        elseif k == "QWINDTH"                                    # opt 20 (bmppin.f:903-937)
            idt = lnb[1] ? _ifix(a[1]) : 1
            pr[1] = WWPB_DEFYRS; pr[2] = 8.0f0; pr[3] = p.wthrsh; pr[4] = p.crash
            lnb[2] && (pr[1] = a[2]); lnb[3] && (pr[2] = a[3])
            lnb[4] && (pr[3] = a[4]); lnb[5] && (pr[4] = a[5])
            pr[4] = min(pr[4], 1.0f0)
            _wwpb_gp_landscape!(p, idt, 305, pr[1:3])            # NPARMS=3: PRMS(4) is not stored
        elseif k == "QRROT"                                      # opt 21
            lnb[1] && (p.bmrrsr = a[1])
            p.bmrrsr < 0.0f0 && (p.bmrrsr = 0.0f0)
            p.bmrrsr > 1.0f0 && (p.bmrrsr = 1.0f0)
            p.bmrrsr > 0 && (p.lrron = true)
        elseif k == "QSRUST"                                     # opt 22
            lnb[1] && (p.bmsrsr = a[1])
            p.bmsrsr < 0.0f0 && (p.bmsrsr = 0.0f0)
            p.bmsrsr > 1.0f0 && (p.bmsrsr = 1.0f0)
            p.bmsrsr > 0 && (p.lsron = true)
        elseif k == "OTHERBB"                                    # opt 23 (bmppin.f:980-1036)
            idt = lnb[1] ? trunc(Int, a[1]) : 1
            pr[1] = WWPB_DEFYRS; pr[2] = 4.0f0; pr[3] = 10.0f0; pr[4] = 0.75f0; pr[5] = 0.7f0
            lnb[2] && (pr[1] = a[2])
            if lnb[3]
                p.temp = a[3]; pr[2] = 0.0f0
            end
            lnb[4] && (pr[3] = a[4]); lnb[5] && (pr[4] = a[5]); lnb[6] && (pr[5] = a[6])
            isiz = 0
            while pr[2] == 0.0f0 && isiz < WWPB_NSCL
                isiz += 1
                p.temp <= p.upsiz[isiz] && (pr[2] = isiz)
            end
            pr[2] == 0.0f0 && (pr[2] = WWPB_NSCL)
            _wwpb_gp_landscape!(p, idt, 323, pr[1:6])            # NPARMS=6: PRMS(6) is the stale value
        elseif k == "QMORT"                                      # opt 24 (bmppin.f:1040-1096)
            idt = lnb[1] ? trunc(Int, a[1]) : 1
            pr[1] = WWPB_DEFYRS; pr[2] = 2.0f0; pr[3] = 0.0f0; pr[4] = 0.0f0; pr[5] = 0.5f0
            p.temp = 0.0f0; p.temp1 = 100.0f0
            lnb[2] && (pr[1] = a[2]); lnb[3] && (pr[2] = a[3])
            lnb[4] && (p.temp = a[4]); lnb[5] && (p.temp1 = a[5]); lnb[6] && (pr[5] = a[6])
            pr[6] = pr[1]
            _wwpb_minmax_classes!(pr, 3, 4, p.temp, p.temp1, p.upsiz)
            _wwpb_gp_landscape!(p, idt, 307, pr[1:6])
        elseif k == "RPHERO" || k == "APHERO"                    # opts 25/26 (bmppin.f:1100-1240)
            actk = k == "RPHERO" ? 302 : 303
            if k == "APHERO"
                nostnd == 0 && continue                          # "Stands not yet read" (before IDT)
            end
            idt = lnb[1] ? _ifix(a[1]) : 1
            pr[1] = lnb[3] ? a[3] : 75.0f0
            pr[1] = min(pr[1], 100.0f0); pr[1] = max(pr[1], 0.0f0)
            nostnd <= 0 && continue
            lst = _wwpb_stand_list!(p, kr, sids, srt())
            kode = gp_add!(p.gp, idt, actk, pr[1:1], lst)
            (kode === nothing || kode == 0) && gp_clos!(p.gp, actk)
        elseif k == "SPRAY"                                      # opt 27 (bmppin.f:1244-1305)
            nostnd == 0 && continue
            idt = lnb[1] ? _ifix(a[1]) : 1
            lnb[3] && (pr[1] = a[3])
            lst = _wwpb_stand_list!(p, kr, sids, srt(); spray = true)
            kode = gp_add!(p.gp, idt, 304, pr[1:1], lst)
            (kode === nothing || kode == 0) && gp_clos!(p.gp, 304)
        elseif k == "SALVAGE"                                    # opt 28 (bmppin.f:1309-1444)
            nostnd == 0 && continue
            idt = 1
            p.temp = 10.0f0; p.temp1 = 60.0f0; p.temp2 = 2.0f0; pr[4] = 10.0f0; pr[5] = 0.8f0
            lnb[1] && (idt = trunc(Int, a[1]))
            lnb[3] && (p.temp = a[3]); lnb[4] && (p.temp1 = a[4]); lnb[5] && (p.temp2 = a[5])
            lnb[6] && (pr[4] = a[6]); lnb[7] && (pr[5] = a[7])
            pr[1] = 0.0f0; pr[2] = 0.0f0; pr[3] = 0.0f0
            p.temp <= 3.0f0 && (pr[1] = 1.0f0)
            p.temp1 <= 3.0f0 && (pr[2] = 1.0f0)
            isiz = 0
            while (pr[1] == 0.0f0 || pr[2] == 0.0f0) && isiz < WWPB_MXDWHZ
                isiz += 1
                (p.temp <= p.wpsiz[isiz] && pr[1] == 0.0f0) && (pr[1] = isiz + 1)
                (p.temp1 <= p.wpsiz[isiz] && pr[2] == 0.0f0) && (pr[2] = isiz + 1)
            end
            pr[1] == 0.0f0 && (pr[1] = WWPB_MXDWHZ + 1)
            pr[2] == 0.0f0 && (pr[2] = WWPB_MXDWHZ + 1)
            pr[3] = p.temp2 < 1.0f0 ? 1.0f0 : p.temp2 < 2.0f0 ? 2.0f0 : p.temp2 < 5.0f0 ? 3.0f0 :
                    p.temp2 < 10.0f0 ? 4.0f0 : 5.0f0
            lst = _wwpb_stand_list!(p, kr, sids, srt())
            kode = gp_add!(p.gp, idt, 318, pr[1:5], lst)
            (kode === nothing || kode == 0) && gp_clos!(p.gp, 318)
        elseif k == "SANITIZE"                                   # opt 29 (bmppin.f:1448-1600)
            nostnd == 0 && continue
            idt = 1
            p.temp = 6.0f0; p.temp1 = 999.0f0; pr[3] = 0.0f0; pr[4] = 10.0f0; pr[5] = 0.95f0
            lnb[1] && (idt = trunc(Int, a[1]))
            lnb[3] && (p.temp = a[3]); lnb[4] && (p.temp1 = a[4])
            lnb[5] && (pr[3] = a[5]); lnb[6] && (pr[4] = a[6]); lnb[7] && (pr[5] = a[7])
            pr[1] = 0.0f0; pr[2] = 0.0f0
            p.temp <= 3.0f0 && (pr[1] = 1.0f0)
            p.temp1 <= 3.0f0 && (pr[2] = 1.0f0)
            _wwpb_minmax_classes!(pr, 1, 2, p.temp, p.temp1, p.upsiz)
            lst = _wwpb_stand_list!(p, kr, sids, srt())
            kode = gp_add!(p.gp, idt, 308, pr[1:5], lst)
            (kode === nothing || kode == 0) && gp_clos!(p.gp, 308)
        elseif k == "OWVALUES"                                   # opt 30 (bmppin.f:1604-1648)
            pr[1:6] .= -1.0f0
            idt = lnb[1] ? _ifix(a[1]) : 1
            for j in 2:7
                lnb[j] && (pr[j-1] = a[j])
            end
            _wwpb_gp_landscape!(p, idt, 310, pr[1:6])
        elseif k == "OWTYPE"                                     # opt 31 (bmppin.f:1652-1683)
            (lnb[1] && _ifix(a[1]) == 0) && (p.outoff = true)
            lnb[2] && (p.ufloat = Float32(_ifix(a[2])))
            lnb[3] && (p.stocko = 100.0f0 - a[3])
            p.stocko < 1.0f0 && (p.stocko = 1.0f0)
            p.outoff || (p.stocko = p.stocko / 100.0f0)
        elseif k == "OWIPSDV"                                    # opt 32 (bmppin.f:1687-1730)
            pr[1:4] .= -1.0f0
            idt = lnb[1] ? _ifix(a[1]) : 1
            for j in 2:5
                lnb[j] && (pr[j-1] = a[j])
            end
            _wwpb_gp_landscape!(p, idt, 311, pr[1:4])
        elseif k == "QFIRE"                                      # opt 33 (bmppin.f:1734-1764)
            pr[1] = WWPB_DEFYRS; pr[2] = 3.0f0
            idt = lnb[1] ? _ifix(a[1]) : 1
            lnb[2] && (pr[1] = a[2]); lnb[3] && (pr[2] = a[3])
            pr[2] = min(pr[2], 4.0f0); pr[2] = max(pr[2], 1.0f0)
            _wwpb_gp_landscape!(p, idt, 313, pr[1:2])
        elseif k == "QDEFOL"                                     # opt 34 (bmppin.f:1768-1822)
            pr[1] = WWPB_DEFYRS; pr[2] = 0.25f0; pr[3] = 0.0f0; pr[4] = 0.0f0
            p.temp = 8.0f0; p.temp1 = 30.0f0
            idt = lnb[1] ? _ifix(a[1]) : 1
            lnb[2] && (pr[1] = a[2]); lnb[3] && (pr[2] = a[3])
            pr[2] = min(pr[2], 1.0f0); pr[2] = max(pr[2], 0.0f0)
            lnb[4] && (p.temp = a[4]); lnb[5] && (p.temp1 = a[5])
            _wwpb_minmax_classes!(pr, 3, 4, p.temp, p.temp1, p.upsiz)
            _wwpb_gp_landscape!(p, idt, 314, pr[1:4])
        elseif k == "SLASHMGT"                                   # opt 35 (bmppin.f:1826-1890)
            nostnd == 0 && continue
            pr[1] = 0.0f0; pr[2] = 0.8f0
            idt = lnb[1] ? _ifix(a[1]) : 1
            lnb[3] && (pr[1] = a[3]); lnb[4] && (pr[2] = a[4])
            pr[1] = min(pr[1], 1.0f0); pr[1] = max(pr[1], 0.0f0)
            pr[2] = min(pr[2], 1.0f0); pr[2] = max(pr[2], 0.0f0)
            lst = _wwpb_stand_list!(p, kr, sids, srt())
            kode = gp_add!(p.gp, idt, 315, pr[1:2], lst)
            (kode === nothing || kode == 0) && gp_clos!(p.gp, 315)
        elseif k == "NONSTOCK"                                   # opt 36 (bmppin.f:1894-1925)
            p.nsstnd = 0; empty!(p.nsstds)
            while true
                st, v = _wwpb_ld_char!(kr)
                st === :eof && break
                st === :value && (p.suplrecs = v)
                p.suplrecs[1] == '*' && continue
                occursin("-999", p.suplrecs) && break
                p.nsstnd += 1
                p.nsstnd <= WWPB_MXSTND && push!(p.nsstds, p.suplrecs)
            end
        elseif k == "BMDAMAGE"                                   # opt 37
            p.linvon = true
            lnb[1] && (p.dedyrs = Int32(max(0, trunc(Int, a[1]))))
        elseif k == "BMFDBK"                                     # opt 38
            p.tfdbk = 50.0f0; p.lfdbk = true
            lnb[1] && (p.tfdbk = a[1])
        elseif k == "COMMENT"                                    # opt 39 (KEYRDR consumes COMMENT..END)
        elseif k == "BMOUT"                                      # opt 40 (bmppin.f:2120-2160)
            (!lnb[1] || a[1] == 0.0f0) && (p.lbmcyc = true)
            (!lnb[2] || a[2] == 0.0f0) && (p.lbmlpy = true)
        end
    end
    return p
end

# BMINI(i,j,k) with FVS's column-major storage (BSPEC=4 aliases BMINI(i,1,k+1)).
function _wwpb_set_bmini!(p::WwpbPpe, i::Integer, j::Integer, k::Integer, v::Float32)
    flat = Int(i) + WWPB_MXSTND * (Int(j) - 1) + 3 * WWPB_MXSTND * (Int(k) - 1)
    1 <= flat <= length(p.bmini) || error("WWPB BMHIST: BMINI($i,$j,$k) out of bounds (FVS)")
    p.bmini[flat] = v
    return p
end

# the (min, max) size-class search shared by QMORT/QDEFOL/SANITIZE: classes are found by the
# first UPSIZ >= dbh; a still-zero class at the end is NSCL.
function _wwpb_minmax_classes!(pr::Vector{Float32}, i1::Int, i2::Int, t0::Float32, t1::Float32,
                               upsiz::Vector{Int32})
    isiz = 0
    while (pr[i1] == 0.0f0 || pr[i2] == 0.0f0) && isiz < WWPB_NSCL
        isiz += 1
        (t0 <= upsiz[isiz] && pr[i1] == 0.0f0) && (pr[i1] = isiz)
        (t1 <= upsiz[isiz] && pr[i2] == 0.0f0) && (pr[i2] = isiz)
    end
    pr[i1] == 0.0f0 && (pr[i1] = WWPB_NSCL)
    pr[i2] == 0.0f0 && (pr[i2] = WWPB_NSCL)
    return pr
end

# The landscape-level GPNEW + GPADSD(MXSTND) + GPCLOS(actk) pattern (VARYRAIN, BKPKILL, LIGHTN,
# QWINDTH, OTHERBB, QMORT, OWVALUES, OWIPSDV, QFIRE, QDEFOL): the special stand MXSTND carries the
# landscape-global parameters. A failed GPNEW skips GPADSD/GPCLOS.
function _wwpb_gp_landscape!(p::WwpbPpe, idt::Integer, actk::Integer, prms::Vector{Float32})
    kode = gp_new!(p.gp, idt, actk, prms)
    kode > 0 && return kode
    gp_adsd!(p.gp, WWPB_MXSTND)
    gp_clos!(p.gp, actk)
    return kode
end

# ---- the bmpdmp.f state dump (test/fixtures/wwpb_ppin) ----------------------------------------
_z8(x::Float32) = uppercase(string(reinterpret(UInt32, x), base = 16, pad = 8))
_z16(x::Float64) = uppercase(string(reinterpret(UInt64, x), base = 16, pad = 16))
_z16(x::Float32) = "00000000" * _z8(x)
_lw(b::Bool) = b ? " T" : " F"
_iw(i::Integer, w::Int) = lpad(string(i), w)

"""
    wwpb_ppin_dump(io, p, icall)

Write the BMPDMP section (test/fixtures/wwpb_ppin/bmpdmp.f) for BMPPIN call `icall`, so the jl
parse state compares byte-for-byte against the oracle's `bmppin.dump`.
"""
function wwpb_ppin_dump(io::IO, p::WwpbPpe, icall::Integer)
    println(io, "CALL ", _iw(icall, 3))
    println(io, "LBMDEB", _lw(p.lbmdeb)); println(io, "LCDENS", _lw(p.lcdens))
    println(io, "LBMVOL", _lw(p.lbmvol)); println(io, "LBMCYC", _lw(p.lbmcyc))
    println(io, "LBMLPY", _lw(p.lbmlpy))
    println(io, "PBSPEC", _iw(p.pbspec, 6)); println(io, "NBGEN", _iw(p.nbgen, 6))
    println(io, "NIBGEN", _iw(p.nibgen, 6))
    for i in 1:3, j in 1:p.maxsp
        p.hspec[i, j] != 0 && println(io, "HSPEC", _iw(i, 4), _iw(j, 4), _iw(p.hspec[i, j], 6))
    end
    println(io, "IBADBB", _iw(p.ibadbb, 6))
    println(io, "IPSON", _lw(p.ipson)); println(io, "IPSMIN", _iw(p.ipsmin, 6))
    println(io, "IPSMAX", _iw(p.ipsmax, 6)); println(io, "PFSLSH", _z8(p.pfslsh))
    println(io, "BMCNT", _iw(p.bmcnt, 6))
    for i in 1:p.bmcnt
        println(io, "BMSTDS", _iw(i, 6), " ", p.bmstds[i])
        for j in 1:3, k in 1:2
            println(io, "BMINI", _iw(i, 6), _iw(j, 6), _iw(k, 6), " ", _z8(p.bmini[i, j, k]))
        end
    end
    println(io, "WTCNT", _iw(p.wtcnt, 6))
    for i in 1:p.wtcnt
        println(io, "WTSC", _iw(i, 6), " ", p.wtstds[i], " ", _z8(p.wtsc[i]))
    end
    for i in 1:3
        println(io, "ATTR", _iw(i, 2), _iw(p.iscmin[i], 6), " ", _z8(p.usera[i]), " ", _z8(p.userc[i]),
                " ", _z8(p.selfa[i]), " ", _z8(p.urmax[i]))
    end
    println(io, "REPRO ", _z8(p.replac), " ", _z8(p.repmax), " ", _z8(p.dbhmax))
    for i in 1:3
        println(io, "INC", _iw(i, 2), join(" " .* _z8.(p.inc[i, :])))
    end
    println(io, "RRSR ", _z8(p.bmrrsr), " ", _z8(p.bmsrsr), _lw(p.lrron), _lw(p.lsron))
    println(io, "OW", _lw(p.outoff), " ", _z8(p.ufloat), " ", _z8(p.stocko))
    println(io, "NSSTND", _iw(p.nsstnd, 6))
    for i in 1:p.nsstnd
        println(io, "NSSTDS", _iw(i, 6), " ", p.nsstds[i])
    end
    println(io, "INV", _lw(p.linvon), _iw(p.dedyrs, 6))
    println(io, "FDBK", _lw(p.lfdbk), " ", _z8(p.tfdbk))
    println(io, "RNG ", _z16(p.rng_s0), " ", _z16(p.rng_ss))
    println(io, "MIMGL", _iw(length(p.gp.lists), 6))
    for (i, l) in enumerate(p.gp.lists)
        np = length(l.prms)
        npw = l.actk == 0 && np == 0 ? 1 : np         # a failed GPNEW slot: MIACT(2)=MIACT(3)=0
        println(io, "GP", _iw(i, 4), _iw(l.date, 8), _iw(l.actk, 6), _lw(l.open), _iw(npw, 4),
                _iw(length(l.stands), 6))
        np > 0 && println(io, "GPP", join(" " .* _z8.(l.prms)))
        isempty(l.stands) || println(io, "GPS", join(_iw.(l.stands[1:min(end, 20)], 6)))
    end
    return io
end
