# =============================================================================
# ontario/volume.jl — ON (Ontario) per-tree volume (canada/on/vols.f + varvol.f + volont.f).
#
# ON's default volume method is METHC=METHB=8 (the FVS-ON default, vols.f) which routes through
# the Ontario ZAK/HONER special equations in volont.f — NOT R9CLARK/NATCRS (that is method 6).
# For each tree:
#   • VN  = GTV = total merch cubic ft  (pulpwood + sawlog), ground-to-tip.
#   • VM  = GMV = merch sawlog cubic ft  (stump→ZAKHT-merch-height / HONER merch fraction).
#   • BFV = NMV = net merch volume: Mowraski cull applied to GMV (age-based), reported in the
#           board-foot column of the metric .sum.
# ZAK species (varvol.f ONEQ) use the Zakrzewski taper-integral (ZAKVOL) + ZAKHT merch height;
# HON species use the Honer total/merch equations (HONER). The Mowraski cull needs the tree age
# (ABIRTH), which ON dubs from initial height via HTCALC MODE0=0 (Carmean NC-128 SI curves,
# canada/on/htcalc.f + findag.f). We compute-and-freeze that age on the first (cyc0) call, exactly
# as cratet.f seeds ABIRTH once before projection.
#
# Metric constants come from common/METRIC.F77. Transcendentals go through glibc logf/expf/powf
# (on_logf/on_expf/on_powf, defined in diameter_growth.jl) so the Float32 taper integrals and the
# ZAKHT cube-root chain match FVSon_g16 bit-for-bit. SQRT uses Julia's IEEE sqrt (== glibc sqrtf).
#
# VALIDATED: per-tree GTV/GMV/NMV dump-replay BIT-EXACT vs an instrumented canada/on/vols.f
# (single-.o swap into FVSon_g16, /workspace/.onwork/FVSon_voldump) on ont01.
# =============================================================================

const ON_M3toFT3 = 35.314455f0   # common/METRIC.F77  (m³ → ft³)
const ON_CMtoFT  = 0.0328084f0   # common/METRIC.F77  (cm → ft)

# gfortran's `X**4` (__builtin_powi) evaluates as (X²)², which rounds 1 ULP differently from
# Julia's literal `x^4` (power_by_squaring). The Zak taper integrals are catastrophically
# cancelling, so that 1 ULP propagates — use (x²)² everywhere the Fortran writes `**4`.
@inline _on_p4(x::Float32) = (t = x*x; t*t)

# ── species → equation-family maps (volont.f / varvol.f DATA) ────────────────
# ISPMPZ: FVS species → Zak equation (1..12).  ISPMPH: → Honer (1..26).  ISPMPM: → Mowraski (1..14).
const ON_ISPMPZ = Int8[
  3, 3, 2, 2, 1, 5, 4, 6, 4,12, 7,12,12,12,11,11,11, 8, 8,11,
 11,11,11,10,11, 8, 8,11,11,11,11,11,11,11,11,11,11,11,11, 9,
  9, 9,10,11,11,11,11,11,11,11,11,11,11,11,11,11,11,11,11,11,
 11,11,11,11,11,11,11,11, 3, 1, 5, 4]
const ON_ISPMPH = Int8[
  3, 4, 2, 2, 1, 5, 7, 9, 6,11,10, 8, 1,10,18,18,26,13,13,23,
 20,22,22,14,21,12,12,17,19,16,16,16,16,16,16,16,19,19,19,24,
 26,25,15,12,19,12,22,12,12,12,12,12,22,12,19,22,12,22,12,16,
 23,23,23,12,12,12,12,22, 3, 1, 5, 6]
const ON_ISPMPM = Int8[
  3, 3, 2, 2, 1, 5, 5, 6, 4, 8, 7, 9, 4, 7,14,14,10,13,14,13,
  4,14,14,13,13,12,13,13,13,13,14,13,13,13,14,13,13,13,13,10,
 10,10,11,13,13,13,13,13,14,14,13,13,13,13,13,13,13,13,13,13,
 13,13,13,14,14,14,13,13, 3, 1, 5, 4]
# ONEQ: which family each species uses ('ZAK' vs 'HON').  true = ZAK.
const ON_IS_ZAK = Bool[
 true,false,true,true,true,true,true,true,true,true,
 true,false,true,true,true,true,true,true,true,false,
 false,false,false,true,false,true,true,false,false,false,
 false,false,false,false,false,false,false,false,false,true,
 true,true,true,true,false,true,false,true,true,true,
 true,true,false,true,false,false,true,false,true,false,
 false,false,false,true,true,true,true,false,true,true,
 true,true]

# ── Honer coefficients (volont.f, indexed by ISPMPH 1..26) ───────────────────
const ON_HB1 = Float32[
 0.184,0.151,0.151,0.151,0.176,0.164,0.169,0.155,0.152,0.155,
 0.164,0.145,0.145,0.181,0.176,0.145,0.145,0.145,0.145,0.145,
 0.145,0.145,0.145,0.127,0.127,0.127]
const ON_HC1 = Float32[
 0.691,0.71,0.897,0.897,1.44,1.588,1.226,1.112,2.139,4.167,
 1.588,1.046,1.046,1.449,2.222,1.512,0.959,1.046,1.046,0.634,
 0.948,1.877,0.033,-0.312,0.42,-0.312]
const ON_HC2 = Float32[
 363.676,355.623,348.53,348.53,342.175,333.364,315.832,350.092,301.634,244.906,
 333.364,383.972,383.972,344.754,300.373,336.509,334.829,383.972,383.972,440.496,
 401.456,332.585,393.336,436.683,394.644,436.683]
const ON_HR1 = Float32[
 0.9735,0.9672,0.9635,0.9672,0.9611,0.9526,0.9645,0.9645,0.9352,0.9645,
 0.9526,0.9057,0.9057,0.8778,0.9087,0.9057,0.9057,0.9057,0.9057,0.9057,
 0.9057,0.9057,0.9057,0.9087,0.9354,0.9354]
const ON_HR2 = Float32[
 -0.2348,-0.0393,-0.15,-0.0393,-0.2456,-0.1027,-0.1616,-0.1616,-0.0395,-0.1616,
 -0.1027,-0.0708,-0.0708,-0.2417,-0.3049,-0.0708,-0.0708,-0.0708,-0.0708,-0.0708,
 -0.0708,-0.0708,-0.0708,-0.3049,0.0957,0.0957]
const ON_HR3 = Float32[
 -0.7378,-1.0523,-0.8081,-1.0523,-0.6801,-0.8199,-0.7945,-0.7945,-0.8147,-0.7945,
 -0.8199,-0.8375,-0.8375,-0.5247,-0.5107,-0.8375,-0.8375,-0.8375,-0.8375,-0.8375,
 -0.8375,-0.8375,-0.8375,-0.5107,-1.1613,-1.1613]

# ── Zak coefficients (volont.f, indexed by ISPMPZ 1..12) ─────────────────────
const ON_ZB2 = Float32[
 -1.80769,-1.75095,-1.72170,-1.62979,-1.61060,-1.34130,-1.57624,-1.37784,-1.49699,-1.24598,
 -1.31327,-1.89146]
const ON_ZG2 = Float32[
 0.90926,0.87184,0.84388,0.77509,0.82290,0.50717,0.74247,0.55538,0.63057,0.43204,
 0.45938,1.00000]

# ── Mowraski cull coefficients (volont.f, indexed by ISPMPM 1..14) ───────────
const ON_MAM = Float32[
 0.004286,0.000101,0.012639,0.003614,0.000364,0.003204,0.00894,0.003614,0.000825,0.005207,
 0.00329,0.000324,0.003759,0.015715]
const ON_MBM = Float32[
 2.5398,0.9831,8.3752,3.132,1.1654,1.5584,4.5996,3.132,1.0931,1.4052,
 1.5971,0.4106,1.34313,4.06754]

# ── Age dubbing: LS species map + Carmean NC-128 SI coefficients (htcalc.f) ──
const ON_MAPLS = Int16[
  74,108, 95, 95,104, 68, 64, 55, 70, 59,126,127, 58, 58, 14, 15, 28,  4,  1, 35,
  53, 53, 53,  5, 51,  2,  2, 11, 12, 41, 44, 36, 36, 38, 49, 36, 10, 10, 10, 32,
  32, 25,  8, 16, 16, 16, 58, 50, 58, 58, 58, 58, 58, 53, 19, 58, 58, 58, 27, 25,
  58, 58, 58, 50, 50, 58, 50, 58, 74,104, 68, 70]
# LTBHEC(6,127): B1 B2 B3 B4 B5 BH  (htcalc.f DATA), one row per LS SI curve.
const ON_LTBHEC = Float32[
 2.9435 0.9132 -0.0141 1.6580 -0.1095 0.0
 3.3721 0.8407 -0.0150 2.6208 -0.2661 0.0
 6.1308 0.6904 -0.0195 10.1563 -0.5330 0.0
 1.0645 0.9918 -0.0812 1.5754 -0.0272 0.0
 2.2835 0.9794 -0.0054 0.5819 -0.0281 0.0
 6.0522 0.6768 -0.0217 15.4232 -0.6354 0.0
 1.5980 1.0000 -0.0198 0.9824 0.0000 0.0
 1.7902 0.9522 -0.0173 1.1668 -0.1206 0.0
 2.4321 0.9207 -0.0168 1.5247 -0.1042 0.0
 1.8326 1.0015 -0.0207 1.4080 -0.0005 0.0
 29.7300 0.3631 -0.0127 16.7616 -0.6804 0.0
 1.5768 0.9978 -0.0156 0.6705 0.0182 0.0
 4.1492 0.7531 -0.0269 14.5384 -0.5811 0.0
 4.2286 0.7857 -0.0178 4.6219 -0.3591 0.0
 1.6505 0.9096 -0.0644 125.7045 -0.8908 0.0
 1.2898 0.9982 -0.0289 0.8546 0.0171 0.0
 1.6622 0.8860 -0.1113 66.8363 -1.0584 0.0
 2.2349 0.8420 -0.0808 15.0884 -0.6292 0.0
 1.5932 1.0124 -0.0122 0.6245 0.0130 0.0
 3.5384 0.7932 -0.0244 29.2355 -0.7291 4.5
 1.0902 1.0298 -0.0354 0.7011 0.1178 0.0
 6.0673 0.6774 -0.0391 9.6135 -0.5504 0.0
 1.1798 1.0000 -0.0339 0.8117 -0.0001 0.0
 1.2673 1.0000 -0.0331 1.1149 0.0001 0.0
 1.2941 0.9892 -0.0315 1.0481 -0.0368 0.0
 1.2721 0.9995 -0.0256 0.7447 -0.0019 0.0
 1.3213 0.9995 -0.0254 0.8549 -0.0016 0.0
 1.3615 0.9813 -0.0675 1.5494 -0.0767 0.0
 1.9426 0.8886 -0.0640 21.0753 -0.6786 0.0
 1.2834 0.9571 -0.0680 100.0000 -0.9223 0.0
 1.4475 1.0098 -0.0200 0.8489 0.0146 0.0
 5.2188 0.6855 -0.0301 50.0071 -0.8695 0.0
 2.1567 0.9374 -0.0155 2.4997 -0.2338 4.5
 5.1493 0.6948 -0.0248 20.9210 -0.7143 0.0
 7.1846 0.6781 -0.0222 13.9186 -0.5268 0.0
 2.1037 0.9140 -0.0275 3.7962 -0.2530 0.0
 1.2866 0.9962 -0.0355 1.4485 -0.0316 0.0
 0.4737 1.2905 -0.0236 0.0979 0.6121 0.0
 4.9676 0.7459 -0.0154 7.3640 -0.5144 0.0
 0.5605 1.3105 -0.0145 0.1779 0.4323 0.0
 4.5598 0.8136 -0.0132 2.2410 -0.1880 0.0
 1.6763 0.9837 -0.0220 0.9949 0.0240 0.0
 1.0945 0.9938 -0.0755 2.5601 0.0114 0.0
 1.3466 0.9590 -0.0574 8.9538 -0.3454 0.0
 1.3295 0.9565 -0.0668 16.0085 -0.4157 0.0
 1.9044 0.9752 -0.0162 0.9262 0.0000 0.0
 1.5403 1.0006 -0.0216 1.0616 -0.0044 0.0
 6.1785 0.6619 -0.0241 25.0185 -0.7400 0.0
 2.9989 0.8435 -0.0200 3.4635 -0.3020 0.0
 0.9680 1.0301 -0.0468 0.1639 0.4127 0.0
 4.7633 0.7576 -0.0194 6.5110 -0.4156 0.0
 1.0370 1.1906 -0.0030 0.1391 0.2655 0.0
 6.4362 0.6827 -0.0194 10.9767 -0.5477 0.0
 1.0438 1.0708 -0.0222 1.5915 -0.1068 4.5
 2.0770 0.9303 -0.0285 2.8937 -0.1414 0.0
 8.1200 0.6748 -0.0111 6.4229 -0.4586 4.5
 1.5341 1.0013 -0.0208 0.9986 -0.0012 0.0
 0.9276 1.0591 -0.0424 0.3529 0.3114 0.0
 1.1151 1.0000 -0.0504 1.3076 0.0009 0.0
 1.5470 1.0000 -0.0225 1.1129 0.0000 0.0
 2.5878 0.8755 -0.0220 3.5505 -0.2882 0.0
 1.0716 1.1276 0.0179 1.2495 -0.0029 4.5
 6.7791 0.6876 -0.0280 12.1447 -0.4142 0.0
 8.6744 0.9986 -0.0031 0.8904 -0.0006 0.0
 2.0854 0.9547 -0.0427 3.8109 -0.2288 4.5
 4.4803 0.7382 -0.0289 26.6132 -0.6461 4.5
 11.3079 0.5419 -0.0345 34.1568 -0.6078 0.0
 1.3342 1.0008 -0.0401 1.8068 0.0248 0.0
 20.3317 0.4649 -0.0275 7.2043 -0.5166 4.5
 1.7620 1.0000 -0.0201 1.2307 0.0000 0.0
 16.2120 0.4580 -0.0135 8.0105 -0.5321 0.0
 2.9232 0.8737 -0.0178 4.6529 -0.3319 4.5
 1.3307 1.0442 -0.0496 3.5829 0.0945 0.0
 1.6330 1.0000 -0.0223 1.2419 0.0000 0.0
 2.0141 0.8989 -0.0236 7.9469 -0.5084 4.5
 2.3102 0.8350 -0.0512 152.9926 -1.0625 0.0
 1.2660 1.0034 -0.0365 1.5515 -0.0221 0.0
 1.4232 0.9989 -0.0285 1.2156 0.0088 0.0
 1.4809 1.0145 -0.0142 0.6040 0.0242 0.0
 0.8977 1.0624 -0.0398 0.1419 0.4709 0.0
 2.2746 0.9019 -0.0220 2.5540 -0.2208 0.0
 1.7327 0.9998 -0.0384 1.1430 -0.0004 0.0
 1.4105 0.9977 -0.0747 2.0668 -0.0104 0.0
 1.1557 1.0031 -0.0408 0.9807 0.0314 0.0
 1.6072 0.9192 -0.0390 12.9271 -0.6427 0.0
 1.3379 0.9999 -0.0534 0.9608 -0.0001 0.0
 1.1510 1.0000 -0.0375 0.8394 0.0000 0.0
 2.0185 0.8815 -0.0902 18.8088 -0.5520 0.0
 1.2144 0.9999 -0.0916 1.7968 -0.0002 0.0
 1.8395 1.0001 -0.0335 1.0774 0.0001 0.0
 1.4698 0.9998 -0.0645 1.7575 0.0009 0.0
 1.4210 0.9947 -0.0269 1.1344 -0.0109 0.0
 1.1672 1.0010 -0.0459 1.3460 0.0204 0.0
 1.3196 1.0000 -0.0356 1.4271 0.000017 0.0
 1.8900 1.0000 -0.0198 1.3892 0.0000 0.0
 19.0635 0.5885 -0.00081 3.3922 -0.3418 4.5
 2.0401 1.0003 -0.0361 1.7914 -0.0090 0.0
 2.6359 0.8259 -0.0389 21.5578 -0.6271 0.0
 0.7666 1.0909 -0.0733 3.2335 -0.2947 4.5
 2.0434 0.9978 -0.0147 1.0937 -0.0035 0.0
 13.6713 0.5404 -0.0283 8.7720 -0.5308 4.5
 1.1266 1.0051 -0.0367 0.6780 0.0404 0.0
 1.9660 1.0000 -0.0240 1.8942 0.0000 0.0
 3.2425 0.7980 -0.0435 52.0549 -0.7064 0.0
 0.6689 1.1249 -0.0785 1.9792 -0.1365 4.5
 1.5269 0.9955 -0.0550 1.9118 0.00048 0.0
 1.4638 0.9979 -0.0743 2.2460 -0.0040 0.0
 1.2096 1.0027 -0.0671 1.2282 0.0335 0.0
 1.1727 1.0042 -0.0439 1.3558 0.0240 0.0
 1.1421 1.0042 -0.0374 0.7632 0.0358 0.0
 3.0849 0.8076 -0.0341 26.2342 -0.6702 0.0
 1.1643 0.9999 -0.0413 1.1057 -0.0002 0.0
 1.1579 1.0000 -0.0930 1.4274 0.0001 0.0
 2.9579 0.8274 -0.0581 9.3221 -0.4616 0.0
 1.0060 1.1098 -0.0535 0.5548 0.2433 0.0
 1.0107 1.1384 -0.0393 0.4584 0.2413 0.0
 1.1519 1.0000 -0.1003 1.6640 0.0001 0.0
 1.5177 1.0000 -0.0551 1.4360 -0.0001 0.0
 1.5861 0.9999 -0.0390 0.9753 -0.0017 0.0
 1.1547 0.9973 -0.0915 1.2294 0.0029 0.0
 2.7644 0.9991 -0.0090 0.6293 0.0003 0.0
 1.2697 1.0002 -0.0885 2.0238 0.0006 0.0
 1.2096 1.0140 -0.0380 1.3247 0.0374 0.0
 1.1204 0.9984 -0.0597 2.4448 -0.0284 0.0
 0.7716 1.1087 -0.0348 0.1099 0.5274 0.0
 1.9730 1.0000 -0.0154 1.0895 0.0000 0.0
 2.1493 0.9979 -0.0175 1.4086 -0.0008 0.0]

# ── HONER: total (VN) + merch sawlog (VM) cubic ft.  volont.f ENTRY HONER. ────
@inline function on_honer(sp::Int, d_in::Float32, h_ft::Float32,
                          topd_in::Float32, stmp_ft::Float32)
    j = Int(ON_ISPMPH[sp])
    d_cm = d_in * ON_INtoCM
    h_m  = h_ft * ON_FTtoM
    td_cm = topd_in * ON_INtoCM
    st_m  = stmp_ft * ON_FTtoM
    b1 = ON_HB1[j]
    totcu = 0.0043891f0 * d_cm * d_cm * (1f0 - 0.04365f0*b1)^2 /
            (ON_HC1[j] + 0.3048f0*ON_HC2[j]/h_m)
    x = td_cm^2 * (1f0 + st_m/h_m) / (d_cm^2 * (1f0 - 0.04365f0*b1)^2)
    sawcu = totcu * (ON_HR1[j] + ON_HR2[j]*x + ON_HR3[j]*x*x)
    totcu = totcu * ON_M3toFT3
    sawcu = sawcu * ON_M3toFT3
    return totcu, sawcu   # VN(GTV), VM(GMV)
end

# ── ZAKVOL: Zakrzewski taper-integral cubic volume (ground/stump → U).  ───────
# ltotal=true  → total, zero stump (B=0, U=H);  false → merch (B=stump, U=ZHT).
@inline function on_zakvol(sp::Int, d_in::Float32, h_ft::Float32, u_ft::Float32,
                           bark::Float32, ltotal::Bool, stmp_ft::Float32)
    d = d_in * ON_INtoCM
    h = h_ft * ON_FTtoM
    u = u_ft * ON_FTtoM
    h < 1.40f0 && return 0f0
    b = ltotal ? 0f0 : stmp_ft * ON_FTtoM
    j = Int(ON_ISPMPZ[sp])
    b2 = ON_ZB2[j]; g2 = ON_ZG2[j]
    u > h && (u = h)
    c = d * bark
    a2 = 1f0 + (h / d)
    z0 = 1f0 - 1.3f0 / h
    y11 = z0 - a2
    y22 = z0^2 + b2*z0^3 + g2*_on_p4(z0)
    b12 = y11 / y22
    k = 7.853982f-5 * c^2 * b12
    h2 = h*h; h3 = h2*h; h4 = h3*h
    lu = on_logf(-h + u + a2*h)
    lb = on_logf(-h + b + a2*h)
    tt = (-1f0/12f0 * (12f0 * h4 * a2^3 * lu * b2 +
          3f0 * g2 * _on_p4(u) + 6f0 * h2 * g2 * a2^2 * u^2 -
          12f0 * h * g2 * u^3 - 12f0 * h3 * g2 * a2 * u -
          4f0 * b2 * h * u^3 - 12f0 * h3 * a2 * b2 * u +
          12f0 * b2 * h2 * u^2 - 12f0 * h3 * a2^2 * g2 * u +
          18f0 * g2 * h2 * u^2 - 12f0 * h3 * a2^2 * b2 * u +
          12f0 * h4 * _on_p4(a2) * lu * g2 -
          12f0 * h3 * a2^3 * g2 * u - 4f0 * h * g2 * a2 * u^3 -
          12f0 * h3 * g2 * u + 6f0 * h2 * b2 * a2 * u^2 -
          12f0 * h3 * a2 * u + 12f0 * h4 * a2^2 * lu -
          12f0 * u * h3 - 12f0 * h3 * b2 * u +
          12f0 * h2 * g2 * a2 * u^2 + 6f0 * h2 * u^2) / h3 +
          1f0/12f0 * (-12f0 * h3 * b2 * b -
          4f0 * h * g2 * a2 * b^3 +
          12f0 * h4 * a2^3 * lb * b2 -
          12f0 * h3 * a2 * b2 * b - 12f0 * h3 * a2^2 * g2 * b -
          12f0 * h3 * a2^2 * b2 * b - 12f0 * h3 * a2^3 * g2 * b -
          12f0 * h3 * g2 * a2 * b - 12f0 * h * g2 * b^3 -
          4f0 * b2 * h * b^3 + 12f0 * h2 * g2 * a2 * b^2 +
          18f0 * g2 * h2 * b^2 + 6f0 * h2 * b2 * a2 * b^2 +
          12f0 * h4 * _on_p4(a2) * lb * g2 +
          6f0 * h2 * g2 * a2^2 * b^2 - 12f0 * h3 * a2 * b +
          6f0 * h2 * b^2 + 12f0 * h4 * a2^2 * lb +
          12f0 * b2 * h2 * b^2 + 3f0 * g2 * _on_p4(b) - 12f0 * b * h3 -
          12f0 * h3 * g2 * b) / h3)
    return tt * k * ON_M3toFT3
end

# ── ZAKHT: height (ft) to the merch top diameter for the ZAK merch-vol call. ──
# SQRT of a negative value is NaN in gfortran and goes on through the tests of volont.f:380 and varvol.f:349: no merchantable volume.
@inline _on_sqrt(x::Float32)::Float32 = x < 0f0 ? NaN32 : sqrt(x)
@inline function on_zakht(sp::Int, d_in::Float32, h_ft::Float32, bark::Float32, topd_in::Float32)
    d = d_in * ON_INtoCM
    h = h_ft * ON_FTtoM
    dib = d * bark
    u = max(1.0f0, topd_in * ON_INtoCM)
    j = Int(ON_ISPMPZ[sp])
    b2 = ON_ZB2[j]; g2 = ON_ZG2[j]
    ca_h = 7.853982f-5 * u * u
    z0 = 1f0 - 1.3f0 / h
    s = 1f0 + (h / d)
    k = ((z0 - s) * 7.853982f-5 * dib^2) / (z0^2 + b2*z0^3 + g2*_on_p4(z0))
    t1 = 1f0/g2
    t3 = sqrt(3f0)
    t5 = b2*b2
    t6 = t5*k
    t7 = k*ca_h
    t9 = s*g2
    t11 = ca_h*ca_h
    t13 = s*t5
    t15 = k*k
    t17 = g2*g2
    t21 = k*t11
    t22 = t5*b2
    t26 = ca_h*b2
    t30 = s*s
    t35 = s*t15*k
    t43 = t17*g2
    t48 = t15*ca_h
    t56 = t5*t5
    t60 = 27f0*t11*ca_h*t17 - ca_h*t5*t15 - 4f0*t21*t22 +
          4f0*ca_h*g2*t15 - 80f0*t26*t15*s*g2 +
          128f0*ca_h*t30*t17*t15 - 16f0*t35*g2 + 6f0*t21*t13*g2 -
          192f0*t21*b2*t30*t17 - 256f0*t21*t30*s*t43 +
          18f0*t21*b2*g2 + 18f0*t48*t22*s - 144f0*t21*s*t17 -
          144f0*t48*t30*g2*t5 + 27f0*t48*t30*t56 + 4f0*t35*t5
    t62 = _on_sqrt(ca_h * t60)
    t69 = on_powf((9f0*t7*b2 - 72f0*t7*t9 + 27f0*t11*g2 +
                   27f0*t7*t13 + 2f0*t15 + 3f0*t3*t62)/t15/t43, 1f0/3f0)
    t71 = k*g2
    t73 = on_powf(54f0, 1f0/3f0)
    t74 = t73*t73
    t75 = t69*t69
    t79 = t73*ca_h
    t84 = 1f0/k
    t86 = 1f0/t69
    t88 = _on_sqrt((27f0*t6*t69 - 72f0*t71*t69 + 2f0*t74*t75*k*t17 +
                36f0*t79*b2 + 144f0*t79*t9 + 12f0*t73*k)*t84*t86)
    t90 = sqrt(6f0)
    t92 = t69*t88
    t99 = t88*t73
    t105 = t3*t69
    t118 = _on_sqrt((27f0*t6*t92 - 72f0*t71*t92 - t88*t74*t75*k*t17 -
                 18f0*t99*t26 - 72f0*t99*ca_h*s*g2 - 6f0*t99*k -
                 324f0*t105*b2*k*g2 - 648f0*t105*ca_h*t17 +
                 81f0*t105*t22*k)*t84*t86/t88)
    r = -b2*t1/4f0 - t3*t1*t88/36f0 + t90*t1*t118/36f0
    zht = h*(1f0-r)
    (zht < 0f0 || zht > h) && (zht = 0f0)
    return zht * ON_MtoFT
end

# ── Mowraski cull: NMV = GMV·(1-(1-exp(-AM·age))^BM).  volont.f ENTRY MOWRASKI. ─
@inline function on_mowraski(sp::Int, vm::Float32, age::Float32)
    j = Int(ON_ISPMPM[sp])
    x = 1f0 - on_powf(1f0 - on_expf(-ON_MAM[j]*age), ON_MBM[j])
    return vm * x
end

# ── Age dubbing from initial height (HTCALC MODE0=0 + FINDAG HTMAX-1.1 retry). ─
@inline function _on_htcalc_htmax(sp::Int, si::Float32)
    idx = Int(ON_MAPLS[sp])
    b1 = ON_LTBHEC[idx,1]; b2 = ON_LTBHEC[idx,2]
    return b1 * on_powf(si, b2)
end
@inline function _on_htcalc_age(sp::Int, h::Float32, si::Float32)
    idx = Int(ON_MAPLS[sp])
    b1 = ON_LTBHEC[idx,1]; b2 = ON_LTBHEC[idx,2]; b3 = ON_LTBHEC[idx,3]
    b4 = ON_LTBHEC[idx,4]; b5 = ON_LTBHEC[idx,5]; bh = ON_LTBHEC[idx,6]
    # AGET = 1/B3 * ln(1 - ((H-BH)/B1/SI^B2)^(1/B4/SI^B5))     (htcalc.f, N<=0 branch)
    base = ((h - bh) / b1) / on_powf(si, b2)
    expo = (1f0/b4) / on_powf(si, b5)
    return (1f0/b3) * on_logf(1f0 - on_powf(base, expo))
end
"""
    on_tree_age(sp, h_ft, si) -> age

ON effective tree age dubbed from initial height (findag.f → htcalc.f MODE0=0). `si` is the
species SITEAR. Mirrors FINDAG's HTMAX-1.1 fallback when H is within 1 ft of the species HTMAX
(the age formula is unstable there). Returns 0 if HTMAX-H<=1 even after the fallback (then FVS
leaves ABIRTH unset → Mowraski uses age 0 ⇒ full cull), matching cratet.f `IF(SITAGE>0)ABIRTH=`.
"""
@inline function on_tree_age(sp::Int, h_ft::Float32, si::Float32)
    htmax = _on_htcalc_htmax(sp, si)
    h = h_ft
    if htmax - h <= 1f0
        h = htmax - 1.1f0
        # HTCALC recomputes with the reduced H; if still within 1 ft it returns AGET=0 (GO TO 900).
        (htmax - h <= 1f0) && return 0f0
    end
    aget = _on_htcalc_age(sp, h, si)
    return aget
end

# canada/on/varvol.f:321-357 OCFVOL past the DBHMIN gate: ZAKVOL GTV (total, U=H) + ZAKVOL GMV to the ZAKHT merch
# height, or HONER; negative ⇒ 0 (:361-366).
@inline function _on_ocfvol_kernel(sp::Int, d::Float32, h::Float32, bark::Float32, topd::Float32, stmp::Float32)
    if ON_IS_ZAK[sp]
        vn = on_zakvol(sp, d, h, h, bark, true, stmp)          # GTV: total, zero stump, U=H
        zht = on_zakht(sp, d, h, bark, topd)
        vm = zht > 0f0 ? on_zakvol(sp, d, h, zht, bark, false, stmp) : 0f0
    else
        vn, vm = on_honer(sp, d, h, topd, stmp)                # HON: total + merch
    end
    return max(vn, 0f0), max(vm, 0f0)
end

"""
    on_fmsvol(s, sp, d, h) -> (VN, VM, VMAX)

The cubic volume of FFE's FMSVOL/FMSVL2 (fire/base/fmsvol.f:132-141) for ON, BARK = BRATIO(JS,D,H).
"""
function on_fmsvol(s::StandState, sp::Int, d::Float32, h::Float32)
    s.control.merch_init || init_merch_standards!(s)
    r = _on_cubic(s, sp, d, h, on_bratio(sp, d, h))
    return (r.vn, r.vm, r.vmax)
end

# ---- the other methods (VOLUME / BFVOLUME field 7) -------------------------------------------------------------------
# canada/on/vols.f:151-159 cubic: METHC 6 NATCRS, 5/8 OCFVOL (5 = GVRVOL), anything else CFVOL. :240-256 board: METHB 6/9
# NATCRS (its Scribner VOL(2) under both), 8 OBFVOL, anything else BFVOL; a board method other than 8 is divided by FT3toM3
# (:266-270). Stock FVSon dies with SIGSEGV on METHC 5/6 and METHB 6/9: varvol.f / gvrvol.f call R9CLARK / R9VOL without
# their newest arguments, and OCFVOL hands GVRVOL a dummy argument that entry does not have
# (docs/patches/livecrash_on_nvel_call_args.patch, docs/FVS_SOURCE_BUGS.md).
struct OnVol
    vn::Float32; vm::Float32; vmax::Float32                 # total merch / sawlog cubic; VMAX for CFTOPK / BFTOPK
    bf::Float32                                              # NATCRS's SAWBF
    ht1::Float32; ht2::Float32                               # HT2TD(IT,1) / HT2TD(IT,2) (NATCRS only)
end

"VEQNNC / VEQNNB (canada/on/sitset.f:584-613): VOLEQNUM's, else R9_EQN's for method 5 ('900DVEE') or 6/9 ('900CLKE')."
function on_voleq(s::StandState, sp::Int, board::Bool)::String
    ov = _voleqnum_ov(board ? s.control.voleq_bf : s.control.voleq_cf, sp)
    isempty(ov) || return ov
    tab, vs, blank = _on_veq(s, sp, board)
    return blank ? "" : (tab > 0 ? "900DVEE" : "900CLKE") * lpad(string(vs), 3, '0')
end
# The same without the string: (DVEE table or 0 = CLKE, species digits, blank).
@inline function _on_veq(s::StandState, sp::Int, board::Bool)::Tuple{Int,Int,Bool}
    c = s.control; ov = _voleqnum_ov(board ? c.voleq_bf : c.voleq_cf, sp)
    isempty(ov) || return (_r9_veq(ov)..., false)
    m = board ? c.sp_methb[sp] : c.sp_methc[sp]
    m == 5 && return (900, r9_dvee_volspp("LS", _r9_fia(s, sp)), false)
    return m == 6 || m == 9 ? (0, _r9_fia(s, sp), false) : (0, 0, true)
end

@inline function _on_cubic(s::StandState, sp::Int, d::Float32, h::Float32, bark::Float32)::OnVol
    c = s.control; m = c.sp_methc[sp]
    if m == 8
        d < c.sp_dbh_min[sp] && return OnVol(0.0001f0, 0.0001f0, 0.0001f0, 0f0, 0f0, 0f0)
        vn, vm = _on_ocfvol_kernel(sp, d, h, bark, c.sp_top_diam[sp], c.sp_stump_ht[sp])
        return OnVol(vn, vm, vn, 0f0, 0f0, 0f0)
    end
    return m == 6 ? on_natcrs(s, sp, d, h) : m == 5 ? on_gvrvol(s, sp, d, h, bark) : on_cfvol(s, sp, d, h, bark)
end

# canada/on/varvol.f with VOLEQNUM number `ov`: r9clark.f:161-178 takes one that starts with 9 (r9prep.f reads the next two as
# digits: `nothing` here, the caller goes on) or 8 (R8PREP; 8xxDVEE runs Region 8's Clark profile under mrules.f's default log
# rules); any other returns errFlg 1 and no volume. -> (VOL(4), VOL(7), VOL(2), HT1PRD, HT2PRD)
function _on_r9clark_other(ov::String, d::Float32, h::Float32, prod::String, sp01::Bool, bftopd::Float32, topd::Float32, x1::Float32,
                           x2::Float32)::Union{Nothing,NTuple{5,Float32}}
    ov[1] == '9' && isdigit(ov[2]) && isdigit(ov[3]) && return nothing
    (ov[1] != '8' || _r8clark_lookup(ov)[2] != 0) && return (0f0, 0f0, 0f0, x1, x2)
    v, saw, plp = _R8CLARK_VOL(ov, d, h, bftopd, topd, 0f0, prod; spflg = sp01, clk = SubString(ov, 4, 6) == "CLK", ht1prd = x1, ht2prd = x2)
    saw < 9.5f0 && (saw = 0f0)                                # r9clark.f:320: MERCHL + TRIM + STUMP
    return (v[4], sp01 ? v[7] : 0f0, v[10], prod == "01" ? saw : x1, prod != "01" || sp01 ? plp : x2)
end

# varvol.f ENTRY NATCRS: R9CLARK to BFTOPD (saw) and TOPD (pulp). The heights of the first call go into the second, for a
# different VEQNNB. A blank or non-region-9 equation returns no volume and leaves the heights (r9clark.f errFlg 1).
function on_natcrs(s::StandState, sp::Int, d::Float32, h::Float32)::OnVol
    c = s.control
    qc = _on_veq(s, sp, false); qb = _on_veq(s, sp, true)
    topd = c.sp_top_diam[sp]; bftopd = c.sp_bf_topd[sp]
    dmin = d >= c.sp_dbh_min[sp]; bfmin = d >= c.sp_bf_dbhmin[sp]
    hts = s.scratch.r9_hts
    function clark(q, board, prod, sp01, x1, x2)
        q[3] && return (0f0, 0f0, 0f0, x1, x2)
        ov = _voleqnum_ov(board ? c.voleq_bf : c.voleq_cf, sp)
        if !isempty(ov)
            r = _on_r9clark_other(ov, d, h, prod, sp01, bftopd, topd, x1, x2)
            r === nothing || return r
        end
        v = r9clark_cubic(q[2], d, h, prod, bftopd, topd, 0f0; board_scribner = true, vbuf = s.scratch.r9_vol,
                          logbuf = s.scratch.r9_logbuf, hts = hts, bfpflg = true, spflg = sp01, ht1prd = x1, ht2prd = x2, clk = q[1] == 0)
        return (v[4], v[7], v[2], hts[1], hts[2])
    end
    (dmin || bfmin) || return OnVol(0f0, 0f0, 0f0, 0f0, 0f0, 0f0)
    if dmin && !bfmin
        v4, _, _, _, x2 = clark(qc, false, "02", false, 0f0, 0f0)
        return OnVol(max(v4, 0f0), 0f0, v4, 0f0, 0f0, x2)
    end
    v4, v7, bf, x1, x2 = clark(qc, false, "01", dmin, dmin ? 2f0 : 0f0, 0f0)
    tot = dmin ? v4 + v7 : 0f0
    qb == qc || ((_, _, bf, x1, x2) = clark(qb, true, "01", dmin, x1, x2))
    return OnVol(max(tot, 0f0), max(v4, 0f0), tot, max(bf, 0f0), x1, dmin ? x2 : 0f0)
end

# canada/on/nbolt.f: 8-ft bolts to BFTOPD/BARK and TOPD/BARK. BA = the stand BA of the last DENSE.
function _on_nbolt(s::StandState, sp::Int, d::Float32, h::Float32, bark::Float32)
    c = s.control
    d < c.sp_dbh_min[sp] && return (0f0, 0f0)
    b = _ON_NBOLT[sp]; si = s.plot.sp_site_index[sp]; ba = s.plot.basal_area
    tht = _dvee_estht(b, d, si, ba, 0f0)
    bolts(top) = Float32(unsafe_trunc(Int32, _dvee_estht(b, d, si, ba, min(top / bark / d, 1f0)) * (h / tht) / 8.333333f0))
    n2 = bolts(c.sp_top_diam[sp])
    return (d < c.sp_bf_dbhmin[sp] ? 0f0 : bolts(c.sp_bf_topd[sp]), n2)
end
const _ON_NBOLT = let r(p...) = reduce(vcat, [fill(Float32(x), n) for (n, x) in p])
    b1 = r((2, 16.934), (2, 36.851), (1, 16.281), (2, 31.957), (1, 14.304), (1, 20.038), (1, 13.62), (1, 8.2079), (1, 5.3117),
           (2, 16.934), (2, 11.291), (1, 13.625), (1, 6.9572), (2, 6.86), (3, 8.458), (1, 7.1852), (1, 6.3628), (3, 5.3416),
           (1, 8.1782), (4, 9.2078), (1, 6.6844), (2, 3.8011), (3, 6.1034), (1, 5.5346), (2, 6.4301), (1, 7.2773), (25, 6.4301),
           (1, 16.934), (1, 16.281), (1, 31.957), (1, 20.038))
    b2 = r((2, .12972), (2, .08298), (1, .08621), (2, .18511), (1, .19894), (1, .18981), (1, .24255), (1, .19672), (1, .10357),
           (2, .12972), (2, .25250), (1, .28668), (1, .26564), (2, .27725), (3, .27527), (1, .28384), (1, .27859), (3, .23044),
           (1, .27316), (4, .22208), (1, .19049), (2, .39213), (3, .17368), (1, .22637), (2, .23545), (1, .22721), (25, .23545),
           (1, .12972), (1, .08621), (1, .18511), (1, .18981))
    b3 = r((5, 1.0), (2, 1.7020), (1, 1.4195), (1, 1.2909), (1, 1.2885), (1, 1.3112), (3, 1.0), (2, 1.5466), (1, 1.6124), (1, 1.0),
           (2, 1.4287), (3, 1.9602), (1, 1.4417), (1, 1.8677), (3, 1.1529), (1, 1.7250), (5, 1.00), (2, 2.9053), (4, 1.00),
           (2, 1.3380), (1, 1.0000), (25, 1.3380), (2, 1.0), (1, 1.7020), (1, 1.2909))
    b4 = r((2, .20854), (2, .00001), (1, .16220), (2, .0), (1, .23349), (1, .17836), (1, .25831), (1, .33978), (1, .68454),
           (2, .20854), (2, .35711), (1, .30651), (1, .48660), (2, .40115), (3, .34894), (1, .38884), (1, .49589), (3, .54194),
           (1, .38694), (4, .31723), (1, .43972), (2, .55634), (3, .44725), (1, .46918), (2, .47370), (1, .41179), (25, .47370),
           (1, .20854), (1, .16220), (1, .0), (1, .17836))
    b5 = r((2, .77792), (2, .63884), (1, .86833), (2, .68967), (1, .76878), (1, .57343), (1, .68128), (1, .76173), (1, .7141),
           (2, .77792), (2, .7506), (1, 1.0292), (1, .76954), (2, .85299), (3, .89213), (1, .82157), (1, .76169), (3, .8344),
           (1, .75822), (4, .8356), (1, .82962), (2, .84317), (3, 1.02370), (1, .72456), (2, .73385), (1, .76498), (25, .73385),
           (1, .77792), (1, .86833), (1, .68967), (1, .57343))
    b6 = r((2, .12902), (2, .18231), (1, .23316), (2, .162), (1, .12399), (1, .10159), (1, .10771), (1, .11666), (1, .00),
           (2, .12902), (2, .06859), (1, .07460), (1, .01618), (2, .12403), (3, .12594), (1, .11411), (1, .05841), (3, .06372),
           (1, .10847), (4, .13465), (1, .10806), (2, .09593), (3, .1461), (1, .11782), (2, .08228), (1, .11046), (25, .08228),
           (1, .12902), (1, .23316), (1, .162), (1, .10159))
    @assert all(length(x) == 72 for x in (b1, b2, b3, b4, b5, b6))
    NTuple{6,Float32}[(b1[i], b2[i], b3[i], b4[i], b5[i], b6[i]) for i in 1:72]
end

# ls/gvrvol.f (METHC 5): NBOLT's bolts through R9VOL.
function on_gvrvol(s::StandState, sp::Int, d::Float32, h::Float32, bark::Float32)::OnVol
    c = s.control
    n1, n2 = _on_nbolt(s, sp, d, h, bark)
    bfmin = d >= c.sp_bf_dbhmin[sp]
    # The second R9VOL call, for a VEQNNB other than VEQNNC, only yields board feet that OCFVOL drops; but on a blank VEQNNB
    # r9vol.f:46-49 (`VOLEQ(8:10) = '0'//VOLEQ(8:9)`, on the COMMON array) shifts a zero in per call, which FVS_InvReference shows.
    second(x) = (k = c.on_r9_blank; x && k[sp] < 3 && _on_veq(s, sp, true)[3] && (k[sp] += Int8(1)); nothing)
    q = _on_veq(s, sp, false); ifor = _r9_iforst(s.plot.user_forest_code); top = c.sp_bf_topd[sp]
    if d < c.sp_dbh_min[sp] || n2 <= 0f0                    # cases 4 / 5: no pulpwood; sawtimber when D >= BFMIND
        bfmin || return OnVol(0f0, 0f0, 0f0, 0f0, 0f0, 0f0)
        second(true)
        r = r9vol_dvee(q[2], q[1], ifor, d, h, true, top; bfpflg = true, spflg = false, bolts = (n1, 0f0), dvest = false)
        return OnVol(0f0, max(r[3], 0f0), 0f0, 0f0, 0f0, 0f0)
    end
    saw = bfmin && n1 > 0f0                                 # case 3 (PROD '01' + topwood), else case 2 (PROD '02')
    second(saw)
    r = r9vol_dvee(q[2], q[1], ifor, d, h, saw, top; bfpflg = true, spflg = true, bolts = saw ? (n1, n2) : (n2, n2), dvest = false)
    tot = saw ? r[3] + r[4] : r[3]
    return OnVol(max(tot, 0f0), saw ? max(r[3], 0f0) : 0f0, max(tot, 0f0), 0f0, 0f0, 0f0)
end

# The user regression of CFVOLEQU / BFVOLEQU (ls/cfvol.f, ls/bfvol.f): column `sp` of the 16-row table, at height `h`; the
# transition is tested on `d2h` = D*D*H of the whole tree.
@inline function _on_volequ(q::Matrix{Float32}, sp::Int, d::Float32, h::Float32, d2h::Float32, t4::Float32)::Float32
    k = (q[1, sp] > 0f0 ? d2h : d) < q[2, sp] ? 2 : 9
    return @inbounds q[k+1, sp] + q[k+2, sp] * d + q[k+3, sp] * d * h + (t4 >= 0f0 ? q[k+4, sp] * t4 : q[k+4, sp] * d * d * h) +
                     q[k+5, sp] * fpow(d, q[k+6, sp]) * fpow(h, q[k+7, sp])
end

# ls/cfvol.f: the regression at the total height (VMAX) and at the pulpwood / sawlog bolt heights (NBOLT x 8.333333 ft).
function on_cfvol(s::StandState, sp::Int, d::Float32, h::Float32, bark::Float32)::OnVol
    c = s.control; q = c.cfvolequ
    isempty(q) && return OnVol(0f0, 0f0, 0f0, 0f0, 0f0, 0f0)              # canada/on/cubrds.f: all 0
    d2h = d * d * h
    f(x) = max(_on_volequ(q, sp, d, x, d2h, -1f0), 0f0)
    n1, n2 = _on_nbolt(s, sp, d, h, bark)
    bfmin = d >= c.sp_bf_dbhmin[sp]
    pulp = !(d < c.sp_dbh_min[sp] || n2 <= 0f0)
    vn = pulp ? f(n2 * 8.333333f0) : 0f0
    vm = (pulp ? bfmin && n1 > 0f0 : bfmin) ? f(n1 * 8.333333f0) : 0f0
    return OnVol(vn, vm, f(h), 0f0, 0f0, 0f0)
end

# ls/bfvol.f: METHB 3/4/5 are western log rules (0 here); else the BFVOLEQU regression, floored at 10 unless exactly 0.
function on_bfvol(s::StandState, sp::Int, d::Float32, h::Float32)::Float32
    q = s.control.bfvolequ; m = s.control.sp_methb[sp]
    (isempty(q) || 3 <= m <= 5) && return 0f0
    d2h = d * d * h
    b = _on_volequ(q, sp, d, h, d2h, d2h)
    return b < 10f0 && b != 0f0 ? 10f0 : b
end

# ── driver: per-tree VN/VM/BFV → tree.cuft_vol/merch_cuft_vol/bdft_vol. ───────
"""
    compute_volumes_on!(s) -> s

ON (Ontario) per-tree volume — canada/on vols.f + varvol.f (METHC=METHB=8 default) + volont.f.
Fills `cuft_vol` (GTV total merch cubic), `merch_cuft_vol`/`saw_cuft_vol` (GMV merch sawlog
cubic), and `bdft_vol` (NMV = Mowraski-culled GMV, the metric .sum board column). Top-killed records
take CFTOPK on the NORMHT tree (vols.f:127-160); the board NMV keeps the untruncated GMV (OBFVOL VMAX=0).
"""

"""
    _on_vols_defect(c, sp, d, vn, vm, bf, defect) -> (CFV, WK1, BFV, DEFECT')

canada/on/vols.f:186-337. ICDF/IBDF start from the record's input DEFECT digits; with LCVOLS (MCDEFECT/VOLUME) the cubic
percent is the LARGEST of that, NINT(ALGSLP(D,DBHCLS,CFDEFT)·100) and the MCFDLN log-linear NINT((TEMVOL−VOLCOR)/TEMVOL·100)
(TEMVOL = CFV−WK1), clamped 0..99; the board percent likewise (BFV>0 ∧ LBVOLS). PULPV=(CFV−WK1) takes ICDF, BFV and WK1 take
IBDF (≥99 ⇒ 0), CFV=PULPV+WK1, and DEFECT=(DEFECT÷10⁴)·10⁴+ICDF·100+IBDF.
"""
function _on_vols_defect(c, sp::Int, d::Float32, vn::Float32, vm::Float32, bf::Float32, defect::Int)
    icdf = defect ÷ 1000000
    ibdf = defect ÷ 10000 - (defect ÷ 1000000) * 100
    cfdef = c.sp_cf_defect; bfdef = c.sp_bf_defect
    if vn > 0f0
        if any(!iszero, view(cfdef, :, sp))
            dli = round(Int, _algslp_col(d, _DBHCLS, cfdef, sp) * 100f0, RoundNearestTiesAway)
            dli > icdf && (icdf = dli)
        end
        temvol = vn - vm
        if temvol != 0f0 && (c.sp_cf_form0[sp] != 0f0 || c.sp_cf_form1[sp] != 1f0)
            volcor = fexp(c.sp_cf_form0[sp] + c.sp_cf_form1[sp] * flog(temvol))
            dll = round(Int, (temvol - volcor) / temvol * 100f0, RoundNearestTiesAway)
            dll > icdf && (icdf = dll)
        end
        # LCVOLS is true only once VOLUME/MCDEFECT/MCFDLN ran; its absence leaves the input digits unclamped
        (any(!iszero, view(cfdef, :, sp)) || c.sp_cf_form0[sp] != 0f0 || c.sp_cf_form1[sp] != 1f0) &&
            (icdf = clamp(icdf, 0, 99))
    end
    if bf > 0f0 && (any(!iszero, view(bfdef, :, sp)) || c.sp_bf_form0[sp] != 0f0 || c.sp_bf_form1[sp] != 1f0)
        dli = round(Int, _algslp_col(d, _DBHCLS, bfdef, sp) * 100f0, RoundNearestTiesAway)
        dli > ibdf && (ibdf = dli)
        if c.sp_bf_form0[sp] == 0f0 && c.sp_bf_form1[sp] == 1f0
            volcor = bf
        else
            volcor = fexp(c.sp_bf_form0[sp] + c.sp_bf_form1[sp] * flog(bf))
        end
        dll = round(Int, (bf - volcor) / bf * 100f0, RoundNearestTiesAway)
        dll > ibdf && (ibdf = dll)
        ibdf = clamp(ibdf, 0, 99)
    end
    bf < 0f0 && (bf = 0f0)
    cfv = max(vn, 0f0); wk1 = max(vm, 0f0)
    pulpv = cfv - wk1
    pulpv = icdf < 99 ? pulpv * (1f0 - Float32(icdf) / 100f0) : 0f0
    if ibdf < 99
        f = 1f0 - Float32(ibdf) / 100f0
        bf = bf * f; wk1 = wk1 * f
    else
        bf = 0f0; wk1 = 0f0
    end
    return pulpv + wk1, wk1, bf, (defect ÷ 10000) * 10000 + icdf * 100 + ibdf
end

function compute_volumes_on!(s::StandState)
    s.control.merch_init || init_merch_standards!(s)
    t = s.trees; c = s.control; p = s.plot
    dbhmin = c.sp_dbh_min; bfmind = c.sp_bf_dbhmin; bftopd = c.sp_bf_topd
    topd = c.sp_top_diam; stmp = c.sp_stump_ht
    fill!(t.merch_top_cf, 0f0); fill!(t.merch_top_bf, 0f0)        # vols.f HT2TD = 0; NATCRS fills it
    vntot = rpt_on(s) ? (_mrep(s).e[:onvn] = zeros(Float32, t.n + Int(t.ndead))) : nothing     # VN before the defect: SPCCC (canada/on/vols.f:180)
    # vols.f IPASS=2 (:372-378, ILOW=IREC2..MAXTRE): the cycle-0 inventory-dead records are volumed too (their
    # FVS_TreeList TCuM/MCuM/CCum); jl keeps them after the live block.
    @inbounds for i in 1:(t.n + Int(t.ndead))
        # vols.f:125 `IF(P.LE.0.0) GO TO 200`: a record emptied this cycle is not re-volumed — WK1 (MCuM) keeps the DG
        # dgdriv.f DO 5 loaded at the top of the cycle (TRIPLE copies it to the copies, triple.f:68); CFV/BFV go to 0
        # through gradd's PROB round trip (_vol_prob_roundtrip!).
        if i <= t.n && t.tpa[i] <= 0f0 && t.vol_bark[i] > 0f0
            t.merch_cuft_vol[i] = t.dg_prev[i]
            continue
        end
        d = t.dbh[i]; h = t.height[i]; sp = Int(t.species[i])
        sp < 1 && continue                     # an emptied slot (no species) carries no volume
        # canada/on/vols.f:127-128 TKILL = H≥4.5 ∧ ITRUNC>0 ⇒ H = NORMHT/100 for BARK, OCFVOL and CFTOPK.
        tkill = h >= 4.5f0 && t.trunc[i] > 0
        tkill && (h = Float32(t.norm_ht[i]) / 100f0)
        # vols.f:133 `IF(.NOT.LSTART) D=D+DG(I)/BARK` with that NORMHT BARK: for a top-killed record ≠ the DBH UPDATE grew.
        (tkill && i <= t.n && s.scratch.vol_dstart[i] > 0f0) &&
            (d = s.scratch.vol_dstart[i] + t.diam_growth[i] / t.vol_bark[i])
        # vols.f:131 BARK=BRATIO(ISPC,D,H) is evaluated BEFORE `IF(.NOT.LSTART) D=D+DG/BARK`, i.e. at the cycle-START
        # DBH and the already-updated HT (update.f DO 90 runs first), and OCFVOL/volont reuse that BARK for the dib.
        # The update loop stashes exactly that value in vol_bark (NORMHT for a top-killed record); 0 ⇒ the LSTART
        # (fvs.f:211) call, D unchanged.
        bark = (i <= t.n && t.vol_bark[i] > 0f0) ? t.vol_bark[i] : on_bratio(sp, d, h)
        # OCFVOL (varvol.f:321-366): below the pulpwood-minimum DBH VN=VM=0.0001; VMAX=VN, CTKFLG=VN>0.
        cv = _on_cubic(s, sp, d, h, bark)
        vn, vm, vmax = cv.vn, cv.vm, cv.vmax
        vm0 = vm
        methc = c.sp_methc[sp]; methb = c.sp_methb[sp]
        methc == 6 && (t.merch_top_bf[i] = cv.ht1; t.merch_top_cf[i] = cv.ht2)
        # vols.f:159-160 `IF(CTKFLG .AND. TKILL .AND. VMAX .GT. 0.) CALL CFTOPK(ISPC,D,H,VN,VM,SCF,VMAX,LCONE,BARK,
        # ITRUNC(I))` (ie/cftopk.f; the private oracle passes the ON-absent SCF as 0 — vols_cftopk_args.patch).
        if tkill && vn > 0f0 && vmax > 0f0
            vn, vm, _ = cftopk((stmp = stmp, topd = topd), sp, d, h, vn, vm, 0f0, vmax, bark, Int(t.trunc[i]))
        end
        bf = 0f0
        # Board section (NMV): only when D >= BFMIND and D > BFTOPD (vols.f board gate).
        if d >= bfmind[sp] && d > bftopd[sp] && methb != 8
            if methb == 6 || methb == 9
                nv = cv
                if methc != 6                                       # vols.f:245: NATCRS runs for the board feet alone
                    nv = on_natcrs(s, sp, d, h)
                    t.merch_top_bf[i] = nv.ht1; t.merch_top_cf[i] = nv.ht2
                end
                bf = nv.bf; vmax = nv.vmax
                nv.vm > 0f0 || (vmax = 0f0)                         # BTKFLG = SAWCU > 0 and SAWBF > 0
            else
                bf = on_bfvol(s, sp, d, h)
            end
            if tkill && vmax > 0f0
                bf = bftopk((bftopd = bftopd, bfstmp = c.sp_bf_stump), sp, d, h, bf, vmax, bark, Int(t.trunc[i]))
            end
            bf = bf / FT3_TO_M3                                    # vols.f:266-270
        elseif d >= bfmind[sp] && d > bftopd[sp]
            # volont.f:405 reads ABIRTH(IT) as it stands: dubbed ONCE for every inventory record by CRATET's FINDAG
            # (cratet_findag_dub!(::Ontario), from the INVENTORY height) and advanced by FINT after UPDATE's VOLS
            # (gradd.f:205) — never re-dubbed here from the grown height (a record with FINDAG age 0 keeps 0).
            # varvol.f OBFVOL: `IF (IMC(IT) .GT. 3 ...) GOTO 200` — an inventory-dead record (IMC 7/9) keeps the OVM=0.0001
            # sentinel as the MOWRASKI input (its cubic OCFVOL volume is computed normally).
            # OBFVOL recomputes OVM from the untruncated (D, NORMHT) tree and sets VMAX=0 ⇒ vols.f:246 never calls BFTOPK.
            # The volume is OBFVOL's own ZAKVOL/HONER one, whatever the cubic method (0.0001 below DBHMIN).
            ovm = (i > t.n || d < dbhmin[sp]) ? 0.0001f0 : methc == 8 ? vm0 :
                  _on_ocfvol_kernel(sp, d, h, bark, topd[sp], stmp[sp])[2]
            nmv = on_mowraski(sp, max(ovm, 0f0), t.birth_age[i])
            bf = nmv > 0f0 ? nmv : 0f0
        end
        # vols.f:186-337: the cubic/board DEFECT correction (input DEFECT digits, the MCDEFECT/BFDEFECT DBH curves, the
        # MCFDLN/BFFDLN log-linear forms), then DEFECT(I) is re-coded with the percentages APPLIED this cycle (11223344).
        vntot === nothing || (vntot[i] = vn)
        cfv, wk1, bfv, dcode = _on_vols_defect(c, sp, d, vn, vm, bf, Int(t.defect[i]))
        t.cuft_vol[i] = cfv
        t.merch_cuft_vol[i] = wk1
        t.saw_cuft_vol[i] = wk1
        t.bdft_vol[i] = bfv
        t.defect[i] = Int32(dcode)
    end
    return s
end
