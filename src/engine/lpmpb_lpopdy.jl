# =============================================================================
# lpmpb_lpopdy.jl — LPMPB's population-dynamics model of an epidemic (keyword POPDYN): mpbdrv.f, mpgr.f, surfce.f, mpbmod.f, tafit.f.
#
# FVS dropped the insect models in 2015 with faults in this path; this is the model as docs/patches/insects_mpb_popdyn.patch repairs it
# (docs/FVS_SOURCE_BUGS.md, "Insect models"), compared with FVS built from that patch. BETIN is also checked on its own
# (test/unit/test_lpopdy_chain.jl).
# =============================================================================

const LPO_EPS    = 1.0e-6
const LPO_BMIN   = 1.0e-10
const LPO_SQFTPA = 43560.0f0
const LPO_CE     = 1.0f0
const LPO_CF     = (0.01f0, 0.01f0, 0.5f0)       # CF1, CF2, CF3 (mpbint.f)
const LPO_PGRX   = Float32[0.0, 0.7, 1.0, 1.3, 1.5]   # mpbmod.f resistance table
const LPO_TAY    = Float32[2.0, 2.1, 2.4, 2.7, 3.0]
const LPO_PCTCO  = 65.0f0

"The epidemic MPBCOM and MPBMOD's saved locals carry from cycle to cycle."
Base.@kwdef mutable struct MpbPop
    yr::Int = 0                                    # MPBYR, the year of the epidemic; above 0 between cycles: it goes on
    sadlpp::Float32 = 0f0                          # SADLPP, surface of dead lodgepole per acre
    lgo::Bool = true; pass1::Bool = true
    ta::Float32 = 0f0; by::Float32 = 0f0; p::Float32 = 0f0; sexrat::Float32 = 0.66f0
    tm::Vector{Float32} = zeros(Float32, 30)       # trees killed so far, by class
    resist::Float32 = 0f0; fm1::Vector{Float32} = zeros(Float32, 3)                # for DEBUG
    pgr::Float32 = 0.9f0                           # MPGR
    rec::Vector{Int} = Int[]; odg::Vector{Float32} = Float32[]; npyr::Int = 0      # MPSVDG
    nlp::Int = 0; tprob::Float32 = 0f0             # ILP and TPROB, before tripling
    plot::MpbPlot = MpbPlot()
end

# -----------------------------------------------------------------------------
# BETIN incomplete-beta package (betin/forw/back/pqsml/mpbgam.f), Float64.
# -----------------------------------------------------------------------------
function _lpo_mpbgam(xx::Float64)::Float64
    zz = xx
    local dlgam::Float64
    if xx > 1.0e10
        dlgam = xx < 1.0e70 ? zz*(dlog(zz)-1.0) : 1.0e75
    elseif xx <= 1.0e-9
        dlgam = -1.0e75
    else
        term = 1.0
        while zz <= 18.0
            term *= zz; zz += 1.0
        end
        rz2 = 1.0/zz^2
        dlgam = (zz-0.5)*dlog(zz) - zz + Float64(0.9189385332046727f0) - dlog(term) +
            (1.0/zz)*(0.8333333333333333e-1 - (rz2*(0.2777777777777777e-2 +
            (rz2*(0.7936507936507936e-3 - (rz2*(0.5952380952380952e-3)))))))
    end
    return dexp(dlgam)
end

function _lpo_pqsml(x::Float64, p::Float64, q::Float64)::Float64
    u = dpow(x, p); s = u/p; xk = 0.0
    while true
        xk += 1.0
        u = (xk-q)*x*u/xk
        v = u/(xk+p)
        s += v
        abs(v) > abs(LPO_EPS*s) || break
    end
    return s*_lpo_mpbgam(p+q)/(_lpo_mpbgam(p)*_lpo_mpbgam(q))
end

function _lpo_forw(x::Float64, p::Float64, q::Float64, x1::Float64, x2::Float64, n::Int)::Float64
    n < 1 && return x1
    n == 1 && return x2
    n1 = n-1; t1 = x1; pq1 = p+q-1.0; xa1 = 1.0-x; forr = x2
    for i in 1:n1
        xi = Float64(i); temp = forr
        forr = forr + (forr-t1)*(pq1+xi)*xa1/(xi+q)
        t1 = temp
    end
    return forr
end

function _lpo_back(x::Float64, p::Float64, q::Float64, z::Float64, n::Int)::Float64
    bk = z
    n == 0 && return bk
    q1 = q-1.0; ap = z; fn = Float64(n); xnu = Float64(n+n+6)
    while true
        xn = xnu; r = 0.0; bk = z
        while true
            xn -= 1.0
            t = p + xn
            u = (t+q1)*x
            r = u/(u+t-t*r)
            xn <= fn && (bk = r*bk)
            bk < LPO_BMIN && return bk
            xn > 1.0 || break
        end
        abs(bk-ap) < abs(LPO_EPS*bk) && return bk
        ap = bk; xnu += 5.0
    end
end

"BETIN (betin.f): regularized incomplete beta I_x(a,b), DOUBLE precision."
function mpb_betin(a::Float64, b::Float64, x::Float64)::Float64
    (a > 0.0 && b > 0.0 && x >= 0.0 && x <= 1.0) || return 0.0
    ia = trunc(Int, a); p = a - ia
    if p == 0.0; p = 1.0; ia -= 1; end
    (x == 0.0 || x == 1.0) && return x
    local bet::Float64
    if x <= 0.5
        q = b; m = trunc(Int, q); q1 = q - m
        if q1 == 0.0; q1 = 1.0; m -= 1; end
        x1 = _lpo_pqsml(x, p, q1)
        x2 = m > 0 ? _lpo_pqsml(x, p, q1+1.0) : 0.0
        bet = _lpo_back(x, p, q, _lpo_forw(x, p, q1, x1, x2, m), ia)
    else
        y = 1.0 - x; q = p; p = b; m = trunc(Int, p); p1 = p - m
        if p1 == 0.0; m -= 1; p1 = 1.0; end
        x1 = _lpo_back(y, p1, q,      _lpo_pqsml(y, p1, q),      m)
        x2 = _lpo_back(y, p1, q+1.0,  _lpo_pqsml(y, p1, q+1.0),  m)
        bet = 1.0 - _lpo_forw(y, p, q, x1, x2, ia)
    end
    bet < LPO_BMIN && (bet = 0.0)
    return bet
end

# -----------------------------------------------------------------------------
# Phloem model (mpbdrv.f:106-116) — XPT per LP tree.
# -----------------------------------------------------------------------------
"XPT phloem thickness proxy: exp(-3.17152 + .12591 ln(BAI5) + .50932 ln(DBH) - .0077 HT), 0 if BAI5≤1e-4."
@inline function mpb_phloem_xpt(dbh::Float32, dg::Float32, ht::Float32)::Float32
    dds5 = (2.0f0*dbh*dg + dg*dg)/2.0f0
    bai5 = dds5*0.7853982f0
    bai5 <= 0.0001f0 && return 0.0f0
    return fexp(-3.17152f0 + 0.12591f0*flog(bai5) + 0.50932f0*flog(dbh) - 0.0077f0*ht)
end

"""
    mpb_svdg!(s)

MPSVDG (mpgr.f): the dominant lodgepole records (PCT 65 or more) with their diameter growth before this cycle's DGDRIV, and the years it covers.
"""
function mpb_svdg!(s::StandState)
    e = (s.mpb::MpbState).pop; c = s.control; cyc = Int(c.cycle); t = s.trees
    empty!(e.rec); empty!(e.odg)
    cyc == 0 && c.growth_idg > 1 && return nothing                  # measured growth of the coming period: no ratio
    for i in insect_sp_records(s, mpb_idxlp(s.variant))
        t.crown_ratio[i] < LPO_PCTCO || (push!(e.rec, i); push!(e.odg, cyc == 0 ? something(_cycle1_do220_dg(s, i), t.diam_growth[i]) : t.diam_growth[i]))
    end
    e.npyr = cyc == 0 ? inventory_ifint(s) : cycle_year_at(c, cyc) - cycle_year_at(c, cyc - 1)
    (s.mpb::MpbState).debug && rpt(s, "(/,'IN PGR - ',I4,' TREE RECS SELECTED; PCTCO=',F8.3,' NPYR=',I3)", length(e.rec), LPO_PCTCO, e.npyr)       # mpgr.f:141
    return nothing
end

"MPGR (mpgr.f): the periodic growth ratio of those records, new growth over old on a YR basis. (A record without past growth has none.)"
function mpb_mpgr!(s::StandState, prob::AbstractVector{Float32})
    e = (s.mpb::MpbState).pop; t = s.trees
    e.pgr = 0.9f0
    length(e.rec) > 2 || return nothing
    scale = htg_period(s.variant) / Float32(e.npyr); sump = 0f0; avrat = 0f0    # YR (blkdat.f): 5 in OC and OP, else 10
    debug = (s.mpb::MpbState).debug
    for (j, (i, g)) in enumerate(zip(e.rec, e.odg))
        d2 = t.dbh[i] * variant_bratio(s, t.species[i], t.dbh[i], t.height[i])
        x = d2 * d2 - g * (2f0 * d2 - g) * scale
        odg = x > 0.000001f0 ? d2 - sqrt(x) : 0f0
        debug && rpt(s, "('J=',I4,' I=',I4,' D1=',F5.2,' D2=',F5.2,' FDG=',F4.2,' ODG=',F4.2,' PRB=',F6.3)", j, i, d2 - g, d2, t.diam_growth[i], odg, prob[i])
        odg <= 0f0 && continue
        sump = sump + prob[i]; avrat = avrat + (t.diam_growth[i] / odg * prob[i])
    end
    sump > 0f0 && (e.pgr = avrat / sump)
    debug && rpt(s, "(/,'IN MPGR - ICYC=',I3,'; PGR=',F8.3,'; SUMP=',F8.3)", Int(s.control.cycle) + 1, e.pgr, sump)
    return nothing
end

"SURFLP (surflp.f): surface to a 5-inch top of a lodgepole of diameter `d`."
@inline mpb_surflp(d::Float32) = d > 5.0f0 ? 8.835f0 * d - 40.82f0 : d * 0.672f0

# mpblkd<v>.f MPBSPM: the surface equation of each species (W white pine, L larch, D Douglas-fir, P ponderosa pine, . the host);
# the variants without a file from data/insect_hosts.csv.
mpb_spm(v) = v isa BlueMountains ? "WLDDLL.WDPLLLLDDLD" : v isa CentralIdaho ? "WLDDDD.WDPWLLLDLDLD" :
    v isa CentralRockies ? "DDDDDLLLLL.LPLWLWWWDDDDDDDDDLLLLLLLPLD" : v isa EastCascades ? "WLDDDD.WDPDLLLDDLLLDDLDDDDDDDDLD" :
    v isa EasternMontana ? "LLDLLL.WDPDDDDDDDLD" : v isa InlandEmpire ? "WLDDDD.WDPLWLLLLLDDDDDL" : v isa SouthCentralOregon ?
    "WWDDLL.WDPLDDDDLLLDLLLDDDDDDDDDLD" : v isa Teton ? "WLDLWD.WDPLLLLDDLD" : v isa Utah ? "WLDDWD.WDPLLDLLLLDDDDDLD" :
    v isa Kootenai ? "WLDDDD.WDPD" : (h = insect_hosts(v); h === nothing || isempty(h.mpb) ? "WLDDDD.WDPD" : h.mpb)

"SURFCE (surfce.f): the surface to 5-inch tops of all trees that are not lodgepole, per acre (SNOHST)."
function mpb_snohst(s::StandState, prob::AbstractVector{Float32})::Float32
    t = s.trees; lp = mpb_idxlp(s.variant); sno = 0f0
    for (sp, eq) in enumerate(mpb_spm(s.variant))
        sp == lp && continue
        for i in insect_sp_records(s, sp)
            ld = flog(t.dbh[i]); h = t.height[i]; lh = flog(h); v = t.cuft_vol[i]
            x = eq == 'W' ? 19.6794f0 + 0.2345f0 * h + 0.1363f0 * v + 0.8841f0 * (-1.8673f0 + 0.86f0 * ld + 1.07854f0 * lh) :
                eq == 'L' ? 31.90062f0 - 0.12195784f0 * h + 0.071106f0 * v + 0.972312f0 * (-3.0779f0 + 0.062565f0 * ld + 1.46018f0 * lh) :
                eq == 'D' ? 19.4183f0 + 0.2631f0 * h + 0.2593f0 * v + 0.8274f0 * (-1.73648f0 + 0.912291f0 * ld + 1.010666f0 * lh) :
                            9.1767f0 + 0.4531f0 * h + 0.3719f0 * v + 0.7589f0 * (-1.51556f0 + 0.99399f0 * ld + 0.93723f0 * lh)
            x >= 0f0 && (sno = sno + x * prob[i])
        end
    end
    return sno
end

"EFELEV and EFLAT (mpbmod.f) from the elevation in hundreds of feet and the latitude."
mpb_efelev(elev::Float32)::Float32 = clamp(2.62f0 - 2.70f-2 * (elev <= 0f0 ? 63f0 : elev), 0f0, 1f0)
mpb_eflat(forlat::Float32)::Float32 = clamp(4.667f0 - 8.333f-2 * forlat, 0f0, 1.5f0)

"PMSLP (pmslp.f): linear interpolation in a table; outside it the last value."
function mpb_pmslp(xx::Float32, x::Vector{Float32}, y::Vector{Float32})::Float32
    for i in 1:length(x)-1
        x[i] <= xx <= x[i+1] && return y[i] + ((y[i+1] - y[i]) / (x[i+1] - x[i])) * (xx - x[i])
    end
    return y[end]
end

"TAFIT (tafit.f): the threshold at which a parabola through three trials reaches `y0`. (Its X01 and X02 keep the values of the call before.)"
function mpb_tafit(q::MpbinOnly, x, y, y0::Float32, tamid::Float32; tr::Union{Nothing,Function} = nothing)::Float32
    d = 0f0; x1 = x2 = -999f0
    a = (y[1] - y[2]) / ((x[1] - x[3]) * (x[1] - x[2])) - (y[2] - y[3]) / ((x[2] - x[3]) * (x[1] - x[3]))
    b = (y[2] - y[3] - a * (x[2]^2 - x[3]^2)) / (x[2] - x[3])
    c = y[1] - a * x[1]^2 - b * x[1]
    if a == 0f0
        x0 = b == 0f0 ? x[1] : (y0 - c) / b                         # (three equal trials: 0/0 in stock FVS)
    else
        d = b^2 - 4f0 * a * (c - y0)
        if d < 0f0
            x0 = -b / (a + a)
        else
            x1 = (-b + sqrt(d)) / (2f0 * a); x2 = (-b - sqrt(d)) / (2f0 * a)
            x0 = abs(tamid - x1) > abs(tamid - x2) ? x2 : x1
        end
    end
    tr === nothing || tr(a, b, c, d, x0, x0, x1, x2)
    return min(max(x0, q.tamin), q.tamax)
end

"""
    mpb_mod!(s, m, class, surf, diam, phloem; snohst, tprob, elev, iy0, ifint, last) -> (survivors, MPBTPAK)

MPBMOD (mpbmod.f): the epidemic, year by year, on the lodgepole classes (`class` trees per acre). It ends when fewer than one beetle per acre
emerges or after MAXYEARS, or goes on in the next cycle (`m.pop.yr` stays above 0) when its next year is that cycle's first. With PARTIAL
the threshold of aggregation is first fitted: three trials of the years the epidemic has already run, then TAFIT for the surface killed so far.
"""
function mpb_mod!(s, m::MpbState, class::Vector{Float32}, surf::Vector{Float32}, diam::Vector{Float32}, phloem::Vector{Float32};
                  snohst::Float32 = 0f0, tprob::Float32 = sum(class), elev::Float32 = 0f0, iy0::Int = 0, ifint::Int = 10, last::Bool = true)
    q = m.kw; e = m.pop; nc = length(class); ng = q.ng; ninc = q.incrs + 1; dst = q.dst
    w(f, l...) = ins_w(s, m.out, m.debug, f, l...); db = m.debug && rpt_on(s)
    yrs(n, i, x0) = haskey(q.yr, n) ? q.yr[n][i] : x0
    lps = !isdisjoint(q.on, (2, 36, 37)); ldc = !isdisjoint(q.on, (3, 38)); lagg = 7 in q.on; lrep = 8 in q.on
    efelev = mpb_efelev(elev); eflat = mpb_eflat(m.forlat)
    start = e.yr == 0; graph = q.graph; sscum = e.sadlpp; tamid = 0f0; ntry = 0
    xt = zeros(Float32, 3); yt = zeros(Float32, 3)
    if start
        e.lgo = q.nepiyr <= 0; e.pass1 = true
        e.lgo || (tamid = (q.tamin + q.tamax) / 2f0; w("(//,'SADLPP = ',F10.2)", e.sadlpp))
    end
    if start && db                                                  # mpbmod.f:164-172
        w("(//,'EFELEV = ',F4.2,'  EFLAT = ',F4.2)", efelev, eflat)
        w("(//,'SWITCHES:   LAGG     LPS     LDC     LREP    MPBGRF',/,T7,5L8)", lagg, lps, ldc, lrep, graph && e.lgo)
    end
    trees = copy(class); agg = zeros(Float32, nc, ninc); ad = zeros(Float32, ninc); amp = zeros(Float32, ninc)
    exodus = Float32[1f0 - fexp(-LPO_CE * dst[g] * dst[g] / (q.excon * LPO_SQFTPA)) for g in 1:ng]
    sexdbh = Float32[0.918f0 - 0.0168f0 * d for d in diam]; efphlm = Float32[max(16.67f0 * x - 0.667f0, 0f0) for x in phloem]
    while true                                                      # labels 8 and 25: a trial, or the epidemic itself
        plotting = graph && e.lgo
        if start
            e.yr = 0; e.sexrat = 0.66f0; sscum = e.lgo ? e.sadlpp : 0f0
            e.by = q.strbug; e.p = q.strp; fill!(e.tm, 0f0); fill!(e.fm1, 0f0)
            if plotting
                e.plot = mpb_plot(ng)
                pt_int!(e.plot, 0, Float32(iy0), Float32[0, 0, e.by, 0, 0, 0, e.sexrat, e.p, 0, 0])
            end
        end
        lastyr = max(e.yr - 1, 0)
        if e.pass1
            e.ta = q.tafac; resist = 0f0
            if !(28 in q.on)                                        # LCRES: no threshold given with AGGTHRES
                resist = mpb_pmslp(e.pgr, LPO_PGRX, LPO_TAY)
                e.ta = min(max(resist, q.tamin), q.tamax)
            end
            e.resist = resist
            w("(/,'PERIODIC GROWTH RATIO = ',F5.3,' RESIST = ',F5.2,'  THRESHOLD OF AGGREGATION = ',F5.2,/)", e.pgr, resist, e.ta)
        end
        copyto!(trees, class); os = 0f0
        for i in 1:nc; os = os + surf[i] * trees[i]; end
        e.lgo && (os = os + e.sadlpp)
        if db                                                       # mpbmod.f:246
            w("(//,'PHLOEM = ',20F6.3)", phloem...); w("(//,'EFPHLM = ',20F6.3)", efphlm...); w("(//,'SEXDBH = ',20F6.3)", sexdbh...)
        end
        if e.lgo || db
            e.yr > 0 && w("(//,40('*'),10X,'STAND HAS BEEN UPDATED',10X,40('*'),//)")
            w("(   T9,'DIAMETER CLASSES',5(T2,'ID',T40,10F9.2,/))", diam...)
            w("(//,T9,'SURFACE AREA/TREE',5(T2,'IS',T40,10F9.2,/))", surf...)
            w("(//,T9,'TREES/ACRE',5(T2,'IT',T40,10F9.2,/))", trees...)
            if db
                w("(//,'IE',T9,'EXODUS(',I1,') =',F8.5,';  FM1(',I1,') =',F8.5)", (x for g in 1:ng for x in (g, exodus[g], g, e.fm1[g]))...)
                ng > 1 && w("(/,'%  **NOTE -- IN THE % LOSS TABLES BELOW, THE PROPORTION OF THE WHOLE POPULATION REPRESENTED',/,'%    BY EACH " *
                            "GENOTYPE IS GIVEN IN THE ''EMERGENCE'' COLUMN.  ALL OTHER VALUES ARE % WITHIN A GENOTYPE.')")
            end
        end
        while true                                                  # label 55: one year
            icalyr = iy0 + e.yr - lastyr; e.yr += 1; y = e.yr
            p = e.p; pq = 1f0 - p
            geno = ng == 3 ? (p * p, 2f0 * p * pq, pq * pq) : (p, pq, 0f0)
            lagg && (e.by = e.by + e.by * yrs(7, y, 0.9f0))
            by = e.by; teb = ntuple(g -> by * geno[g], 3)
            ((y == 1 && e.lgo) || db) && w("(//,'   YEAR ')")
            db && w("('         INC   PIONEER     EFFECTIVE   LIVE (E1)   DEAD AND    AGG. (E3)  AMPLITUDE     # AGG.     RHO3      FM3''S:',/," *
                    "16X,'DENSITY',2('     SURFACE'),'   NON-HOST SUR  SURFACE',/)")
            bold = zeros(Float32, 3); b3sum = zeros(Float32, 3); anex = zeros(Float32, 3); anfml = zeros(Float32, 3, 3)
            tkyr = zeros(Float32, nc); tb1 = 0f0; te1 = 0f0; cem = 0.0; tb1g = zeros(Float32, 3)
            sprayed(i) = lps && diam[i] >= yrs(36, y, 10f0); found = yrs(2, y, 0f0); spkill = yrs(37, y, 0f0)
            for inc in 1:ninc                                       # DO 220
                e1 = 0f0; pse1 = 0f0
                for i in 1:nc; e1 = e1 + surf[i] * trees[i]; sprayed(i) && (pse1 = pse1 + surf[i] * trees[i] * found); end
                pse3 = 0f0; e3 = 0f0; ef3 = 0f0; tagg = 0f0; amp[inc] = 0f0
                for k in 1:inc-1
                    amp[k] = max(q.amp1 - q.amp2 * ad[k] * (1f0 - e.sexrat), 0f0)
                    for i in 1:nc
                        tagg = tagg + agg[i, k]; e3 = e3 + surf[i] * agg[i, k]; ef3 = ef3 + surf[i] * agg[i, k] * amp[k]
                        sprayed(i) && (pse3 = pse3 + surf[i] * agg[i, k] * found)
                    end
                end
                rho1 = 0f0; for i in 1:nc; rho1 = rho1 + trees[i]; end
                pspe1 = e1 > 1f-30 ? pse1 / e1 : 1f0; pspe3 = e3 > 1f-30 ? pse3 / e3 : 1f0
                e2 = os - (e1 + e3) + snohst; effs = e1 + e2 + ef3
                rho = (rho1 / LPO_SQFTPA, max(tprob - tagg - rho1, 0f0) / LPO_SQFTPA, tagg / LPO_SQFTPA)
                cem = inc == 1 ? 1.0 / 2^q.incrs : cem * (q.incrs - (inc - 1) + 1) / (inc - 1)      # EMERG (emerg.f)
                bnew = Float32(by * cem)
                b1inc = 0f0; b3inc = 0f0
                for g in 1:ng
                    b0 = geno[g] * bnew + bold[g]
                    ex = b0 * exodus[g]; lrep && (ex = ex + ex * yrs(8, y, 0.9f0))
                    b0 = b0 - ex
                    fm(k) = (x = -LPO_CF[k] * 2f0 * sqrt(rho[k]) * dst[g] * dst[g] / dst[1]; x > -80f0 ? fexp(x) : 0f0)
                    b1 = b0 * e1 / effs; b2 = b0 * e2 / effs; b3 = b0 * ef3 / effs
                    f1 = b1 * fm(1); f2 = b2 * fm(2); f3 = b3 * fm(3)
                    db && (e.fm1[g] = fm(1))
                    b1 = b1 - f1; b2 = b2 - f2; b3 = b3 - f3
                    lps && (b1 = b1 * (1f0 - pspe1 * spkill); b3 = b3 * (1f0 - pspe3 * spkill))
                    bold[g] = b1 + b2; b1inc = b1inc + b1; b3inc = b3inc + b3; b3sum[g] = b3sum[g] + b3
                    anex[g] = anex[g] + ex
                    anfml[g, 1] = anfml[g, 1] + f1; anfml[g, 2] = anfml[g, 2] + f2; anfml[g, 3] = anfml[g, 3] + f3
                    tb1g[g] = b1
                end
                pioden = e1 > 0f0 ? Float64(b1inc / e1) : 0.0
                xx = 1.0 - ccall((:exp, "libm.so.6"), Float64, (Float64,), -pioden)                 # glibc DEXP
                for i in 1:nc
                    agg[i, inc] = 0f0
                    dta = Float64(e.ta); dsmta = Float64(surf[i]) - dta + 1.0
                    xx != 0.0 && dsmta > 0.0 && (agg[i, inc] = Float32(Float64(trees[i]) * mpb_betin(dta, dsmta, xx)))
                    trees[i] = trees[i] - agg[i, inc]
                end
                ad[inc] = 0f0
                ef3 > 0f0 && for k in 1:inc-1; ad[k] = ad[k] + amp[k] * b3inc / ef3; end
                for g in 1:ng; tb1 = tb1 + tb1g[g]; end
                te1 = te1 + e1
            end
            ss = 0f0; batk = 0f0; nby = 0f0; byt = 0f0
            for inc in 1:ninc                                       # DO 280
                a = ad[inc]; x = -0.117f0 * a
                eggs = 630f0 * (1f0 - (x > -80f0 ? fexp(x) : 0f0))
                for i in 1:nc
                    psurv = 1f0 - fexp(-a * 0.04328f0)
                    a >= 2.595f0 && (psurv = psurv * 6.812f0 * fexp(-1.191f0 * sqrt(a)))
                    young = eggs * psurv * efelev * eflat * efphlm[i]
                    if a >= q.critad
                        kill = agg[i, inc]; tkyr[i] = tkyr[i] + kill; e.tm[i] = e.tm[i] + kill
                        sk = surf[i] * kill; ss = ss + sk; batk = batk + sk * a
                        byinc = young * sk * q.hs; byt = byt + byinc; nby = nby + byinc * sexdbh[i]
                    else
                        trees[i] = trees[i] + agg[i, inc]; agg[i, inc] = 0f0
                    end
                end
            end
            byt > 0f0 && (e.sexrat = nby / byt)
            ldc && (nby = nby - nby * yrs(3, y, 0f0) * yrs(38, y, 0f0))
            e.by = nby
            b3all = 0f0; for g in 1:ng; b3all = b3all + b3sum[g]; end
            b3all == 0f0 || (e.p = ng == 3 ? (b3sum[1] + 0.5f0 * b3sum[2]) / b3all : (b3sum[1] / b3all)^2)
            sscum = sscum + ss
            aden = ss > 0f0 ? batk / ss : 0f0; eden = ss > 0f0 ? byt / ss : 0f0
            earat = batk > 0f0 ? nby / batk : 0f0; apd = tb1 / te1
            plotting && pt_int!(e.plot, ninc, Float32(icalyr), Float32[ss, yrs(16, y, 0f0), nby, apd, aden, eden, e.sexrat, e.p, 0, 0])
            db && w("(//,T3,I5,T10, 'DIAMETER CLASSES',5(T2,'DC',T40,10F9.2,/))", icalyr, diam...)
            if e.lgo || db
                sum3(v) = (x = 0f0; for g in 1:ng; x = x + v[g]; end; x)
                pct(v, b) = abs(b) >= 1f-30 ? 100f0 * v / b : 0f0   # PERCNT
                f(tag) = "(//,T3,I5,T10, '" * tag[1] * "',5(T2,'" * tag[2] * "',T40,10F9.2,/))"
                w(f(("SURVIVING TREES/ACRE", "ST")), icalyr, trees...); w(f(("T/A KILLED THIS YEAR", "TK")), icalyr, tkyr...)
                w("('0',T4,I5,T10, 'CUMULATIVE MORTALITY',5(T2,'CM',T40,10F9.2,/))", icalyr, view(e.tm, 1:nc)...)
                w("(/,T39,'   EMERGENCE      EXODUS  MORTALITY1  MORTALITY2  MORTALITY3   SURVIVORS')")
                col(g) = (teb[g], anex[g], anfml[g, 1], anfml[g, 2], anfml[g, 3], b3sum[g])
                ng > 1 && for g in 1:ng; w("('B',I1,I5,T9,'BEETLES -- GENOTYPE ',I1,T40,6F12.3)", g, icalyr, g, col(g)...); end
                tot = (by, sum3(anex), sum3(view(anfml, :, 1)), sum3(view(anfml, :, 2)), sum3(view(anfml, :, 3)), b3all)
                w("('TB',I5,T9,'TOTAL BEETLES',T40,6F12.3,/,'B')", icalyr, tot...)
                ng > 1 && for g in 1:ng
                    x = col(g)
                    w("('%',I1,I5,T9,'% GENOTYPE(',I1,')',T40,6F12.3)", g, icalyr, g, pct(x[1], by), (pct(v, x[1]) for v in x[2:6])...)
                end
                w("('%T',I5,T9,'% TOTAL',T40,6F12.3,/,'%')", icalyr, (pct(v, by) for v in tot)...)
                w("('S ',I5,T9,'SURFACE KILLED =',F10.2,';','  CUMULATIVE SURFACE KILLED =',F10.2,';','  OFFSPRING =',F10.2,';','  NEXT P =',F8.5" *
                  ",/,'D ',I5,T9,'ATTACK DENSITY =',F8.4,';',' EMERGENCE DENSITY =',F8.3,';',' EMERGENCE/ATTACK =',F8.3,';'," *
                  "' PIONEER DENSITY =',F12.8)", icalyr, ss, sscum, nby, e.p, icalyr, aden, eden, earat, apd)
            end
            if e.lgo
                tmmpb = 0f0; for i in 1:nc; tmmpb = tmmpb + e.tm[i]; end
                w("('MPBTPAK=',F7.1)", tmmpb)
                if !(nby >= 1f0 && e.yr < m.mpmxyr)
                    e.yr = 0; e.sadlpp = 0f0; q.nepiyr = 0
                    return trees, tmmpb
                elseif icalyr == iy0 + ifint
                    last || (e.sadlpp = sscum; return trees, tmmpb)
                    w("(//,25('*'),'    NOTE:  EPIDEMIC IS EXTENDING PAST THE LAST TREE GROWTH CYCLE YEAR    ',25('*'))")
                end
            elseif !(nby >= 1f0 && e.yr < q.nepiyr)
                break
            end
        end
        ntry += 1; start = true; e.pass1 = false                    # label 420: the trials of PARTIAL
        if ntry < 3
            xt[ntry] = e.ta; yt[ntry] = sscum
            e.ta = ntry == 1 ? (xt[1] < q.tamin + q.tatol ? tamid : q.tamin) : (xt[1] > q.tamax - q.tatol ? tamid : q.tamax)
            db && w("(/,100('*'),//,'RESIST = ',F5.2,'  TA = ',5F5.2)", e.resist, e.ta)
        else
            xt[3] = e.ta; yt[3] = sscum
            e.ta = mpb_tafit(q, xt, yt, e.sadlpp, tamid; tr = !db ? nothing : (x...) ->
                             w("(//,'A,B,C,DISCRM =',1P4G12.4,'  XAVE,X0,X01,X02 =',4G12.4)", x...)); e.lgo = true
            db && w("(/,100('*'),//,'RESIST = ',F5.2,'  TA = ',5F5.2)", e.resist, e.ta)
        end
    end
end

"""
    mpb_drv!(s, prob, wk2) -> MPBTPAK

MPBDRV (mpbdrv.f) on the tripled list: phloem thickness, the classes of GARBEL, the surfaces, the epidemic, and WK2 from each class's survival.
"""
function mpb_drv!(s::StandState, prob::AbstractVector{Float32}, wk2::AbstractVector{Float32})
    m = s.mpb::MpbState; e = m.pop; t = s.trees; c = s.control; cyc = Int(c.cycle)
    e.yr == 0 && mpb_mpgr!(s, prob)
    lp = insect_sp_records(s, mpb_idxlp(s.variant))
    xpt = zeros(Float32, t.n)
    for i in lp; xpt[i] = mpb_phloem_xpt(t.dbh[i], t.diam_growth[i], t.height[i]); end
    m.debug && rpt(s, "('CALLING GARBEL (LP)')")
    cl, diam, phloem, lo, hi = garbel!(lp, prob, (t.dbh, xpt), (m.kw.better[1], m.kw.better[2]), min(e.nlp, Int(m.nclass)), 0.5f0)
    e.yr == 0 && mpb_head!(s, m)
    y0 = cycle_year_at(c, cyc); surf = Float32[mpb_surflp(d) for d in diam]; sno = mpb_snohst(s, prob)
    m.debug && rpt(s, "(/,'SNOHST (TOTAL NON-LPP SURFACE AREA TO 5 INCH TOPS) ',E14.7,//,'LPP SURFACE AREA BY CLASS . . .',//,3(10E13.3,/))",
                   sno, surf...)                                                                                        # surfce.f:114
    # mpbmod.f:154's default for an elevation of 0 never applies: STDINFO and the database take positive values only, and every variant sets one
    left, tmmpb = mpb_mod!(s, m, cl, surf, diam, phloem; snohst = sno, tprob = e.tprob,
                           elev = s.plot.elevation, iy0 = y0, ifint = cycle_year_at(c, cyc + 1) - y0, last = cyc + 1 >= _op_ncyc(s))
    e.yr > 0 && (m.out.work[cyc+2] = true)
    m.debug && rpt(s, "(/,'SURVIV . . .',//,3(10E13.3,/))", (left[k] / cl[k] for k in eachindex(cl))...)
    for k in eachindex(cl)
        dead = 1f0 - left[k] / cl[k]
        for i in view(lp, lo[k]:hi[k])
            x = prob[i] * dead
            x > wk2[i] && (wk2[i] = x)
            prob[i] - wk2[i] < 1f-6 && (wk2[i] = prob[i] - 1f-6)
        end
    end
    m.debug && rpt(s, "(//,'MPBYR = ',I3,' MPBGRF = ',L2)", e.yr, m.kw.graph)
    e.yr > 0 || !m.kw.graph || mpb_plot_report!(s, m)
    return tmmpb
end
