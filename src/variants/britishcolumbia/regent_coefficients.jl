# =============================================================================
# regent_coefficients.jl (britishcolumbia) — BC small-tree growth coefficients + V3 HTG regression.
#
# CHUNK 6. `canada/bc/regent.f` V3 small-tree height increment. Zone-matched ST_COEF blocks (27),
# same matcher pattern as DG/HTG. VALIDATED: V3 HTG regression 91.7% bit-exact / 100% ≤1 ULP vs
# oracle (test/harness/britishcolumbia/regent_htg_validate.jl). ⚠ CON is SITE-ADJUSTED (like DGCON).
#
# Data: data/britishcolumbia/regent_stcoef.csv (27 ST_COEF: SPP, ZONE, CON/CASP/SASP/SLP/HT/LNHT/
# CCF/BAL/EXPMLT/HCCFL/CCFSL/SD). The V2 regime, DBH-from-height, XWT blend and SIZCAP live in regent.jl; the SBS-zone
# logistic increment is bc_v3_sthg_sbs below.
# =============================================================================

struct BCStCoef
    spp::Vector{Int}
    zones::Vector{String}
    CON::Float32; CASP::Float32; SASP::Float32; SLP::Float32
    HT::Float32; LNHT::Float32; CCF::Float32; BAL::Float32
    EXPMLT::Float32; HCCFL::Float32; CCFSL::Float32; SD::Float32
end

function _bc_load_stcoef()
    rows = _bc_readcsv("regent_stcoef.csv"); h = rows[1]
    ci(n) = findfirst(==(n), h); f(r,n) = parse(Float32, strip(r[ci(n)]))
    out = BCStCoef[]
    for r in rows[2:end]
        isempty(strip(r[1])) && continue
        push!(out, BCStCoef(_bc_splitlist(r[ci("spp")], Int), _bc_splitstr(r[ci("zones")]),
            f(r,"CON"), f(r,"CASP"), f(r,"SASP"), f(r,"SLP"), f(r,"HT"), f(r,"LNHT"),
            f(r,"CCF"), f(r,"BAL"), f(r,"EXPMLT"), f(r,"HCCFL"), f(r,"CCFSL"), f(r,"SD")))
    end
    out
end
const BC_STCOEF = _bc_load_stcoef()

# --- small-tree DBH-from-height (regent.f:186-195): D = HHT1·(H-4.5)^HHT2 + DADJ (H>4.5) else DIAM+DADJ ---
const BC_RG_HHT1 = Float32[0.0781,0.0751,0.0828,0.1155,0.0729,0.0730,0.0988,0.0658,0.0658,0.2160,
                           0.0729,0.0729,0.0729,0.0828,0.0729]
const BC_RG_HHT2 = Float32[1.1645,1.1176,1.1713,1.0688,1.1988,1.2343,1.0807,1.3817,1.3817,1.0049,
                           1.1988,1.1988,1.1988,1.1713,1.1988]
const BC_RG_DIAM = Float32[0.4,0.3,0.3,0.3,0.2,0.2,0.4,0.3,0.3,0.5,0.2,0.2,0.2,0.3,0.2]
# small/large blend bounds XMINV3/XMAXV3: regent.f:211-212 DATA XMAXv3/MAXSP*4.0/, XMINv3/MAXSP*2.0/ (every species)
const BC_RG_XMIN = fill(2.0f0, 15)
const BC_RG_XMAX = fill(4.0f0, 15)

"""
    bc_v3_sthg_sbs(ip, h1_ft, ccfs, ccfl, rhcon, aspect, slope) -> small-tree HTG (ft)

The V3 SBS-zone small-tree height increment (Zumrawi's logistic model, canada/bc/regent.f:1386-1393):
`HTGRL = (STG%CON + STG%HT·H1m) / (1 + STG%EXPMLT·EXP(STG%HCCFL·H1·FTtoM/MAX(CCFL,36) + STG%CCFSL·CCFS/MAX(CCFL,36)))`
with the exponent at most 60 (docs/patches/livecrash_bc_sthgzone.patch), then `HTGRL·CMtoFT·EXP(RHCON)` — an increment in cm converted to ft, NOT exponentiated. `ccfs`/`ccfl` are the record's
CCF in smaller trees / in the other trees scaled to the subcycle CCF (bc_sbs_ccf). Statement order kept for Float32:
`STG%HCCFL*H1*FTtoM/X` is ((HCCFL·H1)·FTtoM)/X.
"""
function bc_v3_sthg_sbs(ip::Integer, h1_ft::Real, ccfs::Real, ccfl::Real, rhcon::Real, aspect::Real, slope::Real)
    ip < 1 && return 0f0                                    # STG%FIT false
    b = BC_STCOEF[ip]
    h1 = Float32(h1_ft); x = max(Float32(ccfl), 36f0)       # 36 is the minimum of the data behind the model
    con = bc_stcon(ip, aspect, slope)
    htgrl = (con + b.HT * (h1 * BC_FTtoM)) /
            (1f0 + b.EXPMLT * fexp(min(60f0, (b.HCCFL * h1 * BC_FTtoM) / x + (b.CCFSL * Float32(ccfs)) / x)))
    return (htgrl * BC_CMtoFT) * fexp(Float32(rhcon))
end

"""
    bc_sbs_ccf(s, n) -> (sbscc1, sbscc2, sbsccf)

SBS-zone record CCF partition (canada/bc/regent.f:1249-1268): SBSCC1(I) = CCFCAL mode-1 CCF of record I (with its
PROB), SBSCCF their REAL*4 sum in record order, and SBSCC2(I) the CCF of the records ranked BELOW I by RDPSRT's
descending-DBH order (the cumulative sum from the smallest record, shifted one place; the smallest gets 0).
"""
function bc_sbs_ccf(s::StandState, n::Int)
    t = s.trees
    c1 = zeros(Float32, n); c2 = zeros(Float32, n); tot = 0f0
    @inbounds for i in 1:n
        c1[i] = bc_tree_ccf(Int(t.species[i]), t.dbh[i], t.tpa[i]); tot += c1[i]
    end
    n == 0 && return c1, c2, tot
    indx = zeros(Int, n)
    rdpsrt!(n, t.dbh, indx, true)
    @inbounds begin
        c2[indx[n]] = c1[indx[n]]
        for i in n-1:-1:1; c2[indx[i]] = c1[indx[i]] + c2[indx[i+1]]; end
        for i in 1:n-1;    c2[indx[i]] = c2[indx[i+1]]; end
        c2[indx[n]] = 0f0
    end
    return c1, c2, tot
end

"""small-tree DBH from height (regent.f:1361-1363): power form + DELMAX/DADJ density adj."""
@inline function bc_st_dbh(sp::Integer, h::Real, dadj::Real)
    h = Float32(h)
    h > 4.5f0 ? BC_RG_HHT1[sp]*fpow(h - 4.5f0, BC_RG_HHT2[sp]) + Float32(dadj) : BC_RG_DIAM[sp] + Float32(dadj)   # AA*(H-4.5)**BB = powf
end

"""Resolve the ST_COEF block for `sp` (regent.f 2-pass PrettyName match, fallback `zone*"/all "`)."""
function bc_resolve_stcoef(sp::Integer, series::AbstractString, zone::AbstractString)
    for pat in (series, zone * "/all ")
        for (idx, b) in enumerate(BC_STCOEF)
            (sp in b.spp) || continue
            for z in b.zones
                occursin(z, pat) && return idx
            end
        end
    end
    0
end

"""Site-adjusted small-tree constant (regent HTCONS): ST_COEF%CON + aspect/slope terms (like DGCON)."""
function bc_stcon(ip::Integer, aspect::Real, slope::Real)
    ip < 1 && return 0f0
    b = BC_STCOEF[ip]; asp = Float32(aspect); slp = Float32(slope)
    # regent.f:2094-2096 STG%CON = CON + (SLP + CASP*COS(ASPECT) + SASP*SIN(ASPECT))*SLOPE (glibc cosf/sinf)
    return b.CON + (b.SLP + b.CASP*fcos(asp) + b.SASP*fsin(asp))*slp
end

"Is set `ip` one of Zumrawi's logistic models (increment in cm, additive error)? The others are Temesgen's for ln(increment), also those that SBS has borrowed from IDF."
bc_logistic(ip::Integer) = ip > 0 && BC_STCOEF[ip].EXPMLT > 0f0

"The 5-year height growth (ft) of record `i` with set `ip`; `part` = `bc_sbs_ccf` of the stand in the zones with logistic sets."
bc_v3_growth(sp, ip, i, h1, bal, rdj, part, rhcon, aspect, slope; guard::Bool = true) =
    bc_logistic(ip) ? bc_v3_sthg_sbs(ip, h1, (part[2][i]*rdj)/part[3], ((part[3] - part[1][i])*rdj)/part[3], rhcon, aspect, slope) :
                      bc_v3_sthg(sp, ip, h1, bal, rdj, rhcon, aspect, slope; guard)

"The growth of a cycle with its random error, of which the sets have the standard deviation: in feet for the logistic models, of ln(growth) for the others (docs/patches/bc_sthg_log_error.patch)."
function bc_v3_error(htgr::Float32, zzran::Float32, ip::Integer)
    ip > 0 || return htgr
    sd = BC_STCOEF[ip].SD
    return bc_logistic(ip) ? max(0f0, htgr + zzran * sd) : htgr * fexp(zzran * sd)
end

const _BC_STHG_OVF = log(Float64(floatmax(Float32)) / Float64(3.28084f0))   # LOG(DBLE(HUGE(1.0))/DBLE(MtoFT))

"""
    bc_v3_sthg(sp, ip, h1_ft, bal, rdj, rhcon, aspect, slope) -> small-tree HTG (ft)

Port of the V3 non-SBS small-tree height regression (canada/bc/regent.f:1396-1402). VALIDATED
91.7% bit-exact. `h1_ft`=working height, `bal`=tree BAL (ft²/ac), `rdj`=RDNEXT (CCF term),
`rhcon`=RHCON small-tree calib. The logistic sets take `bc_v3_sthg_sbs` instead (`bc_v3_growth`).
"""
function bc_v3_sthg(sp::Integer, ip::Integer, h1_ft::Real, bal::Real, rdj::Real, rhcon::Real,
                    aspect::Real, slope::Real; guard::Bool = true)
    ip < 1 && return 0f0                                    # STG%FIT false
    b = BC_STCOEF[ip]
    htm = max(2f0, Float32(h1_ft) * BC_FTtoM)
    con = bc_stcon(ip, aspect, slope)
    # regent.f:1396-1401: ALOG/EXP = logf/expf; STG%BAL(ISPC)*BAL*FT2pACRtoM2pHA*0.01 left to right
    pre = con + Float32(rhcon) + b.LNHT*flog(htm) + b.HT*htm +
          ((b.BAL*Float32(bal)) * BC_FT2pACRtoM2pHA) * 0.01f0 + b.CCF*Float32(rdj)
    # Live-crash guard (livecrash_bc_htgf_sproutage.patch: regent.f:1401 IF (DBLE(HTGRL) .GT. LOG(DBLE(HUGE(1.0))/
    # DBLE(MtoFT))) HTGRL = 0.0): where EXP(HTGRL)·MtoFT overflows (FMKILL-fallback sprouts, RDJ ≈ -8e4) the growth is 0.
    # The calibration's copy (regent.f:1836-1841) has no guard: guard=false.
    guard && Float64(pre) > _BC_STHG_OVF && return 0f0
    return fexp(max(-88f0, pre)) * 3.28084f0                # MtoFT
end
