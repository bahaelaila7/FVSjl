# forkod_errgro.jl — the FVS03 warning every variant's FORKOD raises (`CALL ERRGRO(.TRUE.,3)`) for a forest/location
# code it does not recognize, and WHEN FVS calls FORKOD:
#   • STDINFO with a non-blank forest field (initre.f:887-890 `IF(LNOTBK(1)) … CALL FORKOD`), at that keyword;
#   • the DB stand reader: the REGION*100+FOREST composite (dbsstandin.f:526-544; KT/WS/SN ×100+district, KT ×1000
#     +compartment) and again the LOCATION override (:547-552);
#   • PROCESS when no FORKOD has run (initre.f:383 / dbsstandin.f:556 `IF(KODFOR.EQ.0) CALL FORKOD` — every FORKOD
#     leaves KODFOR non-zero, so this is "none ran yet"), with KODFOR = 0.
# FVS03 is also a DBSERROR ⇒ DBSCASE(1) (see errgro!), so it decides whether a later DSNOUT is refused.
#
# `_forkod_known(s, variant, k)` = FORKOD takes a branch that does NOT call ERRGRO(3). For most variants that is
# k ∈ JFOR(1:NUMFOR) ∪ the `SELECT CASE (KODFOR)` labels (reservation pseudo-codes) — the sets below are transcribed
# from each linked forkod.f and were checked code-by-code against the live FVS{v}_up FVS_Error rows (every JFOR/CASE
# code, its ±1 neighbours, blank, 1/2/99/100/101/999/9999/12345/999999; test/integration/test_forkod_fvs03.jl).
# OC links ca/forkod.f and OP pn/forkod.f; BC's canada/bc/forkod.f never raises FVS03.


const _FK_BM = Set{Int}([604, 607, 614, 616, 619, 8117])   # bm/forkod.f JFOR(1:5) ∪ CASE labels
_forkod_known(::StandState, ::BlueMountains, k::Int) = k in _FK_BM
const _FK_CA = Set{Int}([505, 506, 508, 511, 514, 518, 610, 611, 710, 711, 712, 7801, 7803, 7804, 7805, 7809, 7811, 7812, 7818, 7822, 7823, 7826, 7827, 7829, 7837, 7842, 7846, 7864, 8104])   # ca/forkod.f JFOR(1:11) ∪ CASE labels
_forkod_known(::StandState, ::CentralCalifornia, k::Int) = k in _FK_CA
const _FK_CI = Set{Int}([117, 402, 406, 412, 413, 414, 7721, 8107])   # ci/forkod.f JFOR(1:6) ∪ CASE labels
_forkod_known(::StandState, ::CentralIdaho, k::Int) = k in _FK_CI
const _FK_CR = Set{Int}([201, 202, 203, 204, 205, 206, 207, 208, 209, 210, 211, 212, 213, 214, 215, 216, 224, 301, 302, 303, 304, 305, 306, 307, 308, 309, 310, 311, 312, 7101, 7104, 7105, 7106, 7108, 7111, 7113, 7114, 7206, 7207, 7208, 7209, 7210, 7211, 7213, 7214, 7217, 7302, 7305, 7306, 7601, 7609, 7701, 7702, 7703, 7704, 7705, 7706, 7707, 7708, 7709, 7710, 7718, 7719, 7720, 7724, 7725, 7726, 7727, 7728, 7835, 7847, 7848, 7859, 7901, 7902, 7903, 7904, 7905, 7906, 7907, 7908, 7909, 7910, 7911, 7912, 7913, 7914, 7915, 7916, 7917, 7918, 7919, 7920, 7921, 7922, 7923, 7924, 7925, 8001])   # cr/forkod.f JFOR(1:29) ∪ CASE labels
_forkod_known(::StandState, ::CentralRockies, k::Int) = k in _FK_CR
const _FK_CS = Set{Int}([905, 908, 911, 912, 7110, 7111, 7112, 7202, 7203, 7204, 7205, 7210, 7509, 7602, 7606, 7608, 7609, 7611])   # cs/forkod.f JFOR(1:4) ∪ CASE labels
_forkod_known(::StandState, ::CentralStates, k::Int) = k in _FK_CS
const _FK_EC = Set{Int}([603, 606, 608, 613, 617, 621, 699, 8106, 8117, 8130, 8131])   # ec/forkod.f JFOR(1:7) ∪ CASE labels
_forkod_known(::StandState, ::EastCascades, k::Int) = k in _FK_EC
const _FK_EM = Set{Int}([102, 108, 109, 111, 112, 115, 7101, 7102, 7103, 7107, 7108, 7109, 7301, 7302, 7303, 7304, 7305, 7307])   # em/forkod.f JFOR(1:6) ∪ CASE labels
_forkod_known(::StandState, ::EasternMontana, k::Int) = k in _FK_EM
const _FK_IE = Set{Int}([102, 103, 104, 105, 106, 109, 110, 112, 113, 114, 116, 117, 118, 613, 621, 8106, 8107, 8109, 8131, 8132, 8133, 8137])   # ie/forkod.f JFOR(1:15) ∪ CASE labels
_forkod_known(::StandState, ::InlandEmpire, k::Int) = k in _FK_IE
const _FK_LS = Set{Int}([902, 903, 904, 906, 907, 909, 910, 913, 924, 7107, 7109, 7501, 7502, 7506, 7507, 7508, 7510, 7511, 7512, 7513, 7514, 7515, 7516, 7517, 7518, 7519, 7520, 7521, 7522, 7523, 7524, 7525, 7526, 7527, 7528, 7529, 7530, 7531, 7532, 7533, 7534, 7535, 7536, 7537])   # ls/forkod.f JFOR(1:9) ∪ CASE labels
_forkod_known(::StandState, ::LakeStates, k::Int) = k in _FK_LS
const _FK_NC = Set{Int}([505, 507, 508, 510, 514, 518, 611, 705, 712, 715, 800, 7806, 7807, 7810, 7813, 7815, 7816, 7820, 7821, 7824, 7830, 7831, 7833, 7834, 7839, 7841, 7843, 7845, 8103, 8105])   # nc/forkod.f JFOR(1:11) ∪ CASE labels
_forkod_known(::StandState, ::Klamath, k::Int) = k in _FK_NC
const _FK_NE = Set{Int}([911, 914, 919, 920, 921, 922, 930, 8200, 8201, 8202, 8203, 8204, 8206, 8208, 8209, 8211, 8214, 8215, 8216, 8217, 8218])   # ne/forkod.f JFOR(1:7) ∪ CASE labels
_forkod_known(::StandState, ::Northeast, k::Int) = k in _FK_NE
const _FK_ON = Set{Int}([902, 903, 904, 906, 907, 909, 910, 913, 915, 916, 924])   # canada/on/forkod.f JFOR(1:11) ∪ CASE labels
_forkod_known(::StandState, ::Ontario, k::Int) = k in _FK_ON
const _FK_PN = Set{Int}([609, 612, 708, 709, 712, 800, 8101, 8102, 8103, 8104, 8105, 8110, 8111, 8113, 8114, 8115, 8116, 8119, 8120, 8121, 8122, 8123, 8125, 8126, 8127, 8128, 8129])   # pn/forkod.f JFOR(1:6) ∪ CASE labels
_forkod_known(::StandState, ::PacificNorthwest, k::Int) = k in _FK_PN
const _FK_SO = Set{Int}([505, 506, 509, 511, 514, 601, 602, 620, 701, 702, 799, 7711, 7836, 7838, 7844])   # so/forkod.f JFOR(1:11) ∪ CASE labels
_forkod_known(::StandState, ::SouthCentralOregon, k::Int) = k in _FK_SO
const _FK_TT = Set{Int}([403, 405, 415, 416, 7306, 8107])   # tt/forkod.f JFOR(1:4) ∪ CASE labels
_forkod_known(::StandState, ::Teton, k::Int) = k in _FK_TT
const _FK_UT = Set{Int}([401, 404, 407, 408, 409, 410, 417, 418, 419, 7702, 7711, 7712, 7714, 7715, 7716, 7717, 7718, 7721, 7722, 7723, 7728, 7729, 7835, 7920, 8001])   # ut/forkod.f JFOR(1:9) ∪ CASE labels
_forkod_known(::StandState, ::Utah, k::Int) = k in _FK_UT
const _FK_WC = Set{Int}([603, 605, 606, 610, 613, 615, 618, 708, 709, 710, 711, 8124, 8130])   # wc/forkod.f JFOR(1:11) ∪ CASE labels
_forkod_known(::StandState, ::WestCascades, k::Int) = k in _FK_WC
_forkod_known(::StandState, ::Olympic, k::Int) = k in _FK_PN                 # OP links pn/forkod.f
_forkod_known(::StandState, ::OregonCoast, k::Int) = oc_forkod_known(k)       # OC links ca/forkod.f (same set as _FK_CA)
_forkod_known(::StandState, ::BritishColumbia, ::Int) = true                  # canada/bc/forkod.f: no ERRGRO(3)
# sn/forkod.f: a 5-digit code whose forest IFORDI = KODFOR/100 is 905/908/836/824/860/835/701 collapses to IFORDI; the
# CASE labels are those (701, 905, 908) and the reservation/OTSA pseudo-codes (_SN_FORKOD_REMAP keys); CASE DEFAULT
# accepts IFORDI ∈ JFOR — for an uncollapsed code that is a region-8 forest 801..813 (any district: it is normalized).
function _forkod_known(::StandState, ::Southern, k::Int)
    ifordi = div(k, 100)
    kk = ifordi in (905, 908, 836, 824, 860, 835, 701) ? ifordi : k
    return kk in (701, 905, 908) || haskey(_SN_FORKOD_REMAP, kk) || 801 <= ifordi <= 813
end
# ws/forkod.f: CASE (40000:) decodes KFOR1 = INT(REAL(KODFOR)/100.) and accepts only a JFOR forest; below 40000 the
# CASE labels (reservation pseudo-codes) and the JFOR search.
const _FK_WS_RES = Set{Int}([7712, 7713, 7715, 7801, 7808, 7814, 7817, 7825, 7827, 7828, 7832, 7835, 7847, 7849, 7850, 7851, 7852, 7853, 7854, 7855, 7856, 7857, 7858, 7859, 7860, 7861, 7862, 7863, 7865, 7866, 7867])
function _forkod_known(::StandState, ::WestSierra, k::Int)
    k >= 40000 && return trunc(Int, Float32(k) / 100f0) in WS_JFOR
    return k in _FK_WS_RES || k in WS_JFOR
end
# kt/forkod.f: the three reservation remaps, the trailing-zero pad, then (only for KODFOR > 0) IFORDI = KODFOR/100000
# must be a JFOR forest — a code ≤ 0 (blank) never reaches the check.
function _forkod_known(::StandState, ::Kootenai, k::Int)
    k = k == 8109 ? 11300000 : k == 8133 ? 11000000 : k == 8137 ? 11800000 : k
    k = _kt_forkod_pad(k)
    return k <= 0 || div(k, 100000) in KT_JFOR
end
# ak/forkod.f: `LOGICAL FORFOUND/.FALSE./` is DATA-initialized (implicitly SAVEd) and never reset, and only the JFOR
# search sets it ⇒ once any stand of the run has matched JFOR, no later code raises FVS03 (MEASURED FVSak_up: of 45
# ascending probe codes only the 7 below the first JFOR hit, 703, warn). `ak_forfound` is carried across stands.
function _forkod_known(s::StandState, ::SoutheastAlaska, k::Int)
    (k == 1002 || k == 1003 || k == 701) && return true
    k in AK_JFOR && (s.control.ak_forfound = true; return true)
    return s.control.ak_forfound
end

"""
    forkod_errgro!(s, kodfor)

One FVS FORKOD call on `kodfor`: marks that a FORKOD ran and raises FVS03 when the variant's forkod.f takes its
ERRGRO(3) branch. (The variant's IFOR/IGL decode itself stays in its `xx_forkod!`.)
"""
function forkod_errgro!(s::StandState, kodfor::Integer)
    s.control.forkod_ran = true
    known = _forkod_known(s, s.variant, Int(kodfor))
    rpt_on(s) ? rpt_forkod!(s, Int(kodfor), known) : known || errgro!(s, 3)
    return s
end
