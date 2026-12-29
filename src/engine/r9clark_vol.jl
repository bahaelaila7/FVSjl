# =============================================================================
# r9clark_vol.jl — NVEL Region-9 Clark profile volume model (NE variant)
#
# Translated from volume/r9clark_fvsMod.f (r9Prep / r9dia417 / r9totHt / r9cuft /
# r9ht / r9cor) + ne/mrules.f (REGN.EQ.9) + the fvsvol.f NATCRS driver. NE sets
# METHB=METHC=6 (ne/grinit.f) → every species uses the eastern Clark profile model
# `900CLKE{fia}` (geog 0, topDib digit 0). The taper math here is the Region-9
# sibling of the already-ported R8 Clark (r8clark_vol.jl) — same profile family,
# different coefficient fit (volume/NVEL/r9coeff.inc, 47 species/groups).
#
# Entry: `r9clark_cubic(spp, dbhOb, htTot, prod, mTopP, mTopS, stump, bfTopP, bfStmp; ...)` → vol[15]
# (vol[1]=total cuft, vol[4]=saw cuft, vol[7]=topwood cuft, vol[2]=board feet: International ¼", or Scribner for LS).
# Board feet are the r9bdft logs of the R9LOGS bucking (`_r9_bucked_bf`, `_r9_scribner_bf`, below).
#
# Wired: `compute_volumes_ne!` (this file) is the NATCRS driver for NE/CS/LS and the SN R9 forests (volume.jl
# compute_volumes! dispatch), also read by the FFE snag volumes (fire/snag.jl) and `r9_natcrs_cuft`. Validated
# end-to-end in the tiered suite (NE/CS/LS .sum cubic + board feet, FVS_TreeList volumes) against FVS{ne,cs,ls}_up.
#
# PER-TREE ORACLE RECIPE (from the port): build a clean SINGLE-stand keyfile (CR→LF; take lines up to the first
# PROCESS), insert a `DATABASE/DSNOUT/<db>/SUMMARY/TREELIDB/END` block BEFORE `TREEDATA`, and NAME THE TREE FILE TO
# MATCH THE KEYFILE STEM (TREEDATA reads <stem>.tre). The `.trl` COMPLETE TREE LIST has per-tree TOT CU / MCH CU /
# SAW CU / SAW BD columns.
# =============================================================================

# --- R9 Clark coefficients (volume/NVEL/r9coeff.inc → CSV) -------------------
# Per species/group row: dib4in,a4,b4 (coefA) + a17/b17 at three top-diam classes
# (coef0=topDib 0, coef4=topDib 4, coef79=topDib 7/9) + the total-height profile
# params r,c,e,p,a,b (from coef0 cols 4-9). Species codes ≥1000 are species groups.
struct _R9Coef
    spp::Int
    a4::Float32; b4::Float32
    a17_0::Float32; b17_0::Float32
    a17_4::Float32; b17_4::Float32
    a17_7::Float32; b17_7::Float32
    r::Float32; c::Float32; e::Float32; p::Float32; a::Float32; b::Float32
end

const _R9COEF = let
    path = data_path("northeast", "volume", "r9clark_coef.csv")
    rows = _R9Coef[]
    for (k, line) in enumerate(eachline(path))
        k == 1 && continue
        f = split(strip(line), ',')
        isempty(f[1]) && continue
        g(i) = parse(Float32, f[i])
        # cols: spp,dib4in,a4,b4, a17_0,b17_0,r_0,c_0,e_0,p_0,a_0,b_0,
        #       a17_4,b17_4,r_4,c_4,e_4,p_4,q_4, a17_7,b17_7,r_7,c_7,e_7,p_7,q_7
        push!(rows, _R9Coef(parse(Int, f[1]),
            g(3), g(4),            # a4,b4  (coefA cols 3,4; col2 dib4in unused here)
            g(5), g(6),            # a17_0,b17_0
            g(13), g(14),          # a17_4,b17_4
            g(20), g(21),          # a17_7,b17_7
            g(7), g(8), g(9), g(10), g(11), g(12)))  # r_0,c_0,e_0,p_0,a_0,b_0
    end
    sort!(rows; by = r -> r.spp)
    rows
end
const _R9_GRP_START = findfirst(r -> r.spp >= 1000, _R9COEF)  # grpIdx (first group row)

# r9Prep species→group fallback (r9clark_fvsMod.f:592-651): exact species first,
# else a group code (conifer/spruce/pine + the hardwood genus groups).
function _r9_spp_group(spp::Int)
    if spp < 300
        spp in 90:99   && return 1090   # spruces
        spp in 100:199 && return 1100   # pines
        return 1000                     # other conifers
    end
    spp in 310:329 && return 1310       # maples
    spp in 370:379 && return 1370       # birches
    spp in 400:410 && return 1400       # hickories
    spp in 540:549 && return 1540       # ashes
    (spp in (740, 742, 744, 745, 753))      && return 1740   # cottonwoods
    (spp in (741, 743, 746, 752))           && return 1750   # poplars
    spp in 760:769 && return 1760       # cherries/plums
    spp in 800:899 && return 1800       # oaks
    spp in 950:954 && return 1950       # basswoods
    spp in 970:979 && return 1970       # (oaks/elms group)
    return 1300                         # generic hardwood
end

"Look up the R9 Clark coefficient row for FIA species `spp`, applying the group fallback."
function _r9_coef(spp::Int)::_R9Coef
    idx = findfirst(r -> r.spp == spp, _R9COEF)
    idx !== nothing && return _R9COEF[idx]
    grp = _r9_spp_group(spp)
    gidx = findfirst(r -> r.spp == grp, _R9COEF)
    gidx === nothing && error("R9 Clark: no coefficient for species $spp (group $grp)")
    return _R9COEF[gidx]
end

# --- ne/mrules.f REGN.EQ.9 (CLK / NVB) --------------------------------------
# Returns (maxLen, minLen, minLenT, merchL, trim, mTopP, mTopS, stump) after the
# region-9 defaults + the prod-01 stump rule. mTopP/mTopS/stump default only when
# the caller passes ≤0 (the driver passes SCFTOPD/TOPD/SCFSTMP, all set, so the
# fallbacks here only fire for an unset stump).
@inline function _r9_mrules(spp::Int, prod::String, mTopP::Float32, mTopS::Float32, stump::Float32, clk::Bool = true)
    clk || return 16f0, 2f0, 2f0, 8f0, 0.5f0, mTopP <= 0f0 ? 6f0 : mTopP, mTopS <= 0f0 ? 4f0 : mTopS, stump <= 0f0 ? 1f0 : stump
    maxLen = 8f0; minLen = 2f0; minLenT = 4f0; merchL = 8f0; trim = 0.3f0
    if mTopP <= 0f0
        mTopP = spp < 300 ? 7.6f0 : 9.6f0
    end
    mTopS <= 0f0 && (mTopS = 4f0)
    if stump <= 0.01f0
        stump = prod == "01" ? 1f0 : 0.5f0
    end
    return maxLen, minLen, minLenT, merchL, trim, mTopP, mTopS, stump
end

# --- per-tree coefficient state (the Fortran CLKCOEF type) -------------------
# IMMUTABLE + isbits (all Float32) ⇒ stack-allocated, no per-tree heap. r9clark_cubic rebuilds it once
# with the resolved dbhIb/dib17/totHt (the only fields set after construction); the taper functions
# (_r9_dia417/_r9_cuft/_r9_ht/_r9_dib/_r9_bucked_bf) only READ it.
struct _R9State
    r::Float32; c::Float32; e::Float32; p::Float32; a::Float32; b::Float32
    a4::Float32; b4::Float32; a17::Float32; b17::Float32
    dbhIb::Float32; dib17::Float32; totHt::Float32
end

# r9totHt (r9clark_fvsMod.f:920-958): total height from inside-bark dbh, top
# height/diameter and the a/b total-height coefficients.
function _r9_totht(htTot::Float32, dbhIb::Float32, dib17::Float32,
                   topHt::Float32, topDib::Float32, a::Float32, b::Float32)::Float32
    if htTot > 0f0
        return htTot > 17.4f0 ? htTot : topHt
    elseif topHt > 17.3f0
        Im = topDib^2 > b * (a - 1f0)^2 * dib17^2 ? 1f0 : 0f0
        Qa = b + Im * (1f0 - b) / a^2
        Qb = -2f0 * b - Im * 2f0 * (1f0 - b) / a
        Qc = b + (1f0 - b) * Im - topDib^2 / dib17^2
        tot = 17.3f0 + (topHt - 17.3f0) * (2f0 * Qa) /
              (-1f0 * Qb - fpow(Qb^2 - 4f0 * Qa * Qc, 0.5f0))   # r9clark.f:982 (…)**0.5 = powf, not sqrt
        tot = max(tot, topHt + topDib * 2f0)
        tot = min(tot, topHt + topDib * 8f0)
        return tot
    else
        return 17.3f0 + dib17 * 3f0
    end
end

# r9dia417 (r9clark_fvsMod.f:817-917): inside-bark diameter at 4.5' and 17.3'.
# Returns (dbhIb, dib17, errFlg). net01 trees carry measured htTot so topDib=0.
function _r9_dia417(st::_R9State, topDib::Float32, dbhOb::Float32, topHt::Float32,
                    ht1Prd::Float32, ht2Prd::Float32, sawDib::Float32, plpDib::Float32)
    dbhIb = st.a4 + st.b4 * dbhOb
    (dbhIb >= dbhOb || dbhIb <= 0f0) && (dbhIb = max(dbhOb - 0.1f0, 0.1f0))
    if (topDib > dbhIb && topHt > 4.5f0) || (topDib < dbhIb && topHt < 4.5f0)
        return dbhIb, 0f0, 11
    end
    local dib17::Float32
    if abs(ht2Prd - 17.3f0) < 1f-5
        dib17 = plpDib
    elseif abs(ht1Prd - 17.3f0) < 1f-5
        dib17 = sawDib
    elseif topHt > 17.3f0
        dib17 = dbhIb * (st.a17 + st.b17 * (17.3f0 / topHt)^2)   # R9 uses dbhIb
        dib17 = max(dib17, topDib + 0.1f0)
    else
        dib17 = topDib - 0.1f0
    end
    if ht1Prd > 17.3f0 && dib17 < sawDib
        dib17 = sawDib + (dbhIb - sawDib) * (ht1Prd - 17.3f0) / (ht1Prd - 4.5f0)
    elseif ht2Prd > 17.3f0 && dib17 < plpDib
        dib17 = plpDib + (dbhIb - plpDib) * (ht2Prd - 17.3f0) / (ht2Prd - 4.5f0)
    end
    dib17 < 0.1f0 && (dib17 = 0.1f0)
    return dbhIb, dib17, 0
end

# r9cuft (r9clark_fvsMod.f:961-1113): cubic foot volume from lowrHt to upprHt
# along the 3-segment Clark profile.
_r9_cuft(st::_R9State, lowrHt::Float32, upprHt::Float32)::Float32 =
    _r9cuft(st.r, st.c, st.e, st.p, st.b, st.a, st.totHt, st.dbhIb, st.dib17, lowrHt, upprHt)   # r8clark_vol.jl kernel

# r9ht (r9clark_fvsMod.f:1245-1369): height at which inside-bark diameter stmDib occurs.
function _r9_ht(st::_R9State, stmDib::Float32)::Float32
    totHt = st.totHt; dbhIb = st.dbhIb; dib17 = st.dib17
    r = st.r; c = st.c; e = st.e; p = st.p; b = st.b; a = st.a
    G = fpow(1f0 - 4.5f0 / totHt, r)                       # Clark real powers **R/**P → FFI companion (doctrine #8)
    W = (c + e / dbhIb^3) / (1f0 - G)
    X = fpow(1f0 - 4.5f0 / totHt, p)
    Y = _r9_ypow(17.3f0, totHt, p)                         # r9clark.f:1310-1315 r9ht guard (NVEL 8ab71d4)
    Z = (dbhIb^2 - dib17^2) / (X - Y)
    Is = stmDib >= dbhIb ? 1f0 : 0f0
    Ib = (stmDib < dbhIb && stmDib >= dib17) ? 1f0 : 0f0
    Im = stmDib^2 > b * (a - 1f0)^2 * dib17^2 ? 1f0 : 0f0
    Qa = b + Im * (1f0 - b) / a^2
    Qb = -2f0 * b - Im * 2f0 * (1f0 - b) / a
    Qc = b + (1f0 - b) * Im - stmDib^2 / dib17^2
    stemHt = 0f0
    if Is == 1f0
        xxx = (stmDib^2 / dbhIb^2 - 1f0) / W + G
        xxx > 0f0 && (stemHt = totHt * (1f0 - fpow(xxx, 1f0 / r)))
    elseif Ib == 1f0
        xxx = X - (dbhIb^2 - stmDib^2) / Z
        xxx > 0f0 && (stemHt = totHt * (1f0 - fpow(xxx, 1f0 / p)))
    else
        xxx = Qb^2 - 4f0 * Qa * Qc
        xxx > 0f0 && (stemHt = 17.3f0 + (totHt - 17.3f0) * ((-Qb - fpow(xxx, 0.5f0)) / (2f0 * Qa)))   # r9clark.f:1395 xxx**0.5 = powf
    end
    return stemHt
end

# r9cor (r9clark_fvsMod.f:1507-1574): final per-species/product correction factors.
@inline _r9_cf2(spp::Int)::Float32 = spp < 300 ? 1.04f0 : ((741 <= spp <= 746) || spp == 621) ? 1f0 : 1.1f0
@inline function _r9_cor!(vol::Vector{Float32}, spp::Int, iProd::Int)
    cf1 = cf2 = cf3 = _r9_cf2(spp)
    vol[1] *= cf2
    vol[2] *= cf3
    vol[7] *= cf2
    vol[4] *= iProd == 1 ? cf1 : cf2
    return vol
end

# r9dib (r9clark.f:1116): inside-bark diameter at height `h` along the 3-segment Clark profile.
function _r9_dib(st::_R9State, h::Float32)::Float32
    r = st.r; c = st.c; e = st.e; p = st.p; b = st.b; a = st.a
    totHt = st.totHt; dbhIb = st.dbhIb; dib17 = st.dib17
    (r < 0f0 && abs(h - totHt) < 0.00001f0) && (h = h - 0.1f0)
    sttot = h / totHt
    flog(1f0 - sttot) < (-20f0 / abs(r)) && (sttot = 1f0)   # ALOG + **R/**P → FFI companion (doctrine #8)
    ds = 0f0; db = 0f0; dt = 0f0
    if h < 4.5f0
        ds = dbhIb^2 * (1f0 + (c + e / dbhIb^3) *
             (fpow(1f0 - sttot, r) - fpow(1f0 - 4.5f0 / totHt, r)) / (1f0 - fpow(1f0 - 4.5f0 / totHt, r)))
    elseif h <= 17.3f0
        # r9clark.f:1231-1236 r9dib: guard the near-zero denominator term for a very short bole with a steep
        # taper — Y=0 when (totHt−17.3) ≤ 0.2 AND p > 16 (NVEL 3c9756a; was the local 0.005748/p>14 patch).
        y = _r9_ypow(17.3f0, totHt, p)
        db = dbhIb^2 - (dbhIb^2 - dib17^2) *
             (fpow(1f0 - 4.5f0 / totHt, p) - fpow(1f0 - h / totHt, p)) /
             (fpow(1f0 - 4.5f0 / totHt, p) - y)
    else
        im = h < (17.3f0 + a * (totHt - 17.3f0))
        dt = dib17^2 * (b * (((h - 17.3f0) / (totHt - 17.3f0)) - 1f0)^2 +
             (im ? ((1f0 - b) / a^2) * (a - (h - 17.3f0) / (totHt - 17.3f0))^2 : 0f0))
    end
    s = ds + db + dt
    return s > 0f0 ? fpow(s, 0.5f0) : 0f0         # r9clark.f:1265 (Ds+Db+Dt)**0.5 = powf (gfortran keeps **.5 as powf)
end

# International ¼-inch board feet per log (r9bdft, r9clark.f:1482) — the NE `.sum` BdFt is FVS's
# vol(10) (International), NOT vol(2) (Scribner). Log-end (small) DIB is the rounded INT(dib+0.499).
@inline function _r9_intl_log(len::Float32, idib::Int)::Float32
    idib < 4 && return 0f0
    d = Float32(idib)
    bd = 0.04976191f0 * len * d^2 + 0.006220239f0 * len^2 * d - 0.1854762f0 * len * d +
         0.0002591767f0 * len^3 + 0.01159226f0 * len^2 + 0.04222222f0 * len
    return round(bd / 5f0, RoundNearestTiesAway) * 5f0
end

# Scribner Decimal-C board feet per log (r9clark.f R9BDFT `nint(len·scrbnr(int(dib)))`, scrbnr = the
# 120-entry FACTOR table in data/lakestates/scribner_factor.csv). The LS `.sum` BdFt is FVS's vol(2)
# (Scribner), NOT vol(10) (International) — cf. ls/vols.f:348-387 "COMPUTE SCRIBNER BOARD FOOT VOLUME".
# The r9cor correction (cf3 == cf4) and the DIB rounding (INT(dib+0.499)) are identical to International,
# so Scribner differs ONLY in this per-log kernel (and each log is nint-rounded before the sum).
const _R9_SCRBNR = let
    path = data_path("lakestates", "scribner_factor.csv")
    v = zeros(Float32, 120)
    for (k, line) in enumerate(eachline(path))
        k == 1 && continue
        f = split(strip(line), ',')
        v[parse(Int, f[1])] = parse(Float32, f[2])
    end
    v
end
@inline function _r9_scrib_log(len::Float32, idib::Int)::Float32
    idib < 1 && return 0f0
    round(len * _R9_SCRBNR[min(idib, 120)], RoundNearestTiesAway)   # nint(len·scrbnr(idib))
end

# r9bdft (r9clark.f:1380) + R9LOGS bucking (r9logs.f R9LOGLEN/R9LOGDIB): board feet of the sawtimber
# section [stump, sawHt]. Bucks even-foot logs (shared R9LOGLEN rule, identical to `_r8_scribner_bf`),
# takes each log's small-end (top) DIB from the R9 taper `_r9_dib`. `logfn` maps (len, idib)→board feet:

# R9LOGS ERRFLG=12 (r9logs.f:61-73 initial NUMSEG; :130-135 topwood JLOG; R9LOGLEN :244-263 JLOG and the leftover log): the
# stem needs more than the fixed 20 LOGLEN slots. r9clark.f:375-390 / :433-448 (the oracle's keep-cubic patch; upstream zeroes
# all of VOL) then returns VOL(2)=0 board feet. PLPHT is nonzero only when r9clark ran its pulp section (prod≠'01' or SPFLG=1,
# r9clark.f:240-263) — i.e. when the board feet come from fvsvol.f's FIRST call (BFPFLG=1); the separate board call
# (fvsvol.f:356-405: PROD '01', SPFLG=0) passes PLPHT=0, so only the sawlogs count there.
function _r9_logs_overflow(sawHt::Float32, plpHt::Float32, stump::Float32,
                           minLen::Float32, maxLen::Float32, trim::Float32)::Bool
    numseg = sawHt > 0f0 ? trunc(Int, (sawHt - stump) / (maxLen + trim)) : trunc(Int, (plpHt - stump) / (maxLen + trim))
    numseg > 20 && return true
    sawHt > 0f0 || return false          # the SAWHT≤0 branch only reaches R9LOGLEN with JLOG=NOLOGS (≤20, checked above)
    lmerch = sawHt - stump
    nologp = trunc(Int, lmerch / (maxLen + trim))
    leftov = lmerch - ((maxLen + trim) * Float32(nologp)) - trim
    # LOGLEN(1:JLOG) is MAXLEN except the last one or two (the leftover log and the even-length resegmentation), so it is
    # carried as scalars (no per-tree array); LOGLEN(k) is 0 where never assigned (the no-saw-log branch).
    entered = false; jlog = 0; la = 0f0; lb = 0f0; two = false
    if !(lmerch < minLen + trim || (nologp == 0 && leftov < minLen + trim))
        entered = true
        jlog = nologp; numsg = nologp
        la = maxLen                                                   # LOGLEN(JLOG) before the resegmentation
        if leftov >= minLen + trim
            numsg += 1; jlog += 1
            jlog > 20 && return true
            la = leftov
        end
        if numsg == 1
            la = Float32(trunc(Int, Float32(trunc(Int, la)) / 2f0) * 2)
        elseif leftov < minLen
            la = Float32(trunc(Int, Float32(trunc(Int, la)) / 2f0) * 2)
        else
            la = Float32(trunc(Int, Float32(trunc(Int, (maxLen + leftov) / 2f0)) / 2f0) * 2)
            lb = Float32(trunc(Int, Float32(trunc(Int, maxLen + leftov - la)) / 2f0) * 2); two = true
        end
        nologp = jlog
    end
    if plpHt > 0f0 && plpHt > sawHt                                  # r9logs.f:112-139 topwood
        sh = stump
        for k in 1:nologp                                            # SAWHT = SAWHT + LOGLEN(I) + TRIM (left-assoc)
            lk = !entered ? 0f0 : k == jlog ? la : (two && k == jlog - 1) ? lb : maxLen
            sh = sh + lk + trim
        end
        lm = plpHt - sh
        nologs = trunc(Int, lm / (maxLen + trim))
        lo = lm - ((maxLen + trim) * Float32(nologs)) - trim
        (lm < minLen + trim || (nologs == 0 && lo < minLen + trim)) && (nologs = 0)
        if nologs > 0 || lo > minLen + trim
            jl = nologp + 1 + nologs - 1
            jl > 20 && return true
            lo >= minLen + trim && jl + 1 > 20 && return true            # R9LOGLEN leftover log
        end
    end
    return false
end

# `_r9_intl_log` = vol(10) International ¼" (NE/CS `.sum`), `_r9_scrib_log` = vol(2) Scribner (LS `.sum`).
function _r9_bucked_bf(st::_R9State, sawHt::Float32, stump::Float32,
                       minLen::Float32, maxLen::Float32, trim::Float32, logfn::F,
                       logbuf::Union{Vector{Float32},Nothing} = nothing)::Float32 where {F}
    lmerch = sawHt - stump
    nlogp = clamp(floor(Int, lmerch / (maxLen + trim)), 0, 39)
    leftov = lmerch - (maxLen + trim) * nlogp - trim
    # logLen entries are written before read (1:tlogs, tlogs≤nlogp), so a reused dirty buffer is value-safe.
    logLen = logbuf === nothing ? zeros(Float32, 40) : logbuf; tlogs = 0
    if !(lmerch < minLen + trim || (nlogp == 0 && leftov < minLen + trim))
        for i in 1:nlogp; logLen[i] = maxLen; end
        if leftov >= minLen + trim
            nlogp += 1; logLen[nlogp] = leftov
        end
        if nlogp == 1
            logLen[1] = Float32(floor(Int, logLen[1]) ÷ 2 * 2)
        elseif leftov < minLen
            logLen[nlogp] = Float32(floor(Int, logLen[nlogp]) ÷ 2 * 2)
        else
            combined = maxLen + leftov
            logLen[nlogp]   = Float32(floor(Int, combined / 2) ÷ 2 * 2)
            logLen[nlogp-1] = Float32((floor(Int, combined - logLen[nlogp]) ÷ 2) * 2)
        end
        tlogs = nlogp
    end
    tlogs == 0 && return 0f0
    bf = 0f0; ht = stump
    for i in 1:tlogs
        len = logLen[i]
        ht = ht + trim + len                    # R9LOGDIB r9logs.f:334 HT=HT+TRIM+LOGLEN(I) = (HT+TRIM)+LOGLEN: Fortran
                                                # is LEFT-assoc; `ht += trim+len` rounds trim+len first (Float32 0.3 ⇒ 1-ULP top heights)
        idib = trunc(Int, _r9_dib(st, ht) + 0.499f0)   # r9logdib: LOGDIA = INT(DIB+0.499)
        bf += logfn(len, idib)
    end
    return round(bf)                            # r9bdft:1499 vol(10)=NINT(vol(10)) / vol(2)=NINT(vol(2))
end

# R9LOGLEN (r9logs.f:210-289): ILOG..JLOG full MAXLEN logs, the LEFTOV log appended when ≥ MINLEN+TRIM, then the
# even-foot resegmentation of the top one/two logs. JLOG and NUMSEG are Fortran by-reference ⇒ returned.
function _r9_loglen!(loglen::Vector{Float32}, ilog::Int, jlog::Int, numseg::Int, minLen::Float32, maxLen::Float32,
                     trim::Float32, leftov::Float32)
    if jlog > 0
        jlog > 20 && return (jlog, numseg, true)
        for i in ilog:jlog; loglen[i] = maxLen; end
    end
    if leftov >= minLen + trim
        numseg += 1; jlog += 1
        jlog > 20 && return (jlog, numseg, true)
        loglen[jlog] = leftov
    end
    ev(x) = Float32(trunc(Int, Float32(trunc(Int, x)) / 2f0) * 2)        # INT(INT(x)/2)*2 (REAL / 2)
    if numseg == 1
        loglen[ilog] = ev(loglen[ilog])
    elseif leftov < minLen
        loglen[jlog] = ev(loglen[jlog])
    else
        loglen[jlog] = Float32(trunc(Int, (maxLen + leftov) / 2f0)); loglen[jlog] = ev(loglen[jlog])
        loglen[jlog - 1] = Float32(trunc(Int, maxLen + leftov - loglen[jlog])); loglen[jlog - 1] = ev(loglen[jlog - 1])
    end
    return (jlog, numseg, false)
end

# R9LOGS (r9logs.f:29-197) bucking: sawlogs on [STUMP, SAWHT] (or, SAWHT ≤ 0, pulp logs on [STUMP, PLPHT]) plus the
# topwood logs on [top of the sawlogs, PLPHT] when PLPHT > SAWHT. Returns (NOLOGP, NOLOGS, ERRFLG≠0); LOGLEN(1:TLOGS).
# r9clark.f zeroes LOGLEN on entry (and NOLOGP/NOLOGS = 0), so `loglen` is cleared here.
function _r9_logs!(loglen::Vector{Float32}, sawHt::Float32, plpHt::Float32, stump::Float32,
                   minLen::Float32, maxLen::Float32, trim::Float32)
    fill!(loglen, 0f0)
    nologp = 0; nologs = 0
    numseg = sawHt > 0f0 ? trunc(Int, (sawHt - stump) / (maxLen + trim)) : trunc(Int, (plpHt - stump) / (maxLen + trim))
    numseg > 20 && return (0, 0, true)
    if sawHt > 0f0
        lmerch = sawHt - stump
        nologp = trunc(Int, lmerch / (maxLen + trim))
        leftov = lmerch - ((maxLen + trim) * Float32(nologp)) - trim
        if !(lmerch < minLen + trim || (nologp == 0 && leftov < minLen + trim))
            jlog, nologp, err = _r9_loglen!(loglen, 1, nologp, nologp, minLen, maxLen, trim, leftov)
            err && return (0, 0, true)
            nologp = jlog                                           # r9logs.f "NOLOGP = JLOG" (20260921)
        end
        if plpHt > 0f0 && plpHt > sawHt                             # r9logs.f:112-139 topwood
            sh = stump
            for i in 1:nologp; sh = sh + loglen[i] + trim; end       # SAWHT = SAWHT + LOGLEN(I) + TRIM
            lm = plpHt - sh
            nologs = trunc(Int, lm / (maxLen + trim))
            lo = lm - ((maxLen + trim) * Float32(nologs)) - trim
            (lm < minLen + trim || (nologs == 0 && lo < minLen + trim)) && (nologs = 0)
            if nologs > 0 || lo > minLen + trim
                ilog = nologp + 1; jlog = ilog + nologs - 1
                jlog > 20 && return (0, 0, true)
                jlog, nologs, err = _r9_loglen!(loglen, ilog, jlog, nologs, minLen, maxLen, trim, lo)
                err && return (0, 0, true)
            end
        end
    else
        lmerch = plpHt - stump
        nologs = trunc(Int, lmerch / (maxLen + trim))
        leftov = lmerch - ((maxLen + trim) * Float32(nologs)) - trim
        (lmerch < minLen + trim || (nologs == 0 && leftov < minLen + trim)) && (nologs = 0)
        if nologs > 0
            _, nologs, err = _r9_loglen!(loglen, 1, nologs, nologs, minLen, maxLen, trim, leftov)
            err && return (0, 0, true)
        end
    end
    return (nologp, nologs, false)
end

# ECVOL per-log capture of one R9CLARK call (r9clark.f:369-487): R9LOGDIB DIBs (HT = (HT+TRIM)+LOGLEN, class
# INT(DIB+0.499)); cubic LOGVOL(4) = R9LGCFT Smalian on the raw DIBs, rescaled to TCFVOL = VOL(4)+VOL(7) (pre-r9cor);
# board LOGVOL(1) = R9BDFT nint(LEN·SCRBNR(INT(DIB))) for every bucked log (sawlogs → VOL(2), topwood → VOL(12)) when
# NUMSEG = NOLOGP > 0, then ×cf4 by r9cor (not re-rounded). ecvol.f walks logs while LOGDIA(log+1,1) > 0.
function _r9_ecvol_logs!(logs, st::_R9State, sawHt::Float32, plpHt::Float32, stump::Float32, minLen::Float32,
                         maxLen::Float32, trim::Float32, spp::Int, board::Bool, tcfvol::Float32)
    loglen = zeros(Float32, 20)
    nologp, nologs, err = _r9_logs!(loglen, sawHt, plpHt, stump, minLen, maxLen, trim)
    err && return logs
    tlogs = nologp + nologs
    tlogs == 0 && return logs
    raw = Vector{Float32}(undef, tlogs + 1)
    raw[1] = _r9_dib(st, 4.5f0)
    ht = stump
    for i in 1:tlogs
        ht = ht + trim + loglen[i]
        raw[i + 1] = _r9_dib(st, ht)
    end
    cls(x) = Float32(trunc(Int, x + 0.499f0))
    if board
        nologp > 0 || return logs                                   # r9bdft: IF(NUMSEG.GT.0)
        cf4 = spp < 300 ? 1.04f0 : ((741 <= spp <= 746) || spp == 621) ? 1f0 : 1.1f0
        for i in 1:tlogs
            dc = cls(raw[i + 1]); dc > 0f0 || break
            idib = trunc(Int, dc)
            lv = idib >= 1 ? round(loglen[i] * _R9_SCRBNR[min(idib, 120)], RoundNearestTiesAway) : 0f0
            push!(logs, (dc, lv * cf4))
        end
    else
        lv = Vector{Float32}(undef, tlogs); tot = 0f0
        for i in 1:tlogs
            lv[i] = 0.00272708f0 * (raw[i] * raw[i] + raw[i + 1] * raw[i + 1]) * loglen[i]
            tot += lv[i]
        end
        for i in 1:tlogs
            dc = cls(raw[i + 1]); dc > 0f0 || break
            push!(logs, (dc, (lv[i] / tot) * tcfvol))
        end
    end
    return logs
end

# International ¼" (vol10 — NE/CS) and Scribner Decimal-C (vol2 — LS) board-foot wrappers over the
# shared R9LOGS bucking. Same log lengths + DIBs; only the per-log kernel differs.
@inline _r9_intlqtr_bf(st::_R9State, sawHt, stump, minLen, maxLen, trim, logbuf = nothing) =
    _r9_bucked_bf(st, sawHt, stump, minLen, maxLen, trim, _r9_intl_log, logbuf)
@inline _r9_scribner_bf(st::_R9State, sawHt, stump, minLen, maxLen, trim, logbuf = nothing) =
    _r9_bucked_bf(st, sawHt, stump, minLen, maxLen, trim, _r9_scrib_log, logbuf)

"""
    r9clark_cubic(spp, dbhOb, htTot, prod, mTopP, mTopS, stump) -> vol::Vector{Float32}

R9 Clark cubic volumes for FIA species `spp`. `prod`="01" (sawtimber) or "02"
(pulpwood). Returns vol[15]: vol[1]=total cuft, vol[4]=sawtimber cuft, vol[7]=
topwood cuft (so merch cuft = vol[4]+vol[7]). Mirrors r9clark's prod-01 cubic
branch + the NATCRS flags (CUTFLG=CUPFLG=SPFLG=1). With `bfTopP`/`bfStmp` ≥ 0 it also returns the board
feet of the R9LOGS-bucked logs (r9bdft) in vol[2]: International ¼", or Scribner Decimal-C under `board_scribner`
(LS). NaN/short-tree guards follow the Fortran.
"""
function r9clark_cubic(spp::Int, dbhOb::Float32, htTot::Float32, prod::String,
                       mTopP::Float32, mTopS::Float32, stump::Float32,
                       bfTopP::Float32 = -1f0, bfStmp::Float32 = -1f0;
                       board_scribner::Bool = false,
                       vbuf::Union{Vector{Float32},Nothing} = nothing,
                       logbuf::Union{Vector{Float32},Nothing} = nothing,
                       hts::Union{Vector{Float32},Nothing} = nothing,
                       bfpflg::Bool = false, log_bf = nothing, log_ft3 = nothing, bftot::Bool = false,
                       spflg::Bool = true, ht1prd::Float32 = 0f0, ht2prd::Float32 = 0f0, clk::Bool = true)::Vector{Float32}
    # `clk` = false: VOLEQ(4:6) is not 'CLK' (ON, a DVEE number): mrules.f's default log rules. `spflg` = SPFLG of a prod-'01' call, `ht1prd`/`ht2prd` = merch heights given on entry (canada/on/varvol.f's second call).
    # `bftot`: vol[14] ← the separate board call's own TVOL(1) (NATCRS's BFMAX, fvsvol.f:484): the total cubic from BFSTMP
    # (r9clark.f:222-228), not from the cubic call's STMP/SCFSTMP. (R9CLARK's own VOL(14), the stump volume, is left out: fvsvol.f reads TVOL(1), (2), (4), (7) and (10) only.)
    # `log_ft3`/`log_bf` ← ECVOL (LOGDIA(I+1,1), LOGVOL(4|1,I)) of the cubic call / board call (`_r9_ecvol_logs!`).
    # `hts` (optional 3-slot buffer) ← [HT1PRD, HT2PRD, board HT1PRD] as r9clark.f returns them: HT1PRD = sawHt and
    # HT2PRD = plpHt after the MERCHL+TRIM+STUMP zeroing (r9clark.f:260-262, 320-322; HT1PRD stays 0 for prod '02'),
    # and the board call's HT1PRD = the same saw height to BFTOPD/BFSTMP. fvsvol.f turns them into HT2TD.
    hts === nothing || (fill!(hts, 0f0); hts[1] = ht1prd; hts[2] = ht2prd)
    vol = vbuf === nothing ? zeros(Float32, 15) : fill!(vbuf, 0f0)
    iProd = prod == "01" ? 1 : 2
    sawHtLog = Ref(0f0)                                     # the (zeroed) sawHt R9LOGS receives
    co = _r9_coef(spp)
    maxLen, minLen, minLenT, merchL, trim, mTopP, mTopS, stump =
        _r9_mrules(spp, prod, mTopP, mTopS, stump, clk)
    sawDib = mTopP != 0f0 ? mTopP : (spp < 300 ? 7.6f0 : 9.6f0)
    plpDib = mTopS != 0f0 ? mTopS : 4f0

    # topHt / topDib from measured total height (r9Prep:700-753). net01 trees all
    # carry htTot, so this is the htTot>0 branch.
    short = false; shrtHt = 0f0; topDib = 0f0; topHt = 0f0
    if htTot > 0f0
        topDib = 0f0
        if htTot >= 17.4f0
            topHt = htTot
        else
            short = true; topHt = 17.4f0; shrtHt = htTot
        end
    else
        return vol      # height required for net01 path
    end
    dbhOb <= topDib && return vol
    # r9Prep (r9clark.f:588-600): inconsistent merch heights ⇒ errFlg 7/8
    ((ht1prd > 0f0 && htTot < ht1prd) || (ht2prd > 0f0 && htTot < ht2prd) || (ht2prd > 0f0 && ht2prd < ht1prd)) && return vol

    # A17/B17 select on topDib (=0 here → coef0 class) — i.e. the construction values, so no post-set.
    st = _R9State(co.r, co.c, co.e, co.p, co.a, co.b, co.a4, co.b4,
                  co.a17_0, co.b17_0, 0f0, 0f0, 0f0)
    dbhIb, dib17, err = _r9_dia417(st, topDib, dbhOb, topHt, ht1prd, ht2prd, sawDib, plpDib)
    err != 0 && return vol
    totHt = _r9_totht(htTot, dbhIb, dib17, topHt, topDib, st.a, st.b)
    totHt <= 17.3f0 && return vol
    # immutable _R9State ⇒ rebuild with the resolved dbhIb/dib17/totHt (stack-allocated, no heap)
    st = _R9State(co.r, co.c, co.e, co.p, co.a, co.b, co.a4, co.b4,
                  co.a17_0, co.b17_0, dbhIb, dib17, totHt)

    # total cuft to the tip (CUTFLG=1)
    cfVol = _r9_cuft(st, stump, st.totHt)
    short && (cfVol = cfVol * shrtHt / 17.3f0)
    vol[1] = cfVol

    # secondary-product flag: SPFLG=1 when D≥SCFMIND, i.e. the sawtimber (prod-01) path.
    spFlg = iProd == 1 && spflg

    # Pulpwood / merch-cubic section (r9clark:237-280): runs for prod≠1 OR spFlg.
    # tcfVol = cubic stump→pulp-top. For prod-02 trees this IS the merch cubic (vol[4]);
    # for prod-01 trees it is carried so topwood = tcfVol − saw cubic.
    tcfVol = 0f0
    plpHt = 0f0                                         # r9clark.f:240 plpHt=0.0 unless the pulp section runs
    if iProd != 1 || spFlg
        plpHt = ht2prd > 0f0 ? ht2prd : _r9_ht(st, plpDib)
        (topDib <= plpDib && topHt < plpHt) && (plpHt = topHt)
        plpHt < merchL + stump + trim && (plpHt = 0f0)
        hts === nothing || (hts[2] = plpHt)
        if plpHt - stump >= minLen
            tcfVol = _r9_cuft(st, stump, plpHt)
            short && (tcfVol = tcfVol * shrtHt / 17.3f0)
            iProd != 1 && (vol[4] = tcfVol)            # prod-02 merch cubic (CUPFLG=1)
        end
    end

    # Sawtimber section (r9clark:286-367): iProd==1 → saw cubic + topwood.
    # FVS books vol(4)=cfVol and vol(7)=max(tcfVol−cfVol,0) inside `if(cupFlg.eq.1 .or. spFlg.eq.1)` —
    # NOT gated on sawHt>0. When the saw bole is too short (sawHt→0) FVS's r9cuft(stump,0)=0, so vol(4)
    # (saw cubic)=0 BUT vol(7) (topwood) = tcfVol−0 = the FULL merch cubic. Gating the whole block on
    # sawHt>0 (the old bug) dropped the merch bole for a sawtimber-SIZED tree with no valid sawlog — e.g.
    # a hardwood right at SCFMIND whose saw top (9.6") sits just below DBH so the sawlog can't make MERCHL.
    if iProd == 1
        sawHt = ht1prd > 4.5f0 ? ht1prd : _r9_ht(st, sawDib)
        (topDib <= sawDib && topHt < sawHt) && (sawHt = topHt)
        sawHt < merchL + trim + stump && (sawHt = 0f0)
        hts === nothing || (hts[1] = sawHt)
        sawHtLog[] = sawHt
        scfVol = 0f0
        if sawHt > 0f0
            scfVol = _r9_cuft(st, stump, sawHt)
            short && (scfVol = scfVol * shrtHt / 17.3f0)
        end
        vol[4] = scfVol                                     # saw cubic (0 when no valid sawlog)
        spFlg && (vol[7] = max(tcfVol - scfVol, 0f0))       # topwood = merch − saw (= full merch when sawHt=0)
    end

    # Board feet (r9bdft International ¼") — computed for ANY board-eligible tree, INDEPENDENT of the sawtimber
    # prod class. FVS vols.f:354 books BFV whenever `D ≥ BFMIND .AND. D > BFTOPD` (the caller applies that gate),
    # NOT gated on SCFMIND/prod — so a tree with a raised SCFMIND (VOLUME) that is prod-02 for the cubic still
    # gets board feet if it clears BFMIND (the volume_override case). The board bole runs to the BOARD merch top
    # + stump (BFVOLUME sp_bf_topd/sp_bf_stump); when those equal the sawtimber values `bfHt≡sawHt`, so a prod-01
    # bf==saw tree is BIT-EXACT (same _r9_ht + topHt-cap + short-log checks). cf correction (_r9_cor! vol(10),
    # cf4≡cf3) applies via vol[2].
    bfDib = bfTopP > 0f0 ? bfTopP : sawDib
    bfSt  = bfStmp > 0.01f0 ? bfStmp : bfStmp < 0f0 ? stump : 1f0      # r9clark.f:724-729 STUMP ≤ 0.01, PROD '01' ⇒ 1.0
    bfHt = ht1prd > 4.5f0 ? ht1prd : _r9_ht(st, bfDib)
    (topDib <= bfDib && topHt < bfHt) && (bfHt = topHt)
    bfHt < merchL + trim + bfSt && (bfHt = 0f0)
    hts === nothing || (hts[3] = bfHt)
    bfHt > 0f0 && !_r9_logs_overflow(bfHt, (bfpflg && spFlg) ? plpHt : 0f0, bfSt, minLen, maxLen, trim) &&
        (vol[2] = board_scribner ? _r9_scribner_bf(st, bfHt, bfSt, minLen, maxLen, trim, logbuf) :
                                   _r9_intlqtr_bf(st, bfHt, bfSt, minLen, maxLen, trim, logbuf))

    # ECVOL logs (vols.f:346 SCFV>0 / :433 BFV>0 ⇒ prod-'01' cubic call; the board call, or the cubic call when BFPFLG=1).
    if log_ft3 !== nothing && iProd == 1
        _r9_ecvol_logs!(log_ft3, st, hts === nothing ? sawHtLog[] : hts[1], spFlg ? plpHt : 0f0, stump, minLen, maxLen,
                        trim, spp, false, vol[4] + vol[7])
    end
    if log_bf !== nothing && bfHt > 0f0
        _r9_ecvol_logs!(log_bf, st, bfHt, (bfpflg && spFlg) ? plpHt : 0f0, bfSt, minLen, maxLen, trim, spp, true, 0f0)
    end
    # FVS r9clark.f:454-462 applies the correction (r9cor) FIRST, THEN nint-rounds. The port had these
    # REVERSED (round-half-even then cor), so each printed value was cor×(0.1-multiple) instead of the clean
    # nint(cor×raw) FVS emits — a consistent ~0.3% high bias on TCuFt/BdFt (per-tree within .trl print
    # precision, but it accumulated ×TPA). nint = round-half-AWAY-from-zero (Fortran NINT), not Julia's
    # default round-half-to-even. Board feet (vol[2]) rounds to a whole number (r9clark.f:457).
    if bftot
        v1b = bfSt == stump ? cfVol : (v = _r9_cuft(st, bfSt, st.totHt); short ? v * shrtHt / 17.3f0 : v)
        vol[14] = v1b * _r9_cf2(spp)
    end
    _r9_cor!(vol, spp, iProd)
    rnd(x) = round(x, RoundNearestTiesAway)
    vol[1] > 0f0 && (vol[1] = rnd(vol[1] * 10f0) / 10f0)
    vol[14] > 0f0 && (vol[14] = rnd(vol[14] * 10f0) / 10f0)
    vol[2] > 0f0 && (vol[2] = rnd(vol[2]))
    vol[4] > 0f0 && (vol[4] = rnd(vol[4] * 10f0) / 10f0)
    vol[7] > 0f0 && (vol[7] = rnd(vol[7] * 10f0) / 10f0)
    return vol
end

# --- NE merch standards (ne/sitset.f:505-560) + the per-tree volume driver -----
# IFOR-dependent merch rules. Softwood = species index ≤ 25. Stumps from grinit.f
# (STMP 0.5 / SCFSTMP 1.0). Returns the per-tree (dbhmin, topd, scfmind, scftopd,
# stmp, scfstmp) used by the cubic columns. Board-foot mins are bf-equal here.
@inline function _ne_merch(spi::Integer, ifor::Integer)
    if spi <= 25                          # softwoods
        return (5f0, 4f0, 9f0, 7.6f0, 0.5f0, 1f0)
    else                                  # hardwoods
        dbhmin = (ifor == 1 || ifor == 3) ? 6f0 : (ifor == 4 ? 8f0 : 5f0)
        topd   = ifor == 3 ? 5f0 : 4f0
        return (dbhmin, topd, 11f0, 9.6f0, 0.5f0, 1f0)
    end
end

# CS merch standards (cs/sitset.f:130-227). Softwoods = species 1-7 (RC/JU/SP/VP/LP/OS/WP);
# eastern redcedar (sp 1) gets a lower sawtimber min, but only on forest IFOR=1 (Mark Twain).
# Board-foot mins equal the sawtimber-cubic mins (BFMIND==SCFMIND, BFTOPD==SCFTOPD), so the
# returned (scfmind, scftopd) cover both — bf-equal, like _ne_merch. Returns the 6-tuple
# (dbhmin, topd, scfmind, scftopd, stmp, scfstmp) the eastern volume driver consumes.
@inline function _cs_merch(spi::Integer, ifor::Integer)
    if spi <= 7                           # softwoods
        scfmind = (ifor == 1 && spi == 1) ? 6f0   : 9f0
        scftopd = (ifor == 1 && spi == 1) ? 5f0   : 7.6f0
        return (5f0, 4f0, scfmind, scftopd, 0.5f0, 1f0)
    else                                  # hardwoods
        dbhmin  = ifor == 1 ? 5f0   : 6f0
        topd    = ifor == 2 ? 5f0   : 4f0
        scfmind = ifor == 1 ? 9f0   : 11f0
        scftopd = ifor == 1 ? 7.6f0 : 9.6f0
        return (dbhmin, topd, scfmind, scftopd, 0.5f0, 1f0)
    end
end

# LS merch standards (ls/sitset.f:305-385). Softwoods = species index ≤ 14. Aspen/poplar
# (species 40-42 = BT/QA/BP) get raised sawtimber mins on some forests. Board-foot mins equal
# the sawtimber-cubic mins for LS in every IFOR case (BFMIND==SCFMIND, BFTOPD==SCFTOPD), so the
# returned (scfmind, scftopd) cover both — bf-equal. Stumps from grinit.f (STMP 0.5 / SCFSTMP 1.0).
# TOPD (merch-cubic top) is a flat 4 for LS (no IFOR dependence, unlike CS). Returns the 6-tuple
# (dbhmin, topd, scfmind, scftopd, stmp, scfstmp) the eastern volume driver consumes.
@inline function _ls_merch(spi::Integer, ifor::Integer)
    if spi <= 14                          # softwoods
        return (5f0, 4f0, 9f0, 7.6f0, 0.5f0, 1f0)
    else                                  # hardwoods
        aspen = (40 <= spi <= 42)
        dbhmin  = ifor == 2 ? (aspen ?  6f0 :  5f0) : (ifor == 6 ? 6f0 : 5f0)
        scfmind = ifor == 2 ? (aspen ? 11f0 :  9f0) : (ifor == 5 ? (aspen ? 9f0 : 11f0) : 11f0)
        scftopd = ifor == 2 ? (aspen ? 9.6f0 : 7.6f0) : (ifor == 5 ? 7.6f0 : 9.6f0)
        return (dbhmin, 4f0, scfmind, scftopd, 0.5f0, 1f0)
    end
end

# Fallback SN forest when a stand carries no forest code — a neutral non-special forest so `_sn_merch`
# yields the region-8 defaults (the North Carolina IFOR=11 and IFOR=10 branches never fire on it).
const _SN_DEFAULT_IFOR = 1

# SN merch standards (setcubicdflts.f:350-414, the region-8 block). Softwoods = species index ≤ 17
# (plus sp 88); hardwoods otherwise. FVS overwrites every species from this block keyed on
# softwood/hardwood + IFOR — the only non-default forests are North Carolina (IFOR=11) and a single
# IFOR=10 softwood case. The two NC coastal districts (KODIST 3/10) get yet-lower tops, but KODIST is
# not plumbed through the FIA reader, so the common non-coastal NC branch is used. Board-foot mins are
# bf-equal (like the eastern variants); stumps STMP 0.5 / SCFSTMP 1.0 (grinit.f). Returns the 6-tuple
# (dbhmin, topd, scfmind, scftopd, stmp, scfstmp). For every non-NC forest this reproduces the SN
# merch_specs.csv defaults exactly (softwood 7/10, hardwood 9/12, top 4), so non-NC stays bit-exact.
@inline function _sn_merch(spi::Integer, ifor::Integer, kodist::Integer)
    softwood = spi <= 17 || spi == 88
    if ifor == 14 || ifor == 15
        # REGION 9 (forkod.f CASE (905,908): IFOR 14/15, ISEFOR=0 ⇒ IREGN=9): setcubicdflts.f:470-489 (run before SITSET,
        # initre.f:462/469, so it wins); sitset.f:548-612's BFMIND/BFTOPD equal these SCF values ⇒ bf-equal still holds.
        r15hw = ifor == 15 && !softwood
        return (r15hw ? 6f0 : 5f0, r15hw ? 5f0 : 4f0, r15hw ? 11f0 : 9f0, r15hw ? 9.6f0 : 7.6f0, 0.5f0, 1f0)
    end
    nc = ifor == 11                          # North Carolina overrides (setcubicdflts.f:363-413)
    coastal = nc && (kodist == 3 || kodist == 10)   # NC coastal districts get lower tops (:368,388,411)
    topd = nc ? 3.5f0 : 4f0                  # :364-365 (NC) / :360
    dbhmin = if nc                           # :368-373
        coastal ? (softwood ? 5.6f0 : 6f0) : 8f0
    else
        spi in (7,13,39,43,44,52,53,55,63) ? 6f0 : 4f0
    end
    if softwood                              # :377-402
        if nc
            scfmind, scftopd = coastal ? (11f0, 6.3f0) :
                               (spi in (2,12,15,16,17) ? (12f0, 9f0) : (10f0, 6.3f0))
        elseif ifor == 10 && spi == 2
            scfmind, scftopd = 9f0, 7f0
        else
            scfmind, scftopd = 10f0, 7f0
        end
    else                                     # hardwoods :404-413
        scfmind, scftopd = nc ? (coastal ? (13f0, 8f0) : (15f0, 11f0)) : (12f0, 9f0)
    end
    return (dbhmin, topd, scfmind, scftopd, 0.5f0, 1f0)
end

# Region-9 Clark `.sum` board type is per-national-forest (volinit.f:434-451, the R9 branch):
# after R9CLARK fills both vol2 (Scribner) and vol10 (International ¼"), FVS overwrites
# vol2←vol10 for the listed R9 forests, so those report International and every other R9
# forest reports Scribner. IFORST is the 2-digit forest within KODFOR/LOCATION (LOCATION mod
# 100, or the middle two digits when KODFOR>10000, per fvsvol.f:89-96). Confirmed against live
# FVSls (debug-stamped volinit): FIA stand LOCATION=924→IFORST=24∈list→International; lst01
# LOCATION=903→IFORST=3∉list→Scribner. LS defaults to Scribner ⇒ only these forests flip.
const _R9_INTL_BDFT_FORESTS = (4, 5, 8, 11, 12, 14, 19, 20, 21, 22, 24, 30)
_r9_iforst(kodfor::Integer) = (k = Int(kodfor); k > 10000 ? (k ÷ 100) % 100 : k % 100)

# VOLS's BARK of record `i`: BRATIO on the start-of-cycle DBH (vols.f:157), the DG-time stash.
_r9_vol_bark(s::StandState, i::Int, sp::Int, d::Float32)::Float32 = i <= s.trees.n && s.trees.vol_bark[i] > 0f0 ?
    s.trees.vol_bark[i] : bark_ratio(s.calib.bark_a, s.calib.bark_b, sp, d)

"""
    compute_volumes_ne!(s)

NE per-tree volume driver (the Region-9 analogue of the SN `compute_volumes!`
body): NVEL R9 Clark cubic via `r9clark_cubic`, with the NE IFOR-dependent merch
standards. Loads cuft/merch-cuft/saw-cuft/board-feet per tree (board feet = Scribner
via R9LOGS bucking + r9bdft). Broken-top trees are trimmed with CFTOPK/BFTOPK (vols.f:193) below.
"""
function compute_volumes_ne!(s::StandState)
    # LS `.sum` BdFt is Scribner (vol2) EXCEPT on the R9 forests that FVS maps to International
    # ¼" (vol10) per _R9_INTL_BDFT_FORESTS; NE/CS report International ¼" (vol10). ls/vols.f:348-387.
    board_scribner = (s.variant isa LakeStates) &&
                     !(_r9_iforst(s.plot.user_forest_code) in _R9_INTL_BDFT_FORESTS)
    iforst = _r9_iforst(s.plot.user_forest_code)    # fvsvol.f:89-96 INTFOR → FORST (R9VOL IFORST)
    t = s.trees; co = s.coef
    cs = s.variant isa CentralStates
    ifor = Int(s.plot.forest_idx); ifor == 0 && (ifor = cs ? 1 : _NE_DEFAULT_IFOR)
    # Merch standards live in Control.sp_* (init_merch_standards! seeds them from _ne_merch/_cs_merch, the
    # IFOR code rules — so values are IDENTICAL for a stand with no override), and VOLUME/BFVOLUME override
    # those same fields (apply_volume_overrides!). Read them here (not a fresh _ne_merch call) so the R9 path
    # honors VOLUME/BFVOLUME just like the SN Clark path — FVS's merch standards are one overridable common.
    init_merch_standards!(s)
    md = s.control
    # Volume defect (FVS vols.f:285-432) — the SAME ICDF/IBDF block the SN path uses; vols.f is the shared
    # driver, so the R9 (NE/CS) volumes get defect-corrected too. Gated on any defect source being present.
    ctl = s.control
    cfdef = ctl.sp_cf_defect; bfdef = ctl.sp_bf_defect        # MCDEFECT / BFDEFECT DBH curves
    cff0 = ctl.sp_cf_form0; cff1 = ctl.sp_cf_form1            # MCFDLN cubic log-linear form coefs
    bff0 = ctl.sp_bf_form0; bff1 = ctl.sp_bf_form1            # BFFDLN board log-linear form coefs
    anydef_cf = any(!iszero, cfdef) || any(!iszero, cff0) || any(!=(1f0), cff1)   # LCVOLS: a CFDEFT curve or CFLA form set
    anydef_bf = any(!iszero, bfdef) || any(!iszero, bff0) || any(!=(1f0), bff1)   # LBVOLS: a BFDEFT curve or BFLA form set
    anyform = any(!iszero, cff0) || any(!=(1f0), cff1) || any(!iszero, bff0) || any(!=(1f0), bff1)
    anydef = anydef_cf || anydef_bf || anyform || any(!iszero, t.defect)
    # vols.f:86-90 zeroes HT2TD for every record at VOLS entry; NATCRS (fvsvol.f:337-339, 484-487) refills it.
    fill!(t.merch_top_cf, 0f0); fill!(t.merch_top_bf, 0f0)
    hts = zeros(Float32, 3)
    ecl = econ_log_capture(s)                        # ie/vols.f ECVOL per-log arrays (ECON units 4/5), else nothing
    lv = lv_any(s)                                   # VOLUME/BFVOLUME field 7 off NVEL (legacy_vol.jl)
    # vols.f IPASS=2 (ILOW=IREC2..MAXTRE) also volumes the cycle-0 input dead records (FVS_TreeList rows only).
    @inbounds for i in 1:(t.n + t.ndead)
        d = t.dbh[i]; h = t.height[i]; sp = Int(t.species[i])
        # vols.f:130-131 `P=PROB(I); IF(P.LE.0.0) GO TO 200`: a live record killed outright is not re-volumed — its
        # HT2TD stays at the VOLS-entry 0 (above) and its CFV/MCFV/SCFV/BFV are the gradd.f PROB round trip's 0
        # (_vol_prob_roundtrip!). MEASURED live FVScs 66519757010661 2032: such rows report Ht2TDCF 0.
        i <= t.n && !(t.tpa[i] > 0f0) && continue
        if d < 1f0
            t.cuft_vol[i] = 0f0; t.merch_cuft_vol[i] = 0f0
            t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = 0f0
            dp = Int(t.defect[i])                           # no volume ⇒ ICDF/IBDF = the input digits (vols.f:301/359/461)
            dp == 0 || (t.defect[i] = _defect_pack(dp, dp ÷ 1000000, (dp ÷ 10000) % 100))
            continue
        end
        # Broken-top trees (FVS vols.f:146 `IF(TKILL) H=NORMHT/100`): build the volume profile from the
        # NORMAL (predicted full) height — `norm_ht`, resolved by dub_missing_heights! — then truncate it
        # back to the break with CFTOPK/BFTOPK (vols.f:193). Without this a top-killed tree's cubic was
        # built on the SHORT broken height (net01 SM d10.4 HTTOPK49: jl TOT 13.8 vs live 15.4).
        tkill = h >= 4.5f0 && t.trunc[i] > 0
        tkill && (h = Float32(t.norm_ht[i]) / 100f0)   # vols.f:146 H=NORMHT(I)/100.0 (a divide, not ×0.01)
        lbf, lft = econ_log_bufs(ecl)                # fvsvol.f:224-230 zeroes LOGDIA/LOGVOL each call
        fias = strip(string(co.code_fia[sp]))
        fia = isempty(fias) ? 0 : parse(Int, fias)
        dbhmin = md.sp_dbh_min[sp]; topd = md.sp_top_diam[sp]
        scfmind = md.sp_scf_dbhmin[sp]; scftopd = md.sp_scf_topd[sp]
        stmp = md.sp_stump_ht[sp]; scfstmp = md.sp_scf_stump[sp]
        bfmind = md.sp_bf_dbhmin[sp]; bftopd = md.sp_bf_topd[sp]; bfstmp = md.sp_bf_stump[sp]
        # Equations (cs/ls/ne sitset.f): VEQNNC = '900DVEE' for METHC 5 else '900CLKE'; VEQNNB = '90tDVEE' for METHB 5
        # (t = r9_dvee_bf_eqtab; NE forests without a DVEE board table fall back to '900CLKE') else '900CLKE'.
        methb = md.sp_methb[sp]
        # legacy methods (legacy_vol.jl): METHC/METHB off NVEL ⇒ CFVOL/BFVOL in VOLS and a blank VEQNNC/VEQNNB, so the
        # NATCRS that does run has BFPFLG 0 (VEQNNB ≠ VEQNNC). SN on a region-9 forest is not in VOLS's CS/LS/NE test, so its
        # METHC/METHB 5 is legacy there.
        # VOLEQNUM puts its own equation there under any method.
        lvc = lv && lv_cubic_legacy(s, sp); lvb = lv && lv_board_legacy(s, sp)
        ovc = _voleqnum_ov(md.voleq_cf, sp); ovb = _voleqnum_ov(md.voleq_bf, sp)
        veqc = isempty(ovc) ? (!lvc && md.sp_methc[sp] == 5 ? (900, r9_dvee_volspp(_r9_var(s.variant), fia)) : (0, fia)) : _r9_veq(ovc)
        bf_tab = isempty(ovb) && methb == 5 && !lvb ? r9_dvee_bf_eqtab(s, sp) : 0
        veqb = isempty(ovb) ? (bf_tab > 0 ? (bf_tab, r9_dvee_volspp(_r9_var(s.variant), fia)) : (0, fia)) : _r9_veq(ovb)
        cf_nvb = nvbeq_form(ovc)                                          # METHC 10 (NVBEQDEF): never the board equation
        cf_nvb && (veqc = (-1, fia))
        cf_dvee = veqc[1] != 0
        d2h = d * d * h                                                   # vols.f:158, ahead of NATCRS
        bf_tab = veqb[1]
        nob = lvb && (lvc || isempty(ovb))                                # no board call on a non-blank VEQNNB
        veq_eq = !(lvb && isempty(ovb)) && !(lvc && lv_veqnnc_blank(s, sp)) && veqc == veqb   # VEQNNB .EQ. VEQNNC
        # fvsvol.f:245-251 BFPFLG=1 (R9, D≥BFMIND, VEQNNB=VEQNNC, board MIND/STMP/TOPD = the sawtimber ones): board feet
        # from the cubic call; otherwise the separate board call (fvsvol.f:356, D≥BFMIND). Under FIAVBC VEQNNC is the NVB
        # equation ≠ VEQNNB ⇒ BFPFLG=0 always (fiavbc_volumes! runs this kernel for the board call only).
        bfpflg = !md.fia_nvb && d >= bfmind && veq_eq && bfmind == scfmind && bfstmp == scfstmp && bftopd == scftopd
        bscrib = methb == 9 ? false : board_scribner                    # fvsvol.f:515 METHB 9 ⇒ BBFV=TVOL(10) (Int'l ¼")
        if cf_dvee
            # METHC 5: the cubic NVEL call is R9VOL (VOLINIT→DVEST), PROD '01' & top SCFTOPD at D≥SCFMIND (fvsvol.f:192-197).
            vs = veqc[2]
            prod01 = d >= scfmind
            if cf_nvb
                v1, v4, v7, h1, h2 = nvbeq_cf(s, sp, ovc, d, h, prod01 ? "01" : "02", prod01 ? scftopd : topd, topd,
                                              prod01 ? scfstmp : stmp, i <= t.n,
                                              tkill && i <= t.n && startswith(ovc, "NVB") ? Float32(t.trunc[i]) / 100f0 : 0f0;
                                              logs = lft)
                tv2 = 0f0; tv10 = 0f0
            else
                v1, tv2, v4, v7, tv10, h1, h2 = r9_dvee_call(veqc, ovc, iforst, d, h, prod01, prod01 ? scftopd : topd, topd;
                                                             bfpflg = bfpflg, spflg = prod01, live = i <= t.n,
                                                             bark = _r9_vol_bark(s, i, sp, d), log_ft3 = lft, log_bf = bfpflg ? lbf : nothing,
                                                             fclass = nvel_formclass(s, sp, d))
                startswith(ovc, "B") || (lft = nothing)                    # only BLMVOL fills the log arrays
            end
            if d >= dbhmin                                                # fvsvol.f:331-333 (HT2TD = R9_MHTS LOG counts)
                t.merch_top_cf[i] = max(h1, h2)
                bfpflg && (t.merch_top_bf[i] = h1)
            end
            isempty(ovc) || md.fia_nvb || (lvc && lvb) || (h = r8_call_h(ovc, iforst, d, h))   # 8xxDVEE can change VOLS's H (r8vol.jl TOTHT)
            bfmax = 0f0                                                   # fvsvol.f:484 BFMAX = the board call's TVOL(1)
            if !bfpflg && d >= bfmind                                     # the separate board call (fvsvol.f:356-499)
                if bf_tab != 0
                    bfmax, tv2, _, _, tv10, bh1, _ = r9_dvee_call(veqb, ovb, iforst, d, h, true, bftopd, topd;
                                                                  bfpflg = true, spflg = false, live = i <= t.n,
                                                                  bark = _r9_vol_bark(s, i, sp, d), log_bf = lbf, fclass = nvel_formclass(s, sp, d))
                    t.merch_top_bf[i] = bh1
                    isempty(ovb) || (h = r8_call_h(ovb, iforst, d, h))
                else                                                      # VEQNNB '900CLKE': the Clark board
                    _vc = r9clark_cubic(veqb[2], d, h, prod01 ? "01" : "02", prod01 ? scftopd : topd, topd, 0f0,
                                        bftopd, bfstmp; board_scribner = bscrib,
                                        vbuf = s.scratch.r9_vol, logbuf = s.scratch.r9_logbuf, hts = hts, log_bf = lbf,
                                        bftot = true)
                    tv2 = _vc[2]; tv10 = _vc[2]; bfmax = _vc[14]
                    t.merch_top_bf[i] = hts[3]
                end
            end
            vmax = tcf = max(v1, 0f0)
            mcf = d >= dbhmin ? max(v4 + v7, 0f0) : 0f0                   # fvsvol.f:501-512
            scf = d >= scfmind ? v4 : 0f0
            bf = (d >= bfmind && d > bftopd) ? max(methb == 9 ? tv10 : tv2, 0f0) : 0f0
        else
        prod = d >= scfmind ? "01" : "02"
        mtopp = d >= scfmind ? scftopd : topd
        # fvsvol.f:163,196: STUMP=STMP(ISPC), or SCFSTMP(ISPC) for a '01' (D≥SCFMIND) tree — passed to NVEL as is. (jl passed
        # 0 ⇒ r9 MRULES's 1.0/0.5 default, which equals the GRINIT SCFSTMP/STMP, so this only matters once a VOLUME card
        # changes a stump; since FVS 5d725206 such a card applies from the inventory on, exposing STMP on the '02' trees.)
        stump = d >= scfmind ? scfstmp : stmp
        # A board equation of another Clark species (VOLEQNUM) needs its own R9CLARK call; run first, the buffers are shared.
        own_bf = bf_tab == 0 && veqb[2] != veqc[2] && d >= bfmind
        own_v2 = 0f0; own_max = 0f0; own_ht = 0f0
        if own_bf
            v = r9clark_cubic(veqb[2], d, h, prod, mtopp, topd, stump, bftopd, bfstmp; board_scribner = bscrib,
                              vbuf = s.scratch.r9_vol, logbuf = s.scratch.r9_logbuf, hts = hts, log_bf = lbf, bftot = true)
            own_v2 = v[2]; own_max = v[14]; own_ht = hts[3]
        end
        # BFPFLG=1 (above): board feet from the first NVEL call, whose R9LOGS also buckles the topwood (PLPHT) into the
        # 20-log limit.
        v = r9clark_cubic(veqc[2], d, h, prod, mtopp, topd, stump, bftopd, bfstmp;
                          board_scribner = bscrib,
                          vbuf = s.scratch.r9_vol, logbuf = s.scratch.r9_logbuf, hts = hts, bfpflg = bfpflg,
                          log_bf = own_bf ? nothing : lbf, log_ft3 = lft, bftot = tkill && !bfpflg && d >= bfmind)
        # fvsvol.f:331-333 (D≥DBHMIN): HT2TD(IT,2)=MAX(HT1PRD,HT2PRD); BFPFLG=1 ⇒ HT2TD(IT,1)=HT1PRD of this call;
        # otherwise the separate board call's HT1PRD (fvsvol.f:485, D≥BFMIND) — the Clark saw height to BFTOPD/BFSTMP
        # (`hts[3]`), or R9_MHTS's sawlog count for a METHB-5 DVEE board equation.
        if d >= dbhmin
            t.merch_top_cf[i] = max(hts[1], hts[2])
        end
        bf2 = v[2]
        bfmax = 0f0
        if d >= bfmind
            if bfpflg
                d >= dbhmin && (t.merch_top_bf[i] = hts[1])
            elseif bf_tab != 0
                lbf === nothing || (lbf = NTuple{2,Float32}[])            # R9VOL carries no logs
                bfmax, tv2, _, _, tv10, bh1, _ = r9_dvee_call(veqb, ovb, iforst, d, h, true, bftopd, topd; bfpflg = true, spflg = false,
                                                              live = i <= t.n, bark = _r9_vol_bark(s, i, sp, d), log_bf = lbf, fclass = nvel_formclass(s, sp, d))
                bf2 = methb == 9 ? tv10 : tv2
                t.merch_top_bf[i] = bh1
                isempty(ovb) || (h = r8_call_h(ovb, iforst, d, h))
            elseif own_bf
                t.merch_top_bf[i] = own_ht
                bf2 = own_v2; bfmax = own_max
            else
                t.merch_top_bf[i] = hts[3]
                bfmax = v[14]                             # the board call's total (0 unless `tkill`: only BFTOPK reads it)
            end
        end
        vmax = v[1]
        tcf = v[1]
        mcf = d >= dbhmin  ? v[4] + v[7] : 0f0
        scf = d >= scfmind ? v[4] : 0f0
        bf  = (d >= bfmind && d > bftopd) ? max(bf2, 0f0) : 0f0           # board feet: FVS vols.f:354 D≥BFMIND & D>BFTOPD
        end
        if lvc || lvb
            gate = d >= bfmind && d > bftopd                              # ie/vols.f:361-365
            if lvb
                # NATCRS's board call on the blank VEQNNB: HT2TD(IT,1) 0, BFMAX 0 ⇒ VMAX (fvsvol.f:474-504); then BFVOL.
                nob && (t.merch_top_bf[i] = 0f0; bfmax = 0f0)
                bf = gate ? bfvol_legacy(s, sp, d, h, d2h) : 0f0
            else
                # cubic legacy, board NVEL: the board-section NATCRS (gate only) — its separate board call is the kernel's
                # BFPFLG=0 board above; BFMAX = that call's TVOL(1).
                gate || (t.merch_top_bf[i] = 0f0)
                bfpflg && (bfmax = vmax)                      # fvsvol.f:504 IF(BFMAX.EQ.0) BFMAX=VMAX
            end
            if lvc
                (!lvb && gate && !lv_veqnnc_blank(s, sp)) || (t.merch_top_cf[i] = 0f0)
                if tkill && bf > 0f0 && bfmax > 0f0
                    bark = (i <= t.n && t.vol_bark[i] > 0f0) ? t.vol_bark[i] : bark_ratio(s.calib.bark_a, s.calib.bark_b, sp, d)
                    mkb = (bftopd = (md.sp_bf_topd[sp],), bfstmp = (md.sp_bf_stump[sp],))
                    bf = bftopk(mkb, 1, d, h, bf, bfmax, bark, Int(t.trunc[i]))
                end
                tcf = 0f0; mcf = 0f0; scf = 0f0; lft = nothing
            end
        end
        if tkill && !lvc && (vmax > 0f0 || bfmax > 0f0)                   # vols.f:198 VMAX > 0, :397 BFMAX > 0
            # vols.f:157 BARK=BRATIO(ISPC,D,H) on the START-of-cycle DBH (before :158 D=D+DG/BARK) — the DG-time stash, as the
            # SN R8 path does. Inert for NE/CS/LS (constant BKRAT); SN on a region-9 forest (D-dependent BARKC) needs it
            # (MEASURED FVSsn_up STDINFO 905, top-killed SA 8.34": live BARK 0.850029 = BRATIO(8.0), jl had BRATIO(8.34)).
            bark = (i <= t.n && t.vol_bark[i] > 0f0) ? t.vol_bark[i] : bark_ratio(s.calib.bark_a, s.calib.bark_b, sp, d)
            # _ne_merch returns per-species SCALARS; wrap as 1-tuples so cftopk/bftopk's `merch.x[sp]`
            # works with sp=1. The BOARD top-kill (bftopk) uses the BOARD's own top/stump (sp_bf_topd/sp_bf_stump),
            # NOT the sawtimber scftopd/scfstmp — bf-equal by default so this is inert, but a VOLUME card with a
            # blank SCFTOPD zeroes scftopd (keeping sp_bf_topd) ⇒ a broken-top tree's board must not follow the
            # sawtimber-cubic top. (The non-tkill path at r9clark_cubic already passes sp_bf_topd for the board.)
            mk = (stmp = (stmp,), topd = (topd,), scfstmp = (scfstmp,), scftop = (scftopd,),
                  bftopd = (md.sp_bf_topd[sp],), bfstmp = (md.sp_bf_stump[sp],))
            startswith(ovc, "NVB") || vmax <= 0f0 ||                      # ie/vols.f:198: NVBC trimmed at BRKHT already
                ((tcf, mcf, scf) = cftopk(mk, 1, d, h, tcf, mcf, scf, vmax, bark, Int(t.trunc[i])))
            # vols.f:397 BFTOPK(…,BFMAX,…): fvsvol.f:484 BFMAX = TVOL(1) of the separate board call (the Clark total for a
            # Clark board under a DVEE cubic, R9VOL's VOL(1) for a DVEE board), :504 IF(BFMAX.EQ.0) BFMAX=VMAX. MEASURED
            # FVScs_up 152156768010661 VOLUME …5 (Clark board), top-killed EC 21.4"/29.8": BdFt 385.229 / 293.183.
            bf = bftopk(mk, 1, d, h, bf, bfmax == 0f0 ? vmax : bfmax, bark, Int(t.trunc[i]))
        end
        if anydef
            mcf, scf, bf, icdf, ibdf = _apply_tree_defect(mcf, scf, bf, d, sp, Int(t.defect[i]),
                                              cfdef, bfdef, cff0, cff1, bff0, bff1, anydef_cf, anydef_bf)
            t.defect[i] = _defect_pack(Int(t.defect[i]), icdf, ibdf)   # vols.f:461
        else
            mcf = (mcf - scf) + scf                        # ie/vols.f:330, :446 (PULPV): not always the same number
        end
        t.cuft_vol[i]      = tcf
        t.merch_cuft_vol[i] = mcf
        t.saw_cuft_vol[i]   = scf
        t.bdft_vol[i]       = bf
        econ_log_store!(ecl, i, bf, scf, lbf, lft)   # ie/vols.f:346 (SCFV>0, CS/LS/NE/SN) / :433 (BFV>0) ECVOL
    end
    return s
end

"""
    r9_natcrs_cuft(s, sp, d, h) -> (tcf, mcf)

The NATCRS cubic volumes that FFE's FMSVOL/FMSVL2 (fmsvol.f:118-153, METHC 6 = the '900CLKE' R9 Clark default) gets
for a tree of (`d`, `h`) in the R9-Clark eastern variants CS/LS/NE, with no top-kill (LTKIL=.FALSE.): TCF = the total
cubic, MCF = the DBH-gated merch cubic (v4+v7, 0 below DBHMIN) — the same merch standards (VOLSTD common, VOLUME/
BFVOLUME-overridable) and product split as `compute_volumes_ne!`. FMCROWE's DBHMIN-tree bole (fmcrowe.f:268-280), the
live FMDOUT/FMCRBOUT stem of a broken-top tree and the eastern snag bole all read it. A species on METHC 5 (a
`VOLUME …5` DVEE card) or 8 goes to OCFVOL instead (fmsvol.f:137-139): the TWIGS cubic `ocfvol_r9` (twigcf.jl).
"""
function r9_natcrs_cuft(s::StandState, sp::Integer, d::Float32, h::Float32)
    s.control.fia_nvb && (r = fiavbc_fmsvol(s, Int(sp), d, h); return r[1], r[2])   # FIAVBC: NSVB NATCRS
    s.control.merch_init || init_merch_standards!(s)
    md = s.control
    m = md.sp_methc[sp]
    (m == Int32(5) || m == Int32(8)) && return ocfvol_r9(s, sp, d, h)
    lg = fmsvol_legacy(s, sp, d, h)                       # any other non-NVEL METHC: ls/cfvol.f ⇒ 0 (legacy_vol.jl)
    lg === nothing || return lg[1], lg[2]
    d < 1f0 && return 0f0, 0f0                                                       # volinit.f:168
    fias = strip(string(s.coef.code_fia[sp])); fia = isempty(fias) ? 0 : parse(Int, fias)
    scfmind = md.sp_scf_dbhmin[sp]; topd = md.sp_top_diam[sp]
    ovc = _voleqnum_ov(md.voleq_cf, sp)                   # VOLEQNUM's cubic equation
    if nvbeq_form(ovc)
        p01 = d >= scfmind
        v1, v4, v7, _, _ = nvbeq_cf(s, Int(sp), ovc, d, h, p01 ? "01" : "02", p01 ? md.sp_scf_topd[sp] : topd, topd,
                                    p01 ? md.sp_scf_stump[sp] : md.sp_stump_ht[sp], true, 0f0)
        return max(v1, 0f0), (d >= md.sp_dbh_min[sp] ? max(v4 + v7, 0f0) : 0f0)
    elseif !isempty(ovc)
        tab, fia = _r9_veq(ovc)
        if tab != 0
            v1, _, v4, v7, _, _, _ = r9_dvee_call((tab, fia), ovc, _r9_iforst(s.plot.user_forest_code), d, h, d >= scfmind,
                                                  d >= scfmind ? md.sp_scf_topd[sp] : topd, topd; bfpflg = false, spflg = d >= scfmind,
                                                  live = true, bark = bark_ratio(s.calib.bark_a, s.calib.bark_b, sp, d),
                                                  fclass = nvel_formclass(s, Int(sp), d))
            return max(v1, 0f0), (d >= md.sp_dbh_min[sp] ? v4 + v7 : 0f0)
        end
    end
    prod = d >= scfmind ? "01" : "02"
    mtopp = d >= scfmind ? md.sp_scf_topd[sp] : topd
    v = r9clark_cubic(fia, d, h, prod, mtopp, topd, d >= scfmind ? md.sp_scf_stump[sp] : md.sp_stump_ht[sp])
    return v[1], (d >= md.sp_dbh_min[sp] ? v[4] + v[7] : 0f0)
end
_r9_east(v) = v isa CentralStates || v isa LakeStates || v isa Northeast
