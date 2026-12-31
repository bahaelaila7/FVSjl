# =============================================================================
# compress.jl — COMPRESS (act 250): reduce the tree list to NCLAS representative
# records by principal-component-score clustering, then merge each class into one
# record (PROB-conserving). FAITHFUL transliteration of base/comprs.f + base/comcup.f
# (the act-250 driver): the 1966 IBM-SSP symmetric eigensolver (`_ibm_eigen`, a direct
# port of base/eigen.f) and the Scowen-1965 Quickersort sorts (`rdpsrt!`/`iqrsrt!`,
# quickersort.jl) are ported exactly, so the PC scores AND the discrete class partition
# are bit-reproducible against Fortran — not just the conserved aggregate. (Earlier this
# used LinearAlgebra.eigen + library sorts, whose differing eigenvector basis / tie order
# flipped the partition; that was the accepted COMPRESS divergence, now closed.) comcup.f
# calls this with WK2 (the mortality weight) zeroed, so the per-class weight is just PROB.
#
# Classification variables (comprs.f:161): HT, ICR, IMC, ln(DBH), DG (NRANK=5).
# =============================================================================

const _CMP_RNGMIN = 0.00001f0   # REAL (comprs.f)
const _CMP_ALGTOL = 0.066f0
# minimum standard deviations per classification variable (comprs.f:171-188)
const _CMP_STDFLOOR = (1.0, 0.1e-3, 0.1e-3, 5e-3, Float64(0.02f0))   # comprs.f:188 `0.02` is a REAL literal

# =============================================================================
# IBM-SSP EIGEN (1966) — faithful port of base/eigen.f (the routine comprs.f calls).
#
# Real-symmetric eigensolver by cyclic Jacobi diagonalization with threshold sweeps,
# operating on COLUMN-PACKED upper-triangular storage (A[i+(j²−j)/2] = M[i,j], i≤j),
# all in Float64. On return the eigenvalues sit on the diagonal of `a` in DESCENDING
# order and `r` holds the eigenvectors column-wise in the SAME order (column c =
# r[(c-1)n+1 : c·n]). This replaces `LinearAlgebra.eigen`, whose (valid) eigenvector
# basis differs from FVS at the ULP level and so flipped the discrete PC-score class
# partition (the prior accepted COMPRESS divergence). Translated statement-for-statement
# from eigen.f — same Jacobi rotation order, sin/cos formula, and final descending sort —
# so the eigenvectors (and thus the partition) are bit-reproducible against Fortran.
#
# `xtx` is the full 5×5 correlation matrix; only its upper triangle (i≤j) is read.
function _ibm_eigen(xtx::Matrix{Float64}, n::Int, ev = nothing)      # ev: takes the eigenvalues when they are wanted
    a = zeros(Float64, n * (n + 1) ÷ 2)                 # column-packed upper triangle
    @inbounds for j in 1:n, i in 1:j
        a[i + (j * j - j) ÷ 2] = xtx[i, j]
    end
    r = zeros(Float64, n * n)                           # eigenvectors, column-wise
    iq = -n                                             # generate identity (MV=0)
    @inbounds for j in 1:n
        iq += n
        for i in 1:n
            r[iq + i] = (i == j) ? 1.0 : 0.0
        end
    end
    rng = 1.0e-12
    dn = Float64(n)
    anorm = 0.0                                         # off-diagonal norm
    @inbounds for i in 1:n, j in i:n
        i == j && continue
        ia = i + (j * j - j) ÷ 2
        anorm += a[ia] * a[ia]
    end
    if anorm > 0.0
        anorm = sqrt(anorm * 2.0)
        anrmx = anorm * rng / dn
        ind = 0
        thr = anorm
        while true                                      # threshold loop (45)
            thr /= dn
            while true                                  # sweep loop (50)
                @inbounds for l in 1:n-1
                    lq = (l * l - l) ÷ 2
                    for m in l+1:n
                        mq = (m * m - m) ÷ 2
                        lm = l + mq
                        abs(a[lm]) - thr < 0.0 && continue   # below threshold (130)
                        ind = 1
                        ll = l + lq; mm = m + mq
                        x = (a[ll] - a[mm]) / 2.0
                        y = -a[lm] / sqrt(a[lm] * a[lm] + x * x)
                        x <= 0.0 && (y = -y)
                        sinx = y / sqrt(2.0 * (1.0 + sqrt(1.0 - y * y)))
                        sinx2 = sinx * sinx
                        cosx = sqrt(1.0 - sinx2)
                        cosx2 = cosx * cosx
                        sincs = sinx * cosx
                        ilq = n * (l - 1); imq = n * (m - 1)
                        for i in 1:n                    # rotate L and M cols
                            iqi = (i * i - i) ÷ 2
                            if i != l && i != m
                                im = i - m > 0 ? m + iqi : i + mq
                                il = i - l >= 0 ? l + iqi : i + lq
                                xx = a[il] * cosx - a[im] * sinx
                                a[im] = a[il] * sinx + a[im] * cosx
                                a[il] = xx
                            end
                            ilr = ilq + i; imr = imq + i
                            xx = r[ilr] * cosx - r[imr] * sinx
                            r[imr] = r[ilr] * sinx + r[imr] * cosx
                            r[ilr] = xx
                        end
                        xx = 2.0 * a[lm] * sincs
                        yv = a[ll] * cosx2 + a[mm] * sinx2 - xx
                        xv = a[ll] * sinx2 + a[mm] * cosx2 + xx
                        a[lm] = (a[ll] - a[mm]) * sincs + a[lm] * (cosx2 - sinx2)
                        a[ll] = yv
                        a[mm] = xv
                    end
                end
                if ind == 1                             # a rotation occurred → re-sweep (150)
                    ind = 0
                else
                    break
                end
            end
            thr - anrmx > 0.0 || break                  # converged at final norm (160)
        end
    end
    # sort eigenvalues descending + carry eigenvectors (165)
    iq = -n
    @inbounds for i in 1:n
        iq += n
        ll = i + (i * i - i) ÷ 2
        jq = n * (i - 2)
        for j in i:n
            jq += n
            mm = j + (j * j - j) ÷ 2
            a[ll] - a[mm] >= 0.0 && continue
            x = a[ll]; a[ll] = a[mm]; a[mm] = x
            for k in 1:n
                ilr = iq + k; imr = jq + k
                x = r[ilr]; r[ilr] = r[imr]; r[imr] = x
            end
        end
    end
    ev === nothing || append!(ev, (a[i + (i * i - i) ÷ 2] for i in 1:n))
    return r
end

# MEANSD (meansd.f): two-pass mean + sample variance/std of n values from getv(i).
function _cmp_meansd(getv, n::Int)
    apx = 0.0
    for i in 1:n; apx += getv(i); end
    apx /= n
    sm = 0.0; ssq = 0.0
    for i in 1:n
        z = getv(i) - apx; sm += z; ssq += z * z
    end
    abar = sm / n
    var = n > 1 ? (ssq - sm * abar) / (n - 1) : 0.0
    return apx + abar, var, sqrt(max(var, 0.0))
end

# Sort the sub-permutation ind[lo:lo+len-1] by key[ind[*]] (descending if `desc`),
# Range (max − min) of key over the records ind[lo:lo+len-1] (CMRANG, comprs.f).
function _cmp_range(ind::AbstractVector{<:Integer}, lo::Int, len::Int, key::Vector{Float32})
    len < 1 && return 0f0
    mn = key[ind[lo]]; mx = mn
    @inbounds for k in 1:len-1
        v = key[ind[lo+k]]; v < mn && (mn = v); v > mx && (mx = v)
    end
    return mx - mn
end

"""
    compress!(s, nclas, pn1) -> Bool

Reduce the live tree list to `nclas` representative records (comprs.f). `pn1` is the
fraction of classes found by Method 1 (gap clustering); the rest by Method 2 (range
splitting). No-op (returns false) unless `nclas < n`. Conserves total TPA exactly.
"""
function compress!(s::StandState, nclas::Int, pn1::Float64; wk2::Bool = false)::Bool
    t = s.trees
    dbg(s, "COMPRS") && rpt(s, "(' IN COMPRS: NCLAS,ITRN=',2I6)", nclas, t.n)
    (nclas >= t.n || t.n < 2) && return false
    # FMKILL's crown hand-back is ICR = -FMICR (fmkill.f:92-94): the SIGN is part of ICR, so COMPRS classifies on it
    # (comprs.f:173/194/303 WK4/OBSERV/XICRI read ICR(I)), merges it (comprs.f:853/912 XICRI = ICR·XP, :959 NINT) and
    # moves it with the record. jl keeps that value in s.fire.crown_bypass beside a positive crown_pct, so put the sign
    # back on crown_pct for the compression and split it out again after (MEASURED FVStt_up ttfs RRTYPE 3 + SIMFIRE
    # 2002, instrumented escprs.f:38: 711 of 1500 records enter the cycle-1 ESCPRS with ICR < 0).
    byp = s.fire === nothing ? nothing : s.fire.crown_bypass
    signed = byp !== nothing && any(!=(Int32(0)), byp)
    if signed
        @inbounds for i in 1:min(length(byp), t.n)
            byp[i] != 0 && (t.crown_pct[i] = -abs(t.crown_pct[i]))
        end
    end
    done = _compress_records!(s, nclas, pn1, wk2)
    if signed
        resize!(byp, t.n)
        @inbounds for i in 1:t.n
            if t.crown_pct[i] < 0
                t.crown_pct[i] = -t.crown_pct[i]; byp[i] = t.crown_pct[i]
            else
                byp[i] = Int32(0)
            end
        end
    end
    return done
end

function _compress_records!(s::StandState, nclas::Int, pn1::Float64, wk2::Bool)::Bool
    t = s.trees; n = t.n; D = dbg(s, "COMPRS")
    if D
        p = 0f0; w = 0f0; for i in 1:n; p += t.tpa[i]; wk2 && (w += t.mort_pa[i]); end
        rpt(s, "(' SUM OF PROB (BEFORE)= ',F10.4,' SUM OF MORT= ',F10.4)", p, w)
    end

    # --- classification variables + standardization (comprs.f:160-236) ----------
    htv(i)  = Float64(t.height[i]);  icrv(i) = Float64(t.crown_pct[i])
    imcv(i) = Float64(t.mort_code[i])
    # comprs.f:30 computes WK4(I)=ALOG(DBH(I)) in SINGLE precision (ALOG of a REAL*4 DBH,
    # stored in the single-precision WK4); match that exactly — log(::Float32)→Float32 then
    # promote — so the ln(DBH) classification variable is bit-identical to Fortran.
    lndv(i) = Float64(flog(t.dbh[i]))          # glibc logf (Float32 doctrine)
    dgv(i)  = Float64(t.diam_growth[i])
    getters = (htv, icrv, imcv, lndv, dgv)
    rmean = zeros(5); stdv = zeros(5)
    for k in 1:5
        m, _, sd = _cmp_meansd(getters[k], n)
        rmean[k] = m; stdv[k] = max(sd, _CMP_STDFLOOR[k])
    end
    # correlation matrix (5×5) via centered/scaled cross-products
    obs = zeros(5); xsum = zeros(5); xtx = zeros(5, 5)
    for i in 1:n
        for k in 1:5; obs[k] = (getters[k](i) - rmean[k]) / stdv[k]; end
        for a in 1:5
            xsum[a] += obs[a]
            for b in 1:a; xtx[a, b] += obs[a] * obs[b]; end
        end
    end
    D && rpt(s, "(' IN COMPRS, SUMS: ',5D20.10)", xsum...)
    for a in 1:5, b in 1:a
        xtx[a, b] = (xtx[a, b] - xsum[a] * xsum[b] / n) / (n - 1)
        xtx[b, a] = xtx[a, b]
    end
    for k in 1:5; xtx[k, k] = 1.0; end

    # --- eigen (faithful IBM-SSP EIGEN port) + sign-fix + scale -----------------
    # EIGEN returns eigenvectors column-wise in descending eigenvalue order, so PC1 is
    # column 1 (=R[1:5]) and PC2 is column 2 (=R[6:10]) — matching EIVECT(1:5)/(6:10).
    D && rpt(s, "(/' IN COMPRS: CORRELATIONS (WRITTEN IN VECTOR FORMAT)',' RANK = ',I2,5(/1X,5D20.12))", 5, (xtx[a, b] for a in 1:5 for b in 1:a)...)
    ev = Float64[]
    R = _ibm_eigen(xtx, 5, D ? ev : nothing)
    pc1 = R[1:5]; pc2 = R[6:10]
    neg1 = pc1[4] < 0; neg2 = pc2[2] > 0
    neg1 && (pc1 .= .-pc1)                  # sign-fix on ln(DBH) loading (EIVECT(4))
    neg2 && (pc2 .= .-pc2)                  # sign-fix on ICR loading (EIVECT(7))
    if D
        neg1 && rpt(s, "(' IN COMPRS: SIGN CHANGE ON FIRST EIGENVECTOR.')")
        neg2 && rpt(s, "(' IN COMPRS: SIGN CHANGE ON SECOND EIGENVECTOR.')")
        rpt(s, "(' IN COMPRS: ALGTOL = ',E15.7)", _CMP_ALGTOL)
        rpt(s, "(/' IN COMPRS: EIGENVALUES: ',5D20.12)", ev...)
        rpt(s, "(/' IN COMPRS: EIGENVECTORS, RANK = ',I3,5(/1X,5D20.12))", 5, pc1..., pc2..., R[11:25]...)
        rpt(s, "(' IN COMPRS: FIRST EIGENVALUE = ',D20.12)", ev[1])
    end
    e1 = pc1 ./ stdv; e2 = pc2 ./ stdv      # scale by 1/STDDEV(k)

    # --- PC scores: WK3 = species/point base + PC1 + 4 ; WK4 = PC2 (comprs.f:121/301-318). WK3/WK4 are REAL: the base
    # 25.0*(PI*ISP+ITRE) is REAL arithmetic, the centered HTI/XICRI/X/DBHI/DGI are REAL(·−RMEANS), TERM1 = REAL(the
    # left-to-right double sum + 4.) and WK3 = WK3 + TERM1 a REAL add; every gap/range/tie test below (WK6, WK5,
    # CMRANG, ALGTOL, .001, XRANG) is then REAL too. In Float64 near-equal scores order differently in RDPSRT
    # (LS 21863944010661 SIMFIRE ESCPRS 3000→2100: class 308 merged 810+1170 live, two classes in Float64).
    pi32 = s.plot.pi
    wk3 = zeros(Float32, n); wk4 = zeros(Float32, n)
    for i in 1:n
        hti = Float32(htv(i) - rmean[1]); xicri = Float32(icrv(i) - rmean[2]); x = Float32(imcv(i) - rmean[3])
        dbhi = Float32(lndv(i) - rmean[4]); dgi = Float32(dgv(i) - rmean[5])
        base = 25f0 * (pi32 * Float32(t.species[i]) + Float32(t.plot_id[i]))
        term1 = Float32(hti * e1[1] + xicri * e1[2] + x * e1[3] + dbhi * e1[4] + dgi * e1[5] + 4.0)
        wk3[i] = base + term1
        wk4[i] = Float32(hti * e2[1] + xicri * e2[2] + x * e2[3] + dbhi * e2[4] + dgi * e2[5])
    end

    # === STEP4: sort IND on WK3 (descending) via RDPSRT (comprs.f:322) ==========
    # Faithful transliteration of comprs.f STEP4–STEP6: identical RDPSRT/IQRSRT sorts
    # (Quickersort tie order) and split mechanics, so the discrete class partition is
    # bit-reproducible against Fortran. WK6/WK5/IND2 carry per-class ranges/lengths;
    # IND1 holds class END positions in the IND ordering. Arrays are sized n (≥ the
    # n−1 / nclas extents Fortran's MAXTRE-sized arrays use here).
    ind = zeros(Int, n)
    rdpsrt!(n, wk3, ind, true)                       # IND ← 1..n, sorted descending on WK3

    # STEP5(A): score differences WK6(J−1)=WK3 gap; count near-ties (≤ ALGTOL).
    wk6 = zeros(Float32, n); izers = 0
    x1 = wk3[ind[1]]
    for j in 2:n
        x2 = wk3[ind[j]]
        wk6[j-1] = x1 - x2
        wk6[j-1] <= _CMP_ALGTOL && (izers += 1)
        x1 = x2
    end

    # STEP5(B): number of Method-1 classes.  INT() truncates (comprs.f:343).
    ncls1 = trunc(Int, nclas * pn1 + 0.5)
    isig = n - izers
    isig < ncls1 && (ncls1 = isig)
    ncls1 < 1 && (ncls1 = 1)
    ncls1 > nclas && (ncls1 = nclas)

    # STEP5(C/D): pointer list of the largest gaps (RDPSRT desc), then the first
    # NCLS1−1 of them sorted ascending (IQRSRT); the last class ends at n.
    ind1 = zeros(Int, n)
    rdpsrt!(n - 1, wk6, ind1, true)                  # IND1 ← 1..n−1, sorted descending on WK6
    ncls1 > 1 && iqrsrt!(ind1, ncls1 - 1)
    ind1[ncls1] = n
    ind2 = zeros(Int, n)                             # class lengths
    wk5 = zeros(Float32, n)                           # per-class PC2 (WK4) range
    wk6c = zeros(Float32, n)                                  # per-class PC1 (WK3) range (WK6 reused in Fortran)

    # === STEP6: Method 2 — split the widest classes NCLS2 more times ============
    ncls2 = nclas - ncls1
    D && rpt(s, "(' IN COMPRS: NCLAS=',I4,' PN1=',F5.2,' ITRN=',I4,' NCLS1=',I4,' NCLS2=',I4,' RNGMIN=',E14.6)", nclas, pn1, n, ncls1, ncls2, _CMP_RNGMIN)
    if ncls2 > 0
        # (B) per-class PC1 range (WK6), length (IND2), PC2 range (WK5/CMRANG).
        let i1 = 1
            for I in 1:ncls1
                i2 = ind1[I]
                jj = ind[i2]; kk = ind[i1]
                wk6c[I] = wk3[kk] - wk3[jj]
                len = i2 - i1 + 1
                ind2[I] = len
                wk5[I] = _cmp_range(ind, i1, len, wk4)
                i1 = i2 + 1
            end
        end
        # (C) split loop: at most NCLS2 new classes.
        for _K in 1:ncls2
            # largest range across classes; LTWO ⇒ PC2 (second score) is the wider axis.
            irec = 0; xrang = 0f0; ltwo = false
            for J in 1:ncls1
                x = wk6c[J]; l2 = wk5[J] > x; l2 && (x = wk5[J])
                x <= xrang && continue
                ltwo = l2; xrang = x; irec = J
            end
            (xrang <= _CMP_RNGMIN || irec == 0) && break
            len = ind2[irec]
            i1 = ind1[irec] - len + 1
            ltwo && rdpsrt!(len, wk4, view(ind, i1:i1+len-1), false)   # DESCENDING on WK4
            i2 = ind1[irec]
            xsmal = ltwo ? wk4[ind[i2]] : wk3[ind[i2]]
            # split point = class median, nudged DOWN off near-equal boundaries.
            prang = 0f0
            if len <= 2
                len = 1
            else
                D && (prang = xrang / Float32(len - 1); dbg_saved(s)[:comprs_ln] = len)
                len = (len + 1) ÷ 2
            end
            jk = ind2[irec] - len - 1
            if jk >= 1
                for _J in 1:jk
                    ii = ind1[irec] - len
                    if ltwo
                        (wk4[ind[ii]] - wk4[ind[ii+1]] > 0.001f0) && break
                    else
                        (wk3[ind[ii]] - wk3[ind[ii+1]] > 0.001f0) && break
                    end
                    len += 1
                end
            end
            D && rpt(s, "(' IN COMPRS: NEW WAY: XRANG,PRANG,LN,LEN,I1,I2=',2E15.7,4I5)", xrang, prang, get(dbg_saved(s), :comprs_ln, 0), len, i1, i2)
            # perform the split: upper part stays IREC, lower LEN records → class NCLS1+1.
            ncls1 += 1
            ind1[ncls1] = ind1[irec]
            isp = ind1[irec] - len                   # I: last member of the upper class
            ind1[irec] = isp
            ind2[ncls1] = len
            ind2[irec] -= len
            jkk = ind[i1]
            if !ltwo
                j = ind[isp+1]; wk6c[ncls1] = wk3[j] - xsmal
                j = ind[isp];   wk6c[irec]  = wk3[jkk] - wk3[j]
                wk5[irec]  = _cmp_range(ind, i1, ind2[irec], wk4)
                wk5[ncls1] = _cmp_range(ind, isp + 1, ind2[ncls1], wk4)
            else
                j = ind[isp+1]; wk5[ncls1] = wk4[j] - xsmal
                j = ind[isp];   wk5[irec]  = wk4[jkk] - wk4[j]
                len2 = ind2[irec]
                rdpsrt!(len2, wk3, view(ind, i1:i1+len2-1), false)
                len3 = ind2[ncls1]
                rdpsrt!(len3, wk3, view(ind, isp+1:isp+len3), false)
                jkk = ind[i1]; j = ind[isp]
                wk6c[irec] = wk3[jkk] - wk3[j]
                j = ind[i2]; jkk = ind[isp+1]
                wk6c[ncls1] = wk3[jkk] - wk3[j]
            end
        end
        nclas = ncls1
        iqrsrt!(ind1, nclas)                         # (E) resort the class boundaries ascending
    end

    # --- build class member lists from (ind, ind1[1:nclas]) ---------------------
    classes = Vector{Vector{Int}}()
    let i1 = 1
        for c in 1:nclas
            i2 = ind1[c]
            i2 >= i1 && push!(classes, [ind[k] for k in i1:i2])
            i1 = i2 + 1
        end
    end

    D && _dbg_classes!(s, classes, wk3, wk4, wk2)

    # --- merge each class into one PROB-weighted record (comprs.f:648-…) --------
    _merge_classes!(s, classes, wk2)
    return true
end

"""
    _fmcmpr_class!(t, mem)

FMCMPR (fire/base/fmcmpr.f:42-116) for one class of ≥2 records, `mem` in COMPRS's IND order after the DO 210 swap
(mem[1] = IREC1, the survivor). FMPROB-weighted (not PROB+WK2) REAL*4 means, accumulated first record then the rest in
order, are stored in IREC1: FMPROB(IREC1) = ΣFMPROB; OLDHT, OLDCRL, OLDCRW(·,1:5), CROWNW(·,0:5) = Σ x·FMPROB / ΣFMPROB;
GROW = INT(Σ GROW·FMPROB / ΣFMPROB) (truncated). ΣFMPROB = 0 zeroes them all and GROW = 0 (fmcmpr.f:99-108). The other
members are left as they are (TREDEL/FMTDEL moves or abandons them). Called only when the fire model is on (LFMON).

Not carried: FMICR — jl keeps no FMICR array: every FMICR
read follows an FMICR(I)=ICR(I) reset (FMSDIT fmsdit.f:83 before the COMCUP call, FMMAIN fmmain.f:111 after it; the
ESCPRS calls come after FMMAIN, next read after the next FMSDIT), so FMCMPR's FMICR mean (fmcmpr.f:70/84/98, which
accumulates FMICR(IREC1)·XP for every member — IREC1, not IREC) is never observed.
"""
function _fmcmpr_class!(t::TreeList, mem::Vector{Int})
    fp = t.fm_prob; oh = t.fm_oldht; ol = t.fm_oldcrl; ocw = t.ffe_oldcrw; cw = t.ffe_crownw; gr = t.ffe_grow; oc0 = t.ffe_oldcrw0
    r1 = mem[1]
    @inbounds begin
        xp = fp[r1]; txp = xp                                        # fmcmpr.f:58-59
        txp4 = oh[r1] * xp; txp5 = ol[r1] * xp                       # :62-63
        o1 = ocw[1, r1] * xp; o2 = ocw[2, r1] * xp; o3 = ocw[3, r1] * xp; o4 = ocw[4, r1] * xp; o5 = ocw[5, r1] * xp; o0 = oc0[r1] * xp
        c0 = cw[1, r1] * xp; c1 = cw[2, r1] * xp; c2 = cw[3, r1] * xp; c3 = cw[4, r1] * xp; c4 = cw[5, r1] * xp
        c5 = cw[6, r1] * xp                                          # :64-67 TXP6/TXP7
        txp8 = Float32(gr[r1]) * xp                                  # :68 GROW (INTEGER) · XP
        for k in 2:length(mem)                                       # :72-85 DO I = K, I2
            r = mem[k]; xp = fp[r]
            txp += xp
            txp4 += oh[r] * xp; txp5 += ol[r] * xp
            o1 += ocw[1, r] * xp; o2 += ocw[2, r] * xp; o3 += ocw[3, r] * xp; o4 += ocw[4, r] * xp; o5 += ocw[5, r] * xp; o0 += oc0[r] * xp
            c0 += cw[1, r] * xp; c1 += cw[2, r] * xp; c2 += cw[3, r] * xp; c3 += cw[4, r] * xp; c4 += cw[5, r] * xp
            c5 += cw[6, r] * xp
            txp8 += Float32(gr[r]) * xp
        end
        fp[r1] = txp                                                 # :89
        if txp > 0f0                                                 # :90-98
            oh[r1] = txp4 / txp; ol[r1] = txp5 / txp
            ocw[1, r1] = o1 / txp; ocw[2, r1] = o2 / txp; ocw[3, r1] = o3 / txp; ocw[4, r1] = o4 / txp
            ocw[5, r1] = o5 / txp; oc0[r1] = o0 / txp
            cw[1, r1] = c0 / txp; cw[2, r1] = c1 / txp; cw[3, r1] = c2 / txp; cw[4, r1] = c3 / txp
            cw[5, r1] = c4 / txp; cw[6, r1] = c5 / txp
            gr[r1] = unsafe_trunc(Int32, txp8 / txp)                 # GROW(IREC1) = INT(TXP8/TXP)
        else                                                         # :99-107
            oh[r1] = 0f0; ol[r1] = 0f0; oc0[r1] = 0f0
            for j in 1:5; ocw[j, r1] = 0f0; end
            for j in 1:6; cw[j, r1] = 0f0; end
            gr[r1] = Int32(0)
        end
    end
    return nothing
end

_dbg_cmpr_row(t::TreeList, k::Int) = (t.mort_code[k], t.species[k], t.crown_pct[k], t.trunc[k], t.norm_ht[k], t.dbh[k], t.height[k], t.crown_ratio[k],
                                      t.diam_growth[k], t.cuft_vol[k], t.merch_top_cf[k], t.merch_top_bf[k], t.plot_id[k])
# comprs.f:558-604: the DEBUG list of the classes, their records in IND order.
function _dbg_classes!(s::StandState, classes, wk3::Vector{Float32}, wk4::Vector{Float32}, wk2::Bool)
    t = s.trees; tss = 0f0
    rpt(s, "(//' CLASS TREE#   SCORES',7X,'PROB',8x,'  MORT(WK2) IMC ','   ISP ICR ITRUNC NORMHT  DBH HT    PCT   DG   CFV ','       HT2TDBF HT2TDCF   ITRE')")
    for mem in classes
        xbar = 0f0; for k in mem; xbar += wk3[k]; end; xbar /= Float32(length(mem)); ss = 0f0
        for k in mem
            length(mem) > 1 && (ss += (wk3[k] - xbar)^2)
            rpt(s, "(T8,I4,2E15.7,1X,F7.3,F9.5,I3,2I4,2I7,2(1X,F6.2),1X,F5.1,1X,F5.2,1X,F8.2,1X,F8.2,1X,F8.2,I6)", k, wk3[k], wk4[k], t.tpa[k],
                wk2 ? t.mort_pa[k] : 0f0, _dbg_cmpr_row(t, k)...)
        end
        tss += ss
    end
    rpt(s, "(/' TOTAL WITHIN CLASS SUM OF SQUARES=',E15.6)", tss)
    return
end

# Merge one class into a single record — comprs.f:600-930, in its REAL*4 arithmetic and member order.
# `mem_in` is the class in IND order; DO 210 (comprs.f:605-612) swaps the smallest record index to the front (IREC1,
# the survivor slot), permuting the rest — that permuted order is the accumulation order of every sum below. The
# weight is WK5 = PROB + WK2 (DO 212; WK2 = 0 on both callers: COMCUP and RDMN1 zero it), WK3 its running sum, TXP
# the class total; one RANN picks the record the nominal attributes come from (DO 216). A one-record class is left
# untouched (GOTO 480). MEASURED FVSbc_instr Fir.20 rootdis RDMN1 COMPRS(400,0.5): the jl Float64 means were 1-2
# ULP off on HT/DBH/PROB of ~130 of 400 records and ICR on 31 (NINT vs a rounded Float64 mean).
function _merge_one!(s::StandState, mem_in::Vector{Int}, wk2::Bool = false)::Int
    t = s.trees; D = dbg(s, "COMPRS")
    mem = copy(mem_in)
    @inbounds for ii in 2:length(mem)                       # DO 210: IND(I1) ↔ IND(II) when IND(I1) > IND(II)
        mem[1] > mem[ii] && ((mem[1], mem[ii]) = (mem[ii], mem[1]))
    end
    dst = mem[1]
    length(mem) == 1 && return dst
    m = length(mem)
    # comprs.f:682 CALL FMCMPR(NCLAS) runs on this same post-DO-210 IND order, before the merge loop; it touches only the
    # FFE arrays, which nothing below reads, so merging it class by class here is the same computation.
    (s.fire !== nothing && s.fire.active) && _fmcmpr_class!(t, mem)
    # WK5 = PROB + WK2 (comprs.f:665-667). COMCUP/RDMN1 zero WK2 first; ESCPRS (escprs.f:40, the establishment/sprout
    # list-overflow compression inside GRADD) does not, so there WK2 is this cycle's MORTS mortality (`wk2 = true`).
    wk5 = Float32[t.tpa[r] + (wk2 ? t.mort_pa[r] : 0f0) for r in mem]
    wk3 = similar(wk5); txp = wk5[1]; wk3[1] = txp
    @inbounds for k in 2:m; txp += wk5[k]; wk3[k] = txp; end
    txp == 0f0 && return dst
    x = rann!(s.rng) * txp                                 # CALL RANN(X); X = X*TXP (REAL)
    sel = mem[m]
    @inbounds for k in 1:m
        x <= wk3[k] && (sel = mem[k]; break)
    end
    ltrnk = t.norm_ht[sel] > 0
    # comprs.f:733-745 nominal attributes from the sampled record; IDTREE = IDCMP2 + IY(MAX(1,ICYC)); MISGET/MISPUT.
    t.plot_id[dst] = t.plot_id[sel];   t.species[dst] = t.species[sel]
    t.cut_code[dst] = t.cut_code[sel]; t.special[dst] = t.special[sel]
    t.mort_code[dst] = t.mort_code[sel]; t.iestat[dst] = t.iestat[sel]
    t.tree_id[dst] = Int32(20000000 + cycle_year_at(s.control, Int(s.control.cycle)))   # IY(MAX(1,ICYC)), ICYC = jl cycle+1 (0 ⇒ IY(1) at RDMN1)
    t.dmr[dst] = t.dmr[sel]
    dbg_any(s) && _tr_misput(s)                            # comprs.f:750 MISPUT
    nrm(r) = Float32(t.norm_ht[r]) / 100f0
    if !ltrnk                                              # comprs.f:752-768
        hti = t.norm_ht[dst] > 0 ? nrm(dst) : t.height[dst]
        hti = hti * wk5[1]
        t.norm_ht[dst] = Int32(0); t.trunc[dst] = Int32(0)
        @inbounds for k in 2:m
            r = mem[k]
            xh = t.norm_ht[r] > 0 ? nrm(r) : t.height[r]
            hti = hti + xh * wk5[k]
        end
        t.height[dst] = hti / txp
    else                                                   # comprs.f:770-799
        xx = 0f0; xp = 0f0
        @inbounds for k in 1:m
            r = mem[k]; t.norm_ht[r] > 0 || continue
            xx = xx + Float32(t.trunc[r]) / 100f0 * wk5[k]
            xp = xp + t.height[r] * wk5[k]
        end
        xx = xx / xp
        xit = 0f0; xnr = 0f0; hti = 0f0
        @inbounds for k in 1:m
            r = mem[k]; w = wk5[k]
            hti = hti + t.height[r] * w
            if t.norm_ht[r] > 0
                xnr = xnr + nrm(r) * w
                xit = xit + Float32(t.trunc[r]) / 100f0 * w
            else
                xnr = xnr + t.height[r] * w
                xit = xit + t.height[r] * xx * w
            end
        end
        t.height[dst] = hti / txp
        t.norm_ht[dst] = unsafe_trunc(Int32, xnr / txp * 100f0)
        t.trunc[dst] = unsafe_trunc(Int32, xit / txp * 100f0)
    end
    # comprs.f:800-929 PROB-weighted sums (REAL), first member then the rest in order.
    arrs = (t.bdft_vol, t.cuft_vol, t.merch_cuft_vol, t.saw_cuft_vol, t.cull,
            t.prev_cuft, t.prev_merch, t.prev_saw, t.prev_bdft, t.prev_dbh, t.prev_ht,
            t.abvgrd_bio, t.merch_bio, t.cubsaw_bio, t.foliage_bio,
            t.abvgrd_carb, t.merch_carb, t.cubsaw_carb, t.foliage_carb, t.carbon_frac,
            t.merch_top_bf, t.merch_top_cf, t.diam_growth, t.ht_growth, t.old_crown_pct, t.crown_ratio,
            t.dg_prev, t.wk1, t.crown_width)                    # WK1I (comprs.f:841/900/957)
    acc = zeros(Float32, length(arrs))
    dbhi = 0f0; probi = 0f0; xicri = 0f0; decayi = 0; wdldi = 0; wk2i = 0f0
    df = zeros(Float32, 4)
    dsplit(dv) = (Float32(dv ÷ 1000000), Float32(dv ÷ 10000 - (dv ÷ 1000000) * 100),
                  Float32(dv ÷ 100 - (dv ÷ 10000) * 100), Float32(dv - (dv ÷ 100) * 100))
    @inbounds for k in 1:m
        r = mem[k]; xp = wk5[k]
        for (a, arr) in enumerate(arrs)
            acc[a] = k == 1 ? arr[r] * xp : acc[a] + arr[r] * xp
        end
        dr = t.dbh[r]
        dbhi = k == 1 ? dr * dr * xp : dbhi + dr * dr * xp
        probi = k == 1 ? t.tpa[r] : probi + t.tpa[r]
        D && rpt(s, k == 1 ? "(' IREC1=',I4,' PROB=',F7.3,' PROBI=',F7.3)" : "(' IREC =',I4,' PROB=',F7.3,' PROBI=',F7.3)", r, t.tpa[r], probi)
        wk2i = k == 1 ? t.mort_pa[r] : wk2i + t.mort_pa[r]   # WK2I (comprs.f:842/901, unweighted)
        xicri = k == 1 ? Float32(t.crown_pct[r]) * xp : xicri + Float32(t.crown_pct[r]) * xp
        # DECAYI / WDLDSTEMI are INTEGER: each assignment truncates the REAL expression.
        decayi = k == 1 ? unsafe_trunc(Int, Float32(t.decay_code[r]) * xp) :
                          unsafe_trunc(Int, Float32(decayi) + Float32(t.decay_code[r]) * xp)
        wdldi = k == 1 ? unsafe_trunc(Int, Float32(t.woodland_stems[r]) * xp) :
                         unsafe_trunc(Int, Float32(wdldi) + Float32(t.woodland_stems[r]) * xp)
        d1, d2, d3, d4 = dsplit(Int(t.defect[r]))
        df[1] = k == 1 ? d1 * xp : df[1] + d1 * xp
        df[2] = k == 1 ? d2 * xp : df[2] + d2 * xp
        df[3] = k == 1 ? d3 * xp : df[3] + d3 * xp
        df[4] = k == 1 ? d4 * xp : df[4] + d4 * xp
    end
    @inbounds for (a, arr) in enumerate(arrs); arr[dst] = acc[a] / txp; end
    t.decay_code[dst] = Int32(unsafe_trunc(Int, Float32(decayi) / txp))
    t.woodland_stems[dst] = Int32(unsafe_trunc(Int, Float32(wdldi) / txp))
    t.dbh[dst] = sqrt(dbhi / txp)
    t.crown_pct[dst] = Int32(round(Int, xicri / txp, RoundNearestTiesAway))   # NINT
    t.tpa[dst] = probi
    wk2 && (t.mort_pa[dst] = wk2i)                         # WK2(IREC1)=WK2I (comprs.f:958)
    idf = [unsafe_trunc(Int, df[j] / txp + 0.5f0) for j in 1:4]
    t.defect[dst] = Int32(idf[1] * 1000000 + idf[2] * 10000 + idf[3] * 100 + idf[4])
    t.zrand[dst] = -999f0                                  # comprs.f:929 reset the serial correlation
    return dst
end

# Merge all classes and compact the live tree list to one record per class (comprs.f merge + TREDEL).
# FAITHFUL post-COMPRESS ORDER (#29): the merge VALUES incl. the OLDRN serial-corr deviate are correct via
# _merge_one! (debug-FVS dump verified bit-exact). The FINAL RECORD ORDER must match FVS's compaction
# `CALL TREDEL(ITRN-NCLAS, IND)` at comprs.f:1007 — the same cycle's growth draws `rann!` per record IN ORDER, so
# a wrong order desyncs the RNG and drifts the post-compression DG. A debug-FVS dump of IREC1 proved FVS's
# survivor slot = the **minimum** record index of each class (= `dst=minimum(mem)`, where _merge_one! already
# writes the merged record), NOT mem[1]. TREDEL then negates the non-survivor members (comprs.f:863-869) and
# fills the smallest vacancy with the largest survivor (tredel.f:46-120). We simulate that on the dst (=IREC1)
# slots to get FVS's exact order, then permute the merged records into it.
function _merge_classes!(s::StandState, classes::Vector{Vector{Int}}, wk2::Bool = false)
    t = s.trees
    nc = length(classes)
    nc == 0 && return
    itrn = t.n
    rd_cmpr!(s, classes, wk2)                              # RDCMPR (comprs.f:672), before the record merges
    br_cmpr!(s, classes, wk2)                              # BRCMPR (comprs.f:677), after RDCMPR, before the record merges
    dbg(s, "FMCMPR") && rpt(s, "(' ENTERING ROUTINE FMCMPR CYCLE = ',I2,' LFMON=',L2)", dbg_icyc(s), _tr_lfmon(s))
    svs_cmpr!(s, classes, wk2)                             # SVCMP1/2/3 (comprs.f:686/745/923/1002): members → IREC1
    D = dbg(s, "COMPRS"); p = 0f0; w = 0f0; dstc = Int[]
    for (icl, mem) in enumerate(classes)
        k = _merge_one!(s, mem, wk2); push!(dstc, k); D || continue
        m2 = wk2 ? t.mort_pa[k] : 0f0; p += t.tpa[k]; w += m2
        rpt(s, "(1X,I6,I4,T43,F7.3,F9.5,I3,2I4,2I7,2(1X,F6.2),1X,F5.1,1X,F5.2,1X,F8.2,1X,F8.2,F8.2,I3)", icl, k, t.tpa[k], m2, _dbg_cmpr_row(t, k)...)
    end
    D && rpt(s, "(' SUM OF PROB (AFTER)= ',F10.4,' SUM OF MORT= ',F10.4)", p, w)
    # merged record at dst=min(mem) = FVS IREC1 (survivor)
    # TREDEL order: survivor of class c at slot dstc[c]; every other 1..itrn slot is a vacancy. Fill smallest
    # vacancy with the largest survivor while IVAC ≤ IREC; slot_class[1..nc] after the swaps is the FVS order.
    slot_class = zeros(Int, itrn)
    @inbounds for c in 1:nc; slot_class[dstc[c]] = c; end
    survs = sort(dstc)
    vacs  = Int[i for i in 1:itrn if slot_class[i] == 0]   # ascending (i increasing)
    iv = 1; ir = length(survs)
    svs_tdel_slots!(s, Bool[slot_class[i] != 0 for i in 1:itrn])   # SVTDEL (tredel.f:73) + the ITRE/DBH leftovers
    rdmv = rd_tdel_hook(s)                                 # RDTDEL (tredel.f:95) follows each TREMOV of comprs.f:1007
    @inbounds while iv <= length(vacs) && ir >= 1
        vacs[iv] > survs[ir] && break                      # IVAC > IREC ⇒ done (tredel.f:86)
        rdmv === nothing || rdmv(vacs[iv], survs[ir])
        wpbr_tdel!(s, vacs[iv], survs[ir])                 # BRTDEL (tredel.f:99) follows each TREMOV of comprs.f:1007
        svs_move!(s, vacs[iv], survs[ir])                  # SVCMP2(IVAC,IREC) (tredel.f:101) + SVCMP3
        slot_class[vacs[iv]]  = slot_class[survs[ir]]      # TREMOV survivor → vacancy
        slot_class[survs[ir]] = 0
        iv += 1; ir -= 1
    end
    fvs_order = Int[slot_class[p] for p in 1:nc]           # class at each final position p (FVS order)
    # Slots nc+1:itrn after the TREMOV swaps (before any copy) — the one stale-slot record of COMPRS; what later stale-slot
    # reads see (TRIPLE's HTGF cap HT(ITFN), ec/fmcfmd.f FMPROB/DBH(14), HT2TD).
    _cmpr_stale_slots!(t, itrn, nc, vacs, survs, iv - 1)   # slots nc+1:itrn after the TREMOV swaps (before any copy)
    # gather merged records to 1..nc by ascending dst (safe: dst ≥ target), then permute into FVS order.
    order = sortperm(dstc)
    cur_pos = Vector{Int}(undef, nc)
    @inbounds for j in 1:nc
        c = order[j]; cur_pos[c] = j
        dstc[c] != j && copy_tree!(t, j, dstc[c])
    end
    perm = Int[cur_pos[fvs_order[p]] for p in 1:nc]        # new[p] = old[perm[p]]
    placed = falses(nc); temp = nc + 1                     # temp: a free slot (nc < itrn when compressing)
    # FMTDEL (fmtdel.f) COPIES the FFE arrays, so slot nc+1 keeps its own FFE values in FVS: restore them after its use
    # as the permutation's scratch slot (move_dead_record! keeps them too; FMOLDC/FMSDIT read a record booked there).
    tfp = t.fm_prob[temp]; toh = t.fm_oldht[temp]; tol = t.fm_oldcrl[temp]; tgr = t.ffe_grow[temp]; toc0 = t.ffe_oldcrw0[temp]
    tocw = t.ffe_oldcrw[:, temp]; tcw = t.ffe_crownw[:, temp]
    @inbounds for p0 in 1:nc
        (placed[p0] || perm[p0] == p0) && (placed[p0] = true; continue)
        copy_tree!(t, temp, p0)
        i = p0
        while true
            j = perm[i]; placed[i] = true
            if j == p0; copy_tree!(t, i, temp); break; end
            copy_tree!(t, i, j); i = j
        end
    end
    t.fm_prob[temp] = tfp; t.fm_oldht[temp] = toh; t.fm_oldcrl[temp] = tol; t.ffe_grow[temp] = tgr; t.ffe_oldcrw0[temp] = toc0
    t.ffe_oldcrw[:, temp] = tocw; t.ffe_crownw[:, temp] = tcw
    if t.ndead > 0                                          # shift the dead block down behind the reps
        @inbounds for k in 1:t.ndead
            move_dead_record!(t, nc + k, itrn + k)
        end
    end
    # FVS SPESRT→LNKCHN→SETUP rebuilds the species sort after COMPRESS, re-listing each species in ASCENDING
    # PHYSICAL record index (lnkchn.f is called I=1..IREC1 in order; the tripled lineage order is discarded).
    # Reset sort_key to the compacted position so species_sort! walks each species in physical order — this is
    # the order DGSCOR draws the per-tree RNG, so without it two same-species merged records get SWAPPED bachlo
    # draws (s22: the two sp33 records). Mirrors core/trees.jl compact! (the thin/TREDEL path).
    @inbounds for i in 1:nc; t.sort_key[i] = Float64(i); end
    t.n = nc
    rd_truncate_driver!(s, nc)
    return
end

# TREDEL's TREMOV (tremov.f:36-162) SWAPS the vacancy and survivor records, so after comprs.f:1007 every slot nc+1:itrn
# holds the ORIGINAL (unmerged) data of a non-survivor: the slot's own record, or — where a survivor left — the
# vacancy's record it swapped with. Record that in the per-slot stale shadow (TreeList.stale_*) the way
# tredel_compact! does; jl's own copies leave survivor data there instead. Must run while every non-survivor still
# holds its original values (merges wrote only the survivor slots). `nmv` = the TREMOV count.
function _cmpr_stale_slots!(t::TreeList, itrn::Int, nc::Int, vacs::Vector{Int}, survs::Vector{Int}, nmv::Int)
    nc >= itrn && return
    occ = collect(1:itrn)
    @inbounds for k in 1:nmv
        iv = vacs[k]; ir = survs[length(survs) - k + 1]
        occ[iv], occ[ir] = occ[ir], occ[iv]
    end
    @inbounds for k in (nc + 1):itrn; _stale_slot!(t, k, occ[k]); end
    return
end

# RDESCP (rd/rdescp.f): the record limit ESTAB/ESUCKR fill to — IRRTRE when the root-disease model is on with a disease
# area, else MAXTRE.
function _rdescp(s::StandState)::Int
    rd = s.root_disease
    (rd isa RootDiseaseState && rd.iroot != 0 && sum(rd.parea) != 0f0) && return RD_IRRTRE
    return length(s.trees.dbh)
end

"""
    escprs!(s, itrgt; rank)

ESCPRS (strp/escprs.f): the establishment model's tree-list overflow compression, called from ESNUTR before ESUCKR
(esnutr.f:113-118), inside ESUCKR's sprout loop (esuckr.f:252-256) and from ESTAB. COMPRS(ITRGT, 0.5) on the list as it
stands inside GRADD — WK2 is NOT zeroed (unlike COMCUP), so this cycle's mortality joins the merge weight and is summed
into the survivor (comprs.f:665-667/958) — then SPESRT and the FINDAG dub of missing ABIRTH (escprs.f:72-88). IFST and the
OPADD activity-250 entry (escprs.f:95, :107-112) go to the main report; `rank` = its place among the activities of the cycle: before ESUCKR (115),
in it (116, after the SPROUT cards), after the TALLY (118) or in ESTAB ahead of the PLANT cards (119).
"""
function escprs!(s::StandState, itrgt::Int; rank::Int = 118, debug::Bool = false)
    compress!(s, itrgt, 0.5; wk2 = true)
    spesrt_reorder!(s.trees)
    debug && dbg_findag_all!(s, "")                          # DEBUG is the caller's: ESNUTR, ESUCKR or ESTAB
    findag_dub_missing!(s)                                   # escprs.f:73-90
    # escprs.f:97-99 picks sample trees; every caller sets IFST=1 again when it is through (esnutr.f:123, :410)
    rpt_on(s) && (mr_ifst!(s); mr_ontcur!(s, _ev_dbh_order(s)); mr_ifst!(s))
    kdt = Int(cycle_year_at(s.control, Int(s.control.cycle) + 1)) - 1
    op_add!(s, kdt, 250, kdt, (itrgt, 0.5f0); rank)          # escprs.f:107-112
    debug && rpt_on(s) && ffmt(_rgt(s), _ESCPRS_10, s.trees.n > 0 ? s.trees.n + 1 : nspecies(s.variant) + 1, itrgt, kdt)      # unit JOREGT; I as the last DO loop left it
    return nothing
end

"""
    apply_compress!(s) -> Bool

COMPRESS (act 250) driver (comcup.f). If a COMPRESS is scheduled for the current cycle and the
record count exceeds the target, compress the live tree list (the LAST request wins if several are
due). Returns whether compression fired — the caller then suppresses record tripling this cycle
(NOTRIP). PN1 is stored as a percent and divided by 100 here (comcup.f:93).
"""
function apply_compress!(s::StandState)::Bool
    isempty(s.control.schedule) && return false
    due = nothing; key = (0, 0)                        # comcup.f:75-81: of the cycle's requests (OPFIND) the last one, by
    for a in s.control.schedule                        # date, then every-cycle copies, then input order
        (a.icflag == Int32(250) && act_due(s, a.year)) || continue
        k = (act_year(s, a.year), a.year <= 0 ? 1 : 0)
        (due === nothing || k >= key) && (due = a; key = k)
    end
    due === nothing && return false
    nclas = unsafe_trunc(Int, due.params[1]); pn1 = Float64(due.params[2]) / 100      # comcup.f:91 ITARG=IFIX(PRMS(1))
    nclas < s.trees.n || return false
    if nclas < 1
        # comprs.f:345-349, 1007: no class at all ⇒ TREDEL(ITRN-NCLAS) drops every record (MEASURED FVSie_up COMPRESS 2000 0:
        # the stand is empty from the next row on)
        fill!(view(s.trees.tpa, 1:s.trees.n), 0f0)
        svs_tdel!(s, 1f-5)
        dbg_vols_del!(s, 1f-5)
        comcup!(s.trees; onmove = _record_move_hook(s))
        s.control.no_tripling = true
        return true
    end
    # comprs.f:187/197 classify on DG(I) and comprs.f:800-929 merge it; at the first cycle DG still holds the LSTART
    # dgdriv.f DO-220 DG (measured increment, 0 at HT<=4.5, else the calibration dub), kept lazily in the calib stash.
    # The merged DG is then cycle 1's WK1 (dgdriv.f WK1(I)=DG(I)). MEASURED FVSie_up COMPRESS 2002 (IE3, 2870 records):
    # live DG 1.0125/1.2331/0.3577… at COMPRS, jl 0 ⇒ different classes ⇒ cycle-1 Acc 25 vs 24, Mort 15 vs 16.
    dg0 = Int(s.control.cycle) == 0 ? cycle0_do220_dg(s) : nothing
    if dg0 !== nothing
        copyto!(s.trees.diam_growth, 1, dg0, 1, s.trees.n)
    end
    fired = compress!(s, nclas, pn1)
    dg0 === nothing || copyto!(s.trees.dg_prev, 1, s.trees.diam_growth, 1, s.trees.n)
    dg0 === nothing || dg_done!(s)
    if fired
        # (the caller, grow_cycle!, re-DENSEs: comcup.f:139)
        s.control.no_tripling = true                   # COMCUP sets NOTRIP=.TRUE. (comcup.f:126) — but LTRIP for
                                                       # THIS cycle was already latched (grincr.f:74 precedes the
                                                       # :391 COMCUP), so tripling still fires THIS cycle; NOTRIP
                                                       # suppresses only SUBSEQUENT cycles.
    end
    return fired
end

"""
    cycle0_do220_dg(s) -> Union{Nothing,Vector{Float32}}

DG(I) as the LSTART calibration's dgdriv.f DO 220 leaves it on every record: what COMPRS reads at the first cycle and what cycle 1's
WK1 copies (`_cycle1_do220_dg`, every variant; BM `bm_cycle0_dg`). `nothing` when the calibration stash does not cover the record set.
"""
function cycle0_do220_dg(s::StandState)
    t = s.trees; n = t.n
    s.variant isa BlueMountains && return bm_cycle0_dg(s)
    (length(s.calib.dub_wk2) == n && length(s.calib.dub_wk3) == n) || return nothing
    return Float32[something(_cycle1_do220_dg(s, i), t.diam_growth[i]) for i in 1:n]
end
