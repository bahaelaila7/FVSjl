# =============================================================================
# organon_mortality.jl — OC (Oregon Coast) ORGANON SWO mortality (chunk C6).
#
# Ported from (ORGANON edition SWO / VERSION=1 path only):
#   • organon/mortality.f — MORTAL_RUN (whole-stand mortality driver: individual-tree PM +
#                           SDI-based additional mortality), PM_SWO (the per-tree logistic-mortality
#                           linear predictor), PM_FERT (fertilizer mortality adjustment), QUAD1
#                           (SDI quadratic-mean-diameter target), OLDGRO (old-growth OG; reused C5).
#   • oc/morts.f:498-504 — the FVS-side copy-back: for the ORGANON path `WK2(I)=MORTEXP(I)·(FINT/5)`
#                          (=MORTEXP at FINT=5), MORTEXP(I)=DEADEXP(I)·NPTS (execute2.f:431). The C6
#                          validation target is DEADEXP = EXPAN·PM (trees dying per acre).
#
# SCOPE: the ORGANON SWO mortality core — the deterministic (DGSD=0) per-tree DEADEXP that C4/C5 have
# been consuming as the measured MORTEXP. MORT (INDS(9)=1, oc/grinit.f:364) enables SDI-based
# additional mortality; on a below-carrying-capacity stand (RD ≤ RDCC=0.60) the base individual-tree
# mortality is used and the KR1 density adjustment does not fire, but it is ported faithfully for
# dense stands. VERSION=1 (SWO) ONLY; NWO(2)/SMC(3)/RAP(4) (OP) raise a clear error.
#
# MORTAL_RUN runs inside GROW AFTER growth-1/2 (DGRO/HGRO computed) but BEFORE the DBH/HT update, so
# it sees the ORIGINAL DBH/HT/EXPAN + the C3 dgro (GROWTH(:,2)) for the post-growth BA. It uses the
# start-of-growth BAL (BAL1/BALL1) and the SUBMAX A1/A2. OLDGRO(XIND=0) here is the PRE-growth OG.
#
# MEASURED bit-exact vs the live FVSoc_clean oracle (scoped `DEBUG 1 / DGDRIV HTGF CROWN MORTS`,
# stand S248112 / ocmin, all 27 records) — the dgdriv `MORTEXP` dump. See docs/OC_VARIANT_PORT_AUDIT.md.
# =============================================================================

# --- PM_SWO MPAR(18,9): B0..B7 + POW (species groups 1..18) ------------------------------------
const OC_PM_SWO_B0  = Float32[-4.648483270,-2.215777201,-1.050000682,-1.531051304,-1.922689902,-1.166211991,-0.761609,-4.072781265,-6.089598985,-4.317549852,-2.410756914,-2.990451960,-2.976822456,-6.00031085,-3.108619921,-2.0,-3.020345211,-1.386294361]
const OC_PM_SWO_B1  = Float32[-0.266558690,-0.162895666,-0.194363402,0.0,-0.136081990,0.0,-0.529366,-0.176433475,-0.245615070,-0.057696253,0.0,0.0,0.0,-0.10490823,-0.570366764,-0.5,0.0,0.0]
const OC_PM_SWO_B2  = Float32[0.003699110,0.003317290,0.003803100,0.0,0.002479863,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.018205398,0.015,0.0,0.0]
const OC_PM_SWO_B3  = Float32[-2.118026640,-3.561438261,-3.557300286,0.0,-3.178123293,-4.602668157,-4.74019,-1.729453975,-3.208265570,0.0,-1.049353753,0.0,-6.223250962,-0.99541909,-4.584655216,-3.0,-8.467882343,0.0]
const OC_PM_SWO_B4  = Float32[0.025499430,0.014644689,0.003971638,0.0,0.0,0.0,0.0119587,0.0,0.033348079,0.004861355,0.008845583,0.0,0.0,0.00912739,0.014926170,0.015,0.013966388,0.0]
const OC_PM_SWO_B5  = Float32[0.003361340,0.0,0.005573601,0.0,0.004684133,0.0,0.00756365,0.012525642,0.013571319,0.00998129,0.0,0.002884840,0.0,0.87115652,0.012419026,0.01,0.009461545,0.0]
const OC_PM_SWO_B6  = Float32[0.013553950,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0]
const OC_PM_SWO_B7  = Float32[-2.723470950,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0]
const OC_PM_SWO_POW = Float32[1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0]

"""
    oc_pm_swo(g, dbh, cr, si_1, bal, og) -> (pm, pow)

organon/mortality.f PM_SWO — the logistic-mortality linear predictor for species group `g`. `si_1`
is SITE_1−4.5 (so `si_1+4.5` = raw site), `bal` = basal-area-in-larger (start-of-growth), `og` =
old-growth indicator. Returns the linear predictor and POW (=MPAR(g,9)).
"""
@inline function oc_pm_swo(g::Int, dbh::Float32, cr::Float32, si_1::Float32, bal::Float32, og::Float32)
    b0 = OC_PM_SWO_B0[g]; b1 = OC_PM_SWO_B1[g]; b2 = OC_PM_SWO_B2[g]; b3 = OC_PM_SWO_B3[g]
    b4 = OC_PM_SWO_B4[g]; b5 = OC_PM_SWO_B5[g]; b6 = OC_PM_SWO_B6[g]; b7 = OC_PM_SWO_B7[g]
    pow = OC_PM_SWO_POW[g]
    if g == 14   # Oregon white oak
        pm = b0 + b1*dbh + b2*(dbh*dbh) + b3*cr + b4*(si_1 + 4.5f0) + b5*flog(bal + 5.0f0)
    else
        pm = b0 + b1*dbh + b2*(dbh*dbh) + b3*cr + b4*(si_1 + 4.5f0) + b5*bal + b6*bal*fexp(b7*og)
    end
    return pm, pow
end

"organon/mortality.f PM_FERT — fertilizer mortality adjustment (VERSION<=3). 0.0 with no fert."
function oc_pm_fert(g::Int, cyclg::Int, pn::Vector{Float32}, yf::Vector{Float32})
    if g == 1
        pf1 = 0.0000552859f0; pf2 = 1.5f0; pf3 = -0.5f0
    else
        pf1 = 0.0f0; pf2 = 1.0f0; pf3 = 0.0f0
    end
    xtime = Float32(cyclg)*5.0f0
    fertx1 = 0.0f0
    @inbounds for ii in 2:5
        fertx1 += pn[ii]*fexp((pf3/pf2)*(yf[1]-yf[ii]))
    end
    fertx2 = fexp(pf3*(xtime - yf[1]))
    return pf1*fpow(pn[1] + fertx1, pf2)*fertx2
end

"organon/mortality.f QUAD1 (VERSION<=3) — SDI quadratic-mean-diameter target."
@inline function oc_quad1(ni::Float32, no::Float32, rdcc::Float32, a1::Float32)
    a2 = 0.62305f0; a3 = 14.39533971f0
    a4 = -(flog(rdcc)*a2/a1)
    x = a1 - a2*flog(ni) - (a1*a4)*fexp(-a3*(flog(no) - flog(ni)))
    return fexp(x)
end

"""
    organon_ramort!(pmk, species, expan, n, raage, ran)

organon/mortality.f RAMORT (MORTAL_RUN:122-127, VERSION≤3, RAAGE≥55): raise the red-alder (FIA 351) logistic
predictors by KR1 so the stand's red-alder mortality reaches the yield-table loss RAN·(1−RATPAN2/RATPAN1) (Worthington
QMD/BA at RAAGE and RAAGE+5); a non-positive table TPA kills every red alder (PMK=1000). `ran` = ΣEXPAN of the alders.
"""
function organon_ramort!(pmk::Vector{Float32}, species::AbstractVector{<:Integer}, expan::Vector{Float32}, n::Int,
                         raage::Float32, ran::Float32)
    kb = 0.005454154f0
    ramort1 = 0f0
    @inbounds for i in 1:n
        species[i] == 351 || continue
        pm = 1f0/(1f0 + fexp(-pmk[i])); ramort1 += expan[i]*pm
    end
    raqmdn1 = 3.313f0 + 0.18769f0*raage - 0.000198f0*raage*raage
    raban1 = -26.1467f0 + 5.31482f0*raage - 0.037466f0*raage*raage
    a5 = raage + 5.0f0
    raqmdn2 = 3.313f0 + 0.18769f0*a5 - 0.000198f0*(a5*a5)
    raban2 = -26.1467f0 + 5.31482f0*a5 - 0.037466f0*(a5*a5)
    ratpan1 = raban1/(kb*raqmdn1*raqmdn1)
    ratpan2 = raban2/(kb*raqmdn2*raqmdn2)
    if !(ratpan1 > 0f0 && ratpan2 > 0f0)
        @inbounds for i in 1:n; species[i] == 351 && (pmk[i] = 1000f0); end
        return pmk
    end
    ramort2 = ran*(1f0 - ratpan2/ratpan1)
    if ramort1 < ramort2
        kr1 = 0f0
        for kk in 1:7
            nk = 10f0/fpowi(10f0, kk)
            while true
                kr1 += nk
                ramort1 = 0f0
                @inbounds for i in 1:n
                    species[i] == 351 || continue
                    pm = 1f0/(1f0 + fexp(-(kr1 + pmk[i]))); ramort1 += expan[i]*pm
                end
                if ramort1 > ramort2
                    kr1 -= nk; break
                end
            end
        end
        @inbounds for i in 1:n; species[i] == 351 && (pmk[i] = kr1 + pmk[i]); end
    end
    return pmk
end

"""
    organon_mort_ind!(stor, cyclg, rd, rda, sqmda, stn, qmda, na, a1, a2, a3, rdcc) -> (ind, a1max, no)

organon/mortality.f MORTAL_RUN:80-84 + :150-204 (VERSION≤3) — the stand-density mortality regime: IND=1 ⇒ the
A1MAX max-size-density line, IND=0 ⇒ the QUAD1 approach curve from NO. NO / RD0 / A1MAX / PA1MAX are carried across
cycles in the /ORGANON/ STOR array (execute2.f:147-152 load, :442-447 store; zeroed at grinit.f:422-427): at CYCLG=0
RD0=RD, NO=0, A1MAX=A1 and the stand's starting regime is chosen; later cycles keep a stand that STARTED over the
line (RD0≥1) on the IND=1 line (A1MAX capped by the previous PA1MAX), switch a stand that grew past RD=1 with no NO onto
it, and otherwise keep the carried NO (set once, when RD first exceeds RDCC). Mutates `stor` (1=NO,2=RD0,5=A1MAX,6=PA1MAX).
"""
function organon_mort_ind!(stor::AbstractVector{Float32}, cyclg::Int, rd::Float32, rda::Float32, sqmda::Float32,
                           stn::Float32, qmda::Float32, na::Float32, a1::Float32, a2::Float32, a3::Float32, rdcc::Float32)
    no = stor[1]; rd0 = stor[2]; a1max = stor[5]; pa1max = stor[6]
    if cyclg == 0
        rd0 = rd; no = 0f0; a1max = a1
    end
    ind = 0
    if cyclg == 0
        if rd >= 1f0
            a1max = rda > rd ? (flog(sqmda) + a2*flog(stn)) : (flog(qmda) + a2*flog(na))
            ind = 1
            a1max < a1 && (a1max = a1)
            pa1max = a1max
        else
            ind = 0
            rd > rdcc && (no = stn*fpow(flog(rd)/flog(rdcc), -1f0/a3))
        end
    else
        if rd0 >= 1f0
            ind = 1
            a1max = flog(qmda) + a2*flog(na)
            a1max > pa1max && (a1max = pa1max)
            a1max < a1 && (a1max = a1)
            pa1max = a1max
        elseif rd >= 1f0 && no <= 0f0
            a1max = rda > rd ? (flog(sqmda) + a2*flog(stn)) : (flog(qmda) + a2*flog(na))
            ind = 1
            a1max < a1 && (a1max = a1)
            pa1max = a1max
        else
            ind = 0
            (rd > rdcc && no <= 0f0) && (no = stn*fpow(flog(rd)/flog(rdcc), -1f0/a3))
        end
    end
    stor[1] = no; stor[2] = rd0; stor[5] = a1max; stor[6] = pa1max
    return ind, a1max, no
end

"""
    organon_mortal_swo(buf, dgro, hgro, spgrp, bal1, ball1, a1, a2; si_1, cyclg=0, mort=true)
        -> deadexp::Vector{Float32}

organon/mortality.f MORTAL_RUN (VERSION=1) — the whole-stand ORGANON mortality pass off the C1
`/ORGANON/` buffer and the C3 `dgro`/SUBMAX `a1`,`a2`/start-of-growth BAL. Returns `deadexp[i]` =
EXPAN·PM (trees dying/acre) — the value `oc/morts.f:499` copies into the FVS mortality (`MORTEXP`).
Runs before the DBH/HT update, so it sees the ORIGINAL DBH/HT/EXPAN + `dgro` for the post-growth BA.
"""
function organon_mortal_swo(buf::OrganonBuffer, dgro::Vector{Float32}, hgro::Vector{Float32},
        spgrp::Vector{Int32}, bal1::Vector{Float32}, ball1::Vector{Float32}, a1::Float32,
        a2::Float32; si_1::Float32, cyclg::Int=0, mort::Bool=true, stor::AbstractVector{Float32}=zeros(Float32, 6),
        raage::Float32=0f0, expan_out::Union{Nothing,Vector{Float32}}=nothing)
    n = buf.ntrees
    ib = 5
    a3 = 14.39533971f0
    rdcc = 0.60f0
    kb = 0.005454154f0
    pn = zeros(Float32, 5); yf = zeros(Float32, 5)
    dbh0 = buf.dbh1; ht0 = buf.ht1or; cr0 = buf.cr1
    expan = copy(buf.expan1)                       # TDATAR(:,4) — mutated by mortality
    deadexp = zeros(Float32, n)
    pmk = zeros(Float32, n)
    pow = ones(Float32, n)

    stba = 0.0f0; stn = 0.0f0; ran = 0.0f0
    @inbounds for i in 1:n
        stba += (dbh0[i]*dbh0[i])*kb*expan[i]
        stn  += expan[i]
        buf.species[i] == 351 && (ran += expan[i])   # mortality.f:64-66 RAN (VERSION≤3)
    end
    ran <= 0.0001f0 && (raage = 0f0)
    sqmda = sqrt(stba/(kb*stn))
    rd = stn/fexp(a1/a2 - flog(sqmda)/a2)

    # OLDGRO(XIND=0) — pre-growth old-growth indicator (growth terms drop out at XIND=0)
    og1 = oc_oldgro(spgrp, dbh0, ht0, expan, dgro, hgro, deadexp, n, ib, 0.0f0)

    # individual-tree mortality linear predictors
    @inbounds for i in 1:n
        expan[i] <= 0.0f0 && continue
        g = Int(spgrp[i])
        fertadj = oc_pm_fert(g, cyclg, pn, yf)
        sbal1 = oc_get_bal(dbh0[i], ball1, bal1)
        cr = cr0[i]                                # SCR=0 ⇒ CR = TDATAR(:,3)
        pm, p = oc_pm_swo(g, dbh0[i], cr, si_1, sbal1, og1)
        pow[i] = p
        pmk[i] = pm + fertadj
    end
    raage >= 55.0f0 && organon_ramort!(pmk, buf.species, expan, n, raage, ran)   # mortality.f:122-127

    # first-pass NA/BAA (post-growth BA uses DBH+DGRO)
    na = 0.0f0; baa = 0.0f0
    @inbounds for i in 1:n
        cr = cr0[i]
        cradj = cr <= 0.17f0 ? (1.0f0 - fexp(-fpow(25.0f0*cr, 2.0f0))) : 1.0f0
        xpm = 1.0f0/(1.0f0 + fexp(-pmk[i]))
        ps = fpow(1.0f0 - xpm, pow[i])
        pm = 1.0f0 - ps*cradj
        na  += expan[i]*(1.0f0 - pm)
        baa += kb*((dbh0[i]+dgro[i])*(dbh0[i]+dgro[i]))*expan[i]*(1.0f0 - pm)
    end

    apply_base = true
    if mort
        qmda = sqrt(baa/(kb*na))
        rda = na/fexp(a1/a2 - flog(qmda)/a2)
        ind, a1max, no = organon_mort_ind!(stor, cyclg, rd, rda, sqmda, stn, qmda, na, a1, a2, a3, rdcc)
        qmdp = (ind == 0 && no > 0.0f0) ? oc_quad1(na, no, rdcc, a1) : fexp(a1max - a2*flog(na))
        if rd <= rdcc || qmdp > qmda
            apply_base = true
        else
            apply_base = false
            # SDI density adjustment — iterate KR1 up until QMDP≥QMDA (organon/mortality.f:239-298)
            kr1 = 0.0f0
            for kk in 1:7
                nk = 10.0f0/fpow(10.0f0, Float32(kk))
                while true
                    kr1 += nk
                    naa = 0.0f0; baaa = 0.0f0
                    @inbounds for i in 1:n
                        expan[i] < 0.001f0 && continue
                        cr = cr0[i]
                        cradj = cr <= 0.17f0 ? (1.0f0 - fexp(-fpow(25.0f0*cr, 2.0f0))) : 1.0f0
                        xpm = 1.0f0/(1.0f0 + fexp(-(kr1 + pmk[i])))
                        ps = fpow(1.0f0 - xpm, pow[i])
                        pm = 1.0f0 - ps*cradj
                        naa  += expan[i]*(1.0f0 - pm)
                        baaa += kb*fpow(dbh0[i]+dgro[i], 2.0f0)*expan[i]*(1.0f0 - pm)
                    end
                    qmda = sqrt(baaa/(kb*naa))
                    qmdp = ind == 0 ? oc_quad1(naa, no, rdcc, a1) : fexp(a1max - a2*flog(naa))
                    if qmdp >= qmda
                        kr1 -= nk
                        break
                    end
                end
            end
            @inbounds for i in 1:n
                if expan[i] <= 0.0f0
                    deadexp[i] = 0.0f0; expan[i] = 0.0f0
                else
                    cr = cr0[i]
                    cradj = cr <= 0.17f0 ? (1.0f0 - fexp(-fpow(25.0f0*cr, 2.0f0))) : 1.0f0
                    xpm = 1.0f0/(1.0f0 + fexp(-(kr1 + pmk[i])))
                    ps = fpow(1.0f0 - xpm, pow[i])
                    pm = 1.0f0 - ps*cradj
                    deadexp[i] = expan[i]*pm
                    expan[i] = expan[i]*(1.0f0 - pm)
                end
            end
        end
    end

    if apply_base
        @inbounds for i in 1:n
            cr = cr0[i]
            cradj = cr <= 0.17f0 ? (1.0f0 - fexp(-fpow(25.0f0*cr, 2.0f0))) : 1.0f0
            xpm = 1.0f0/(1.0f0 + fexp(-pmk[i]))
            ps = fpow(1.0f0 - xpm, pow[i])
            pm = 1.0f0 - ps*cradj
            deadexp[i] = expan[i]*pm
            expan[i] = expan[i]*(1.0f0 - pm)
        end
    end
    if expan_out !== nothing                         # mortality.f:317-319 survivor TDATAR(I,4) < 1E-5 ⇒ 0
        @inbounds for i in 1:n; expan_out[i] = expan[i] < 0.00001f0 ? 0f0 : expan[i]; end
    end
    return deadexp
end
