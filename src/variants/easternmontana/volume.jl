# =============================================================================
# volume.jl (easternmontana) — EM volume. Conifers = Region-1 Flewelling FW2 (I00FW2W<fia>, same kernel as
# KT via cr_fw2_vol). Non-conifers = DVEW woodland (em VEQNNC): region-1 codes (102/101DVEW) route through
# NVEL dvest.f → R1KEMP (VOLEQ 2:3='02') / R1ALLEN ('01'); region-2 (200DVEW) → R2OLDV/cr_dve_vol.
# This chunk ports the R1KEMP cubic (r1kemp.f) for the non-conifer FIA codes present in the EM set.
# =============================================================================

# R1KEMP cubic coefficients CBVOLE(ISPEC, 1:8) (volume/NVEL/r1kemp.f DATA CBVOLE), for the EM DVEW species.
# ISPEC map (r1kemp.f:178-204): 746→1 (aspen), 740→2 (cottonwood).
const _EM_R1KEMP_CB = Dict{String,NTuple{8,Float32}}(
    "746" => (0.3482f0, -0.0384f0, 0.001427f0, -0.842503f0, 0.224f0, -0.343f0, 0.217f0, 1.071f0),
    "740" => (0.1064f0, -0.00778f0, 0.000176f0, -0.265342f0, 0.204f0, -0.749f0, 0.194f0, 4.285f0),
    # 106 = pinyon (ISPEC=15): coeffs 1-4 are 0 ⇒ the special linear-from-5 cubic path (r1kemp.f:345).
    "106" => (0f0, 0f0, 0f0, 0f0, 0.211f0, -0.597f0, 0.211f0, -0.597f0),
)
# ISPEC 14/15 species (pinyon 106) skip the DBH≤9.5 polynomial branch — linear c5·D2H100+c6 for all DBH≥5.
const _EM_R1KEMP_LINEAR = Set{String}(["106"])
# R1KEMP board-foot BFVOL(ISPEC,1,1:4) (r1kemp.f:39-40), JTAB=1 table (the '02' species).
const _EM_R1KEMP_BF = Dict{String,NTuple{4,Float32}}(
    "746" => (1.197f0, -18.544f0, 1.216f0, -21.309f0),
    "740" => (1.046f0, -15.966f0, 1.140f0, -46.735f0),
    "106" => (0f0, 0f0, 0f0, 0f0),   # pinyon: BFVOL(15,1,:)=0 ⇒ BFGRS=0 ⇒ BFNET floored to 10/tree
)

# dvest.f:142 `VOL(2) = ANINT(VOL(2))` — every DVE (direct volume estimator) board-foot volume is rounded to the
# nearest whole board foot (half away from zero) after the region routine returns (live FVSem_g16 CW/AS BdFt 62, 56, …).
@inline _dvest_anint(x::Float32)::Float32 = round(x, RoundNearestTiesAway)

# R1KEMP gross board-foot (r1kemp.f:300, JTAB=1): BFGRS = BFVOL·D2H100 + intercept (DBH split at 21).
@inline function _em_r1kemp_board(fia::AbstractString, d::Float32, h::Float32)::Float32
    bf = get(_EM_R1KEMP_BF, fia, nothing); bf === nothing && return 0f0
    d2h100 = d * d * h / 100f0
    bfgrs = d < 21f0 ? bf[1] * d2h100 + bf[2] : bf[3] * d2h100 + bf[4]
    bfgrs < 10f0 && (bfgrs = 10f0)   # BFNET min 10 (r1kemp.f:396)
    return bfgrs
end

# R2OLDV Aspen RM-232 (r2oldv.f:57-90, 200DVEW746 = EM OH): total + merch(top4) cubic + Scribner board.
# D2H = DBH²·HTTOT (full, not /100). Returns (total_cf, merch_cf, board_scribner).
@inline function _em_r2oldv_aspen(d::Float32, h::Float32)
    d2h = d * d * h
    tcuft = d2h <= 12470f0 ? 0.002219f0 * d2h : 0.001896f0 * d2h + 4.0267f0
    gcuft = d2h <= 11800f0 ? 0.002195f0 * d2h - 0.9076f0 : 0.001837f0 * d2h + 3.3075f0
    grsbdt = 0f0
    if d > 7f0
        grsbdt = d2h <= 2500f0 ? 8f0 : (d2h <= 8850f0 ? 0.011389f0 * d2h - 20.5112f0 : 0.010344f0 * d2h - 11.2615f0)
    end
    return max(tcuft, 0f0), max(gcuft, 0f0), max(grsbdt, 0f0)
end

# R1ALLEN cubic (r1allen.f:64-79) for the EM DVEW '01' species: paper birch 375 (ISPC=12, N-central eq)
# and cottonwood 740 (ISPC=13, Edminster RM-351). Both set TCVOL=CUVOL (merch=total per-tree; the .sum
# gates merch at DBHMIN=7). Board RETURNs 0 for 375/740 (r1allen.f:369-374). D2H = DBH²·HTTOT (full).
@inline function _em_r1allen_cubic(fia::AbstractString, d::Float32, h::Float32)::Float32
    d2h = d * d * h
    if fia == "375"                       # paper birch (ISPC=12)
        d < 5f0    && return 0f0
        d < 11f0   && return 0.988264f0 + 0.002732f0 * d2h
        return 2.512836f0 + 0.002446f0 * d2h
    elseif fia == "740"                   # cottonwood (ISPC=13)
        return 0.00142526f0 * fpow(d2h, 1.0636f0)
    end
    return 0f0
end

# R1KEMP gross cubic (r1kemp.f:345-384, ISPEC≠14,15; KLASS=1 default). D2H100=DBH²·HT/100.
# `live`: r1kemp.f:252-262 KLASS — the base VOLS call passes LIVEDEAD='D' for IMC≥6 (em/vols.f:136-140) ⇒ KLASS=1
# (cubic minimum 1.6) instead of PROD='02' KLASS=3 (2.4); FMSVOL/FMSVL2 pass LVD=' ' (fmsvol.f:73,96) ⇒ live.
@inline function _em_r1kemp_cubic(fia::AbstractString, d::Float32, h::Float32, live::Bool = true)::Float32
    cb = get(_EM_R1KEMP_CB, fia, nothing); cb === nothing && return 0f0
    d2h100 = d * d * h / 100f0
    cbgrs = if d < 5f0
        0f0                         # coeffs 9-11 are 0 for these species ⇒ CBGRS=0 for DBH<5 (→ min 2.4)
    elseif fia in _EM_R1KEMP_LINEAR
        cb[5] * d2h100 + cb[6]      # ISPEC 14/15 (pinyon): linear from DBH≥5, no polynomial branch
    elseif d <= 9.5f0
        # r1kemp.f:363 D2H100*(C1*DBHOB + C2*DBHOB**2 + C3*DBHOB**3 + C4): integer powers first (x*x; __powisf2)
        d2h100 * (cb[1] * d + cb[2] * (d * d) + cb[3] * fpowi(d, 3) + cb[4])
    elseif d <= 20.5f0
        cb[5] * d2h100 + cb[6]
    else
        cb[7] * d2h100 + cb[8]
    end
    # FVS cubic call passes PROD='02' (fvsvol.f:184) ⇒ KLASS=3 ⇒ gross cubic minimum 2.4 (r1kemp.f:380-381); a dead
    # record is KLASS=1 ⇒ minimum 1.6 (r1kemp.f:378-379; the dead-LP KLASS=2 branch is ISPEC 8 = 108, an FW2 species
    # in EM). MEASURED FVSem_g16 684750664126144 cycle-0 dead AS D6.1 H35: VMAX 2.2993605 (raw Kemp), not 2.4.
    floor = live ? 2.4f0 : 1.6f0
    cbgrs < floor && (cbgrs = floor)
    return cbgrs
end

function compute_volumes_em!(s::StandState)
    s.control.merch_init || init_merch_standards!(s)
    t = s.trees; veq = s.species.vol_eq; c = s.control
    merch = west_merch(c)
    # Merch standards = the per-species VOLUME/BFVOLUME-changed copies (em/grinit.f defaults TOPD/BFTOPD 4.5, STMP/BFSTMP
    # 1, DBHMIN/BFMIND 7 — LP 6): fvsvol.f NATCRS CF call on TOPD/STMP, BF call on BFTOPD/BFSTMP, MCF gated D ≥ DBHMIN,
    # BBFV D ≥ BFMIND; ie/vols.f:351-363 board gate; ie/cftopk.f / base/bftopk.f on the same standards. (Was hard-wired
    # 4.5/1/7: MEASURED FVSem_up 684750664126144 VOLUME 10/7/1.5, BFVOLUME 12/8/1.5.) The DVE equations here (R1KEMP,
    # R1ALLEN 375/740, R2OLDV 746) read no top or stump (dvest.f; r2oldv.f's PROD '01'·MTOPP≥6 split moves only VOL(4)/(7)).
    # vols.f:86-90 zeroes HT2TD for every record; FVSVOL/NATCRS then fills the FW2 merch-top heights.
    fill!(t.merch_top_cf, 0f0); fill!(t.merch_top_bf, 0f0)
    fill!(t.stale_ht2cf, 0f0); fill!(t.stale_ht2bf, 0f0)   # ie/vols.f:86-90 zeroes HT2TD in every MAXTRE slot
    htb = zeros(Float32, 2)
    ecl = econ_log_capture(s)                        # ie/vols.f ECVOL per-log arrays (ECON units 4/5), else nothing
    @inbounds for i in 1:(t.n + t.ndead)
        d = t.dbh[i]; h = t.height[i]; sp = Int(t.species[i])
        # ie/vols.f:144-145 — TKILL = H≥4.5 and ITRUNC>0 ⇒ H = NORMHT/100: a top-killed tree's full volume (and the
        # CFTOPK/BFTOPK trim that follows) is on its NORMAL height. EM used the current height (measured: DF trc49
        # NORMHT 55.86 — live TCuFt 12.3, jl 12.1).
        (h >= 4.5f0 && t.trunc[i] > 0 && t.norm_ht[i] > 0) && (h = Float32(t.norm_ht[i]) / 100f0)
        if d < 1f0
            t.cuft_vol[i] = 0f0; t.merch_cuft_vol[i] = 0f0
            t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = 0f0; continue
        end
        dbhmin = c.sp_dbh_min[sp]; bfmind = c.sp_bf_dbhmin[sp]
        eq = veq[sp]
        lbf, lft = econ_log_bufs(ecl)                # fvsvol.f:224-230 zeroes LOGDIA/LOGVOL each call (DVE ⇒ no logs)
        # em/sitset.f VOLEQDEF: on Custer (IFOR 2, forest 108 — also the not-found default) PP gets the Region-2
        # Black Hills 203FW2W122 instead of I00FW2W122; every other species/forest pair is forest-independent
        # (live tables for 102/108/109/111/112/115 compared). FVS still passes REGN=KODFOR/100=1 to VOLINIT.
        (sp == 10 && Int(s.plot.forest_idx) == 2) && (eq = "203FW2W122")
        # vols.f:132,150-151: BARK=BRATIO(ISPC,DBH_start,H) before `D=D+DG(I)/BARK` ⇒ projected cycles use the stashed
        # start-of-cycle bark (t.vol_bark) for the merch tops / DBTBH / CFTOPK; grown-DBH bark at cycle 0 / dead records.
        bark = (i <= t.n && t.vol_bark[i] > 0f0) ? t.vol_bark[i] : em_bratio(sp, d)
        if startswith(eq, "I") || eq[4:6] == "FW2"   # conifers — Flewelling FW2 (same as KT)
            tcf, mcf, bf, htcf, htbf = west_fw2_natcrs(eq, d, h, c, sp, htb; bark = bark, iregn = 1,
                                                       lbf = lbf, lft = lft)   # SF_HS merch top + HT1PRD → HT2TD
            d >= dbhmin && (t.merch_top_cf[i] = htcf)
            d >= bfmind && (t.merch_top_bf[i] = htbf)
            tcf = max(tcf, 0f0)
            mcf = d >= dbhmin ? max(mcf, 0f0) : 0f0
            bf  = d >= bfmind ? max(bf, 0f0) : 0f0
        elseif length(eq) >= 6 && eq[4:6] == "DVE"   # non-conifers — DVEW woodland
            fia = strip(eq)[8:10]
            # dvest.f region-1: VOLEQ(2:3)='02'→R1KEMP; '01'→R1ALLEN; region-2 (VOLEQ(1:1)='2')→R2OLDV.
            if eq[1] == '2' && fia == "746"          # OH aspen (200DVEW746) — R2OLDV RM-232
                tcf, mcf, bdf = _em_r2oldv_aspen(d, h)
                # vvolume/fvsvol.f:505 `IF(D .GE. DBHMIN(ISPC)) MCF=TVOL(4)+TVOL(7)` gates every NATCRS equation, R2OLDV
                # included (em/grinit.f:102 DBHMIN=7). MEASURED FVSem_up FIA 1806683137290487 / 1807152569290487: OH
                # D4.7-6.7 MCuFt 0 live vs 0.4-2.8 jl ⇒ .sum MCuFt +39/+97 from 2024.
                mcf = d >= dbhmin ? mcf : 0f0       # GCUFT(top4) has its own floor
                bf = d >= bfmind ? _dvest_anint(bdf) : 0f0
            else
                r1kemp  = eq[1] == '1' && eq[2:3] == "02"
                r1allen = eq[1] == '1' && eq[2:3] == "01"
                tcf = r1kemp  ? _em_r1kemp_cubic(fia, d, h, i <= t.n)  :
                      r1allen ? _em_r1allen_cubic(fia, d, h) : 0f0
                tcf = max(tcf, 0f0)
                # R1KEMP/R1ALLEN VOL(4)=VOL(1) per-tree, gated by DBHMIN (fvsvol.f:505).
                mcf = ((r1kemp || r1allen) && d >= dbhmin) ? tcf : 0f0
                # R1KEMP board (VOL(3)=BFNET); R1ALLEN returns 0 board for 375/740 (r1allen.f:369).
                bf = (r1kemp && d >= bfmind) ? _dvest_anint(_em_r1kemp_board(fia, d, h)) : 0f0
            end
        else
            tcf = 0f0; mcf = 0f0; bf = 0f0
        end
        # em/vols.f:194-196,390-391: NATCRS ends with CTKFLG=BTKFLG=.TRUE. (fvsvol.f:531-532) for every equation,
        # DVE included ⇒ a top-killed (TKILL) woodland tree takes the CFTOPK/BFTOPK trim on its NORMHT volumes too
        # (MEASURED EM 684750664126144 cycle-0 dead AS D6.1 TruncHt 26: live TCuFt 2.2533, untrimmed jl 2.4).
        bfok = west_bf_ok(c, sp, d)                      # ie/vols.f:351-363 (else BFV = 0, no BFTOPK)
        if t.trunc[i] > 0 && tcf > 0f0 && h >= 4.5f0
            vmax = tcf
            lv_note!(s.scratch, i, vmax, bark, h)
            tcf, mcf = cr_cftopk(tcf, mcf, d, h, vmax, bark, Int(t.trunc[i]), merch.stmp[sp], merch.topd[sp])
            bfok && (bf = cr_bftopk(bf, d, h, vmax, bark, Int(t.trunc[i]), merch.bfstmp[sp], merch.bftopd[sp]))
        end
        t.cuft_vol[i] = tcf; t.merch_cuft_vol[i] = mcf
        t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = bfok ? max(bf, 0f0) : 0f0
        econ_log_store!(ecl, i, t.bdft_vol[i], t.merch_cuft_vol[i], lbf, lft)   # ie/vols.f:348/433 ECVOL
    end
    return s
end

"""
    em_nocut_cuft(s, sp, d, h) -> (tcf, mcf)

EM NATCRS total and merchantable cubic on the given DBH/height with NO top-kill (FMSVOL/FMSVL2 call NATCRS
with XHT=−1 ⇒ LTKIL=F ⇒ no CFTOPK) — the same VOL(1)/VOL(4)+VOL(7) equations as `compute_volumes_em!`:
FW2 conifers ⇒ `cr_fw2_vol(iregn=1)` (PP on Custer ⇒ 203FW2W122; MCF gated at DBHMIN 6 LP / 7 else), DVE
hardwoods ⇒ R2OLDV aspen / R1KEMP / R1ALLEN (MCF = TCF at DBH ≥ 7).
"""
function em_nocut_cuft(s::StandState, sp::Int, d::Float32, h::Float32)::NTuple{2,Float32}
    (d < 1f0 || h <= 0f0 || sp < 1 || sp > length(s.species.vol_eq)) && return (0f0, 0f0)
    eq = s.species.vol_eq[sp]
    (sp == 10 && Int(s.plot.forest_idx) == 2) && (eq = "203FW2W122")
    if startswith(eq, "I") || eq[4:6] == "FW2"
        # the same NATCRS as VOLS: the merch top from the SF_HS Newton (MEASURED FVSem_g16 3087467010690 2008 FMCRBOUT, PP
        # D9.2199 H39.4966 MCF 5.5 live; the bisection merch top gave 5.8 ⇒ Aboveground_Merch_Live 11.94876 vs 11.94416).
        # NATCRS's CF call on the species' (VOLUME-changed) TOPD/STMP, MCF gated on DBHMIN (was hard-wired 4.5/1/7|6)
        c = s.control; c.merch_init || init_merch_standards!(s); tpd = c.sp_top_diam[sp]
        v = cr_fw2_vol(eq, d, h; bark = em_bratio(sp, d), topd = tpd, bftopd = tpd, stump = c.sp_stump_ht[sp], iregn = 1,
                       sf_hs = true)
        dbhmin = c.sp_dbh_min[sp]
        return (max(v[1], 0f0), d >= dbhmin ? max(v[4] + v[7], 0f0) : 0f0)
    elseif length(eq) >= 6 && eq[4:6] == "DVE"
        fia = strip(eq)[8:10]
        if eq[1] == '2' && fia == "746"
            tcf, mcf, _ = _em_r2oldv_aspen(d, h)
            return (max(tcf, 0f0), d >= s.control.sp_dbh_min[sp] ? max(mcf, 0f0) : 0f0)   # fvsvol.f:505 DBHMIN gate (NATCRS)
        end
        r1kemp = eq[1] == '1' && eq[2:3] == "02"; r1allen = eq[1] == '1' && eq[2:3] == "01"
        tcf = r1kemp ? _em_r1kemp_cubic(fia, d, h) : r1allen ? _em_r1allen_cubic(fia, d, h) : 0f0
        tcf = max(tcf, 0f0)
        return (tcf, ((r1kemp || r1allen) && d >= s.control.sp_dbh_min[sp]) ? tcf : 0f0)
    end
    return (0f0, 0f0)
end

"""
    em_snag_bole_cuft(s, sp, d, h) -> Float32

EM snag bole volume FMSVOL (em/fmsvol.f, non-eastern branch): `VOL2HT = MAX(0.005454154·H, TCF)`, TCF = the EM
total cubic (NATCRS) on the snag's DBH/height with no top-kill (XHT=−1 ⇒ LTKIL=F ⇒ no CFTOPK) — the same VOL(1)
equations as `compute_volumes_em!`: FW2 conifers ⇒ `cr_fw2_vol(iregn=1)[1]` (PP on Custer ⇒ 203FW2W122), DVE
hardwoods ⇒ R2OLDV aspen / R1KEMP / R1ALLEN cubic. Used for input snags (FMSADD), mortality and fire snags.
Without it EM fell through the R8-Clark path (0 for NVEL codes) ⇒ input snags booked the Jenkins whole-tree
(2012 Standing_Snag_ge3 19.96 vs live 12.38) and mortality snags the cone floor.
"""
function em_snag_bole_cuft(s::StandState, sp::Int, d::Float32, h::Float32)::Float32
    h <= 0f0 && return 0f0                       # D<1 ⇒ NATCRS TCF=0 ⇒ VOL2HT = the cone X (not 0)
    return max(0.005454154f0 * h, em_nocut_cuft(s, sp, d, h)[1])
end

"""
    em_snag_vol_at(s, sp, d, htd, htcur) -> Float32

EM FMSVOL(II, XHT=HTIH) (em/fmsvol.f): the snag's death-form tree (DBHS, HTDEAD) through NATCRS, then CFTOPK at
IHT = INT(XHT·100) — the fat lower bole below the broken top, NOT a short (d, htcur) tree — and
VOL2HT = MAX(0.005454154·HTDEAD, TCF). Every equation takes the CFTOPK trim (fmsvol.f:139-140 `CTKFLG .AND. LTKIL`;
NATCRS returns CTKFLG=.TRUE. for DVE too, fvsvol.f:531), not only the FW2 conifers.
"""
function em_snag_vol_at(s::StandState, sp::Int, d::Float32, htd::Float32, htcur::Float32)::Float32
    htd <= 0f0 && return 0f0                     # D<1 ⇒ NATCRS TCF=0 ⇒ VOL2HT = the cone X (not 0)
    x = 0.005454154f0 * htd
    tcf, mcf = em_nocut_cuft(s, sp, d, htd)
    if htcur < htd && tcf > 0f0
        tcf, _ = cr_cftopk(tcf, mcf, d, htd, tcf, em_bratio(sp, d), unsafe_trunc(Int, htcur * 100f0), 1f0, 4.5f0)
    end
    return max(x, tcf)
end

# em/fmvinit.f:180-420 HTX(I,1:4) per species (snag height-loss multiplier; equals FALLX for every EM species).
const EM_FM_HTX = Float32[0.9, 0.9, 0.9, 1.0, 1.0, 1.0, 1.1, 1.1, 1.1, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0]
