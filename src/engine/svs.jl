# =============================================================================
# svs.jl — SVS (Stand Visualization System), driven by the main engine at FVS's own call sites.
#
# One implementation of every SVS mechanism, on arrays that mirror FVS's COMMONs (SVDATA.F77 objects, SVDEAD.F77 dead
# list + CWD list, FMSVCM.F77 fire picture). The engine calls the SVS seams where FVS calls them:
#   fvs.f:343      SVSTART      → svs_start!            (run_keyfile / svs_project!)
#   grincr.f:287   SVOUT(…,1)   → svs_grincr!           ("Beginning of cycle", ICYC>1, before CUTS)
#   cuts.f:1755    SVCUTS       → svs_svcuts!           (SVRMOV(…,4) + "Post cutting", before TREDEL)
#   fmsalv.f:294   SVSALV       → svs_svsalv!           (FFE salvage of SVS snags)
#   cuts.f:1867    SVOUT(…,2)   → svs_post_salvage!     ("Post salvage" when a salvage cut nothing live)
#   fmeff.f:579    FMSVTOBJ+SVMORT(1,FIRKIL)+FMSVOUT → svs_fire!   (fire mortality + fire pictures)
#   gradd.f:164    SVMORT(0,WK2) → svs_svmort!          (mortality → snags, before UPDATE)
#   gradd.f:235    SVESTB(1)    → svs_svestb!(s, 1)     (objects for this cycle's new records, after ESNUTR)
#   tredel.f/comprs.f/triple.f SVTDEL/SVCMP1-3/SVTRIP → svs_tdel!/svs_move!/svs_cmpr!/svs_svtrip!
#   fvs.f:463      SVOUT(…,3)   → svs_end!              ("End of projection")
# Files: <stem>_index.svs (SVKEY opens it, svkey.f:60) + <stem>_NNN.svs per picture (svout.f:172-212) + the
# SVGRND ground file <stem>_gGGG_cCCC.grd when IGRID>0 (svgrnd.f).
# =============================================================================

const _SV_MXSVOB = 15000        # SVDATA.F77:9
const _SV_MXDEAD = 1000         # SVDEAD.F77:9
const _SV_MXCWD  = 5000         # SVDEAD.F77:15
const _SV_NFLPTS = 20           # FMSVCM.F77 NFLPTS (fire-line points)
const _SV_INtoCM = 2.54f0       # METRIC.F77
const _SV_INtoM  = 0.0254001f0
const _SV_FTtoM  = 0.3048f0
const _SV_ACRtoHA = 0.4046945f0

const _SVS_SIDE_IMPERIAL = 208.7103f0   # sqrt(43560) — square-acre side, feet (svgtpl.f:46)
const _SVS_DIAI_FACTOR   = 0.04166667f0 # DBH(in) → stem radius(ft): 1/12 × 0.5 (svestb.f:308)

# --- SVS state: the SVDATA / SVDEAD / FMSVCM commons of one stand -------------------------------------------------
mutable struct SVSState
    stem::String                 # KWDFIL (picture/index file stem)
    stand::String                # NPLT
    nimage::Int                  # NIMAGE (pictures written so far)
    iplgem::Int; igrid::Int; irpoles::Int; idplots::Int; imetric::Int; icolidx::Int   # SVKEY settings
    isvinv::Int                  # ISVINV (subplots)
    x1r1s::Vector{Float32}; x2r2s::Vector{Float32}; y1a1s::Vector{Float32}; y2a2s::Vector{Float32}   # SVGTPL plots
    nsvobj::Int                  # NSVOBJ
    iobjtp::Vector{Int}          # IOBJTP: 0 none, 1 live, 2 snag, 3 cut tree, 4 CWD, 5 salvaged snag; −1/−2/−3 transient
    is2f::Vector{Int}            # IS2F: tree record (1,3) / dead slot (2,5) / CWD slot (4)
    xsloc::Vector{Float32}; ysloc::Vector{Float32}
    iobjtptmp::Vector{Int}; is2ftmp::Vector{Int}       # FMSVCM IOBJTPTMP/IS2FTMP (pre-fire object copy)
    svmsave::Vector{Float32}; imortcnt::Int            # SVMORT's saved cumulative mortality (svmort.f)
    ndead::Int; ilyear::Int                            # SVDEAD NDEAD, ILYEAR
    isnsp::Vector{Int}; istatus::Vector{Int}; iyrcod::Vector{Int}; oidtre::Vector{Int}
    crndia::Vector{Float32}; crnrto::Vector{Float32}; falldir::Vector{Float32}; odia::Vector{Float32}
    olen::Vector{Float32}; pbfall::Vector{Float32}; sngdia::Vector{Float32}; snglen::Vector{Float32}
    sprobs::Matrix{Float32}                            # SPROBS(MXDEAD,3)
    ncwd::Int
    cwddia::Vector{Float32}; cwddir::Vector{Float32}; cwdlen::Vector{Float32}; cwdpil::Vector{Float32}
    cwdwt::Vector{Float32}
    ssng::Vector{Float32}; dsng::Vector{Float32}; ctcrwn::Vector{Float32}   # cuts.f SSNG/DSNG/CTCRWN of this CUTS
    nyrs::Int                    # FFE NYRS as SVSNAGE's FMSNGHT reads it (fminit.f:848 1; fmmain.f:262 IFINT)
    grincr_cycle::Int            # 0-based cycle whose "Beginning of cycle" picture was written
    # FMSVCM (fire pictures)
    tcwd2::Vector{Float32}       # TCWD2 (fmeff.f:582-598, post-fire) compressed CWD, 6 classes; TCWD is Control.fm_tcwd
    fmy1::Vector{Float32}; fmy2::Vector{Float32}; offset::Vector{Float32}
    flameht::Float32; ifmtyp::Int; fwind::Float32; firtype::Int
    nfmsvpx::Int                 # NFMSVPX (fire pictures; fminit.f:987 default 3)
    salvtpa::Float32             # SALVTPA of this CUTS's FMSALV (cuts.f:386 → the "Post salvage" test, :2000)
    files::Vector{String}        # picture paths written (in order)
    # FFE FMPROB as the SVS pictures see it (SVCWD's BA-weighted V2T): PROB at SVSTART (svstart.f:76) / FMSDIT
    # (grincr.f:230) / FMMAIN (fmmain.f:110, = PROB at SVMORT(0)), minus the fire kill (fmeff.f:547), moved by FMTDEL
    # (fmtdel.f:38) and split by FMTRIP (triple.f:116/147 — the central record keeps it all, see svs_svtrip!).
    fmprob::Vector{Float32}
    # the cycle whose FMMAIN burned (svs_fire!): its FMEFF FMPROB = PROB − CURKIL (fmeff.f:547) then stands — gradd.f's
    # SVMORT(0) (:164) comes after FMMAIN (:118) and FMKILL, and nothing resets FMPROB before the next FMSDIT
    fire_cycle::Int
    sngcnwt::Matrix{Float32}     # SNGCNWT(MXDEAD,0:3): CROWNW(0:3) of the tree when it died; only the API reads it (fvsSVSObjData)
    prob_pile::Vector{Float32}   # PROB before this cycle's PILEBURN kill, which FVS takes off FMPROB only (fmtret.f:141-149)
end

function SVSState(stem::AbstractString, s::StandState)
    c = s.control
    SVSState(String(stem), String(strip(String(s.plot.stand_id))), 0,
             Int(c.svs_iplgem), Int(c.svs_igrid), Int(c.svs_irpoles), Int(c.svs_idplots), Int(c.svs_imetric),
             Int(c.svs_icolidx), 0, Float32[], Float32[], Float32[], Float32[],
             0, zeros(Int, _SV_MXSVOB), zeros(Int, _SV_MXSVOB), zeros(Float32, _SV_MXSVOB), zeros(Float32, _SV_MXSVOB),
             zeros(Int, _SV_MXSVOB), zeros(Int, _SV_MXSVOB), Float32[], 0,
             0, 0, zeros(Int, _SV_MXDEAD), zeros(Int, _SV_MXDEAD), zeros(Int, _SV_MXDEAD), zeros(Int, _SV_MXDEAD),
             zeros(Float32, _SV_MXDEAD), zeros(Float32, _SV_MXDEAD), zeros(Float32, _SV_MXDEAD), zeros(Float32, _SV_MXDEAD),
             zeros(Float32, _SV_MXDEAD), zeros(Float32, _SV_MXDEAD), zeros(Float32, _SV_MXDEAD), zeros(Float32, _SV_MXDEAD),
             zeros(Float32, _SV_MXDEAD, 3),
             0, zeros(Float32, _SV_MXCWD), zeros(Float32, _SV_MXCWD), zeros(Float32, _SV_MXCWD), zeros(Float32, _SV_MXCWD),
             zeros(Float32, _SV_MXCWD),
             Float32[], Float32[], Float32[], 1, 0,
             zeros(Float32, 6), zeros(Float32, _SV_NFLPTS), zeros(Float32, _SV_NFLPTS),
             zeros(Float32, _SV_NFLPTS), 0f0, 0, 0f0, 0, Int(c.svs_nfmsvpx), 0f0, String[],
             zeros(Float32, length(s.trees.tpa)), -1, zeros(Float32, _SV_MXDEAD, 4), Float32[])
end

@inline _svs_on(s::StandState) = s.svs isa SVSState

# __powisf2 (libgcc): gfortran's REAL**INTEGER with a run-time exponent — square-and-multiply in single precision.
@inline function _svs_powi(x::Float32, m::Integer)::Float32
    n = unsigned(abs(Int(m)))
    y = isodd(n) ? x : 1f0
    while (n >>= 1) != 0
        x = x * x
        isodd(n) && (y = y * x)
    end
    return m < 0 ? 1f0 / y : y
end

# Fortran IFIX/INT of a REAL: truncation toward zero.
@inline _ifix(x::Float32) = unsafe_trunc(Int, x)

# SVOUT's 2-character species code (svout.f:414-420 / 447-453).
function _svs_spcd(s::StandState, sp::Integer)
    c = String(s.species.code2[sp])
    (!isempty(c) && c[1] == ' ') && return rpad(string(length(c) > 1 ? c[2] : ' '), 2)   # leading blank → shift left
    return rpad(first(c, 2), 2)
end

# --- SVOBOL/SVCROL: two stem circles overlap iff (r1+r2)² > centre-distance² (svcrol.f:15-22) ---
@inline function _svs_circles_overlap(x1::Float32, y1::Float32, r1::Float32,
                                      x2::Float32, y2::Float32, r2::Float32)::Bool
    d2 = (x2 - x1)^2 + (y2 - y1)^2
    rr = r1 + r2
    return rr * rr > d2
end

# --- SVGTPT (svgtpt.f): a random point in subplot `ipt`'s rectangle (IPLGEM<2) or annulus sector (IPLGEM≥2) ---
function _svgtpt(s::StandState, ipgl::Integer, x1r1::Float32, x2r2::Float32, y1a1::Float32, y2a2::Float32,
                 imetric::Integer)
    r = s.rng
    if ipgl < 2
        x = svrann!(r); x = x1r1 + ((x2r2 - x1r1) * x)                  # svgtpt.f:39-42
        y = svrann!(r); y = y1a1 + ((y2a2 - y1a1) * y)
        return (x, y)
    end
    a = svrann!(r); a = y1a1 + ((y2a2 - y1a1) * a)                       # svgtpt.f:44-55
    rr = svrann!(r); rr = sqrt(x1r1 * x1r1 + rr * (x2r2 * x2r2 - x1r1 * x1r1))
    c = imetric == 0 ? 117.7522f0 : 56.42f0
    return (fcos(a) * rr + c, fsin(a) * rr + c)
end
@inline _svgtpt(s::StandState, sv::SVSState, ipt::Integer) =
    _svgtpt(s, sv.iplgem, sv.x1r1s[ipt], sv.x2r2s[ipt], sv.y1a1s[ipt], sv.y2a2s[ipt], sv.imetric)

# --- SVGTPL (svgtpl.f): the subplot layout --------------------------------------------------------------------------
function _svgtpl!(sv::SVSState, s::StandState)
    t = s.trees
    sqftac = sv.imetric == 0 ? 43560f0 : 10000f0
    sqrtfa = sv.imetric == 0 ? 208.7103f0 : 100f0
    radpi = 3.14159f0
    isvinv = Int(s.plot.points_inv)                                       # ISVINV = IPTINV (svgtpl.f:56)
    @inbounds for i in 1:t.n; Int(t.plot_id[i]) > isvinv && (isvinv = Int(t.plot_id[i])); end
    sv.isvinv = isvinv
    np = max(isvinv, 1) + 1
    sv.x1r1s = zeros(Float32, np); sv.x2r2s = zeros(Float32, np); sv.y1a1s = zeros(Float32, np); sv.y2a2s = zeros(Float32, np)
    x1 = sv.x1r1s; x2 = sv.x2r2s; y1 = sv.y1a1s; y2 = sv.y2a2s
    if sv.iplgem == 1                                                     # svgtpl.f:66-133 subdivided square
        for i in 1:isvinv
            nr = _ifix(sqrt(Float32(isvinv)))
            if nr * nr == isvinv
                nc = nr; ncf = 0
            elseif nr * (nr + 1) < isvinv
                nc = nr + 1; ncf = isvinv - (nc * nr); ncf = nc - ncf + 1
            else
                nc = nr; ncf = isvinv - (nc * nr); ncf = nc - ncf + 1
            end
            if ncf == 0 || i <= nr * (ncf - 1)
                ic = i ÷ nr; mod(i, nr) > 0 && (ic += 1)
                ir = i - ((ic - 1) * nr)
            else
                k = i - (nr * (ncf - 1))
                ic = k ÷ (nr + 1); mod(k, nr + 1) > 0 && (ic += 1)
                ir = k - ((ic - 1) * (nr + 1))
                ic = ic + ncf - 1
            end
            if ncf == 0
                ylen = sqrtfa / Float32(nr); xlen = sqrtfa / Float32(nc)
                x1[i] = xlen * Float32(ic - 1); x2[i] = x1[i] + xlen
                y1[i] = ylen * Float32(ir - 1); y2[i] = y1[i] + ylen
            else
                ap = sqftac / Float32(isvinv)
                ylen1 = sqrtfa / Float32(nr); xlen1 = ap / ylen1
                if ic < ncf
                    x1[i] = xlen1 * Float32(ic - 1); x2[i] = x1[i] + xlen1
                    y1[i] = ylen1 * Float32(ir - 1); y2[i] = y1[i] + ylen1
                else
                    ylen2 = sqrtfa / Float32(nr + 1); xlen2 = ap / ylen2
                    x1[i] = (Float32(ncf - 1) * xlen1) + (Float32(ic - ncf) * xlen2); x2[i] = x1[i] + xlen2
                    y1[i] = ylen2 * Float32(ir - 1); y2[i] = y1[i] + ylen2
                end
            end
        end
    elseif sv.iplgem == 3                                                 # svgtpl.f:134-235 subdivided circle
        nplprg = zeros(Int, 105); mplprg = zeros(Int, 105)
        if isvinv > 4
            ixn = _ifix(sqrt(Float32(isvinv))); ixn * ixn != isvinv && (ixn += 1)
            ixn = iseven(ixn) ? ixn + 2 : ixn + 1
            ixn = ixn ÷ 2
            mplprg[1] = 1; mplprg[2] = 8; n = isvinv
            for j in 3:ixn; mplprg[j] = 8 + mplprg[j - 1]; end
            for j in 1:(ixn - 1); nplprg[j] = j * j; n -= nplprg[j]; end
            while true                                                    # label 10
                nplprg[ixn] += 1; n -= 1
                (n > 0 && nplprg[ixn] < nplprg[ixn - 1] + 8) || break
            end
            while true                                                    # label 20
                for j in 2:ixn
                    if n > 0 && nplprg[j] < mplprg[j]
                        nplprg[j] += 1; n -= 1
                    end
                end
                n > 0 || break
            end
        else
            ixn = 1; nplprg[1] = isvinv
        end
        length(x1) < isvinv + 2 && (resize!(x1, isvinv + 2); resize!(x2, isvinv + 2); resize!(y1, isvinv + 2); resize!(y2, isvinv + 2))
        x1[1] = 0f0; y1[1] = 0f0; npp = 1
        app = sqftac / Float32(isvinv)
        if ixn > 1
            y2[1] = 2 * radpi; x2[1] = sqrt(app / radpi)
            x1[2] = x2[1]; y1[2] = 0f0; npp += 1
            if ixn > 2
                ippc = 1
                for i in 2:(ixn - 1)
                    ippc += nplprg[i]
                    x2[npp] = sqrt((app * Float32(ippc)) / radpi)
                    ang = (2 * radpi) / Float32(nplprg[i])
                    y2[npp] = ang
                    for _ in 1:(nplprg[i] - 1)
                        x2[npp + 1] = x2[npp]; x1[npp + 1] = x1[npp]
                        y2[npp + 1] = y2[npp] + ang; y1[npp + 1] = y2[npp]
                        npp += 1
                    end
                    npp = ippc + 1
                    x1[npp] = x2[npp - 1]; y1[npp] = 0f0
                end
            end
        end
        x2[npp] = sv.imetric == 0 ? 117.7522f0 : 56.42f0
        ang = (2 * radpi) / Float32(nplprg[ixn])
        y2[npp] = ang
        for _ in 1:(nplprg[ixn] - 1)
            x2[npp + 1] = x2[npp]; x1[npp + 1] = x1[npp]
            y2[npp + 1] = y2[npp] + ang; y1[npp + 1] = y2[npp]
            npp += 1
        end
    elseif sv.iplgem == 0                                                 # svgtpl.f:236-247 one full square per plot
        for i in 1:isvinv
            x1[i] = 0f0; y1[i] = 0f0
            x2[i] = sv.imetric == 0 ? 208.7103f0 : 100f0; y2[i] = x2[i]
        end
    else                                                                  # IPLGEM 2: one full circle per plot
        for i in 1:isvinv
            x1[i] = 0f0; y1[i] = 0f0
            x2[i] = sv.imetric == 0 ? 117.7522f0 : 56.42f0
            y2[i] = 2 * radpi
        end
    end
    return sv
end

# Per-record arrays the SVS routines read off the tree list (ARRAYS.F77): live records 1..ITRN, and — at SVSTART only —
# the inventory dead records FVS keeps at IREC2..MAXTRE (fvs.f:352 purges them right after SVSTART). jl stores the dead
# block upward after the live records in READ order; FVS fills it downward from MAXTRE, so FVS's IREC2..MAXTRE walk is
# jl's dead block in REVERSE (intree.f:544 IREC2=IREC2−1 per dead record read).
@inline _svs_dead_rec(t, k::Integer) = t.n + Int(t.ndead) - k + 1      # FVS dead slot IREC2+k−1 → jl record

# CRWDTH of a record: the stored CWIDTH value (live), or CWIDTH's dead-record loops (cwidth.f:91-113, FIXCW :159-181) for an inventory dead.
@inline function _svs_crwdth(s::StandState, i::Integer)
    i <= s.trees.n && return stored_crwdth(s, i)
    t = s.trees; sp = Int(t.species[i])
    return fixcw_crwdth(s, sp, t.dbh[i], tree_crwdth(s, sp, t.dbh[i], t.height[i], t.crown_pct[i]))
end

# --- SVOUT format 30 (svout.f:439-440) / 1060 (:690-693) ---------------------------------------------------------------
#     (A,T16,I5,I3,2I2,F6.1,F6.0,I2,I4,I2,4(F6.1,1X,F4.2),2I2,2F8.2,I2)
function _svs_write_tree!(io::IO, sp2::AbstractString, rec::Integer, dbh::Float32, ht::Float32,
                          crad::Float32, xicr::Float32, x::Float32, y::Float32;
                          itc::Integer = 0, ips::Integer = 1, idir::Integer = 0)
    print(io, rpad(sp2, 15))                       # A + T16
    print(io, _svs_i(rec, 5), _svs_i(itc, 3), _svs_i(0, 2), _svs_i(ips, 2))
    print(io, _svs_f(dbh, 6, 1), _svs_f0(ht, 6))
    print(io, _svs_i(0, 2), _svs_i(idir, 4), _svs_i(0, 2))
    for _ in 1:4
        print(io, _svs_f(crad, 6, 1), " ", _svs_f(xicr, 4, 2))
    end
    print(io, _svs_i(1, 2), _svs_i(0, 2), _svs_f(x, 8, 2), _svs_f(y, 8, 2), _svs_i(0, 2), "\n")
end

# --- minimal Fortran edit-descriptor emitters (fixed width, blank-filled, gfortran rounding) ---
_svs_i(v::Integer, w::Integer) = lpad(string(v), w)
_svs_i4(v::Integer) = lpad(string(v), 4, '0')                       # I4.4
_svs_f(v::Real, w::Integer, d::Integer) = lpad(_fmt_fixed(Float64(v), d), w)
"Fortran F<w>.0 — nearest (ties to even), printed WITH a trailing decimal point (73.0 → \"   73.\")."
_svs_f0(v::Real, w::Integer) = lpad(_fmt_fixed(Float64(v), 0) * ".", w)

"""Format `v` with exactly `d` fractional digits the way gfortran's F edit descriptor does: the exact binary value rounded to
nearest, an exact tie to EVEN (gfortran-16: 0.25 → F6.1 \"0.2\", 72.5 → F6.0 \"72.\") — C printf semantics."""
const _SVS_FFMT = (Printf.Format("%.0f"), Printf.Format("%.1f"), Printf.Format("%.2f"))
_fmt_fixed(v::Float64, d::Integer)::String =
    d <= 2 ? Printf.format(_SVS_FFMT[d + 1], v) : Printf.format(Printf.Format(string("%.", d, "f")), v)

# --- object list helpers ----------------------------------------------------------------------------------------------
# Full list (NSVOBJ = MXSVOB): FVS writes "STAND VISUALIZATION ERROR: TOO MANY OBJECTS", backs NSVOBJ off and calls
# RCDSET(2,.TRUE.) (the run's return code only). The callers differ: SVESTB RETURNs (svestb.f:356-362 / :694-700) — this
# returns false and adds nothing; SVRMOV carries on and stores the tree in slot MXSVOB (svrmov.f:472-482, `overwrite`).
@inline function _svs_newobj!(sv::SVSState, x::Float32, y::Float32, is2f::Integer, iobjtp::Integer; overwrite::Bool = false)::Bool
    if sv.nsvobj + 1 > _SV_MXSVOB
        overwrite || return false
        sv.nsvobj -= 1
    end
    sv.nsvobj += 1
    k = sv.nsvobj
    sv.xsloc[k] = x; sv.ysloc[k] = y; sv.is2f[k] = Int(is2f); sv.iobjtp[k] = Int(iobjtp)
    return true
end

function _svs_full!(s; start::Bool = false)
    start && rpt_on(s) && !dbg_any(s) ? (_mrep(s).e[:svsfull] = true) : # SVSTART (fvs.f:343) follows the inventory DISPLY; with DEBUG its text is held back (:tr_svstart)
        rpt(s, "(//'********   STAND VISUALIZATION ERROR: TOO MANY OBJECTS')")
    rcdset!(s, 2)
end

# The SVOBOL stem-overlap test against every object on the same subplot (svestb.f:325-348 / svrmov.f:443-466): true when
# (x,y) with stem radius `diai` overlaps an existing object of subplot `ipt` (CWD objects skipped).
# SVOBOL(1, X,Y,DIAI,0., IOBJTP,XSLOC,YSLOC,DIAOBJ,0., XS,YS,KODE) over every non-CWD object with IS2F > 0 on the same
# subplot (svestb.f:323-348 / svrmov.f:445-468). IOBJTP=1: SVCROL circles. IOBJTP=2 (snag): IS2F is a SNAG slot yet
# ITRE(IS2F)/DBH(IS2F) are read from the tree arrays, and SVOBOL takes the SVLCOL branch — the INFINITE line through
# (XSLOC,YSLOC) and (DIAOBJ,0) vs the circle (X,Y,DIAI) (svobol.f; svlcol.f; svdfln.f). Any other IOBJTP leaves KODE
# untouched (svobol.f has no branch), so the caller's KODE — carried in and returned here — decides; −1 = never set
# in this SVESTB/SVRMOV call: FVS reads an uninitialised local, FVSjl takes "no overlap" (docs/FVS_SOURCE_BUGS.md).
function _svs_overlaps(sv::SVSState, s::StandState, x::Float32, y::Float32, diai::Float32, ipt::Integer,
                       kode::Int)::Int
    t = s.trees
    fac = sv.imetric == 0 ? _SVS_DIAI_FACTOR : _SV_INtoM * 0.5f0
    @inbounds for k in 1:sv.nsvobj
        tp = sv.iobjtp[k]
        tp == 4 && continue
        j = sv.is2f[k]
        j > 0 || continue
        plt = j <= t.n ? Int(t.plot_id[j]) : Int(s.control.svs_shplot[j])     # Control.svs_shplot/svs_shdbh
        plt == ipt || continue
        diaobj = (j <= t.n ? t.dbh[j] : s.control.svs_shdbh[j]) * fac
        if tp == 1
            kode = _svs_circles_overlap(x, y, diai, sv.xsloc[k], sv.ysloc[k], diaobj) ? 1 : 0
        elseif tp == 2
            kode = _svlcol(x, y, diai, sv.xsloc[k], sv.ysloc[k], diaobj, 0f0)
        else
            kode < 0 && (kode = 0)
        end
        kode == 1 && return 1
    end
    return kode
end

# SVLCOL (svlcol.f) with SVDFLN (svdfln.f): circle (X,Y,R) vs the infinite line through (X1,Y1),(X2,Y2). 1 = overlap.
function _svlcol(x::Float32, y::Float32, r::Float32, x1::Float32, y1::Float32, x2::Float32, y2::Float32)::Int
    if abs(y1 - y2) < 1f-6                                   # svdfln.f: horizontal ⇒ A=Y1, B=0, KODE=0
        return abs(y1 - y) < r ? 1 : 0
    end
    abs(x1 - x2) < 1f-6 && return abs(x1 - x) < r ? 1 : 0    # vertical (SVDFLN KODE=1)
    b1 = (y2 - y1) / (x2 - x1)
    a1 = y1 - (b1 * x1)
    abs(b1) <= 1f-6 && return abs(y1 - y) < r ? 1 : 0
    b = -1.0f0 / b1
    a = y - (b * x)
    xs = (a - a1) / (b1 - b)
    ys = a + (b * xs)
    return ((x - xs)^2) + ((y - ys)^2) < r * r ? 1 : 0
end

# The systematic-sampling lottery shared by SVESTB's live and input-dead passes (svestb.f:174-274 / 540-626): per plot,
# records sorted by DBH descending (RDPSRT .FALSE. on the pre-loaded NTRPLT), cumulative FRACAD in RMVSUM, one SVRANN
# START per plot whose TOADD = PPP−IPLCNT−NTA is positive. `recs` = FVS record order; I1 > 0 with ITARGN ≠ 0 is the quirk
# (svestb.f:248-254 / 607-611: a hit on a record that may not take objects advances START and sets X to the RECORD INDEX).
function _svestb_lottery!(s::StandState, sv::SVSState, recs::Vector{Int}, ppp::Vector{Float32},
                          iplcnt::Vector{Int}, ntoadd::Vector{Int}, fracad::Vector{Float32}, itotal::Int, tppp::Float32,
                          i1::Integer, itargn::Vector{Int}, tr::Bool = false)
    t = s.trees
    rmvsum = zeros(Float32, length(recs))
    for iplt in 1:sv.isvinv
        tr && rptl(s, "--------------ADD IPLT=", iplt, "----------------")
        fill!(rmvsum, 0f0)
        ntr = Int[k for k in eachindex(recs) if Int(t.plot_id[recs[k]]) == iplt]
        n = length(ntr)
        n == 0 && continue
        key = Float32[t.dbh[recs[k]] for k in ntr]                     # RDPSRT(N,DBH,NTRPLT,.FALSE.)
        ord = collect(Int32, 1:n)
        _rdpsrt!(key, ord; lseq = false)
        srt = Int[ntr[Int(ord[k])] for k in 1:n]                         # positions into recs, DBH descending
        ix = srt[1]; rmvsum[ix] = fracad[ix]
        tr && rptl(s, "RMVSUM(", ix, ")=", rmvsum[ix])
        for k in 2:n
            i = srt[k]; rmvsum[i] = fracad[i] + rmvsum[ix]; ix = i
            tr && rptl(s, "RMVSUM(", i, ")=", rmvsum[i])
        end
        nta = 0; for k in 1:n; nta = ntoadd[srt[k]] + nta; end
        toadd = ppp[iplt] - Float32(iplcnt[iplt]) - Float32(nta)          # svestb.f:225
        toadd <= 0f0 && continue
        itoadd = _ifix(toadd) + 1
        xint = rmvsum[srt[n]] / toadd
        x = svrann!(s.rng)                                               # svestb.f:229
        start = xint * x
        x = 0f0
        tr && rptl(s, "N=", n, "ITOADD=", itoadd, " XINT=", xint, " START=", start, "NTA=", nta)
        iadd = 0
        nta = nta + iplcnt[iplt]
        for k in 1:n
            tr && rptl(s, "NTA=", nta, "PPP(IPLT)=", ppp[iplt], "ITOTAL=", itotal, "TPPP=", tppp)
            Float32(itotal) >= tppp && return itotal                     # GOTO 30: every plot done
            Float32(nta) >= ppp[iplt] && break                           # GOTO 20
            i = srt[k]
            tr && rptl(s, "START=", start, " RMVSUM(", i, ")=", rmvsum[i], " X=", x)
            if start > x && start < rmvsum[i]
                if i1 > 0 && itargn[i] != 0
                    x = Float32(i); start = start + xint                 # X = (I): the RECORD index as REAL
                    tr && rptl(s, "TOO BIG")
                    continue
                end
                start = start + xint
                ntoadd[i] += 1; itotal += 1; iadd += 1; nta += 1
                x = rmvsum[i]
                tr && rptl(s, "IADD=", iadd, " NTOADD(", i, ")=", ntoadd[i], " FRACAD(I)=", fracad[i])
                iadd >= itoadd && break
            else
                x = rmvsum[i]
            end
        end
    end
    return itotal
end

"""
    svs_svestb!(s, i1)

SVESTB (base/svestb.f): give tree records SVS objects. `i1 = 0` (SVSTART) places every live record's IFIX(PROB) objects
plus the fractional lottery, then the inventory DEAD records' (IREC2..MAXTRE, PROB·FINTM/FINT) as snags through
SVSNAD(IY(1),…,0); `i1 = 1` (gradd.f:235, after ESNUTR) places objects only for the records established THIS cycle
(ITARGN = ICYC − IESCYC = 0 from IDTREE = IDCMP1 + ICYC·10000 + n) — yet every subplot whose PROB total exceeds its live
objects still draws its lottery START (svestb.f:224-229). Placement: two passes when the list was empty (NN = 2),
SVGTPT's two draws per object, and the SVOBOL overlap retry (≤ 40) only on pass 1 and only for a new record or a
non-empty list (svestb.f:323-324).
"""
function svs_svestb!(s::StandState, i1::Integer; icyc::Integer = Int(s.control.cycle) + 1)
    dbg_any(s) && _tr_svestb_head(s, i1, icyc)
    sv = s.svs; sv isa SVSState || return nothing
    tr = dbg(s, "SVESTB", icyc)
    t = s.trees; itrn = t.n
    fac = sv.imetric == 0 ? _SVS_DIAI_FACTOR : _SV_INtoM * 0.5f0
    # An object may still point behind the list, at a record that is gone: the arrays are MAXTRE and MAXPLT long
    # (svestb.f:73-83), its counts are never read.
    nrec = itrn; for k in 1:sv.nsvobj; sv.iobjtp[k] == 1 && (nrec = max(nrec, Int(sv.is2f[k]))); end
    nplt = max(sv.isvinv, nrec == 0 ? 0 : maximum(Int(t.plot_id[i]) for i in 1:nrec))
    kode = -1                                                            # SVESTB's local KODE, unset at entry
    if itrn > 0
        ppp = zeros(Float32, nplt + 1); iplcnt = zeros(Int, nplt + 1)
        nobts = zeros(Int, nrec); ntoadd = zeros(Int, nrec); fracad = zeros(Float32, itrn); itargn = fill(-1, itrn)
        @inbounds for ii in 1:itrn                                       # svestb.f:91-98
            i = Int(t.plot_id[ii])
            ppp[i] = sv.imetric == 0 ? t.tpa[ii] + ppp[i] : (t.tpa[ii] / _SV_ACRtoHA) + ppp[i]
        end
        tppp = 0f0; for ii in 1:sv.isvinv; tppp = ppp[ii] + tppp; end
        @inbounds for k in 1:sv.nsvobj                                   # svestb.f:104-119
            ii = sv.is2f[k]
            (ii > 0 && sv.iobjtp[k] == 1) || continue
            ip = Int(t.plot_id[ii]); ip > 0 && (iplcnt[ip] += 1)
            nobts[ii] += 1
        end
        itotal = 0; iescyc0 = 0
        @inbounds for i in 1:itrn                                        # svestb.f:126-160
            id = Int(t.tree_id[i])
            if id < 20000000                                             # IDCMP2
                iescyc = id - 10000000                                   # IDCMP1
                iescyc = (iescyc - rem(iescyc, 10000)) ÷ 10000
                itargn[i] = icyc - iescyc
            else
                iescyc = iescyc0
            end
            iescyc0 = iescyc
            tr && rptl(s, "I=", i, " IESCYC=", iescyc, " ITARGN", itargn[i], " IDTREE = ", id)
            if i1 == 0 || itargn[i] == 0
                xm = sv.imetric == 0 ? t.tpa[i] : t.tpa[i] / _SV_ACRtoHA
                if Float32(nobts[i]) < xm
                    Float32(nobts[i]) <= xm - 1f0 && (ntoadd[i] = _ifix(xm - Float32(nobts[i])))
                    fracad[i] = xm - Float32(nobts[i]) - Float32(ntoadd[i])
                else
                    fracad[i] = 0f0
                end
            end
            itotal = ntoadd[i] + itotal + nobts[i]
        end
        tr && rptl(s, "NONFRACTIONAL TOTAL TO HAVE=", Float32(sum(ntoadd)), itotal)
        recs = collect(1:itrn)
        _svestb_lottery!(s, sv, recs, ppp, iplcnt, ntoadd, fracad, itotal, tppp, i1, itargn, tr)
        tr && _tr_svestb_need(s, ntoadd, nobts)
        nn = sv.nsvobj == 0 ? 2 : 1                                      # svestb.f:291-295
        for ii in 1:nn, i in 1:itrn                                      # svestb.f:297-372
            np = ntoadd[i]
            np > 0 || continue
            ipt = Int(t.plot_id[i])
            diai = t.dbh[i] * fac
            for _ in 1:np
                ncks = 0
                x = 0f0; y = 0f0
                while true
                    (x, y) = _svgtpt(s, sv, ipt)
                    sv.nsvobj == 0 && break
                    (ii == 1 && (itargn[i] != 0 || nn == 1)) || break
                    kode = _svs_overlaps(sv, s, x, y, diai, ipt, kode)
                    kode == 1 || break
                    ncks += 1
                    ncks > 40 && break
                end
                _svs_newobj!(sv, x, y, i, 1) || (_svs_full!(s; start = icyc == 0); return nothing)   # svestb.f:356-362: RETURN (skips :468-716)
                ntoadd[i] -= 1
            end
        end
    end
    (tr && itrn > 0) && _tr_svestb_end(s, sv, ntoadd)
    if i1 == 0                                                           # svestb.f:468-478
        sv.ndead = 0; fill!(sv.istatus, 0)
        sv.ncwd = 0; fill!(sv.cwddia, 0f0)
        _svestb_dead!(s, sv)
    end
    return nothing
end

# svestb.f:482-716 — the inventory dead records (IREC2 < MAXTP1 only at SVSTART; fvs.f:352 then purges them). PPP is
# PROB·(FINTM/FINT) (NOTRE expanded the dead PROB by FINT/FINTM, notre.f:119-124; jl keeps it unexpanded, so expand then
# undo in single precision). Placement: two passes, no overlap test (NN = 2 ≠ 1), the objects are created with IOBJTP 0
# and handed to SVSNAD(IY(1),ISNADD,ITOTAL,0) to become snags.
function _svestb_dead!(s::StandState, sv::SVSState)
    t = s.trees; nd = Int(t.ndead)
    nd > 0 || return nothing
    fac = sv.imetric == 0 ? _SVS_DIAI_FACTOR : _SV_INtoM * 0.5f0
    c = s.control
    fint = c.growth_fint; fintm = c.growth_fintm
    recs = Int[_svs_dead_rec(t, k) for k in 1:nd]                        # IREC2..MAXTRE
    nplt = max(sv.isvinv, maximum(Int(t.plot_id[r]) for r in recs))
    ppp = zeros(Float32, nplt + 1); iplcnt = zeros(Int, nplt + 1)
    ntoadd = zeros(Int, nd); fracad = zeros(Float32, nd); nobts = zeros(Int, nd)
    pr = Float32[dead_prob(s, r, t.n) * (fintm / fint) for r in recs]   # PROB(II)·(FINTM/FINT)
    for k in 1:nd
        i = Int(t.plot_id[recs[k]])
        ppp[i] = sv.imetric == 0 ? pr[k] + ppp[i] : (pr[k] / _SV_ACRtoHA) + ppp[i]
    end
    tppp = 0f0; for ii in 1:sv.isvinv; tppp = ppp[ii] + tppp; end
    itotal = 0
    for k in 1:nd                                                        # svestb.f:516-535 (I1 = 0)
        xm = sv.imetric == 0 ? pr[k] : pr[k] / _SV_ACRtoHA
        if Float32(nobts[k]) < xm
            Float32(nobts[k]) <= xm - 1f0 && (ntoadd[k] = _ifix(xm - Float32(nobts[k])))
            fracad[k] = xm - Float32(nobts[k]) - Float32(ntoadd[k])
        else
            fracad[k] = 0f0
        end
        itotal = ntoadd[k] + itotal + nobts[k]
    end
    # the lottery indexes the dead records by their position in IREC2..MAXTRE; t.plot_id/t.dbh are read through recs
    itotal = _svestb_lottery_dead!(s, sv, recs, ppp, iplcnt, ntoadd, fracad, itotal, tppp)
    isnadd = Int[]
    for _ in 1:2, k in 1:nd                                              # svestb.f:630-711 (NN = 2, no overlap test)
        np = ntoadd[k]
        np > 0 || continue
        r = recs[k]
        ipt = Int(t.plot_id[r])
        for _ in 1:np
            (x, y) = _svgtpt(s, sv, ipt)
            _svs_newobj!(sv, x, y, r, 0) || (_svs_full!(s; start = true); return nothing)   # svestb.f:694-700: RETURN before SVSNAD
            push!(isnadd, sv.nsvobj)
            ntoadd[k] -= 1
        end
    end
    _svsnad!(s, sv, Int(current_cycle_year(s)), isnadd, itotal, 0; icyc = 0)   # svestb.f:713-714 SVSNAD(IY(1),…)
    return nothing
end

# The dead-record lottery (svestb.f:540-626): the same systematic sampling over positions 1..nd of IREC2..MAXTRE.
function _svestb_lottery_dead!(s::StandState, sv::SVSState, recs::Vector{Int}, ppp, iplcnt, ntoadd, fracad,
                               itotal::Int, tppp::Float32)
    t = s.trees; nd = length(recs); tr = dbg(s, "SVESTB", 0); i0 = variant_maxtre(s.variant) - nd   # record I = IREC2 + k - 1
    rmvsum = zeros(Float32, nd)
    for iplt in 1:sv.isvinv
        tr && rptl(s, "--------------ADD IPLT=", iplt, "----------------")
        fill!(rmvsum, 0f0)
        ntr = Int[k for k in 1:nd if Int(t.plot_id[recs[k]]) == iplt]
        n = length(ntr)
        n == 0 && continue
        key = Float32[t.dbh[recs[k]] for k in ntr]
        ord = collect(Int32, 1:n)
        _rdpsrt!(key, ord; lseq = false)
        srt = Int[ntr[Int(ord[k])] for k in 1:n]
        ix = srt[1]; rmvsum[ix] = fracad[ix]
        tr && rptl(s, "RMVSUM(", i0 + ix, ")=", rmvsum[ix])
        for k in 2:n; i = srt[k]; rmvsum[i] = fracad[i] + rmvsum[ix]; ix = i; end
        nta = 0; for k in 1:n; nta = ntoadd[srt[k]] + nta; end
        toadd = ppp[iplt] - Float32(iplcnt[iplt]) - Float32(nta)          # svestb.f:590
        toadd <= 0f0 && continue
        itoadd = _ifix(toadd) + 1
        xint = rmvsum[srt[n]] / toadd
        x = svrann!(s.rng)                                               # svestb.f:594
        start = xint * x; x = 0f0; iadd = 0
        nta = nta + iplcnt[iplt]
        for k in 1:n
            Float32(itotal) >= tppp && return itotal                     # GOTO 230
            Float32(nta) >= ppp[iplt] && break                           # GOTO 220
            i = srt[k]
            if start > x && start < rmvsum[i]
                start = start + xint
                ntoadd[i] += 1; itotal += 1; iadd += 1; nta += 1
                x = rmvsum[i]
                iadd >= itoadd && break
            else
                x = rmvsum[i]
            end
        end
    end
    return itotal
end

# FMVINIT HTX(KSP,1:4) as FMSNGHT reads it (the FFE's seeded/SNAGBRK table when FFE is on, else the variant's
# {v}/fmvinit.f defaults — FMVINIT runs in every build, fminit.f, whether or not FMIN is used).
function _svs_htx(s::StandState, sp::Integer)::NTuple{4,Float32}
    fs = s.fire
    (fs !== nothing && !isempty(fs.params.snag_htx)) && return get(fs.params.snag_htx, Int32(sp), (0f0, 0f0, 0f0, 0f0))
    # SO: FMVINIT leaves HTX = −1 and SVSTART's SNGCOE (so/fmcba.f:936-976) sets 1/0/1/0 (California) or 1 (Oregon)
    s.variant isa SouthCentralOregon && return _svs_so_ca(s) ? (1f0, 0f0, 1f0, 0f0) : (1f0, 1f0, 1f0, 1f0)
    h = fmvinit_snag_htx(s.variant, s.coef, sp)
    h !== nothing && return h
    (s.variant isa Southern || s.variant isa CentralStates) && return (0f0, 0f0, 0f0, 0f0)   # sn/cs fmvinit.f HTX 0
    error("SVS snag aging: FMVINIT HTX defaults for $(nameof(typeof(s.variant))) without an FMIN block are missing from fmvinit_snag_htx")
end

# FMSNGHT (fire/vbase/fmsnght.f) for one SVSNAGE year: CASE('CI') WP/RC stop at 75 %; CASE('PN','WC','BM','EC','OP') and
# SO's Oregon forests (KODFOR not 505/506/509/511/701/514) call FMR6HTLS — one RANN per call (the SVSNAGE RANNGET/RANNPUT
# bracket rolls it back) — and lose that fraction X2 a year unless HTX(KSP,·) is outside [0.99, 1.01]; AK and everything
# else take CASE DEFAULT. NYRS = the FFE common (svs nyrs).
function _svs_fmsnght(s::StandState, sv::SVSState, ksp::Integer, htd::Float32, htcurr::Float32, ihrd::Integer)::Float32
    r6 = _snag_r6htls(s)
    x2 = 0f0
    if r6 !== :none                                                      # fmsnght.f:75 / :91 CALL FMR6HTLS(KSP,X2)
        y = rann!(s.rng); x2 = r6_htls(r6, Int(ksp), y); tr_real(() -> _tr_r6htls(s, r6, Int(ksp), x2, y), s)
    end
    htx = _svs_htx(s, ksp)
    i1, i2, sftmult = ihrd == 1 ? (1, 2, 1f0) : (3, 4, _snag_htxsft(s.variant))
    htr1 = _snag_htr1(s.variant); htr2 = _snag_htr2(s.variant)
    nyrs = sv.nyrs
    if r6 !== :none                                                      # fmsnght.f:74-89 / :91-108
        i = htcurr > 0.5f0 * htd ? i1 : i2
        htr = htcurr > 0.5f0 * htd ? htr1 : htr2
        htsnew = (htx[i] > 1.01f0 || htx[i] < 0.99f0) ? htcurr * _svs_powi(1f0 - htr * htx[i] * sftmult, nyrs) :
                                                        htcurr * _svs_powi(1f0 - x2, nyrs)
    elseif s.variant isa CentralIdaho && (ksp == 1 || ksp == 6)
        htsnew = htcurr > 0.75f0 * htd ? htcurr * _svs_powi(1f0 - htr1 * htx[i1] * sftmult, nyrs) : htcurr
    elseif htcurr > 0.5f0 * htd
        htsnew = htcurr * _svs_powi(1f0 - htr1 * htx[i1] * sftmult, nyrs)
    else
        htsnew = htcurr * _svs_powi(1f0 - htr2 * htx[i2] * sftmult, nyrs)
    end
    htsnew < 1.5f0 && (htsnew = 0f0)                                     # fmsnght.f:164
    return htsnew
end

# SO on a California forest without FFE: SVSTART's SNGCOE (vbase/svstart.f:131-135 → so/fmcba.f:893-940) gives the
# California FALLX/ALLDWN/DECAYX/HTX in place of the Oregon (fire_species_props.csv) values. With FFE, FMCBA has already put
# them in the override dicts (_so_snag_params!).
_svs_so_ca(s::StandState) = s.variant isa SouthCentralOregon && !_svs_lfmon(s) &&
                            _so_sngcoe_california(Int(s.plot.user_forest_code))

# FMSNGDK (fire/vbase/fmsngdk.f) years-to-soft with DECAYX (SNAGDCAY override when FFE is on); XMOD = SVHABT = 1.
function _svs_fmsngdk(s::StandState, ksp::Integer, d::Float32)::Float32
    dcx = _svs_so_ca(s) ? 999f0 : coef_col(s.coef, :snag_decayx)[ksp]
    s.fire !== nothing && (dcx = get(s.fire.params.snag_decayx_ovr, Int32(ksp), dcx))
    tr_real(() -> _tr_fmsngdk(s, Int(ksp), d), s)
    return _snag_dktime(s, Int(ksp), d, dcx)
end

_svs_burnyr(s::StandState)::Int = s.fire === nothing ? -1 : Int(s.fire.burnyr)

# FMSFALL ({v}/fmsfall.f) for one SVS snag-year: (DFALLN, RSOFT, RSMAL). The post-burn RSOFT/RSMAL need FFE's PB*
# parameters and IYR−BURNYR < PBTIME (fmsfall.f:22-38).
function _svs_fmsfall(s::StandState, iyr::Integer, ksp::Integer, d::Float32, origden::Float32, denttl::Float32,
                      burnyr::Integer)
    denttl <= 0f0 && return (0f0, 0f0, 0f0)
    coef = s.coef; fs = s.fire
    fx, ad = _svs_so_ca(s) ? _so_sngcoe_ca_fall(ksp) : (coef_col(coef, :snag_fallx)[ksp], coef_col(coef, :snag_alldwn)[ksp])
    rsoft = 0f0; rsmal = 0f0
    if fs !== nothing
        fx = get(fs.params.snag_fallx_ovr, Int32(ksp), fx); ad = get(fs.params.snag_alldwn_ovr, Int32(ksp), ad)
        p = fs.params
        if Float32(iyr - burnyr) < p.pb_time
            dzero = _FM_NZERO / 50f0
            p.pb_soft > 0f0 && (rsoft = p.pb_soft < 1f0 ? 1f0 - fexp(flog(1f0 - p.pb_soft) / p.pb_time) :
                                                          1f0 - fexp(flog(dzero / denttl) / p.pb_time))
            p.pb_smal > 0f0 && (rsmal = p.pb_smal < 1f0 ? 1f0 - fexp(flog(1f0 - p.pb_smal) / p.pb_time) :
                                                          1f0 - fexp(flog(dzero / denttl) / p.pb_time))
        end
    end
    # R6 FMSFALL: FMR6SDCY/FMR6FALL read the habitat ITYPE and (SO) KODFOR from COMMON, as for the FFE snags (snag.jl)
    dfalln = snag_fall_density(coef, ksp, d, origden, denttl; fallx = fx, alldwn = ad, variant = s.variant,
                               itype = _r6_itype(s), kodfor = Int(s.plot.user_forest_code))
    let fallx = fx; tr_real(() -> _tr_fmsfall(s, Int(iyr), Int(ksp), d, denttl, fallx), s); end
    return (dfalln, rsoft, rsmal)
end

"""
    _svsnage!(s, sv, iyear, idead) -> (sncrdi, sncrto, snht, sndi)

SVSNAGE (base/svsnage.f) for dead slot `idead`, aged from ILYEAR to `iyear`: display crown (0.90/yr) and ratio
(:99-118); per year after death the FALL pass (:150-317 — FMSFALL for the cohort SPROBS, the post-burn PBFALL floor,
one SVRANN fall draw for a standing snag with FALRATE > 0 and a second for the felling angle, the cohort recount); a
standing snag then loses height (FMSNGHT, NYRS power), ages its status and softens (FMSNGDK) (:322-413); a fallen one
greys and shrinks 0.1"/yr (0.11 soft) (:450-521). A salvaged snag (negative ISTATUS) ages on |ISTATUS|.
"""
function _svsnage!(s::StandState, sv::SVSState, iyear::Integer, idead::Integer; icyc::Integer = Int(s.control.cycle))
    sv.ndead == 0 && return (0f0, 0f0, 0f0, 0f0)                         # svsnage.f:72
    sv.istatus[idead] == 0 && return (0f0, 0f0, 0f0, 0f0)                # :80-86
    itidif = iyear > sv.iyrcod[idead] ? iyear - sv.iyrcod[idead] : 0
    snht = sv.snglen[idead]; sndi = sv.sngdia[idead]
    sncrdi = sv.crndia[idead] * _svs_powi(0.90f0, itidif)
    if icyc == 0
        sncrto = sv.crnrto[idead]
    elseif snht > 0.5f0
        sncrto = (sv.olen[idead] / snht) * (sv.crnrto[idead] * 0.01f0 - 1f0) + 1f0
        sncrto = sncrto * 100f0
    else
        sncrto = 0f0
    end
    (sncrto <= 0f0 || sncrdi <= 0f0) && (sncrdi = 0f0; sncrto = 0f0)
    (iyear <= sv.ilyear || itidif <= 0) && return (sncrdi, sncrto, snht, sndi)   # :127
    ksp = sv.isnsp[idead]
    ldown = sv.falldir[idead] != -1f0
    istmlt = sv.istatus[idead] < 0 ? -1 : 1
    sv.istatus[idead] *= istmlt
    tr = dbg(s, "SVSNAGE", icyc); falrate = 0f0; ran = false
    if !ldown || sv.sprobs[idead, 3] > 0f0                               # :153-319 fall pass
        burnyr = _svs_burnyr(s)
        for icuryr in (sv.ilyear + 1):iyear
            sv.iyrcod[idead] >= icuryr && continue
            (sv.falldir[idead] != -1f0 && sv.sprobs[idead, 3] == 0f0) && break
            denttl = (sv.falldir[idead] != -1f0 && sv.sprobs[idead, 2] == 0f0) ? 1f0 : sv.sprobs[idead, 2]
            dfalln, rsoft, rsmal = _svs_fmsfall(s, icuryr, ksp, sv.sngdia[idead], sv.sprobs[idead, 1], denttl, burnyr)
            tr && rpt(s, "(' ','IN SVSNAGE, IDEAD=',I4,', RSOFT=',F6.3,', RSMAL=',F6.3,', DFALLN=',F6.3,', ORIGDEN=',F6.3)", idead, rsoft, rsmal, dfalln, sv.sprobs[idead, 1])
            if (icuryr - burnyr) == 1                                    # :209-222
                sv.pbfall[idead] = sv.istatus[idead] == 4 ? rsoft : 0f0
                if s.fire !== nothing && sv.sngdia[idead] < s.fire.params.pb_size
                    sv.pbfall[idead] = rsmal
                    sv.istatus[idead] == 4 && (sv.pbfall[idead] = max(rsoft, rsmal))
                end
            end
            fallnum = dfalln
            if s.fire !== nothing && Float32(icuryr - burnyr) <= s.fire.params.pb_time && sv.iyrcod[idead] <= burnyr
                fallnum < sv.pbfall[idead] * sv.sprobs[idead, 2] && (fallnum = sv.pbfall[idead] * sv.sprobs[idead, 2])
            end
            ran = true
            falrate = sv.sprobs[idead, 2] > 0f0 ? fallnum / sv.sprobs[idead, 2] : 0f0
            if sv.sprobs[idead, 3] > 0f0                                 # :270-277
                expfall = fallnum / sv.sprobs[idead, 1]
                sv.sprobs[idead, 3] = sv.sprobs[idead, 3] > expfall ? sv.sprobs[idead, 3] - expfall : 0f0
            end
            if falrate > 0f0 && sv.falldir[idead] == -1f0                # :287-317
                x = svrann!(s.rng)
                if x < falrate
                    x1 = x
                    x = svrann!(s.rng)
                    sv.falldir[idead] = Float32(_ifix(360f0 * x + 0.5f0))
                    tr && rpt(s, "(' ','IN SVSNAGE (1070), ICURYR:',I4,', X1=',F5.3,', FELLED SNAG:',I4)", icuryr, x1, idead)
                end
                if sv.falldir[idead] >= 0f0
                    xprob = 0f0
                    for j in 1:sv.ndead
                        (sv.oidtre[j] == sv.oidtre[idead] && sv.iyrcod[j] == sv.iyrcod[idead] &&
                         sv.falldir[j] == -1f0) && (xprob += 1f0)
                    end
                    for j in 1:sv.ndead
                        (sv.oidtre[j] == sv.oidtre[idead] && sv.iyrcod[j] == sv.iyrcod[idead]) && (sv.sprobs[j, 2] = xprob)
                    end
                end
            end
        end
    end
    if sv.falldir[idead] == -1f0                                         # :330-413 standing
        save = rannget(s.rng)                                            # RANNGET/RANNPUT bracket (:331/:405)
        for icuryr in max(sv.ilyear + 1, sv.iyrcod[idead] + 1):iyear
            htsnew = _svs_fmsnght(s, sv, ksp, sv.olen[idead], sv.snglen[idead], sv.istatus[idead] == 4 ? 0 : 1)
            snht = htsnew; sv.snglen[idead] = htsnew
            st = sv.istatus[idead]
            if st == 1 || st == 2
                sv.istatus[idead] = itidif < 2 ? 2 : 3
            elseif 90 <= st <= 92
                if itidif < 2
                elseif itidif < 3; sv.istatus[idead] = 91
                elseif itidif < 5; sv.istatus[idead] = 92
                elseif itidif < 6; sv.istatus[idead] = 3
                else;              sv.istatus[idead] = 4
                end
            elseif st == 5
                itidif >= 2 && (sv.istatus[idead] = 6)
            end
            if sv.istatus[idead] != 4                                    # :398-403
                dktime = _svs_fmsngdk(s, ksp, sv.sngdia[idead])
                Float32(icuryr - sv.iyrcod[idead]) >= dktime && (sv.istatus[idead] = 4)
            end
        end
        rannput!(s.rng, save)
        sv.sngdia[idead] = sv.odia[idead]; sndi = sv.odia[idead]          # :411-412
    end
    tr && _tr_svsnage(s, sv, iyear, idead, icyc, falrate, ran)
    if sv.falldir[idead] >= 0f0                                          # :450-521 fallen
        if istmlt == 1
            sv.istatus[idead] <= 2 && (sv.istatus[idead] = 3)
            sv.istatus[idead] == 90 && (sv.istatus[idead] = 91)
        end
        (sv.istatus[idead] == 1 || sv.istatus[idead] == 2) && (sv.istatus[idead] = itidif < 2 ? 2 : 3)
        if sv.istatus[idead] == 5 && itidif >= 2
            sv.istatus[idead] = 6
        elseif 90 <= sv.istatus[idead] <= 92
            if itidif < 2
            elseif itidif < 3; sv.istatus[idead] = 91
            elseif itidif < 5; sv.istatus[idead] = 92
            elseif itidif < 6; sv.istatus[idead] = 3
            else;              sv.istatus[idead] = 4
            end
        end
        rate = sv.istatus[idead] == 4 ? 0.11f0 : 0.1f0
        sndi = sv.odia[idead] - rate * Float32(itidif)
        sndi < 0f0 && (sndi = 0f0)
        sv.sngdia[idead] = sndi
        snht = sv.olen[idead] * sndi / sv.odia[idead]
        snht > sv.snglen[idead] && (snht = sv.snglen[idead])
        sv.snglen[idead] = snht
    end
    sv.istatus[idead] *= istmlt
    return (sncrdi, sncrto, snht, sndi)
end

"""
    _svsnad!(s, sv, iyear, isnadd, nsngs, iswtch; icyc)

SVSNAD (base/svsnad.f): turn the objects listed in `isnadd` (IOBJTP 0 / −1 standing yard-loss / −2 downed / −3
crown-only) into snags in the dead list. ENOUGH-ROOM branch (:151-301): the first ISTATUS = 0 slots take the objects from
the END of ISNADD backward; dims from the record (DBH, HT, ICR, CRWDTH, IDTREE); FALLDIR −1 unless −2/−3 (an SVRANN
felling angle); ISTATUS 5 (fire, ISWTCH 1), 90 (WWPB, 3), else 2 for −1 and 1 otherwise; IYRCOD = IYEAR at ICYC 0 or
for fire/cuts, else IY(ICYC+1)−1; an inventory dead record (ICYC 0) backdates by IMC (7: MAX(IFIX(FINTM·.7),1), status 3;
9: IFIX(FINTM+2), status 4) and grows OLEN/CRNDIA back by HRATE/YHFHT (:227-272). Then compaction (not for fire), and the
SPROBS cohort counts (:762-796). The NOT-ENOUGH-ROOM branch (NDEAD+NSNGS > MXDEAD, :303-704) reads FVS's stale local
IBACK and an IS2F it has already overwritten — `_svsnad_noroom!`.
"""
# ICYC = 0 inventory-dead backdating of slot IDEAD (svsnad.f:227-273 / :427-470 / :640-700): IMC 7 ⇒ recent (died
# MAX(IFIX(FINTM·.7),1) yr back, ISTATUS 3), IMC 9 ⇒ older (IFIX(FINTM+2) yr, ISTATUS 4); OLEN/CRNDIA un-decayed.
function _svsnad_backdate!(sv::SVSState, idead::Int, imc::Int, iyear::Integer, fintm::Float32,
                           trs = nothing, kdead::Int = idead)
    if imc == 7
        sv.iyrcod[idead] -= max(_ifix(fintm * 0.7f0), 1); sv.istatus[idead] = 3
    elseif imc == 9
        sv.iyrcod[idead] -= _ifix(fintm + 2f0); sv.istatus[idead] = 4
    end
    xhmod = 1f0                                                  # SVHABT
    sp = sv.isnsp[idead]
    hrate = sp <= 3 ? 0.9f0 : sp <= 9 ? 1.1f0 : 1.0f0              # svinit.f HRATE/YHFHTH/YHFHTS
    if sv.istatus[idead] == 4
        hrate2 = 2f0; y = sp <= 3 ? 33f0 : sp <= 9 ? 27f0 : 30f0
    else
        hrate2 = 1f0; y = sp <= 3 ? 16f0 : sp <= 9 ? 13f0 : 14f0
    end
    itidif = iyear - sv.iyrcod[idead]
    trs === nothing || rpt(trs, "(/ ' ',T5,'ADDING REC FOR INITIAL TREELIST SNAG:',/,' ',T8,'IDEAD=',I4,', IYRCOD=',I4,', ITIDIF=',I2,/,' ',T8,'BEFORE BACKDATING, ODIA=',F4.1,', OLEN=',F5.1)",
                          kdead, sv.iyrcod[idead], itidif, sv.odia[idead], sv.olen[idead])
    sv.snglen[idead] = sv.olen[idead]
    if itidif > 0
        factor = (1f0 - 0.0228f0 * xhmod * hrate * hrate2)
        if _svs_powi(factor, itidif) > 0.5f0
            sv.olen[idead] = sv.olen[idead] / _svs_powi(factor, itidif)
        else
            sv.olen[idead] = sv.olen[idead] / (0.5f0 * fpow(factor, max(0f0, Float32(itidif) - y)))
        end
    end
    trs === nothing || rpt(trs, "(' ',T8,'AFTER BACKDATING, OLEN=',F5.1,',SNGLEN=',F5.1)", sv.olen[idead], sv.snglen[idead])
    sv.crndia[idead] = sv.crndia[idead] / _svs_powi(0.90f0, itidif)
    return nothing
end

# ICR(R): a tree that survived a fire of this cycle with a scorched crown carries it as -FMICR until the next CROWN (fmkill.f:94), so that
# its snag has no crown in the pictures (svsnage.f:113)
function _svs_icr(s::StandState, r::Integer)
    byp = s.fire === nothing ? nothing : s.fire.crown_bypass
    byp !== nothing && r <= length(byp) && byp[r] != 0 && return -Float32(byp[r])
    return Float32(s.trees.crown_pct[r])
end

# One new snag slot IDEAD from object K = ISNADD(NSNGS−ISNAG) (svsnad.f:160-299 enough room; identical first-fill
# loop of the not-enough-room branch, :330-470). R = IS2F(K) is the dying tree record.
function _svsnad_fill!(s::StandState, sv::SVSState, idead::Int, k::Int, iyear::Integer, iswtch::Integer,
                       iyoftd::Int, icyc::Integer, fintm::Float32)
    t = s.trees
    r = sv.is2f[k]
    sv.isnsp[idead] = Int(t.species[r])
    for z in 1:4; sv.sngcnwt[idead, z] = t.ffe_crownw[z, r]; end     # :185, :196
    if sv.iobjtp[k] == -3                                            # :163-188 crown-only fallen piece
        sv.istatus[idead] = 1
        x = svrann!(s.rng)
        sv.falldir[idead] = Float32(_ifix(360f0 * x + 0.5f0))
        sv.crnrto[idead] = 99f0
        sv.olen[idead] = t.height[r] * _svs_icr(s, r) * 0.01f0
        sv.snglen[idead] = sv.olen[idead]
        chpos = t.height[r] - sv.olen[idead]
        sv.xsloc[k] = sv.xsloc[k] + chpos * fsin(sv.falldir[idead] * 0.0174532778f0)
        sv.ysloc[k] = sv.ysloc[k] + chpos * fcos(sv.falldir[idead] * 0.0174532778f0)
        sv.odia[idead] = t.dbh[r] * sv.olen[idead] / t.height[r]
        sv.sngdia[idead] = sv.odia[idead]
        sv.crndia[idead] = _svs_crwdth(s, r)
        sv.oidtre[idead] = Int(t.tree_id[r])
    else                                                             # :189-220
        sv.olen[idead] = t.height[r]; sv.snglen[idead] = sv.olen[idead]
        sv.odia[idead] = t.dbh[r]; sv.sngdia[idead] = sv.odia[idead]
        sv.crnrto[idead] = _svs_icr(s, r)
        sv.crndia[idead] = _svs_crwdth(s, r)
        sv.oidtre[idead] = Int(t.tree_id[r])
        if sv.iobjtp[k] == -2
            x = svrann!(s.rng)
            sv.falldir[idead] = Float32(_ifix(360f0 * x + 0.5f0))
        else
            sv.falldir[idead] = -1f0
        end
        sv.istatus[idead] = iswtch == 1 ? 5 : iswtch == 3 ? 90 : (sv.iobjtp[k] == -1 ? 2 : 1)
    end
    sv.iyrcod[idead] = iyoftd
    icyc == 0 && _svsnad_backdate!(sv, idead, Int(t.mort_code[r]), iyear, fintm, dbg(s, "SVSNAD", icyc) ? s : nothing)   # :227-273
    sv.is2f[k] = idead
    sv.iobjtp[k] = 2
    sv.ndead += 1
end

# SVSNAD's not-enough-room branch (svsnad.f:302-704): ISNADD sorted ASCENDING by ADDSCO = DBH²·HT (RDPSRT .FALSE. +
# in-place reversal), the largest go into the open slots (first-fill loop :330-470), every occupied slot is aged by
# SVSNAGE (ILYEAR := IYEAR) and listed in INDEX ascending by SNASCO = SNDI²·SNHT, then each remaining add (largest
# first) replaces the smallest snag it out-scores — taking the slot over and zeroing the replaced snag's object via
# IBACK (:524-528, :629-631). INDEX/IBACK/SNASCO are svsnad.f stack locals: entries this call never set (INDEX past IX,
# IBACK of a slot without a snag object, ISNADD(0) at ICYC = 0) are undefined in FVS; see below for what FVSjl does there.
function _svsnad_noroom!(s::StandState, sv::SVSState, iyear::Integer, isnadd::Vector{Int}, nsngs::Integer,
                         iswtch::Integer, iyoftd::Int, icyc::Integer, fintm::Float32)
    t = s.trees
    tr = dbg(s, "SVSNAD", icyc); nobj2() = count(k -> sv.iobjtp[k] == 2, 1:sv.nsvobj)
    tr && rptl(s, "SVSNAD1NDEAD=", sv.ndead, "DEADOBJECTS=", nobj2())
    key = Vector{Float32}(undef, nsngs)
    @inbounds for i in 1:nsngs                                           # :144-147 ADDSCO
        r = sv.is2f[isnadd[i]]
        key[i] = t.dbh[r] * t.dbh[r] * t.height[r]
    end
    ord = collect(Int32, 1:nsngs)
    _rdpsrt!(key, ord; lseq = false)                                     # :321 RDPSRT(NSNGS,ADDSCO,ISNADD,.FALSE.)
    srt = isnadd[ord]; sco = key[ord]
    reverse!(srt); reverse!(sco)                                         # :322-331 ascending
    copyto!(isnadd, 1, srt, 1, nsngs)                                    # sco[j] = ADDSCO(ISNADD(j))
    isnag = 0
    if _SV_MXDEAD > sv.ndead                                             # :333-470 largest into the open slots
        for idead in 1:_SV_MXDEAD
            (sv.istatus[idead] == 0 && nsngs > isnag) || continue
            _svsnad_fill!(s, sv, idead, isnadd[nsngs - isnag], iyear, iswtch, iyoftd, icyc, fintm)
            isnag += 1
        end
    end
    index = zeros(Int, _SV_MXDEAD); snasco = zeros(Float32, _SV_MXDEAD)
    ix = 0
    for idead in 1:_SV_MXDEAD                                            # :477-490
        sv.istatus[idead] > 0 || continue
        (_, _, snht, sndi) = _svsnage!(s, sv, iyear, idead; icyc = icyc)
        ix += 1
        index[ix] = idead
        snasco[idead] = sndi * sndi * snht
    end
    sv.ilyear = Int(iyear)                                               # :492
    nd = sv.ndead
    # INDEX(IX+1..), IBACK of a snag without an object and ISNADD(0) are never set (svsnad.f:503-638, docs/FVS_SOURCE_BUGS.md):
    # only the IX snags of the list are sorted and replaced, no object is blanked, and the last add dates by its own record.
    nd = min(nd, ix)
    key2 = Float32[snasco[index[i]] for i in 1:nd]
    ord2 = collect(Int32, 1:nd)
    _rdpsrt!(key2, ord2; lseq = false)                                   # :503 RDPSRT(NDEAD,SNASCO,INDEX,.FALSE.)
    idx = index[ord2]; reverse!(idx)                                     # :504-513 ascending
    copyto!(index, 1, idx, 1, nd)
    ixt = tr ? nobj2() : 0
    tr && rptl(s, "BETWEENNDEAD=", sv.ndead, "DEADOBJECTS=", ixt)
    iback = fill(-1, _SV_MXDEAD)                                         # −1 = never set this call
    @inbounds for k in 1:sv.nsvobj                                       # :524-528
        sv.iobjtp[k] == 2 && (iback[sv.is2f[k]] = k)
    end
    for idead in 1:_SV_MXDEAD                                            # :530-700
        nsngs > isnag || continue
        j = index[idead]                                                 # 0 past the IX entries set
        j != 0 || continue
        k = isnadd[nsngs - isnag]
        sco[nsngs - isnag] > snasco[j] || continue                       # :532
        r = sv.is2f[k]
        tr && rptl(s, ixt, sv.ndead, "ISNADD(", nsngs - isnag, ")=", k, "INDEX(", idead, ")=", j, "IS2F(", k, ")=", r, "ADDSCO=", sco[nsngs - isnag], "SNASCO=", snasco[j])
        sv.isnsp[j] = Int(t.species[r])
        for z in 1:4; sv.sngcnwt[j, z] = t.ffe_crownw[z, r]; end         # :575, :588
        if sv.iobjtp[k] == -3                                            # :547-584
            sv.istatus[j] == 0 && (sv.ndead += 1; tr && rptl(s, "ADDEDTO", sv.ndead))
            sv.istatus[j] = 1
            x = svrann!(s.rng)
            sv.falldir[j] = Float32(_ifix(360f0 * x + 0.5f0))
            sv.crnrto[j] = 99f0
            sv.olen[j] = t.height[r] * _svs_icr(s, r) * 0.01f0
            sv.snglen[j] = sv.olen[j]
            chpos = t.height[r] - sv.olen[j]
            sv.xsloc[k] = sv.xsloc[k] + chpos * fsin(sv.falldir[j] * 0.0174532778f0)
            sv.ysloc[k] = sv.ysloc[k] + chpos * fcos(sv.falldir[j] * 0.0174532778f0)
            sv.odia[j] = t.dbh[r] * sv.olen[j] / t.height[r]
            sv.sngdia[j] = sv.odia[j]
            sv.crndia[j] = _svs_crwdth(s, r)
            sv.oidtre[j] = Int(t.tree_id[r])
        else                                                             # :586-624 (no fire/WWPB ISTATUS here)
            sv.olen[j] = t.height[r]; sv.snglen[j] = sv.olen[j]
            sv.odia[j] = t.dbh[r]; sv.sngdia[j] = sv.odia[j]
            sv.crnrto[j] = _svs_icr(s, r)
            sv.crndia[j] = _svs_crwdth(s, r)
            sv.oidtre[j] = Int(t.tree_id[r])
            if sv.iobjtp[k] == -2
                x = svrann!(s.rng)
                sv.falldir[j] = Float32(_ifix(360f0 * x + 0.5f0))
            else
                sv.falldir[j] = -1f0
            end
            sv.istatus[j] == 0 && (sv.ndead += 1; tr && rptl(s, "ADDEDTO", sv.ndead))
            sv.istatus[j] = sv.iobjtp[k] == -1 ? 2 : 1
            tr && rptl(s, "DEADOBJECTS=", nobj2())
        end
        sv.is2f[k] = j                                                   # :626-633
        sv.iobjtp[k] = 2
        ib = iback[j]
        1 <= ib <= _SV_MXSVOB && (sv.iobjtp[ib] = 0)
        isnag += 1
        sv.iyrcod[j] = iyoftd
        if icyc == 0                                                     # :637-700 — IMC of the NEXT add's record
            _svsnad_backdate!(sv, j, Int(t.mort_code[nsngs > isnag ? sv.is2f[isnadd[nsngs - isnag]] : r]), iyear, fintm, tr ? s : nothing, idead)
        end
    end
    return nothing
end

function _svsnad!(s::StandState, sv::SVSState, iyear::Integer, isnadd::Vector{Int}, nsngs::Integer, iswtch::Integer;
                  icyc::Integer = Int(s.control.cycle) + 1)
    t = s.trees; c = s.control
    itcyc = icyc == 0 ? 1 : icyc
    (icyc == 0 && iswtch == 0) && (sv.ilyear = iyear)                    # :88
    iyoftd = (icyc == 0 || iswtch == 1 || iswtch == 4) ? Int(iyear) : cycle_year_at(c, itcyc) - 1   # IY(ITCYC+1)−1 (:107-111)
    tr = dbg(s, "SVSNAD", icyc); tr && _tr_svsnad_head(s, sv, iyear, iswtch, icyc, nsngs)
    nsngs == 0 && return nothing
    fintm = c.growth_fintm
    if _SV_MXDEAD - sv.ndead >= nsngs                                    # :152 enough room: fill the open slots in order
        isnag = 0
        for idead in 1:_SV_MXDEAD
            (sv.istatus[idead] == 0 && nsngs > isnag) || continue
            _svsnad_fill!(s, sv, idead, isnadd[nsngs - isnag], iyear, iswtch, iyoftd, icyc, fintm)
            isnag += 1
        end
    else
        _svsnad_noroom!(s, sv, iyear, isnadd, nsngs, iswtch, iyoftd, icyc, fintm)
    end
    tr && _tr_svsnad_mid(s, sv, false)
    iswtch != 1 && (_svs_compact_objs!(sv; drop3 = false); tr && _tr_svsnad_mid(s, sv, true))                 # :725-755
    if icyc == 0                                                         # :762-786 SPROBS(·,1)/(·,3) of the new cohorts
        for idead in 1:sv.ndead
            sv.iyrcod[idead] <= iyear || continue
            xprob = 0f0
            for j in 1:sv.ndead; (sv.oidtre[j] == sv.oidtre[idead] && sv.iyrcod[j] == sv.iyrcod[idead]) && (xprob += 1f0); end
            sv.sprobs[idead, 1] = xprob; sv.sprobs[idead, 3] = 1f0
        end
    else
        for idead in 1:sv.ndead
            sv.iyrcod[idead] >= iyear || continue
            xprob = 0f0
            for j in 1:sv.ndead; (sv.oidtre[j] == sv.oidtre[idead] && sv.iyrcod[j] == sv.iyrcod[idead]) && (xprob += 1f0); end
            sv.sprobs[idead, 1] = xprob; sv.sprobs[idead, 3] = 1f0
        end
    end
    for idead in 1:sv.ndead                                              # :788-796 SPROBS(·,2) standing count
        xprob = 0f0
        for j in 1:sv.ndead
            (sv.oidtre[j] == sv.oidtre[idead] && sv.iyrcod[j] == sv.iyrcod[idead] && sv.falldir[j] == -1f0) && (xprob += 1f0)
        end
        sv.sprobs[idead, 2] = xprob
    end
    tr && _tr_svsnad_end(s, sv, iyear, icyc, nsngs)
    return nothing
end

# Object-list compaction (svsnad.f:725-740 / svout.f:704-720 with `drop3`): drop IOBJTP ≤ 0 or IS2F = 0 objects (and
# SVOUT also 3/5), shifting the kept ones down in order. SVOUT zeroes the moved-from IOBJTP; SVSNAD does not (its stale
# tail entries stay above NSVOBJ, where SVCWD's MXSVOB scans can still see a CWD 4).
function _svs_compact_objs!(sv::SVSState; drop3::Bool)
    iput = 0
    @inbounds for k in 1:sv.nsvobj
        tp = sv.iobjtp[k]
        if tp <= 0 || sv.is2f[k] == 0 || (drop3 && (tp == 3 || tp == 5))
            iput == 0 && (iput = k)
        elseif iput > 0 && iput < k
            sv.is2f[iput] = sv.is2f[k]; sv.xsloc[iput] = sv.xsloc[k]; sv.ysloc[iput] = sv.ysloc[k]
            sv.iobjtp[iput] = sv.iobjtp[k]
            drop3 && (sv.iobjtp[k] = 0)
            iput += 1
        end
    end
    iput > 0 && (sv.nsvobj = iput - 1)
    return sv
end

"""
    _svrmov!(s, sv, prob, remove, iswtch, icuryear)

SVRMOV (base/svrmov.f): match the object list to the post-event PROB. Per record NOBTS live objects vs NTOADD =
IFIX(PROB − RMV) (RMV = 0 for cuts, ISWTCH 4), the fractional remainders allotted by a per-plot lottery (one SVRANN per
plot, records by SCORE = ISP·1000+DBH descending); NTORMV = NOBTS − NTOADD, deficits reassigned from a same-species
neighbour within 25 % DBH (:337-412) — for cuts an unmatched deficit gets NEW objects (:421-483); one SVRANN SCORE per
record still to lose objects (:491-498); then in object order a cut (4) splits CTCRWN−DSNG (cut, 3) / CTCRWN (downed
snag, −2) / SSNG+CTCRWN (standing snag, −1) / else cut, SCORE+1 per object (:512-534), any other event marks IOBJTP 0
(:536-539); the marked objects go to SVSNAD. `prob`/`remove` are per record (length ITRN).
"""
function _svrmov!(s::StandState, sv::SVSState, prob::Vector{Float32}, remove::Vector{Float32}, iswtch::Integer,
                  icuryear::Integer)
    t = s.trees; itrn = t.n; tr = dbg(s, "SVRMOV"); tr && _tr_svrmov_head(s, iswtch)
    fac = sv.imetric == 0 ? _SVS_DIAI_FACTOR : _SV_INtoM * 0.5f0
    kode = -1                                                            # SVRMOV's local KODE, unset at entry
    nplt = max(sv.isvinv, itrn == 0 ? 0 : maximum(Int(t.plot_id[i]) for i in 1:itrn))
    wpp = zeros(Float32, nplt + 1); ppp = zeros(Float32, nplt + 1)
    score = zeros(Float32, itrn)
    @inbounds for ii in 1:itrn                                           # :106-116
        score[ii] = Float32(t.species[ii]) * 1000f0 + t.dbh[ii]
        i = Int(t.plot_id[ii])
        if sv.imetric == 0
            wpp[i] = remove[ii] + wpp[i]; ppp[i] = prob[ii] + ppp[i]
        else
            wpp[i] = (remove[ii] / _SV_ACRtoHA) + wpp[i]; ppp[i] = (prob[ii] / _SV_ACRtoHA) + ppp[i]
        end
    end
    ntoadd = zeros(Int, itrn); fracad = zeros(Float32, itrn); nobts = zeros(Int, itrn)
    @inbounds for k in 1:sv.nsvobj                                       # :138-147
        (sv.iobjtp[k] == 1 && 0 < sv.is2f[k] <= itrn) && (nobts[sv.is2f[k]] += 1)          # a higher number counts in FVS for a record that is not there (NOBTS has MAXTRE places)
    end
    @inbounds for i in 1:itrn                                            # :151-183
        rmv = iswtch == 4 ? 0f0 : remove[i]
        xm = sv.imetric == 0 ? prob[i] - rmv : (prob[i] - rmv) / _SV_ACRtoHA
        if xm >= 0f0
            xm + 1f0 > 0f0 && (ntoadd[i] = _ifix(xm))
            fracad[i] = xm - Float32(ntoadd[i])
            fracad[i] < 0.00001f0 && (fracad[i] = 0f0)
        else
            fracad[i] = 0f0
        end
    end
    tr && rptl(s, "NONFRACTIONAL TOTAL TO HAVE=", Float32(sum(ntoadd; init = 0)))
    rmvsum = zeros(Float32, itrn)
    for iplt in 1:sv.isvinv                                              # :198-294
        tr && rptl(s, "-------ADD IPLT=", iplt)
        fill!(rmvsum, 0f0)
        ntr = Int[i for i in 1:itrn if Int(t.plot_id[i]) == iplt]
        n = length(ntr)
        n == 0 && continue
        key = Float32[score[i] for i in ntr]                             # RDPSRT(N,SCORE,NTRPLT,.FALSE.)
        ord = collect(Int32, 1:n)
        _rdpsrt!(key, ord; lseq = false)
        srt = Int[ntr[Int(ord[k])] for k in 1:n]
        i1 = srt[1]; rmvsum[i1] = fracad[i1]
        tr && rptl(s, "RMVSUM(", i1, ")=", rmvsum[i1])
        for k in 2:n; i = srt[k]; rmvsum[i] = fracad[i] + rmvsum[i1]; i1 = i; tr && rptl(s, "RMVSUM(", i, ")=", rmvsum[i]); end
        rmvsum[srt[n]] == 0f0 && continue                                # :244
        nta = 0; for k in 1:n; nta = ntoadd[srt[k]] + nta; end
        wrmv = iswtch == 4 ? 0f0 : wpp[iplt]
        toadd = ppp[iplt] - wrmv - Float32(nta)                          # :260
        tr && rptl(s, "N=", n, "TOADD=", toadd, "PPP(IPLT)=", ppp[iplt], "NTA=", nta)
        toadd < 0.001f0 && continue
        itoadd = _ifix(toadd + 0.5f0)
        xint = rmvsum[srt[n]] / toadd
        x = svrann!(s.rng)                                               # :266
        start = xint * x
        tr && rptl(s, "ITOADD=", itoadd, " XINT=", xint, " START=", start)
        x = 0f0; iadd = 0
        for k in 1:n                                                     # :276-292
            i = srt[k]
            tr && rptl(s, "START=", start, " RMVSUM(", i, ")=", rmvsum[i], " X=", x)
            if start > x && start < rmvsum[i]
                start = start + xint
                ntoadd[i] += 1; iadd += 1
                x = rmvsum[i]
                tr && rptl(s, "IADD=", iadd, " NTOADD(", i, ")=", ntoadd[i], " FRACAD(I)=", fracad[i])
                iadd >= itoadd && break
            else
                x = rmvsum[i]
            end
        end
    end
    ntormv = Int[nobts[i] - ntoadd[i] for i in 1:itrn]                   # :298-300
    tr && _tr_svrmov_need(s, nobts, ntoadd, ntormv)
    nt2 = collect(Int32, 1:itrn)
    itrn > 0 && _rdpsrt!(copy(score), nt2; lseq = true)                  # RDPSRT(ITRN,SCORE,NTRPLT,.TRUE.)
    for kk in 1:itrn                                                     # :339-486
        i = Int(nt2[kk])
        ntormv[i] < 0 || continue
        idel = -1; ibot = 0; itop = 0
        matched = false
        while true
            (itop + ibot == 2) && break                                  # :350 → 50
            if idel < 0
                idel = -idel
                (idel + kk > itrn) && (itop = 1)
                itop == 1 && continue
            else
                idel = -(idel + 1)
                (idel + kk < 1) && (ibot = 1)
                ibot == 1 && continue
            end
            ii = Int(nt2[kk + idel])
            ntormv[ii] < 1 && continue                                   # :388
            t.species[ii] == t.species[i] || continue                    # :392
            (min(t.dbh[ii], t.dbh[i]) < max(t.dbh[ii], t.dbh[i]) * 0.75f0) && continue   # :396
            tr && rpt(s, "(' ASSIGN TREE',I4,' DBH=',F7.2,' ISP=',I3,' TO REPRESENT TREE',I4,' DBH=',F7.2,' ISP=',I3)", ii, t.dbh[ii], t.species[ii], i, t.dbh[i], t.species[i])
            ntormv[ii] -= 1; ntormv[i] += 1                              # :406-407
            ntormv[i] < 0 && continue
            matched = true
            break
        end
        matched && continue
        tr && rptl(s, "ADD TREE I=", i, " DBH=", t.dbh[i], " ISP(I)=", Int(t.species[i]), " PROB=", prob[i])
        if ntormv[i] < 0 && iswtch == 4                                  # :421-483 cuts: add the missing objects
            inum = -ntormv[i]; ntormv[i] = 0
            ipt = Int(t.plot_id[i])
            diai = t.dbh[i] * fac
            for _ in 1:inum
                ncks = 0; x = 0f0; y = 0f0
                while true
                    (x, y) = _svgtpt(s, sv, ipt)
                    sv.nsvobj == 0 && break
                    kode = _svs_overlaps(sv, s, x, y, diai, ipt, kode)
                    kode == 1 || break
                    ncks += 1
                    ncks > 40 && break
                end
                sv.nsvobj + 1 > _SV_MXSVOB && _svs_full!(s)            # svrmov.f:472-482: no RETURN
                _svs_newobj!(sv, x, y, i, 1; overwrite = true)
            end
        end
    end
    @inbounds for ii in 1:itrn                                           # :491-498
        score[ii] = ntormv[ii] > 0 ? svrann!(s.rng) : 0f0
    end
    isnadd = Int[]
    ssng = sv.ssng; dsng = sv.dsng; ctc = sv.ctcrwn
    @inbounds for k in 1:sv.nsvobj                                       # :502-544
        sv.iobjtp[k] == 4 && continue
        isi = sv.is2f[k]
        # svrmov.f:508 asks NTORMV(IS2F) of every object: IS2F of a snag is its slot, not a record
        (tr && 0 < isi <= itrn && ntormv[isi] > 0) &&
            rptl(s, "REMOVE(", isi, ")=", (iswtch == 4 ? get(_mrep(s).e, :tr_wk3, remove) : remove)[isi], " DBH=", t.dbh[isi], " ISP=", Int(t.species[isi]), "NTORMV(", isi, ")=", ntormv[isi], "TOTAL REMOVED=", length(isnadd))
        (sv.iobjtp[k] == 1 && 0 < isi <= itrn && ntormv[isi] > 0) || continue
        if iswtch == 4
            sc = score[isi]
            cc = isi <= length(ctc) ? ctc[isi] : 0f0
            ds = isi <= length(dsng) ? dsng[isi] : 0f0
            ss = isi <= length(ssng) ? ssng[isi] : 0f0
            tr && rptl(s, "SNAG ISI=", isi, "SSNG=", ss, "DSNG=", ds, "CTCRWN=", cc)
            if sc <= cc - ds
                sv.iobjtp[k] = 3
            elseif sc <= cc
                sv.iobjtp[k] = -2; push!(isnadd, k)
            elseif sc <= ss + cc
                sv.iobjtp[k] = -1; push!(isnadd, k)
            else
                sv.iobjtp[k] = 3
            end
            ntormv[isi] -= 1
            score[isi] = score[isi] + 1f0
        else
            sv.iobjtp[k] = 0
            ntormv[isi] -= 1
            push!(isnadd, k)
        end
    end
    isempty(isnadd) || _svsnad!(s, sv, Int(icuryear), isnadd, length(isnadd), iswtch)
    tr && _tr_svrmov_end(s, sv, prob, remove, iswtch, length(isnadd), ntormv)
    return nothing
end

"""
    svs_svmort!(s, icaller, cummort, icuryear)

SVMORT (base/svmort.f). `icaller = 0` (gradd.f:164, before UPDATE): WK2 = this cycle's mortality per record (`mort_pa`),
less what an earlier fire already turned into snags (SVMSAVE, IMORTCNT > 0) floored at 0 → SVRMOV(…,2). `icaller = 1`
(fmeff.f:580, a fire): FIRKIL → SVRMOV(…,1); `2` (WWPB) → 3. Only when the mortality sums positive (:125).
PROB is the pre-mortality PROB (UPDATE subtracts WK2 later): jl has already taken the mortality off `tpa`, so it is
`tpa + mort_pa` for the gradd call and the pre-fire `tpa` for a fire.
"""
function svs_svmort!(s::StandState, icaller::Integer, cummort::AbstractVector{Float32}, icuryear::Integer;
                     prob::Union{Nothing,Vector{Float32}} = nothing)
    sv = s.svs; sv isa SVSState || (dbg_any(s) && _tr_svmort_off(s, icaller, cummort); return nothing)
    t = s.trees; itrn = t.n
    # GRADD runs FMMAIN (gradd.f:118) before SVMORT(0) (:164): with the FFE on NYRS = IY(ICYC+1)−IY(ICYC) (fmmain.f:65/262)
    (icaller == 0 && _svs_lfmon(s)) &&
        (sv.nyrs = Int(cycle_year_at(s.control, Int(s.control.cycle) + 1) - current_cycle_year(s)))
    length(sv.svmsave) < itrn && resize!(sv.svmsave, itrn)
    wk = Vector{Float32}(undef, itrn)
    sm = 0f0
    if sv.imortcnt == 0
        @inbounds for i in 1:itrn; sv.svmsave[i] = cummort[i]; wk[i] = cummort[i]; sm += cummort[i]; end
    else
        @inbounds for i in 1:itrn
            tmp = cummort[i]
            w = cummort[i] - sv.svmsave[i]
            w < 0f0 && (w = 0f0)
            wk[i] = w; sm += w
            sv.svmsave[i] = tmp
        end
    end
    icaller == 0 || (sv.imortcnt += 1)
    pr = prob === nothing ? Float32[t.tpa[i] + t.mort_pa[i] for i in 1:itrn] : prob
    # FMMAIN's FMPROB = this PROB (after FMKILL) — unless that FMMAIN burned: then FMEFF's post-fire FMPROB stands
    # (MEASURED FVSkt_up 196396140020004 SIMFIRE 2032 in the last cycle: the 2042 "End of projection" SVCWD sees TOTBA 0)
    (icaller == 0 && _svs_lfmon(s) && sv.fire_cycle != Int(s.control.cycle)) && _svs_fmprob_set!(sv, pr, itrn)
    sm > 0f0 && _svrmov!(s, sv, pr, wk, icaller == 0 ? 2 : icaller == 1 ? 1 : 3, icuryear)
    icaller == 0 && (sv.imortcnt = 0)
    return nothing
end

# --- record bookkeeping hooks (TREDEL / COMPRS / TRIPLE) ---------------------------------------------------------------

# SVTDEL (svtdel.f, the first call in tredel.f): a live-tree object whose record TREDEL deletes (PROB ≤ `thresh`, the
# records TREDEL's INDEX lists) loses its pointer (IS2F = 0).
function svs_tdel!(s::StandState, thresh::Float32)
    t = s.trees
    _svs_shadow_capture!(s.control, t, i -> t.tpa[i] <= thresh)
    sv = s.svs; sv isa SVSState || return nothing
    @inbounds for k in 1:sv.nsvobj
        i = sv.is2f[k]
        (i > 0 && sv.iobjtp[k] == 1 && i <= t.n) || continue
        t.tpa[i] <= thresh && (sv.is2f[k] = 0)
    end
    return nothing
end

# What TREDEL (tredel.f:79-110) leaves in slots ITRN−IVACT+1..ITRN: the smallest vacancy pairs with the largest
# survivor and TREMOV SWAPS them (tremov.f:13-157), so a slot a survivor leaves holds the deleted record of the vacancy it
# filled; a slot no survivor leaves keeps its own (deleted) record. Snapshot ITRE/DBH there (`del(i)` = record i goes).
function _svs_shadow_capture!(c::Control, t::TreeList, del::F) where {F}
    n = t.n; newn = n
    @inbounds for i in 1:n; del(i) && (newn -= 1); end
    shp = c.svs_shplot; shd = c.svs_shdbh
    @inbounds for k in (newn + 1):min(n, _SV_MXDEAD)
        shp[k] = t.plot_id[k]; shd[k] = t.dbh[k]
    end
    iv = 1; ir = n
    @inbounds while true
        while iv <= n && !del(iv); iv += 1; end
        while ir >= 1 && del(ir); ir -= 1; end
        iv >= ir && break
        if ir <= _SV_MXDEAD
            shp[ir] = t.plot_id[iv]; shd[ir] = t.dbh[iv]
        end
        iv += 1; ir -= 1
    end
    return nothing
end

"""
The ITRE/DBH arrays a stand hands the next one (they are never cleared between stands): its final records in slots
1..ITRN over its TREDEL leftovers above (Control.svs_shplot/svs_shdbh). Run after the stand's projection.
"""
function svs_shadow_end_stand!(s::StandState)
    t = s.trees; c = s.control
    @inbounds for k in 1:min(t.n, _SV_MXDEAD)
        c.svs_shplot[k] = t.plot_id[k]; c.svs_shdbh[k] = t.dbh[k]
    end
    return nothing
end

# SVCMP2(IVAC,IREC) + SVCMP3 for one TREDEL move (tredel.f:101/105): live objects on record IREC follow it to IVAC.
function svs_move!(s::StandState, ivac::Integer, irec::Integer)
    sv = s.svs; sv isa SVSState || return nothing
    sv.fmprob[ivac] = sv.fmprob[irec]                                    # FMTDEL (fmtdel.f:38)
    @inbounds for k in 1:sv.nsvobj
        (sv.iobjtp[k] == 1 && sv.is2f[k] == irec) && (sv.is2f[k] = Int(ivac))
    end
    return nothing
end

# COMPRS's SVCMP1 (comprs.f:686) / SVCMP2(IREC1,IREC) (:745, :923) / SVCMP3 (:1002): every record of a class with more
# than one record and TXP = Σ(PROB+WK2) > 0 maps to the class survivor IREC1 = its lowest record.
function svs_cmpr!(s::StandState, classes::Vector{Vector{Int}}, wk2::Bool = false)
    sv = s.svs; sv isa SVSState || return nothing
    t = s.trees
    t.n == 0 && return nothing
    for mem in classes                                                   # FMCMPR (fmcmpr.f:58-89): FMPROB(IREC1) = the sum of the class (SVCWD reads it)
        length(mem) < 2 && continue
        k1 = minimum(mem); xp = sv.fmprob[k1]
        for i in mem; i == k1 || (xp += sv.fmprob[i]); end
        sv.fmprob[k1] = xp
    end
    sv.nsvobj == 0 && return nothing
    map = zeros(Int, t.n)
    for mem in classes
        length(mem) < 2 && continue
        txp = 0f0
        for i in mem; txp += t.tpa[i] + (wk2 ? t.mort_pa[i] : 0f0); end
        txp == 0f0 && continue
        irec1 = minimum(mem)
        for i in mem; map[i] = irec1; end
    end
    @inbounds for k in 1:sv.nsvobj
        sv.iobjtp[k] == 1 || continue
        ipt = sv.is2f[k]
        (ipt > 0 && ipt <= t.n) || continue
        ipt = map[ipt]
        ipt > 0 && (sv.is2f[k] = ipt)
    end
    return nothing
end

# SVTDEL over COMPRS's deleted records (tredel.f:73 from comprs.f:1007): `keep[i]` false ⇒ deleted.
function svs_tdel_slots!(s::StandState, keep::AbstractVector{Bool})
    _svs_shadow_capture!(s.control, s.trees, i -> !keep[i])
    sv = s.svs; sv isa SVSState || return nothing
    @inbounds for k in 1:sv.nsvobj
        i = sv.is2f[k]
        (sv.iobjtp[k] == 1 && 0 < i <= length(keep) && !keep[i]) && (sv.is2f[k] = 0)
    end
    return nothing
end

"""
    svs_svtrip!(s, nlive)

SVTRIP (svtrip.f, triple.f:47): every live base record `i` (1..`nlive`) splits into central `i`, upper `nlive+2i−1`,
lower `nlive+2i` (triple_records! layout); its NR objects go ⌊.6·NR+.5⌋ central, ⌊.625·rest+.5⌋ upper, the rest lower,
in object order. No-op for ≤ 1 object.
"""
function svs_svtrip!(s::StandState, nlive::Integer)
    sv = s.svs; sv isa SVSState || return nothing
    @inbounds for i in 1:nlive                                           # FMTRIP: 0.25, 0.15, and 0.6 for the original. Stock triple.f:147 names the
        sv.fmprob[nlive + 2i - 1] = sv.fmprob[i] * 0.25f0                # lower copy for the 0.6: docs/patches/triple_central_record.patch
        sv.fmprob[nlive + 2i] = sv.fmprob[i] * 0.15f0; sv.fmprob[i] *= 0.6f0
    end
    for i in 1:nlive
        itr = (i, nlive + 2i - 1, nlive + 2i)
        nr = 0
        @inbounds for k in 1:sv.nsvobj; (sv.iobjtp[k] == 1 && sv.is2f[k] == i) && (nr += 1); end
        nr <= 1 && continue
        nrt1 = _ifix(Float32(nr) * 0.6f0 + 0.5f0)
        nrt2 = max(0, _ifix(Float32(nr - nrt1) * 0.625f0 + 0.5f0))
        nrt3 = max(0, nr - nrt1 - nrt2)
        nrt2 <= 0 && continue
        nrt = (nrt1, nrt2, nrt3)
        slot = 1; ntoc = nrt1
        @inbounds for k in 1:sv.nsvobj
            (sv.iobjtp[k] == 1 && sv.is2f[k] == i) || continue
            sv.is2f[k] = itr[slot]
            ntoc -= 1
            if ntoc == 0
                slot += 1
                slot > 3 && break
                ntoc = nrt[slot]
                ntoc == 0 && break
            end
        end
    end
    return nothing
end

# --- SVOUT (vbase/svout.f) ---------------------------------------------------------------------------------------------

function _svs_treeform(v)
    (v isa Southern || v isa CentralStates || v isa LakeStates || v isa Northeast) && return "EAST"   # svout.f:232-241
    v isa BritishColumbia && return "  BC"
    v isa Ontario && return "  ON"
    return "WEST"
end

"""
    _svout!(s, sv, iyear, ifmclfg, amsg)

SVOUT (vbase/svout.f): write picture NIMAGE+1 — the `<stem>_NNN.svs` file and its `_index.svs` line (:172-212), the
header (:232-258), plot outlines (IDPLOTS, :262-338), the SVGRND ground file (IGRID>0, :336), the fire line + flames
(IFMCLFG 4, FMSVFL :340), range poles (:344-380), SVCWD (FFE on, :386), then every object: live/cut trees from their
record (a cut tree, IOBJTP 3, draws an SVRANN felling angle, :396-441), snags and salvaged snags aged by SVSNAGE (a
salvaged one, 5, draws its felling angle and recounts its cohort first, :443-613), CWD pieces (:616-695). Then ILYEAR =
IYEAR, the object list drops IOBJTP ≤ 0 / IS2F 0 / 3 / 5 (:704-720) and the dead list its ISTATUS ≤ 0 slots (:734-770).
"""
function _svout!(s::StandState, sv::SVSState, iyear::Integer, ifmclfg::Integer, amsg::AbstractString;
                 icyc::Integer = Int(s.control.cycle))
    t = s.trees
    dbg_any(s) && _tr_svout_head(s, iyear, ifmclfg, amsg; icyc = icyc)
    sv.nimage += 1                                                       # :172
    pic = _svs_place(sv, string(basename(sv.stem), "_",
                                sv.nimage < 1000 ? lpad(string(sv.nimage), 3, '0') : lpad(string(sv.nimage), 6, '0'), ".svs"))
    tr = dbg(s, "SVOUT", icyc); tr && _tr_svout_files(s, sv)
    io = IOBuffer()
    pltgeo = sv.imetric == 0 ? (sv.iplgem < 2 ? "#PLOTSIZE 208.71 208.71" : "#ROUNDPLOT 235.5") :
                               (sv.iplgem < 2 ? "#PLOTSIZE 100.00 100.00" : "#ROUNDPLOT 112.84")
    print(io, "#TITLE Stand=", rpad(sv.stand, 1), " Year=", _svs_i4(iyear), " ", amsg, "\n",
          "#TREEFORM ", _svs_treeform(s.variant), ".TRF\n#FORMAT 2\n", pltgeo, "\n")
    print(io, sv.imetric == 0 ? "#UNITS ENGLISH\n" : "#UNITS METRIC\n")
    print(io, ";                  trcl  stus             fang\n",
          ";species        tr#  |crcl|   dbh   ht lang |edia crd  cr    crd  cr    crd  cr    crd  cr ex mk  xloc    yloc  z\n")
    sv.idplots == 1 && _svs_plot_outlines!(io, sv)
    sv.igrid > 0 && _svgrnd!(io, s, sv, ifmclfg)                        # :336
    ifmclfg == 4 && _fmsvfl!(io, s, sv)                                  # :340
    if sv.irpoles == 1                                                   # :344-380
        i, j, xm1, xm2, xm3 = sv.imetric == 0 ? (100, 30, 208.71f0, 117.75f0, 235.50f0) : (50, 5, 100f0, 56.42f0, 112.84f0)
        pole(x, y) = print(io, rpad("RANGEPOLE", 15), "0 0 0 1 ", _svs_i(j, 3), _svs_i(i, 4),
                           " 0 0 0 0 0 0 0 0 0 0 0 1 0 ", _svs_f(x, 8, 2), _svs_f(y, 8, 2), " 0\n")
        if sv.iplgem < 2
            pole(0f0, 0f0); pole(0f0, xm1); pole(xm1, 0f0); pole(xm1, xm1)
        else
            pole(xm2, xm3); pole(xm2, 0f0); pole(xm3, xm2); pole(0f0, xm2)
        end
    end
    _svs_lfmon(s) && _svcwd!(s, sv, iyear; icyc = icyc)                               # :386
    for k in 1:sv.nsvobj                                                 # :390-699
        _svout_object!(io, s, sv, k, iyear, ifmclfg, icyc)
    end
    if sv.nsvobj > 0                                                     # :388 GOTO 50
        sv.ilyear = Int(iyear)                                           # :700
        _svs_compact_objs!(sv; drop3 = true)                             # :704-720
        tr && rpt(s, "(' ',T5,'BEFORE COMPRESS, NDEAD=',I4)", sv.ndead)
        _svs_compact_dead!(sv)                                           # :734-770
        tr && _tr_svout_end(s, sv, iyear, icyc)
    end
    tr && rpt(s, "(' IN SVOUT: END. NSVOBJ=',I6,' JSVOUT=',I4,' JSVPIC=',I4)", sv.nsvobj, 90, _TR_JSVPIC)
    (tr && ifmclfg == 3) && _tr_svcdbh(s, sv, t.tpa, Float32[], 0)
    (dbg_any(s) && haskey(_mrep(s).e, :tr_copy)) && return pic                              # a replay for the trace writes no files
    open(pic, "w") do f; write(f, take!(io)); end
    open(string(sv.stem, "_index.svs"), "a") do f                        # :201-202 / :210-211 FORMAT 10; NPLT(1:MAX(1,ISTLNB(NPLT))): one blank without a stand id
        print(f, "\"Stand=", rpad(sv.stand, 1), " Year=", _svs_i4(iyear), " ", amsg, "\" \"", pic, "\"\n")
    end
    push!(sv.files, pic)
    return pic
end

# One object of SVOUT's object loop (svout.f:390-699): live/cut tree, snag (aged by SVSNAGE), or CWD piece.
function _svout_object!(io::IO, s::StandState, sv::SVSState, k::Integer, iyear::Integer, ifmclfg::Integer, icyc::Integer)
    t = s.trees
    i = sv.is2f[k]
    i > 0 || return nothing
    tp = sv.iobjtp[k]
    if tp == 1 || tp == 3
        ips = 1; idir = 0
        if tp == 3
            ips = 0
            x = svrann!(s.rng)
            idir = _ifix(360f0 * x + 0.5f0)
        end
        crad = _svs_crwdth(s, i) / 2f0
        xicr = Float32(abs(t.crown_pct[i])) * 0.01f0
        if sv.imetric == 0
            _svs_write_tree!(io, _svs_spcd(s, t.species[i]), i, t.dbh[i], t.height[i], crad, xicr,
                             sv.xsloc[k], sv.ysloc[k]; itc = 0, ips = ips, idir = idir)
        else
            _svs_write_tree!(io, _svs_spcd(s, t.species[i]), i, t.dbh[i] * _SV_INtoCM, t.height[i] * _SV_FTtoM,
                             crad * _SV_FTtoM, xicr, sv.xsloc[k], sv.ysloc[k]; itc = 0, ips = ips, idir = idir)
        end
    elseif tp == 2 || tp == 5
        spcd = _svs_spcd(s, sv.isnsp[i])
        if tp == 5                                                   # :460-479
            x = svrann!(s.rng)
            sv.falldir[i] = Float32(_ifix(360f0 * x + 0.5f0))
            xprob = 0f0
            for kk in 1:_SV_MXDEAD
                sv.istatus[kk] != 0 || continue
                (sv.oidtre[kk] == sv.oidtre[i] && sv.iyrcod[kk] == sv.iyrcod[i] && sv.falldir[kk] == -1f0) && (xprob += 1f0)
            end
            for kk in 1:_SV_MXDEAD
                sv.istatus[kk] != 0 || continue
                (sv.oidtre[kk] == sv.oidtre[i] && sv.iyrcod[kk] == sv.iyrcod[i]) && (sv.sprobs[kk, 2] = xprob)
            end
        end
        sncrdi, sncrto, snht, sndi = _svsnage!(s, sv, iyear, i; icyc = icyc)
        if snht <= 0f0                                               # :487-497
            sv.istatus[i] > 0 && (sv.ndead -= 1)
            dbg(s, "SVOUT", icyc) && rpt(s, "(' ',T5,'Dropping snag:',I5,' with SNHT=',F4.1,'. NDEAD=',I5)", i, snht, sv.ndead)
            sv.istatus[i] = 0; sv.iobjtp[k] = 0
            return nothing
        end
        crad = sncrdi / 2f0; xicr = sncrto * 0.01f0
        st = sv.istatus[i]
        if sv.falldir[i] == -1f0                                     # :501-545
            ips = 1; idir = 0
            itc = st == 1 ? 0 : st == 2 ? 98 : (st == 3 || st == 4) ? 94 : st == 5 ? 97 : st == 6 ? 96 :
                  (st == 90 || st == 91 || st == 92) ? st : 0
        else                                                         # :546-588 (an unlisted status keeps 0/1/0)
            a = abs(st)
            ips = 1; idir = 0; itc = 0
            if a in (1, 2, 3, 4, 5, 6, 90, 91, 92)
                idir = _ifix(sv.falldir[i])
                ips = a == 4 ? 3 : 0
                itc = a == 1 ? 0 : a == 2 ? 98 : (a == 3 || a == 4) ? 94 : a == 5 ? 97 : a == 6 ? 96 : a
            end
        end
        if sv.imetric == 0
            _svs_write_tree!(io, spcd, i, sndi, snht, crad, xicr, sv.xsloc[k], sv.ysloc[k]; itc = itc, ips = ips, idir = idir)
        else
            _svs_write_tree!(io, spcd, i, sndi * _SV_INtoCM, snht * _SV_FTtoM, crad * _SV_FTtoM, xicr,
                             sv.xsloc[k], sv.ysloc[k]; itc = itc, ips = ips, idir = idir)
        end
        sv.istatus[i] == 0 && (sv.iobjtp[k] = 0)                     # :603
        (ifmclfg == 4 && itc == 97 && idir == 0) && _fmsvtree!(io, s, sv, k)   # :607-608
    elseif tp == 4                                                   # :616-695
        sndi = sv.cwddia[i]; snht = sv.cwdlen[i]; idir = _ifix(sv.cwddir[i])
        sv.imetric == 0 || (sndi *= _SV_INtoCM; snht *= _SV_FTtoM)
        _svs_write_tree!(io, "SNAG2", i, sndi, snht, 0f0, 0f0, sv.xsloc[k], sv.ysloc[k]; itc = 0, ips = 3, idir = idir)
    end
    return nothing
end

# svout.f:262-338 IDPLOTS: the stand outline and the subplot boundaries.
function _svs_plot_outlines!(io::IO, sv::SVSState)
    if sv.imetric == 0
        print(io, sv.iplgem < 2 ? "#RECTANGLE 0 0 208.71 208.71\n" : "#CIRCLE 117.75 117.75 117.75\n")
    else
        print(io, sv.iplgem < 2 ? "#RECTANGLE 0 0 100.00 100.00\n" : "#CIRCLE 56.42 56.42 56.42\n")
    end
    sv.isvinv > 1 || return
    line(a, b, c, d) = print(io, "#LINE ", _svs_f(a, 8, 2), _svs_f(b, 8, 2), _svs_f(c, 8, 2), _svs_f(d, 8, 2), "\n")
    if sv.iplgem == 1
        xm1 = sv.imetric == 0 ? 208.7103f0 : 100f0
        for i in 1:sv.isvinv
            x1 = sv.x1r1s[i]; y2 = sv.y2a2s[i]
            (x1 > 0f0 && x1 < xm1) && line(x1, sv.y1a1s[i], x1, y2)
            (y2 > 0f0 && y2 < xm1) && line(x1, y2, sv.x2r2s[i], y2)
        end
    elseif sv.iplgem == 3                                                # svout.f:301-332 rings and spokes
        rad = 0f0; ix = 0
        x1 = 0f0; y1 = 0f0; x2 = 0f0; y2 = 0f0
        xm1 = sv.imetric == 0 ? 117.75f0 : 56.42f0
        for i in 1:sv.isvinv
            if sv.x2r2s[i] > rad
                ix > 1 && line(x1, y1, x2, y2)
                ix = 1
                rad = sv.x2r2s[i]
                rad < xm1 && print(io, sv.imetric == 0 ? "#CIRCLE 117.75 117.75" : "#CIRCLE 56.42 56.42", _svs_f(rad, 8, 2), "\n")
            else
                ix += 1
            end
            ix > 1 && line(x1, y1, x2, y2)
            x1 = fcos(sv.y1a1s[i]) * sv.x1r1s[i] + xm1
            y1 = fsin(sv.y1a1s[i]) * sv.x1r1s[i] + xm1
            x2 = fcos(sv.y1a1s[i]) * sv.x2r2s[i] + xm1
            y2 = fsin(sv.y1a1s[i]) * sv.x2r2s[i] + xm1
        end
        ix > 1 && line(x1, y1, x2, y2)
    end
end

# SVOUT's dead-list compression (svout.f:734-770): slots with ISTATUS ≤ 0 are squeezed out in slot order and the snag
# object pointing at each moved slot follows it; NDEAD = the surviving count.
function _svs_compact_dead!(sv::SVSState)
    iput = 0
    for isnag in 1:_SV_MXDEAD
        if sv.istatus[isnag] <= 0
            iput == 0 && (iput = isnag)
        elseif iput > 0 && iput < isnag
            sv.istatus[iput] = sv.istatus[isnag]; sv.isnsp[iput] = sv.isnsp[isnag]
            sv.crndia[iput] = sv.crndia[isnag]; sv.crnrto[iput] = sv.crnrto[isnag]
            sv.olen[iput] = sv.olen[isnag]; sv.odia[iput] = sv.odia[isnag]
            sv.falldir[iput] = sv.falldir[isnag]; sv.iyrcod[iput] = sv.iyrcod[isnag]
            sv.oidtre[iput] = sv.oidtre[isnag]; sv.pbfall[iput] = sv.pbfall[isnag]
            sv.sprobs[iput, 1] = sv.sprobs[isnag, 1]; sv.sprobs[iput, 2] = sv.sprobs[isnag, 2]
            sv.sprobs[iput, 3] = sv.sprobs[isnag, 3]
            sv.sngdia[iput] = sv.sngdia[isnag]; sv.snglen[iput] = sv.snglen[isnag]
            for z in 1:4; sv.sngcnwt[iput, z] = sv.sngcnwt[isnag, z]; end
            sv.istatus[isnag] = 0
            sv.sprobs[isnag, 1] = 0f0; sv.sprobs[isnag, 2] = 0f0; sv.sprobs[isnag, 3] = 0f0
            for j in 1:sv.nsvobj
                if sv.iobjtp[j] == 2 && sv.is2f[j] == isnag
                    sv.is2f[j] = iput
                    break
                end
            end
            iput += 1
        end
    end
    iput > 0 && (sv.ndead = iput - 1)
    return sv
end

# SVGRND (base/svgrnd.f): the `#GROUNDFILE` line, and (except during a fire's first pictures, IFIREFLG 1-3) the ground
# file itself: IGRID×IGRID cells, one SVRANN each, coloured by the fire line when IFIREFLG = 4.
function _svgrnd!(io::IO, s::StandState, sv::SVSState, ifireflg::Integer)
    icolor = sv.icolidx * 12 + 4
    lmono = false
    if sv.icolidx < 0
        lmono = true; sv.icolidx = -sv.icolidx; icolor = sv.icolidx * 12 + 14
    end
    base = basename(sv.stem)
    fname = ifireflg > 3 ?
        string(base, "_g", lpad(string(sv.igrid), 3, '0'), "_c", lpad(string(sv.icolidx), 3, '0'), "_",
               sv.nimage < 1000 ? lpad(string(sv.nimage), 3, '0') : lpad(string(sv.nimage), 6, '0'), ".grd") :
        string(base, "_g", lpad(string(sv.igrid), 3, '0'), "_c", lpad(string(sv.icolidx), 3, '0'), ".grd")
    print(io, "#GROUNDFILE ", fname, "\n\n")
    (1 <= ifireflg <= 3) && return
    code = "ABCDEFGHIJ0123456789QRSTUVWXYZ"
    g = IOBuffer()
    print(g, _svs_i(sv.igrid, 5), _svs_i(sv.igrid, 5), "\n")
    for i in 1:10; print(g, code[i], _svs_i(lmono ? icolor : icolor + i, 3), "\n"); end
    for i in 11:20; print(g, code[i], _svs_i(i + 5, 3), "\n"); end
    for i in 21:30; print(g, code[i], _svs_i(i + 92, 3), "\n"); end
    print(g, "* 7\n")
    ig = sv.igrid
    fline = zeros(Float32, ig)
    if ifireflg == 4
        for i in 1:ig
            j = i * 20 ÷ ig + 1; j > 20 && (j = 20)                     # INT(I*20/IGRID+1), integer arithmetic
            fline[i] = Float32(ig - _ifix((sv.fmy2[j] / (sv.imetric == 0 ? 208.7f0 : 100f0) * Float32(ig)) + 0.5f0))
        end
    end
    row = Vector{Char}(undef, ig)
    for y in 1:ig
        for x in 1:ig
            k = svrann!(s.rng)
            if ifireflg == 4
                yf = Float32(y)
                if yf > fline[x] && yf <= fline[x] + Float32(ig ÷ 10)
                    ic = _ifix(k * 10f0) + 11
                elseif yf > fline[x] + Float32(ig ÷ 10) && yf <= fline[x] + Float32(ig ÷ 5)
                    ic = _ifix(k * 20f0) + 11
                elseif yf > fline[x] + Float32(ig ÷ 5)
                    ic = _ifix(k * 10f0) + 21
                else
                    ic = _ifix(k * 10f0) + 1
                end
            elseif ifireflg == 5
                ic = _ifix(k * 10f0) + 21
            else
                ic = _ifix(k * 10f0) + 1
            end
            row[x] = code[ic]
        end
        print(g, String(row), "\n")
    end
    open(_svs_place(sv, fname), "w") do f; write(f, take!(g)); end      # svgrnd.f:127-138
    return
end

# Where SVOUT/SVGRND put a picture or ground file (svout.f:195-214, svgrnd.f:125-138): OPEN KWDFIL//'/'//name first — it
# succeeds when a directory named like the keyword file (less its extension) exists — else just `name`, in the working
# directory. SVOUT's index line names the file as opened.
_svs_place(sv::SVSState, name::AbstractString) = (d = string(sv.stem, "/"); isdir(d) ? string(d, name) : String(name))

# --- the engine seams --------------------------------------------------------------------------------------------------

svs_new_index(stem::AbstractString) = write(string(stem, "_index.svs"), "#TREELISTINDEX\n")

"""
    svs_start!(s, stem)

SVKEY's index open (svkey.f:60-70, `#TREELISTINDEX`; only the first SVS stand of a run — later stands append, and
NIMAGE keeps counting, `nimage0`) + SVSTART (vbase/svstart.f, fvs.f:343): seed the SVS stream from
the main one (RANNGET(SVS0)), lay out the subplots (SVGTPL), place every record's objects (SVESTB(0) — the inventory dead
records become snags), and write the "Inventory conditions" picture. With FFE on, that picture's CWD comes from an
FMCBA(IY(1),1) dead-fuel load that SVSTART then zeroes (svstart.f:66-111) — run here on a copy of the fire state.
"""
function svs_start!(s::StandState, stem::AbstractString; nimage0::Integer = 0, new_index::Bool = true,
                    common::Union{Nothing,SVSState} = nothing, left::Union{Nothing,SVSState} = nothing)
    s.control.svs_on || return nothing
    sv = SVSState(stem, s)
    # /SVDATA/ and /SVDEAD/ are never cleared between stands: SVESTB(0) empties the snag and down-wood lists (svestb.f:468-478),
    # but not when it returns at "TOO MANY OBJECTS" (:356-362), and then the last stand's snags keep their places
    left === nothing || (svs_ppe_adopt!(sv, left); sv.sngcnwt = left.sngcnwt; sv.ndead = left.ndead; sv.ncwd = left.ncwd)
    common === nothing || svs_ppe_adopt!(sv, common)                     # PPE: one SVDATA/SVDEAD common for all stands
    sv.nimage = Int(nimage0)                                             # NIMAGE is never reset between stands (svout.f:172)
    left = dbg_any(s) ? get(_mrep(s).e, :svs_left, nothing) : nothing    # nor is ILYEAR: SVSNAD and SVOUT set it before a snag ages, so only the
    left === nothing || common !== nothing || (sv.ilyear = left.ilyear)  # first "ENTERING SVOUT" of the stand shows the year of the stand before
    s.svs = sv
    new_index && svs_new_index(sv.stem)
    svs_seed!(s.rng)                                                     # svstart.f:50
    _svgtpl!(sv, s)
    sv.nsvobj = 0; fill!(sv.iobjtp, 0)
    svs_svestb!(s, 0; icyc = 0)
    _svs_fmprob_set!(sv, s.trees.tpa, s.trees.n)                         # svstart.f:76 (= cycle 1's FMSDIT, grincr.f:230)
    iy1 = Int(current_cycle_year(s))
    if _svs_lfmon(s)
        # svstart.f:80 is SO's first FMCBA: ALLDWN/DECAYX/FALLX are set before cycle 1's FMSDIT and CUTS (fuel_additions.jl fmscro!)
        s.variant isa SouthCentralOregon && _so_snag_params!(s)
        _svs_with_fmcba_cwd(s, sv) do
            dbg_any(s) && _tr_svstart(s, s.fire.cwd)
            _svout!(s, sv, iy1, 0, "Inventory conditions"; icyc = 0)
        end
    else
        dbg_any(s) && _tr_svstart(s, nothing)
        _svout!(s, sv, iy1, 0, "Inventory conditions"; icyc = 0)
    end
    dbg(s, "SVSTART", 0) && _tr_svcdbh(s, sv, s.trees.tpa, Float32[], 0)   # svstart.f:140
    return nothing
end

# ---- PPE stand swapping of the SVS commons (ppbase/src/putstd.f:252-279,368-373,753-791; getstd.f the mirror) ----
# The SVDATA/SVDEAD/FMSVCM arrays are ONE common that every PPE stand shares. PUTSTD saves, and GETSTD restores, only the
# first NDEAD snag slots (ISNSP IYRCOD ISTATUS OIDTRE CRNDIA CRNRTO OLEN ODIA FALLDIR PBFALL SNGDIA SNGLEN SPROBS), the
# first NSVOBJ objects (IOBJTP IS2F XSLOC YSLOC) and the first NCWD CWD pieces (CWDDIA CWDLEN CWDPIL CWDDIR); CWDWT and
# FMSVCM's IOBJTPTMP/IS2FTMP are not saved at all. The slots past a stand's counts keep whatever the previously
# processed stand left there, and SVSNAD (svsnad.f:154/335/479/530) and SVOUT's compress (svout.f:737) scan all
# MXDEAD slots — so a stand adds its new snags into the slots after the other stand's leftovers (ISTATUS ≠ 0), its
# PUTSTD then saves the leftovers as its own, and SVOUT's compress of the next stand counts them (NDEAD 485 → 970,
# MEASURED FVSppbmp, docs/FVS_SOURCE_BUGS.md "ppbase/src/putstd.f + getstd.f save the SVS commons only up to …").
# Reproduced by sharing the arrays.
const _SVS_PPE_NDEAD  = (:isnsp, :iyrcod, :istatus, :oidtre, :crndia, :crnrto, :olen, :odia, :falldir, :pbfall,
                         :sngdia, :snglen)
const _SVS_PPE_NOBJ   = (:iobjtp, :is2f, :xsloc, :ysloc)
const _SVS_PPE_NCWD   = (:cwddia, :cwdlen, :cwdpil, :cwddir)
const _SVS_PPE_COMMON = (_SVS_PPE_NDEAD..., :sprobs, _SVS_PPE_NOBJ..., _SVS_PPE_NCWD..., :cwdwt, :iobjtptmp, :is2ftmp)

"Point `sv`'s common arrays at `common`'s (the PPE's single SVDATA/SVDEAD/FMSVCM storage)."
svs_ppe_adopt!(sv::SVSState, common::SVSState) =
    (for f in _SVS_PPE_COMMON; setfield!(sv, f, getfield(common, f)); end; sv)

"PUTSTD: the saved part of the stand's SVS arrays (first NDEAD / NSVOBJ / NCWD entries)."
function svs_ppe_putstd(sv::SVSState)
    d = Pair{Symbol,Any}[]
    for f in _SVS_PPE_NDEAD; push!(d, f => getfield(sv, f)[1:sv.ndead]); end
    push!(d, :sprobs => sv.sprobs[1:sv.ndead, :])
    for f in _SVS_PPE_NOBJ; push!(d, f => getfield(sv, f)[1:sv.nsvobj]); end
    for f in _SVS_PPE_NCWD; push!(d, f => getfield(sv, f)[1:sv.ncwd]); end
    return d
end

"GETSTD: write a PUTSTD image back into the (shared) arrays; everything past the saved counts is left as it is."
function svs_ppe_getstd!(sv::SVSState, d)
    for (f, v) in d
        if f === :sprobs
            sv.sprobs[1:size(v, 1), :] .= v
        else
            copyto!(getfield(sv, f), 1, v, 1, length(v))
        end
    end
    return sv
end

"GRINCR's \"Beginning of cycle\" picture (grincr.f:285-287, ICYC>1, after EVMON/ECSTATUS, before CUTS); once per cycle."
function svs_grincr!(s::StandState)
    sv = s.svs; cyc = Int(s.control.cycle)
    sv isa SVSState || (dbg_any(s) && _tr_svout_grincr(s, cyc); return nothing)
    (cyc >= 1 && sv.grincr_cycle != cyc) || return nothing
    sv.grincr_cycle = cyc
    # FMSDIT (grincr.f:230) precedes this SVOUT; and stop points 1 and 2, where the API may have changed PROB since
    _svs_fmprob_set!(sv, s.control.ev_x.api_dense === nothing ? s.trees.tpa : s.trees.fm_prob, s.trees.n)
    _svout!(s, sv, Int(current_cycle_year(s)), 1, "Beginning of cycle"; icyc = cyc + 1)
    return nothing
end

"MAIN's \"End of projection\" picture (fvs.f:463) after the last cycle."
function svs_end!(s::StandState)
    sv = s.svs
    sv isa SVSState || (dbg_any(s) && _tr_svout_head(s, Int(current_cycle_year(s)), 3, "End of projection"; icyc = Int(s.control.cycle) + 1); return nothing)
    _svout!(s, sv, Int(current_cycle_year(s)), 3, "End of projection"; icyc = Int(s.control.cycle) + 1)
    return nothing
end

# cuts.f:1381-1391 per-record pools SVCUTS reads: SSNG/DSNG/CTCRWN of this CUTS (LYARD — FFE on or YARDLOSS — splits the
# yarding loss; otherwise CTCRWN = PREM, cuts.f:1390).
function svs_cut_record!(s::StandState, i::Integer, prem::Float32)
    sv = s.svs; sv isa SVSState || return nothing
    n = s.trees.n
    if length(sv.ctcrwn) < n
        resize!(sv.ssng, n); resize!(sv.dsng, n); resize!(sv.ctcrwn, n)
        fill!(sv.ssng, 0f0); fill!(sv.dsng, 0f0); fill!(sv.ctcrwn, 0f0)
    end
    c = s.control
    lyard = (s.fire !== nothing && s.fire.active) || c.yardloss_prlost > 0f0
    if lyard
        loss = prem * c.yardloss_prlost
        sv.dsng[i] = sv.dsng[i] + loss * c.yardloss_prdsng
        sv.ssng[i] = sv.ssng[i] + loss * (1f0 - c.yardloss_prdsng)
        sv.ctcrwn[i] = sv.ctcrwn[i] + (c.yardloss_prcrwn * (prem - loss)) + (loss * c.yardloss_prdsng)
    else
        sv.ctcrwn[i] = sv.ctcrwn[i] + prem
    end
    return nothing
end

"svcuts.f:54-97: drop the objects of the records that the cut emptied (IND2(I) < 0, cuts.f:1601-1640: PROB is 0), and IOBJTP 0."
function _svcuts_drop!(sv::SVSState, t)
    n = t.n
    any(i -> t.tpa[i] <= 0f0, 1:n) || return                              # IVAC = 0
    iput = 0
    for k in 1:sv.nsvobj
        tp = sv.iobjtp[k]
        ldrop = tp != 4 && (tp == 0 || (tp == 1 && 0 < sv.is2f[k] <= n && t.tpa[sv.is2f[k]] <= 0f0))
        if ldrop
            iput == 0 && (iput = k)
        elseif iput > 0 && iput < k
            sv.is2f[iput] = sv.is2f[k]; sv.xsloc[iput] = sv.xsloc[k]; sv.ysloc[iput] = sv.ysloc[k]
            sv.iobjtp[iput] = sv.iobjtp[k]
            iput += 1
        end
    end
    iput > 0 && (sv.nsvobj = iput - 1)
    return
end

"""
    svs_svcuts!(s)

SVCUTS (base/svcuts.f, cuts.f:1755 — after the cut, before FMSCUT/TREDEL): SVRMOV(WK3,4,…) on the post-cut PROB, the
"Post cutting" picture, then (IVAC > 0) drop the objects still pointing at a record the cut emptied (IND2 < 0) and any
IOBJTP 0 left over (:54-80). Clears this CUTS's SSNG/DSNG/CTCRWN.
"""
function svs_svcuts!(s::StandState)
    sv = s.svs
    if !(sv isa SVSState)
        if dbg_any(s)                                                    # the objects of an earlier stand are dropped by this stand's cut
            _tr_svrmov_head(s, 4); _tr_svout_head(s, Int(current_cycle_year(s)), 2, "Post cutting")
            old = _tr_svold(s); old === nothing || _svcuts_drop!(old, s.trees)
        end
        return nothing
    end
    t = s.trees; n = t.n
    length(sv.ctcrwn) < n && svs_cut_record!(s, 1, 0f0)                  # size the pools
    yr = Int(current_cycle_year(s))
    prob = Float32[t.tpa[i] for i in 1:n]
    wk3 = s.control.ev_wk3; dbg_any(s) && length(wk3) >= n && (_mrep(s).e[:tr_wk3] = wk3)      # REMOVE, which only the trace reads
    _svrmov!(s, sv, prob, zeros(Float32, n), 4, yr)                      # svcuts.f:48
    _svout!(s, sv, yr, 2, "Post cutting"; icyc = Int(s.control.cycle) + 1)   # :52
    _svcuts_drop!(sv, t)
    fill!(sv.ssng, 0f0); fill!(sv.dsng, 0f0); fill!(sv.ctcrwn, 0f0)
    return nothing
end

"\"Post salvage\" (cuts.f:1866-1868): a salvage (SALVTPA > 0) in a CUTS that removed no live tree (TCUT ≤ 0)."
function svs_post_salvage!(s::StandState)
    sv = s.svs; sv isa SVSState || (_tr_svout_head(s, Int(current_cycle_year(s)), 2, "Post salvage"); return nothing)
    t0 = s.trees
    if !any(i -> t0.tpa[i] <= 1f-10, 1:t0.n)
        _svout!(s, sv, Int(current_cycle_year(s)), 2, "Post salvage"; icyc = Int(s.control.cycle) + 1)
        return nothing
    end
    # FVS's CUTS-entry TREDEL (cuts.f:259-275) has already dropped last cycle's zero-PROB records when this picture is
    # drawn; jl defers that compaction of a salvage-only cycle to grow_cycle! (see _cuts!: compacting before the start-of-
    # cycle DENSE emulation moves growth). So draw the picture over a TREDEL'd COPY of the tree list — record numbers,
    # live-object pointers (SVTDEL/SVCMP2) and the FMPROB order SVCWD sums in are those FVS has — then point the live
    # objects back at the uncompacted records. The real compaction later redoes the same SVTDEL/moves.
    fmp = copy(sv.fmprob)
    moves = Tuple{Int,Int}[]
    svs_tdel!(s, 1f-10)                                                   # SVTDEL (tredel.f:73)
    t2 = deepcopy(t0)
    tredel_compact!(t2; thresh = 1f-10, onmove = (iv, ir) -> (svs_move!(s, iv, ir); push!(moves, (iv, ir))))
    s.trees = t2
    try
        _svout!(s, sv, Int(current_cycle_year(s)), 2, "Post salvage"; icyc = Int(s.control.cycle) + 1)
    finally
        s.trees = t0
    end
    @inbounds for (iv, ir) in moves, k in 1:sv.nsvobj                    # undo the SVCMP2 moves (dead pointers stay 0)
        (sv.iobjtp[k] == 1 && sv.is2f[k] == iv) && (sv.is2f[k] = ir)
    end
    copyto!(sv.fmprob, fmp)
    return nothing
end

"""
    svs_svsalv!(s, iyr, mindbh, maxdbh, maxage, oksoft, prop, proplv; isalvs=0, isalvc=0)

SVSALV (base/svsalv.f, fmsalv.f:294 after each salvage activity): pick the eligible STANDING SVS snags (species per
SALVSP ISALVS/ISALVC, DBH window, age, hard/soft per OKSOFT), fell the PROP share by SVRANN draws in DBH-descending order
until the felled fraction is within .005 of PROP (repeating passes while short), leave the PROPLV share of those (another
SVRANN draw each, plus a felling angle), and mark the removed ones (ISTATUS negated, their object IOBJTP 5).
"""
function svs_svsalv!(s::StandState, iyr::Integer, mindbh::Float32, maxdbh::Float32, maxage::Float32, oksoft::Integer,
                     prop::Float32, proplv::Float32; isalvs::Integer = 0, isalvc::Integer = 0)
    dbg_any(s) && _tr_svsalv_head(s, isalvs, isalvc, mindbh, maxdbh, maxage, oksoft, prop, proplv)
    sv = s.svs; sv isa SVSState || return nothing
    tr = dbg(s, "SVSALV"); b4obj = tr ? count(k -> sv.iobjtp[k] == 2, 1:sv.nsvobj) : 0; felldif = 0f0
    sv.ndead == 0 && return nothing                                      # :104
    nd = sv.ndead
    isalfg = zeros(Int, nd)
    el_snags = 0
    for i in 1:nd                                                        # :126-153
        lincl = _salv_included(s, sv.isnsp[i], isalvs)                   # :129-141 species / species group
        (isalvc == 0 && !lincl) && continue
        (isalvc == 1 && lincl) && continue
        (sv.sngdia[i] < mindbh || sv.sngdia[i] > maxdbh) && continue
        Float32(iyr - sv.iyrcod[i]) > maxage && continue
        (oksoft == 1 && sv.istatus[i] == 4) && continue
        (oksoft == 2 && sv.istatus[i] != 4) && continue
        sv.falldir[i] != -1f0 && continue
        isalfg[i] = 1; el_snags += 1
    end
    tr && rpt(s, "(/,' ',T5,'EL_SNAGS=',I4,', EL_FELL=',F5.0,', EL_CULL=',F5.0)", el_snags, Float32(el_snags) * prop, Float32(el_snags) * prop * proplv)
    el_snags == 0 && return nothing                                      # :169
    isref = collect(Int32, 1:nd)
    _rdpsrt!(sv.sngdia[1:nd], isref; lseq = true)                        # :178 RDPSRT(NDEAD,SNGDIA,ISREF,.TRUE.)
    elf = Float32(el_snags)
    felltpa = 0f0
    done = false
    while !done                                                          # label 120
        for k in 1:nd
            it = Int(isref[k])
            isalfg[it] == 1 || continue
            x = svrann!(s.rng)                                           # :194
            if x <= prop
                felltpa += 1f0
                if felltpa / elf > prop
                    ovrpct = (felltpa / elf) - prop
                    undpct = ((felltpa - 1f0) / elf) - prop
                    tr && rpt(s, "(' ',T5,'OVRPCT=',F8.4,', UNDPCT=',F8.4)", ovrpct, undpct)
                    if ovrpct > abs(undpct)
                        felltpa -= 1f0
                        done = true; break                               # GO TO 210
                    end
                end
                isalfg[it] = 2
            end
            felldif = (felltpa / elf) - prop
            (felldif > 0f0 || abs(felldif) <= 0.005f0) && (done = true; break)
        end
        done && break
        (felltpa / elf) < prop || break                                  # :228-235
        tr && rpt(s, "(' ',T5,'INSUFFICIENT SNAG REMOVAL.FELLDIF=',F6.2,'. TRYING AGAIN...')", felldif)
    end
    culltpa = 0f0
    done = false
    while !done                                                          # label 220
        for k in 1:nd
            it = Int(isref[k])
            isalfg[it] == 2 || continue
            x = svrann!(s.rng)                                           # :251
            if x <= proplv
                culltpa += 1f0
                if culltpa / felltpa > proplv
                    ovrpct = (culltpa / felltpa) - proplv
                    undpct = ((culltpa - 1f0) / felltpa) - proplv
                    tr && rpt(s, "(' ',T5,'OVRPCT=',F8.4,', UNDPCT=',F8.4)", ovrpct, undpct)
                    if ovrpct > abs(undpct)
                        culltpa -= 1f0
                        done = true; break                               # GO TO 310
                    end
                end
                isalfg[it] = 3
                tr && rpt(s, "(' ',T5,'SELECTED TO FELL & LEAVE, SNAG:',I4,', SNGDIA(IT):',F5.2,', CULLTPA:',F6.0)", it, sv.sngdia[it], culltpa)
                x = svrann!(s.rng)                                       # :276
                sv.falldir[it] = Float32(_ifix(360f0 * x + 0.5f0))
            end
            culldif = (culltpa / felltpa) - proplv
            (culldif > 0f0 || abs(culldif) <= 0.005f0) && (done = true; break)
        end
        done && break
        (culltpa / felltpa) < proplv || break                            # :287-293
        tr && rpt(s, "(' ',T5,'INSUFFICIENT SNAG CULLING, TRYING AGAIN...')")
    end
    for i in 1:nd                                                        # :306-316
        isalfg[i] == 2 || continue
        sv.istatus[i] = -sv.istatus[i]
        for j in 1:sv.nsvobj
            if sv.iobjtp[j] == 2 && sv.is2f[j] == i
                sv.iobjtp[j] = 5
                break
            end
        end
    end
    tr && _tr_svsalv_end(s, sv, nd, b4obj, el_snags, felltpa, culltpa)
    return nothing
end

"""
    svs_project!(stem, s; fint=10f0) -> Vector{String}

Run the stand's projection with the SVS output on (the engine drives every SVS seam): SVSTART, then for each cycle the
"Beginning of cycle" picture, CUTS and `grow_cycle!` (whose SVMORT/SVESTB/TREDEL/COMPRS/TRIPLE seams update the
objects), then "End of projection". Returns the picture paths. `s` must be at the inventory state.
"""
function svs_project!(stem::AbstractString, s::StandState; fint::Float32 = 10f0)
    svs_start!(s, stem)
    for _ in 1:Int(s.control.ncycle)
        svs_grincr!(s)
        cuts!(s; fint = fint)
        grow_cycle!(s; fint = fint)
        compute_volumes!(s)
    end
    svs_end!(s)
    pics = (s.svs::SVSState).files
    s.svs = nothing
    return pics
end

# --- single-record entry points (unit tests drive SVSNAGE / the SVOUT snag line on a hand-built dead slot) ---------

"SVDEAD.F77: one SVS snag record (dead slot) as a value — the unit-test view of the dead-list arrays."
mutable struct SVSSnag
    sp::Int; odia::Float32; olen::Float32; sngdia::Float32; snglen::Float32; crndia::Float32; crnrto::Float32
    iyrcod::Int; istatus::Int; falldir::Float32; oidtre::Int
    sprob1::Float32; sprob2::Float32; sprob3::Float32; pbfall::Float32
end
SVSSnag(sp, odia, olen, sngdia, snglen, crndia, crnrto, iyrcod, istatus, falldir, oidtre) =
    SVSSnag(sp, odia, olen, sngdia, snglen, crndia, crnrto, iyrcod, istatus, falldir, oidtre, 1f0, 1f0, 1f0, 0f0)

function _svs_put_snag!(sv::SVSState, j::Integer, sn::SVSSnag)
    sv.isnsp[j] = sn.sp; sv.odia[j] = sn.odia; sv.olen[j] = sn.olen; sv.sngdia[j] = sn.sngdia; sv.snglen[j] = sn.snglen
    sv.crndia[j] = sn.crndia; sv.crnrto[j] = sn.crnrto; sv.iyrcod[j] = sn.iyrcod; sv.istatus[j] = sn.istatus
    sv.falldir[j] = sn.falldir; sv.oidtre[j] = sn.oidtre; sv.pbfall[j] = sn.pbfall
    sv.sprobs[j, 1] = sn.sprob1; sv.sprobs[j, 2] = sn.sprob2; sv.sprobs[j, 3] = sn.sprob3
end
function _svs_get_snag!(sn::SVSSnag, sv::SVSState, j::Integer)
    sn.sp = sv.isnsp[j]; sn.odia = sv.odia[j]; sn.olen = sv.olen[j]; sn.sngdia = sv.sngdia[j]; sn.snglen = sv.snglen[j]
    sn.crndia = sv.crndia[j]; sn.crnrto = sv.crnrto[j]; sn.iyrcod = sv.iyrcod[j]; sn.istatus = sv.istatus[j]
    sn.falldir = sv.falldir[j]; sn.oidtre = sv.oidtre[j]; sn.pbfall = sv.pbfall[j]
    sn.sprob1 = sv.sprobs[j, 1]; sn.sprob2 = sv.sprobs[j, 2]; sn.sprob3 = sv.sprobs[j, 3]
    return sn
end

"""
    svsnage!(sn, s, snags, iyear, ilyear, xmod=1) -> (sndi, snht, sncrdi, sncrto)

SVSNAGE on the dead list `snags` (a collection of `SVSSnag`, which must contain `sn`), aged from `ilyear` to `iyear` at a
projection cycle (ICYC > 0): loads them into dead slots 1..n, runs the one SVSNAGE implementation (`_svsnage!`) on `sn`'s
slot and writes every record back (the cohort recount touches the others).
"""
function svsnage!(sn::SVSSnag, s::StandState, snags, iyear::Integer, ilyear::Integer, xmod::Float32 = 1f0)
    xmod == 1f0 || error("SVSNAGE: SVHABT's XMOD is 1 in every FVS build")
    sv = SVSState("", s)
    lst = collect(snags)
    idx = findfirst(x -> x === sn, lst)
    idx === nothing && (push!(lst, sn); idx = length(lst))
    for (j, o) in enumerate(lst); _svs_put_snag!(sv, j, o); end
    sv.ndead = length(lst); sv.ilyear = Int(ilyear)
    sncrdi, sncrto, snht, sndi = _svsnage!(s, sv, iyear, idx; icyc = 1)
    for (j, o) in enumerate(lst); _svs_get_snag!(o, sv, j); end
    return (sndi, snht, sncrdi, sncrto)
end

"SVOUT's standing-snag tree class for ISTATUS (svout.f:501-545)."
svs_snag_class(st::Integer) = st == 1 ? 0 : st == 2 ? 98 : (st == 3 || st == 4) ? 94 : st == 5 ? 97 : st == 6 ? 96 :
                              (st == 90 || st == 91 || st == 92) ? Int(st) : 0

"""
    svs_write_snag!(io, sn, s, idead, x, y; iyear, ilyear) -> Bool

The SVOUT record of one snag object (dead slot `idead`, location `x`,`y`) aged to `iyear` from `ilyear` — the same
object-emission code `_svout!` runs. False when SVSNAGE drops it (height 0).
"""
function svs_write_snag!(io::IO, sn::SVSSnag, s::StandState, idead::Integer, x::Float32, y::Float32;
                         iyear::Integer, ilyear::Integer)
    sv = SVSState("", s)
    _svs_put_snag!(sv, idead, deepcopy(sn)); sv.ndead = 1; sv.ilyear = Int(ilyear)
    sv.nsvobj = 1; sv.iobjtp[1] = 2; sv.is2f[1] = Int(idead); sv.xsloc[1] = x; sv.ysloc[1] = y
    n0 = position(io)
    _svout_object!(io, s, sv, 1, Int(iyear), 0, 1)
    return position(io) > n0
end

"The \"Inventory conditions\" picture of `s` (SVSTART) as a string — SVS run in a scratch directory and discarded."
function svs_render_cycle0(s::StandState)
    mktempdir() do d
        on = s.control.svs_on
        s.control.svs_on = true
        mkdir(joinpath(d, "svs"))                                        # KWDFIL subdirectory ⇒ the picture lands in it
        try
            svs_start!(s, joinpath(d, "svs"))
        finally
            s.control.svs_on = on
            s.svs = nothing
        end
        return read(joinpath(d, "svs", "svs_001.svs"), String)
    end
end

# --- FFE coupling ------------------------------------------------------------------------------------------------------

"LFMON: the FFE is on (an FMIN block was read, fmin.f:137)."
_svs_lfmon(s::StandState) = s.fire !== nothing && s.fire.active

# SVSTART with the FFE on (svstart.f:70-112): FMPROB = PROB, FMCBA(IY(1),1) loads the inventory fuels into CWD so the
# "Inventory conditions" picture's SVCWD sees them, then FMPROB and CWD are zeroed again. FMCBA's ISWTCH=1 leaves the
# fuel activities undone (fmcba.f OPDONE guards) and everything else FMCBA sets is recomputed by FMMAIN's own FMCBA
# in cycle 1 — so the jl fire state is snapshotted around the picture and restored after it.
function _svs_with_fmcba_cwd(f::Function, s::StandState, sv::SVSState)
    saved = deepcopy(s.fire)
    sched = deepcopy(s.control.schedule)
    pc = saved.shrub.prev_percov; tba = saved.fmtba
    x = s.control.ev_x; de = s.density; keep = (x.hab_kodtyp, de.sdiac, de.atsdix, de.tprobac, de.sdi_cycle)
    x.hab_kodtyp = x.fmkod0                                              # FMKOD, not yet this stand's (fmsdit.f:70)
    de.sdiac = stand_sdi_reineke(s); de.atsdix = x.atsdix0; de.tprobac = NaN32; de.sdi_cycle = s.control.cycle   # FMSSTAGE: XBAMAX = ATSDIX (sstage.f:150)
    m = _mrep(s); told = m !== nothing && pop!(m.e, :fmcba_told, false)::Bool
    m === nothing || (m.e[:fmcba_svstart] = true)          # `ffe_done!`: ISWTCH = 1, no OPDONE ({v}/fmcba.f, e.g. ci/fmcba.f:474, :517, :537)
    try
        dbg_any(s) ? tr_direct(() -> _tr_fmcba_run(s), s) : fmcba!(s)
        pc = s.fire.percov; tba = s.fire.fmtba
        f()
    finally
        m === nothing || (delete!(m.e, :fmcba_svstart); told ? (m.e[:fmcba_told] = true) : delete!(m.e, :fmcba_told))       # FMMAIN's FMCBA warns again
        s.fire = saved
        s.control.schedule = sched
        x.hab_kodtyp, de.sdiac, de.atsdix, de.tprobac, de.sdi_cycle = keep
        # …except PERCOV, which nothing resets: cycle 1's FMCBA takes it as OPERCOV for the CCCHNG of the NC/WS/CA/OC
        # shrub-delay model (ca/fmcba.f:435, :515-520).
        s.fire.shrub.prev_percov = pc
        s.fire.fmtba = tba                                              # …and FMTBA, for a stand cut bare in cycle 1 (fmcba!)
    end
    return nothing
end

# FMCOM TCWD / TCWD2: the 6-class compressed CWD (litter, duff, 0-3, 3-6, 6-12, >12) of fmcons.f:268-287 and
# fmeff.f:582-598, DO P=1,2 / DO H=1,2 / DO D=1,4. The piled pool CWD(2,·) is non-zero only inside FMTRET (fmtret.f:96-131
# piles, FMCONS burns, the rest goes back), so it is `piled` there and zero (P = 2 adds nothing) everywhere else.
function _svs_tcwd!(dst::Vector{Float32}, cwd::Array{Float32,3}, piled::Union{Nothing,Array{Float32,3}} = nothing)
    fill!(dst, 0f0)
    for c in (piled === nothing ? (cwd,) : (cwd, piled))
        @inbounds for h in 1:2, d in 1:4
            dst[1] = dst[1] + c[10, h, d]
            dst[2] = dst[2] + c[11, h, d]
            dst[3] = dst[3] + c[1, h, d] + c[2, h, d] + c[3, h, d]
            dst[4] = dst[4] + c[4, h, d]
            dst[5] = dst[5] + c[5, h, d]
            dst[6] = dst[6] + c[6, h, d] + c[7, h, d] + c[8, h, d] + c[9, h, d]
        end
    end
    return dst
end

"""
FMCONS's TCWD (fmcons.f:268-287, ICALL≠1, before PRBURN consumes CWD) for a fire (fmburn.f:604) or a PILEBURN (fmtret.f:122,
`piled` = CWD(2,·)): what the NEXT fire picture's #PRE_FIRE_LOAD prints, in this stand or a later one (Control.fm_tcwd).
Every build's FMCONS (fire/ie, fire/so, canada/fire/bc) makes the copy.
"""
function svs_fmcons_tcwd!(s::StandState, piled::Union{Nothing,Array{Float32,3}} = nothing)
    _svs_tcwd!(s.control.fm_tcwd, s.fire.cwd, piled)
    return nothing
end

"""
    svs_fire!(s, iyr, flame, firtype, fwind)

FMEFF's SVS block for a fire (fmeff.f:573-600, ICALL = 0, after the kill loop's RANNPUT): FMSVTOBJ (copy the object
list, flag the standing snags the fire scorches), SVMORT(1, FIRKIL, IYR) on the pre-fire PROB, TCWD2 from the current
CWD, then FMSVOUT's fire pictures. NYRS is FMMAIN's cycle length (fmmain.f:65) at the fire.
"""
function svs_fire!(s::StandState, iyr::Integer, flame::Float32, firtype::Integer, fwind::Float32)
    tr_hold(() -> _svs_fire!(s, iyr, flame, firtype, fwind), s, !_tr_on(s))   # the text comes from FMMAIN's replay
end
function _svs_fire!(s::StandState, iyr::Integer, flame::Float32, firtype::Integer, fwind::Float32)
    sv = s.svs; sv isa SVSState || (dbg_any(s) && _tr_fire_off(s, Int(iyr), flame, Int(firtype)); return nothing)
    fs = s.fire; t = s.trees
    sv.nyrs = Int(cycle_year_at(s.control, Int(s.control.cycle) + 1) - current_cycle_year(s))   # fmmain.f:65
    sv.fwind = fwind; sv.firtype = Int(firtype)
    @inbounds for i in 1:sv.nsvobj                                       # FMSVTOBJ (fmsvtobj.f)
        sv.iobjtptmp[i] = sv.iobjtp[i]; sv.is2ftmp[i] = sv.is2f[i]
    end
    @inbounds for i in 1:sv.nsvobj
        sv.iobjtp[i] == 2 || continue
        j = sv.is2f[i]
        (sv.falldir[j] == -1f0 && !(firtype == 1 || firtype == 2)) && continue
        st = sv.istatus[j]
        sv.istatus[j] = st == 2 ? 5 : (st == 3 || st == 4) ? 6 : st
    end
    n = t.n
    svs_svmort!(s, 1, fs.firkil[1:n], Int(iyr); prob = length(sv.prob_pile) == n ? sv.prob_pile : fs.prob_prefire[1:n])   # fmeff.f:580: FIRKIL has the pile burn's kill, PROB is still whole
    _svs_fmprob_set!(sv, t.tpa, n)                                       # FMMAIN FMPROB=PROB − FMEFF's CURKIL (fmeff.f:547)
    sv.fire_cycle = Int(s.control.cycle)
    _svs_tcwd!(sv.tcwd2, fs.cwd)                                         # fmeff.f:582-598
    _fmsvout!(s, sv, Int(iyr), flame, Int(firtype))                      # fmeff.f:599
    return nothing
end

_svs_wmax(sv::SVSState) = sv.imetric == 0 ? (sv.iplgem <= 1 ? 208.71f0 : 235.50f0) : (sv.iplgem <= 1 ? 100.0f0 : 112.84f0)

# FMSVCM FMY2(II): FMY1(20),FMY2(20),OFFSET(20) are contiguous, so II = 21..40 reads OFFSET (FMSVTREE's IFIX(X/FLPART)+1).
# An object farther out reads past the COMMON in FVS; FVSjl takes the nearest part of the fire line.
@inline function _svs_fmy2(sv::SVSState, ii::Integer)::Float32
    1 <= ii <= _SV_NFLPTS && return sv.fmy2[ii]
    _SV_NFLPTS < ii <= 2 * _SV_NFLPTS && return sv.offset[ii - _SV_NFLPTS]
    return sv.fmy2[ii < 1 ? 1 : _SV_NFLPTS]
end

# FMSVOUT (fmsvout.f): NFMSVPX pictures of a fire line sweeping +y; an object shows its post-fire state once the line
# (FMY2, a random walk of BACHLO offsets) has passed it.
function _fmsvout!(s::StandState, sv::SVSState, iyear::Int, flmhtin::Float32, iftyp::Int)
    dbg_any(s) && _tr_fmsvout_head(s, iyear, sv.flameht, iftyp, sv.tcwd2)
    sv.ifmtyp = iftyp; sv.flameht = flmhtin                              # :67-68
    sv.nfmsvpx == 0 && return nothing                                    # :70
    @inbounds for i in 1:sv.nsvobj                                       # :71-78 swap in the pre-fire objects
        a = sv.iobjtptmp[i]; sv.iobjtptmp[i] = sv.iobjtp[i]; sv.iobjtp[i] = a
        b = sv.is2ftmp[i]; sv.is2ftmp[i] = sv.is2f[i]; sv.is2f[i] = b
    end
    dbg(s, "FMSVOUT") && _tr_fmsvout_loads(s, "Post", sv.tcwd2)            # :104 and :203 IF (I.LT.0): the loads stay
    r = s.rng
    xsd = sv.imetric == 0 ? 7.5f0 : 7.5f0 * _SV_FTtoM                    # :190-204
    xymax = _svs_wmax(sv)
    npx = sv.nfmsvpx
    # NFMSVPX = 1 (SVIMAGES 1): live divides by NFMSVPX−1 = 0 (fmsvout.f:205); the one picture is the last one, "After the fire".
    nstep = npx == 1 ? 1 : npx - 1
    xjump = (xymax / Float32(nstep)) / Float32(_SV_NFLPTS)
    sv.fmy2[1] = 0f0
    sv.offset[1] = bachlo(r, 0f0, xsd; stream = :svs)
    for i in 2:_SV_NFLPTS
        sv.fmy2[i] = 0f0
        sv.offset[i] = sv.offset[i - 1] + bachlo(r, 0f0, xsd; stream = :svs)
    end
    for ifm in 1:npx                                                     # :212-251
        for i in 1:_SV_NFLPTS
            sv.fmy1[i] = sv.fmy2[i]
            median = unsafe_trunc(Int, ((Float32(ifm) - 0f0) / Float32(nstep)) * xymax)
            catchup = bachlo(r, 0f0, xjump; stream = :svs)
            sv.fmy2[i] = Float32(median) + sv.offset[i] + catchup
        end
        ifm == npx && fill!(sv.fmy2, xymax)
        part = xymax / Float32(_SV_NFLPTS)
        @inbounds for i in 1:sv.nsvobj
            ii = clamp(_ifix(sv.xsloc[i] / part), 1, _SV_NFLPTS)
            if sv.ysloc[i] <= sv.fmy2[ii] && sv.ysloc[i] > sv.fmy1[ii]
                sv.iobjtp[i] = sv.iobjtptmp[i]; sv.is2f[i] = sv.is2ftmp[i]
            end
        end
        tag = string(" (", lpad(string(ifm), 2, '0'), "/", lpad(string(npx), 2, '0'), ")")
        icyc = Int(s.control.cycle) + 1                                  # FMMAIN runs inside cycle ICYC (1-based)
        if ifm == 1 && npx != 1
            _svout!(s, sv, iyear, 4, "Beginning of fire" * tag; icyc = icyc)
        elseif ifm == npx
            _svout!(s, sv, iyear, 5, "After the fire" * tag; icyc = icyc)
        else
            _svout!(s, sv, iyear, 4, "During the fire" * tag; icyc = icyc)
        end
    end
    return nothing
end

# The flame record (fmsvfl.f:212-216 / fmsvtree.f:162-169): FORMAT('@flame.eob',T16,I5,' 99 0 1 0',2F6.0,I5,' 0',F6.1,
# ' 0 0 0 0 0 0 0 1 0',3F8.2).
function _svs_flame!(io::IO, id::Int, ht::Float32, tilt::Float32, rot::Int, wdth::Float32, x::Float32, y::Float32, z::Float32)
    print(io, "@flame.eob     ", _svs_i(id, 5), " 99 0 1 0", _svs_f0(ht, 6), _svs_f0(tilt, 6), _svs_i(rot, 5), " 0",
          _svs_f(wdth, 6, 1), " 0 0 0 0 0 0 0 1 0", _svs_f(x, 8, 2), _svs_f(y, 8, 2), _svs_f(z, 8, 2), "\n")
end

# FMSVFL (fmsvfl.f): the fire-line / fuel-load header lines and the surface flames of a fire picture.
function _fmsvfl!(io::IO, s::StandState, sv::SVSState)
    r = s.rng
    print(io, "#FIRE_LINE ")                                             # :44 FORMAT (A,100(1X,F6.2))
    for v in sv.fmy2; print(io, " ", _svs_f(v, 6, 2)); end
    print(io, "\n#PRE_FIRE_LOAD")
    for v in s.control.fm_tcwd; print(io, " ", _svs_f(v, 6, 2)); end
    print(io, "\n#POST_FIRE_LOAD")
    for v in sv.tcwd2; print(io, " ", _svs_f(v, 6, 2)); end
    print(io, "\n")
    widthmin = 0f0
    fw = sv.fwind
    tiltbase = fw <= 1f0 ? 5f0 : fw <= 10f0 ? 15f0 : fw <= 35f0 ? 30f0 : 40f0   # :54-62
    nflf = sv.firtype == 1 ? 0 : 250                                     # :68-72
    wmax = _svs_wmax(sv)
    width = sv.iplgem <= 1 ? wmax : 0f0                                  # :78-92 (round plots set it per flame)
    flpart = wmax / Float32(_SV_NFLPTS)                                  # :94
    for iflames in 1:nflf                                                # :101-218
        flmx = 0f0; flmy = 0f0; ii = 1
        skip = false
        while true                                                       # label 20
            flmx = svrann!(r) * wmax
            ii = clamp(_ifix(flmx / flpart), 1, _SV_NFLPTS)
            flmy = bachlo(r, sv.fmy2[ii], 2.5f0; stream = :svs)
            if flmy < 0f0 || flmy > wmax
                skip = true; break                                       # GOTO 30
            end
            if sv.iplgem > 1
                xd, xr, xr2 = sv.imetric == 0 ? (235.50f0, 117.75f0, 13865.06f0) : (112.84f0, 56.42f0, 3183.22f0)
                width = flmy > xr ? 2f0 * sqrt(xr2 - (flmy - xr)^2) : 2f0 * sqrt(xr2 - (xr - flmy)^2)
                widthmin = (xd - width) / 2f0
            end
            (flmx < widthmin || flmx > (widthmin + width)) && continue   # GOTO 20
            break
        end
        skip && continue
        fy = sv.fmy2[ii]; fh = sv.flameht
        flmht = if flmy > (fy + 1.0f0)                                   # :160-176
            tmppct = 1.0f0 / (flmy - fy); tmpvar = 1.0f0 - tmppct^2
            th = fh - (fh * tmpvar)
            bachlo(r, th, th * 0.05f0; stream = :svs)
        elseif flmy >= (fy - 1.0f0)
            bachlo(r, fh, fh * 0.1f0; stream = :svs)
        else
            tmppct = 1.0f0 / (fy - flmy); tmpvar = 1.0f0 - tmppct^3
            th = fh - ((fh * tmpvar) / 2.0f0)
            bachlo(r, th, th * 0.05f0; stream = :svs)
        end
        fmwdth = svrann!(r)                                              # :196-200
        flmwdth = fmwdth * fh + 1.0f0
        flmtilt = bachlo(r, tiltbase, 5.0f0; stream = :svs)
        x = svrann!(r)
        iflr0t = unsafe_trunc(Int, x * 360f0)
        if sv.imetric == 0
            _svs_flame!(io, iflames + sv.nsvobj, flmht, flmtilt, iflr0t, flmwdth, flmx, flmy, 0f0)
        else
            _svs_flame!(io, iflames + sv.nsvobj, flmht * _SV_FTtoM, flmtilt, iflr0t, flmwdth * _SV_FTtoM, flmx, flmy, 0f0)
        end
    end
    return nothing
end

# FMSVTREE (fmsvtree.f): crown flames on a burning snag object (SVOUT's ITC = 97 standing, fire picture) behind the line.
function _fmsvtree!(io::IO, s::StandState, sv::SVSState, k::Integer)
    r = s.rng
    flpart = _svs_wmax(sv) / Float32(_SV_NFLPTS)
    ii = _ifix(sv.xsloc[k] / flpart) + 1
    y = sv.ysloc[k]; fy = _svs_fmy2(sv, ii)
    y < fy || return nothing
    j = sv.is2f[k]
    olen = sv.olen[j]
    basecrwn = ((100f0 - sv.crnrto[j]) / 100f0) * olen
    halfcrwn = ((sv.crnrto[j] / 100f0) * olen) / 2f0
    flmcrawl = 0f0; calc = 0f0
    if sv.ifmtyp == 1                                                    # :46-74
        if y > (fy - 150f0)
            calc = y > (fy - 15f0) ? 0.75f0 : y > (fy - 30f0) ? 0.8f0 : y > (fy - 45f0) ? 0.9f0 :
                   y > (fy - 60f0) ? 1.0f0 : y > (fy - 75f0) ? 0.9f0 : y > (fy - 90f0) ? 0.8f0 :
                   y > (fy - 105f0) ? 0.75f0 : y > (fy - 120f0) ? 0.1f0 : 0f0
            flmcrawl = 3f0 * (halfcrwn * 2f0 / olen) + 1.5f0
        end
    elseif sv.ifmtyp == 2                                                # :75-104
        calc = y > (fy - 15f0) ? 0.25f0 : y > (fy - 30f0) ? 0.50f0 : y > (fy - 45f0) ? 0.75f0 :
               y > (fy - 60f0) ? 1.0f0 : y > (fy - 75f0) ? 0.75f0 : y > (fy - 90f0) ? 0.50f0 :
               y > (fy - 105f0) ? 0.25f0 : y > (fy - 120f0) ? 0.1f0 : 0f0
        flmcrawl = 4f0 * (halfcrwn * 2f0 / olen) + 2f0
        if basecrwn > (sv.flameht * 1.2f0)
            x = svrann!(r)
            x < 0.8f0 && (calc = 0f0)
        end
    end
    z = svrann!(r)                                                       # :106-110
    flmz = (z * halfcrwn) + basecrwn
    flmx = sv.xsloc[k]; flmy = y
    nflms = 0
    while true                                                           # :113-176
        nflms += 1
        flmz = flmz + flmcrawl
        tiltbase = max(min(sv.fwind * 0.5f0, 40f0), 5f0)
        flmtilt = max(bachlo(r, tiltbase, 5f0; stream = :svs), 0f0)
        flmcalc = (olen - flmz) * 0.65f0
        flmht = bachlo(r, flmcalc, sv.imetric == 0 ? 0.5f0 : 0.5f0 * _SV_FTtoM; stream = :svs)
        fmwdth = svrann!(r)
        flmwdth = sv.crndia[j] * (1 - ((flmz - basecrwn) / (halfcrwn * 2))) * calc
        x = svrann!(r)
        iflr0t = unsafe_trunc(Int, x * 90f0 + 270f0)
        if flmht > 0f0 && flmwdth > 0f0
            if sv.imetric == 0
                _svs_flame!(io, nflms + sv.nsvobj, flmht, flmtilt, iflr0t, flmwdth, flmx, flmy, flmz)
            else
                _svs_flame!(io, nflms + sv.nsvobj, flmht * _SV_FTtoM, flmtilt, iflr0t, flmwdth * _SV_FTtoM, flmx, flmy,
                            flmz * _SV_FTtoM)
            end
        end
        (flmht + flmz) >= (olen * calc) && break
    end
    return nothing
end

const _SVCWD_BP = (0.000f0, 3.000f0, 6.000f0, 12.000f0, 999.000f0)      # svcwd.f DATA BP(0:4)

# FFE FMPROB as SVCWD reads it (SVSState.fmprob).
_svs_fmprob(s::StandState, i::Integer) = (s.svs::SVSState).fmprob[i]
_svs_fmprob_set!(sv::SVSState, src::AbstractVector{Float32}, n::Integer) = (copyto!(sv.fmprob, 1, src, 1, n); nothing)

# FMSVL2(SP,D,H,XHT,VOL,0,'D',.FALSE.) with XHT > −1 (fmsvol.f FMSVL2: LTKIL ⇒ CFTOPK at INT(XHT·100), MAX(X,TCF); the
# CS/LS/NE/SN builds take MAX(X,MCF), fire/base/fmsvol.f:146-148 — the FFE eastern snag FMSVOL).
function _svs_fmsvl2_cut(s::StandState, sp::Int, d::Float32, h::Float32, xht::Float32)::Float32
    _snag_east_vol(s.variant) && return ffe_east_snag_vol_at(s, sp, d, h, xht)
    v = ffe_west_snag_vol_at(s, sp, d, h, xht; always = true)
    v === nothing && error("SVS SVCWD: no FMSVL2 volume for $(variant_code(s.variant))")
    return v
end

# svcwd.f SELECT CASE (ISZCLS): the representative piece of each class; 6-12" / 12+" pieces take the mean snag
# length:radius ratio LGRTIO/LGRNUM.
function _svcwd_piece(isz::Integer, lgrtio::Float32, lgrnum::Float32)
    isz == 1 && return (2.99f0, 2.99f0 * 48.0f0)
    isz == 2 && return (5.99f0, 5.99f0 * 48.0f0)
    isz == 3 && return (11.99f0, (11.99f0 * 0.5f0) * (lgrtio / lgrnum) * 0.5f0)
    return (16.0f0, (16.0f0 * 0.5f0) * (lgrtio / lgrnum) * 0.5f0)
end

"""
    _svcwd!(s, sv, iyear)

SVCWD (base/svcwd.f, svout.f:386 when the FFE is on): turn the FFE down-wood pools 0-3/3-6/6-12/12+" (less the fallen
SVS snags already drawn) into a matching count of unpiled SVS CWD pieces — delete surplus pieces per class, compact the
object and CWD lists, add missing pieces (largest class first) at random spots. Both random streams are restored on
exit (svcwd.f RANNGET/SVRANNGET … RANNPUT/SVRANNPUT), so the draws leave no trace.
"""
function _svcwd!(s::StandState, sv::SVSState, iyear::Integer; icyc::Integer = dbg_icyc(s))
    tr = dbg(s, "SVCWD", icyc); tv = dbg_any(s) && _tr_vol_on(s)
    tr && rpt(s, "(' ','ENTERING SVCWD, ICYC=',I2,', IYEAR=',I4,', LFMON=',L1,'.', / )", icyc, iyear, true)
    fs = s.fire; t = s.trees
    cwd = fs.cwd
    v2t = coef_col(s.coef, :v2t)
    tc = zeros(Float32, 3, 4)                                            # TCWD3(IP,ISZ); IP=2 (piled) stays 0 in jl
    @inbounds for ih in 1:2, id in 1:4
        tc[1, 1] = tc[1, 1] + cwd[3, ih, id]
        tc[1, 2] = tc[1, 2] + cwd[4, ih, id]
        tc[1, 3] = tc[1, 3] + cwd[5, ih, id]
        tc[1, 4] = tc[1, 4] + cwd[6, ih, id] + cwd[7, ih, id] + cwd[8, ih, id] + cwd[9, ih, id]
    end
    lgrtio = 0f0; lgrnum = 0f0                                           # LGRTIO/LGRNUM over snags ODIA ≥ 6
    @inbounds for k in 1:sv.nsvobj
        sv.iobjtp[k] == 2 || continue
        j = sv.is2f[k]
        if sv.odia[j] >= 6f0
            lgrtio = lgrtio + ((sv.olen[j] * 12f0) - 54f0) / (0.5f0 * sv.odia[j])
            lgrnum = lgrnum + 1f0
        end
    end
    lgrtio == 0f0 && (lgrtio = 48f0; lgrnum = 1f0)
    for isz in 1:4; tc[3, isz] = tc[1, isz] + tc[2, isz]; end
    tr && rpt(s, "(' ','IN SVCWD, ICYC=',I2,', IYEAR=',I4,':', / ,' ',T5,'TCWD3 ARRAY (PILED & UNPILED):',/,' ',T5,' 0-3in   3-6in   6-12in  12+in ',/," *
                 "' ',T5,'------- ------- ------- -------',/,' ',T5,4(F7.3,1X),'BEFORE SNAG REMOVAL')", icyc, iyear, tc[3, 1], tc[3, 2], tc[3, 3], tc[3, 4])
    if sv.nsvobj > 0                                                     # fallen snags already drawn come off the pools
        sngvol = zeros(Float32, 4)
        bph = zeros(Float32, 5)
        for k in 1:sv.nsvobj
            sv.iobjtp[k] == 2 || continue
            j = sv.is2f[k]
            (sv.falldir[j] == -1f0 || sv.istatus[j] <= 0) && continue
            hiht = sv.snglen[j]; loht = 1.0f0
            diam = sv.odia[j]; htd = sv.olen[j]; sp = sv.isnsp[j]
            diam <= 0.1f0 && (diam = 0.1f0)
            rhrat = ((htd * 12f0) - 54f0) / (0.5f0 * diam)
            for ibp in 0:4
                x = (0.5f0 * _SVCWD_BP[ibp + 1] * rhrat) / 12.0f0
                bph[ibp + 1] = max(1.0f0, htd - x)
            end
            for ibp in 1:4
                hiht <= bph[ibp + 1] && continue
                loht > bph[ibp] && continue
                hicut = hiht > bph[ibp] ? bph[ibp] : hiht
                locut = loht <= bph[ibp + 1] ? bph[ibp + 1] : loht
                tv && for x in (hicut, locut); _tr_fmsvol(s, sp, sv.sngdia[j], sv.snglen[j], x; own = false, out = _mrep(s).out); end
                vhi = _svs_fmsvl2_cut(s, sp, sv.sngdia[j], sv.snglen[j], hicut)
                vlo = _svs_fmsvl2_cut(s, sp, sv.sngdia[j], sv.snglen[j], locut)
                dif = vhi - vlo
                dif = dif * (v2t[sp] / 2000f0)
                sv.istatus[j] == 4 && (dif = dif * 0.80f0)
                sngvol[ibp] = sngvol[ibp] + dif
            end
        end
        tr && rpt(s, "(' ',T5,4(F7.3,1X),'FALLEN SNAG PARECELIZED TONS')", sngvol...)
        for ibp in 4:-1:1                                                # push a class's overflow down (then up)
            xtracw = sngvol[ibp] - tc[3, ibp]
            xtracw > 0f0 || continue
            if ibp > 1
                sngvol[ibp] = tc[3, ibp]
                sngvol[ibp - 1] = sngvol[ibp - 1] + xtracw
            else
                for jbp in 1:4
                    x2 = sngvol[jbp] - tc[3, jbp]
                    if x2 > 0f0 && jbp < 4
                        sngvol[jbp] = tc[3, jbp]
                        sngvol[jbp + 1] = sngvol[jbp + 1] + x2
                    end
                end
            end
        end
        tr && rpt(s, "(' ',T5,4(F7.3,1X),'FALLEN SNAG PARECELIZED TONS, ADJUSTED')", sngvol...)
        for ibp in 1:4, ip in 1:3
            if tc[3, ibp] > 0f0
                tc[ip, ibp] = tc[ip, ibp] - (sngvol[ibp] * (tc[ip, ibp] / tc[3, ibp]))
            else
                tc[ip, ibp] = 0f0
            end
            tc[ip, ibp] < 0f0 && (tc[ip, ibp] = 0f0)
        end
    end
    tr && rpt(s, "(' ',T5,4(F7.3,1X),'AFTER SNAG REMOVAL')", tc[3, 1], tc[3, 2], tc[3, 3], tc[3, 4])
    avgv2t = 0f0; totba = 0f0                                            # BA-weighted V2T of the live trees
    @inbounds for i in 1:t.n
        fp = _svs_fmprob(s, i)
        fp > 0f0 || continue
        treeba = fp * t.dbh[i] * t.dbh[i] * 0.0054542f0
        totba = totba + treeba
        avgv2t = avgv2t + (treeba * (v2t[t.species[i]] / 2000f0))
    end
    if totba > 0f0
        avgv2t = avgv2t / totba
    else
        # svcwd.f:420-424: the plain mean of V2T(1:MAXSP) — the variant's MAXSP, not jl's padded 108-slot coefficient
        # vector (MEASURED FVSkt_up 196396140020004 SIMFIRE 2022 80 % kill: AVGV2T 0.011877272 with TOTBA 0 ⇒ 174 0-3"
        # pieces; the padded mean gave 0.0012097 ⇒ 1704)
        avgv2t = 0f0
        nsp = nspecies(s.variant)
        for i in 1:nsp; avgv2t = avgv2t + v2t[i] / 2000f0; end
        avgv2t = avgv2t / Float32(nsp)
    end
    for ip in 1:3, isz in 1:4                                            # tons → cuft
        tc[ip, isz] = avgv2t > 0f0 ? tc[ip, isz] / avgv2t : 0f0
    end
    tr && rpt(s, "(' ',T5,4(F7.1,1X),'CONVERTED TO CUFT (AVGV2T=',F6.4,')')", tc[3, 1], tc[3, 2], tc[3, 3], tc[3, 4], avgv2t)
    pcsize = zeros(Float32, 2, 4); nsvchg = zeros(Int, 2, 4); trc = tr ? zeros(Int, 4) : Int[]
    for ips in 1:2, isz in 1:4                                           # expected piece counts vs existing objects
        avgdia, avglen = _svcwd_piece(isz, lgrtio, lgrnum)
        pcsize[ips, isz] = 3.1416f0 * ((avgdia / 2)^2) * avglen / 1728f0
        ipcnt = unsafe_trunc(Int, tc[ips, isz] / pcsize[ips, isz] + 0.5f0)
        nsvcwd = 0
        @inbounds for k in 1:_SV_MXSVOB                                  # MXSVOB-wide: stale CWD 4s above NSVOBJ count too
            sv.iobjtp[k] == 4 || continue
            c = sv.is2f[k]
            1 <= c <= _SV_MXCWD || continue                              # CWDPIL(IS2F) outside its array in FVS
            (sv.cwdpil[c] == Float32(ips - 1) && sv.cwddia[c] <= _SVCWD_BP[isz + 1] && sv.cwddia[c] > _SVCWD_BP[isz]) &&
                (nsvcwd += 1)
        end
        nsvchg[ips, isz] = ipcnt - nsvcwd
        (tr && ips == 1) && (trc[isz] = nsvcwd)
    end
    for ips in 1:2, isz in 1:4                                           # delete surplus pieces (first in CWD order)
        nsvchg[ips, isz] < 0 || continue
        num2del = -nsvchg[ips, isz]; ndl1 = 0; ndl2 = 0
        tr && rpt(s, "(/,' ',T5,'DELETING CWD OBJECTS FOR ISZCLS=',I1,':',/,' ',T5,'   MIN DIAMETER FOR SIZECLASS=',F7.3,/,' ',T5,'   MAX DIAMETER FOR SIZECLASS=',F7.3,/," *
                     "' ',T5,'   OBJECT DELETIONS SCHEDULED=',I4)", isz, _SVCWD_BP[isz], _SVCWD_BP[isz + 1], num2del)
        for icwd in 1:sv.ncwd
            (sv.cwdpil[icwd] == Float32(ips - 1) && sv.cwddia[icwd] <= _SVCWD_BP[isz + 1] &&
             sv.cwddia[icwd] > _SVCWD_BP[isz]) || continue
            sv.cwddia[icwd] = 0f0; ndl1 += 1
            for k in 1:sv.nsvobj
                if sv.iobjtp[k] == 4 && sv.is2f[k] == icwd
                    ndl2 += 1; sv.iobjtp[k] = 0; sv.is2f[k] = 0; sv.iobjtptmp[k] = 0; sv.is2ftmp[k] = 0
                    break
                end
            end
            num2del -= 1
            num2del == 0 && break
        end
        tr && rpt(s, "(' ',T5,'   CWD DELETIONS DONE        =',I4,/,' ',T5,'   OBJECT DELETIONS DONE     =',I4)", ndl1, ndl2)
    end
    iput = 0                                                             # compact the object list (IOBJTP 0 holes)
    for k in 1:sv.nsvobj
        if sv.iobjtp[k] == 0
            iput == 0 && (iput = k)
        elseif iput > 0 && iput < k
            sv.iobjtp[iput] = sv.iobjtp[k]; sv.iobjtptmp[iput] = sv.iobjtptmp[k]
            sv.is2f[iput] = sv.is2f[k]; sv.is2ftmp[iput] = sv.is2ftmp[k]
            sv.xsloc[iput] = sv.xsloc[k]; sv.ysloc[iput] = sv.ysloc[k]
            sv.iobjtp[k] = 0; sv.is2f[k] = 0; sv.iobjtptmp[k] = 0; sv.is2ftmp[k] = 0
            iput += 1
        end
    end
    iput > 0 && (sv.nsvobj = iput - 1)
    iput = 0                                                             # compact the CWD list (CWDWT is not moved)
    for icwd in 1:sv.ncwd
        if sv.cwddia[icwd] == 0f0
            iput == 0 && (iput = icwd)
        elseif iput > 0 && iput < icwd
            sv.cwdpil[iput] = sv.cwdpil[icwd]; sv.cwddia[iput] = sv.cwddia[icwd]
            sv.cwdlen[iput] = sv.cwdlen[icwd]; sv.cwddir[iput] = sv.cwddir[icwd]
            sv.cwddia[icwd] = 0f0
            for k in 1:sv.nsvobj
                if sv.iobjtp[k] == 4 && sv.is2f[k] == icwd
                    sv.is2f[k] = iput; sv.is2ftmp[k] = iput
                    break
                end
            end
            iput += 1
        end
    end
    iput > 0 && (sv.ncwd = iput - 1)
    r = s.rng
    saveso = rannget(r); savesv = r.svs0                                 # RANNGET(SAVESO) / SVRANNGET(SAVESVSO)
    ips = 1
    for isz in 4:-1:1                                                    # add missing unpiled pieces, largest first
        nsvchg[ips, isz] > 0 || continue
        tr && rpt(s, "(/,' ',T5,'ADDING CWD OBJECTS FOR ISZCLS=',I1)", isz)
        avgdia, avglen = _svcwd_piece(isz, lgrtio, lgrnum)
        for _ in 1:nsvchg[ips, isz]
            (_SV_MXCWD > sv.ncwd && _SV_MXSVOB > sv.nsvobj) || continue
            sv.ncwd += 1
            c = sv.ncwd
            sv.cwdpil[c] = Float32(ips - 1)
            sv.cwddia[c] = avgdia
            sv.cwdlen[c] = avglen / 12.0f0
            sv.cwdwt[c] = pcsize[ips, isz] * avgv2t
            xx = rann!(r)
            sv.cwddir[c] = Float32(_ifix(360f0 * xx + 0.5f0))
            sv.nsvobj += 1
            o = sv.nsvobj
            sv.is2f[o] = c; sv.iobjtp[o] = 4; sv.is2ftmp[o] = c; sv.iobjtptmp[o] = 4
            x, y = if sv.iplgem < 2
                sv.imetric == 0 ? _svgtpt(s, 0, 0f0, 208.7103f0, 0f0, 208.7103f0, 0) : _svgtpt(s, 0, 0f0, 100.0f0, 0f0, 100.0f0, 1)
            else
                sv.imetric == 0 ? _svgtpt(s, 2, 0f0, 117.7522f0, 0f0, 2 * 3.14159f0, 0) :
                                  _svgtpt(s, 2, 0f0, 56.42f0, 0f0, 2 * 3.14159f0, 1)
            end
            sv.xsloc[o] = x; sv.ysloc[o] = y
        end
    end
    tr && _tr_svcwd_end(s, sv, pcsize, tc, trc, nsvchg)
    rannput!(r, saveso); r.svs0 = savesv                                 # RANNPUT / SVRANNPUT
    return nothing
end
