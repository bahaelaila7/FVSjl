# =============================================================================
# volume.jl (centralidaho) — CI volume (ci VEQNNC). Chunk 8. Region-4 forests: same three families as UT:
#   400MATW → R4 Matney taper (r4vol); I15FW2W → Flewelling FW2 (cr_fw2_vol); 400DVEW → r4d2h woodland.
#   Region-1 Nez Perce (117): I00FW2W FW2, 616BEHW Behre (r6_behre_vol), 102DVEW R1KEMP / 200DVEW R2OLDV (nvel_dve).
# VEQNNC dumped from live FVSci cit01.out. Merch (ci/grinit.f): TOPD=6, DBHMIN=8 (sp7 LP=7) — = UT.
# CI bark = ci_bratio (POWER model), so this mirrors compute_volumes_ut! but swaps the bark call.
# =============================================================================

# CI volume equations are FOREST-dependent (NVEL voleqdef.f R4_EQN, dispatched by FORNUM=forest%100). The base
# table below is the INGY-region assignment (region-4 forests FORNUM 2/12/13 = 402/412/413, incl. cit01=412):
# for the 4 mixed-conifer species GF/ES/PP/DF it uses the Flewelling I15FW2W* profile. The OTHER region-4 CI
# forests — FORNUM 6/14 = 406/414 (Salmon-Challis / Sawtooth) — use the region-4 Matney 400MATW* equation for
# those same 4 species; every other species is identical across the region-4 forests. jl previously hardcoded
# ONLY the INGY table (from cit01), so DF/GF/ES/PP volume on 406/414 stands was wrong (FW2 merch ~11% / board
# ~19% low vs Matney) — confirmed bit-exact: DBH34.1 DF live 400MATW202 gives merch 129.4/bdft 740 = live.
const CI_VOL_EQ = String[
    "400MATW117", "400MATW073", "I15FW2W202", "I15FW2W017", "400MATW015",   # WP WL DF GF WH
    "400MATW081", "400MATW108", "I15FW2W093", "400MATW019", "I15FW2W122",   # RC LP ES AF PP
    "400MATW108", "400DVEW998", "400MATW746", "400DVEW064", "400DVEW475",   # WB PY AS WJ MC
    "400MATW108", "400DVEW998", "400MATW108", "400MATW108"]                 # LM CW OS OH
# Matney override for FORNUM 6/14 (forest_idx 3=406, 6=414): GF(4) ES(8) PP(10) DF(3) → region-4 Matney.
const CI_VOL_EQ_MATNEY = let v = copy(CI_VOL_EQ)
    v[3] = "400MATW202"; v[4] = "400MATW015"; v[8] = "400MATW093"; v[10] = "400MATW122"; v
end
# Nez Perce (forest_idx 1 = KODFOR 117) is the one REGION-1 CI forest: ci/sitset.f:185-210 calls VOLEQDEF with
# IREGN = KODFOR/100 = 1 ⇒ voleqdef.f R1_EQN (FIA → EQNUM binary search, voleqdef.f:164-299, incl. the CI special case
# FIA 101 WB → EQNUM(1) I00FW2W012, :259-264, and the not-found fallback FIA<300 → EQNUM(26) I00FW2W260 / ≥300 →
# EQNUM(36) 200DVEW746, :285-292). Table = the live FVSci "NATIONAL VOLUME ESTIMATOR LIBRARY EQUATION NUMBERS" for
# KODFOR 117 (CUBIC = BOARD for every species): INGY Flewelling I00FW2W (geosub 00), R6 Behre for PY, R1 Kemp
# 102DVEW (AS/WJ/CW), R4 woodland MC 400DVEW475 and the R2 aspen 200DVEW746 for OH.
const CI_VOL_EQ_R1 = String[
    "I00FW2W119", "I00FW2W073", "I00FW2W202", "I00FW2W017", "I00FW2W260",   # WP WL DF GF WH
    "I00FW2W242", "I00FW2W108", "I00FW2W093", "I00FW2W019", "I00FW2W122",   # RC LP ES AF PP
    "I00FW2W012", "616BEHW231", "102DVEW746", "102DVEW060", "400DVEW475",   # WB PY AS WJ MC
    "I00FW2W073", "102DVEW740", "I00FW2W260", "200DVEW746"]                 # LM CW OS OH
# forest_idx (ci_forkod! order [117,402,406,412,413,414]) → equation table. 1=117 region 1; 3=406, 6=414 are the
# region-4 Matney forests; 2/4/5 (402/412/413) the region-4 INGY table.
@inline ci_vol_eq_table(forest_idx::Integer) =
    forest_idx == 1 ? CI_VOL_EQ_R1 : (forest_idx == 3 || forest_idx == 6) ? CI_VOL_EQ_MATNEY : CI_VOL_EQ
# fvsvol.f:89-95 IREGN = KODFOR/100, with KODFOR the ci/forkod.f-corrected code JFOR(IFOR) (reservations 7721/8107 →
# 406, an unknown code → the grinit IFOR=4 default 412) ⇒ 1 on Nez Perce, 4 elsewhere. NVEL MRULES (mrules.f:46-70
# REGN 1 FW2 vs :262-278 REGN 4) differ only in MINLENT (topwood, unused: SPFLG=0 west) ⇒ same FW2 merch/board rules.
@inline ci_iregn(forest_idx::Integer) = (1 <= forest_idx <= length(CI_JFOR) ? CI_JFOR[forest_idx] : 412) ÷ 100

"""
    ci_natcrs(eq, sp, d, h, bark, iregn, live, c, htb) -> (tcf, mcf, bf)

CI NATCRS (vvolume/fvsvol.f) for one record WITHOUT the top-kill trim, on the species' merch standards in `c`
(`Control.sp_*`: ci/grinit.f:91-97,135-136 TOPD/BFTOPD 6, STMP/BFSTMP 1, DBHMIN/BFMIND 8 — LP 7 —, as VOLUME/BFVOLUME
changed them): VOLINIT cubic call (PROD='02', TOPDIAM=MTOPS=TOPD, STUMP=STMP, fvsvol.f:164-167) + board call (PROD='01',
MTOPP=BFTOPD, STUMP=BFSTMP, fvsvol.f:372-374), MCF = TVOL(4)+TVOL(7) only at D ≥ DBHMIN (fvsvol.f:505), BBFV = TVOL(2)
only at D ≥ BFMIND (fvsvol.f:510-516). Families (volinit.f dispatch): MAT → R4 Matney r4vol (MTOPP only); FW2 →
Flewelling PROFILE (west_fw2_natcrs, IREGN from fvsvol.f); 616BEH → R6VOL Behre at FC = FRMCLS (default 80, ci/grinit.f; base/formcl.f,
ci/grinit.f:92; MTOPP only); DVE → dvest.f: VOLEQ(1:1)='4' R4 woodland r4d2h, '1' R1KEMP/R1ALLEN, '2' R2OLDV (nvel_dve;
`live` = LIVEDEAD 'L' picks the R1KEMP KLASS, ie/vols.f:142-146) — none reads a top or stump. `htb` (optional)
receives HT1PRD (cubic, board) for HT2TD (fvsvol.f:337-339, 484-487), gated by DBHMIN / BFMIND; `bfmax` the board call's
TVOL(1) when it differs from the cubic call's (R1KEMP's '01' minimum), else 0.
"""
function ci_natcrs(eq::AbstractString, sp::Int, d::Float32, h::Float32, bark::Float32, iregn::Int, live::Bool, c,
                   htb::Union{Nothing,Vector{Float32}} = nothing; lbf = nothing, lft = nothing,
                   bfmax::Union{Nothing,Base.RefValue{Float32}} = nothing)
    htb === nothing || (htb[1] = 0f0; htb[2] = 0f0)
    se = strip(eq); mdl = length(se) >= 7 ? se[4:6] : "   "
    dbhmin = c.sp_dbh_min[sp]; bfmind = c.sp_bf_dbhmin[sp]
    topd = c.sp_top_diam[sp]; bftopd = c.sp_bf_topd[sp]
    if mdl == "MAT"
        tcf, mcf = r4vol_volumes(eq, d, h, topd, 0f0; logs = lft)
        mcf = d >= dbhmin ? max(mcf, 0f0) : 0f0
        bf = d >= bfmind ? r4vol_board(eq, d, h, bftopd, 0f0; logs = lbf) : 0f0
        return (max(tcf, 0f0), mcf, bf)
    elseif mdl == "FW2"
        hb = htb === nothing ? zeros(Float32, 2) : htb
        tcf, mcf, bf, htcf, htbf = west_fw2_natcrs(eq, d, h, c, sp, hb; bark = bark, iregn = iregn, lbf = lbf, lft = lft)
        if htb !== nothing
            htb[1] = d >= dbhmin ? htcf : 0f0; htb[2] = d >= bfmind ? htbf : 0f0
        end
        return (max(tcf, 0f0), d >= dbhmin ? max(mcf, 0f0) : 0f0, d >= bfmind ? max(bf, 0f0) : 0f0)
    elseif mdl == "BEH"                                   # region-1 PY 616BEHW231 (voleqdef.f:196 EQNUM(22))
        v1, vol2, vol4, ht1 = r6_behre_vol(d, h, bark, frmcls_ifix(c.sp_form_class[sp]), 0f0, lbf, lft; mtopp = topd)
        htbf = ht1
        bftopd == topd || ((_, vol2, _, htbf) = r6_behre_vol(d, h, bark, frmcls_ifix(c.sp_form_class[sp]), 0f0, nothing, nothing; mtopp = bftopd))
        if htb !== nothing
            htb[1] = d >= dbhmin ? ht1 : 0f0; htb[2] = d >= bfmind ? htbf : 0f0
        end
        return (max(v1, 0f0), d >= dbhmin ? max(vol4, 0f0) : 0f0, d >= bfmind ? max(vol2, 0f0) : 0f0)
    elseif se[1] == '4'                                   # dvest.f:86 R4 woodland (r4d2h)
        tcf = max(r4d2h_vol1(eq, d, h; mstem = frmcls_ifix(c.sp_form_class[sp]) == 1 ? 1 : 0), 0f0)
        return (tcf, d >= dbhmin ? tcf : 0f0, 0f0)
    else                                                  # dvest.f:28-69 region-1 Kemp/Allen, region-2 R2OLDV
        v = nvel_dve(eq, d, h; live = live, fclass = frmcls_ifix(c.sp_form_class[sp]))
        vb = d >= bfmind ? nvel_dve(eq, d, h; board = true, live = live, fclass = frmcls_ifix(c.sp_form_class[sp])) : _NVEL_ZERO
        bfmax === nothing || (bfmax[] = vb.v1)
        return (max(v.v1, 0f0), d >= dbhmin ? max(v.v4 + v.v7, 0f0) : 0f0, max(vb.v2, 0f0))
    end
end

function compute_volumes_ci!(s::StandState)
    s.control.merch_init || init_merch_standards!(s)
    t = s.trees; veq = s.species.vol_eq; sd = s.coef.species; c = s.control
    cimerch = west_merch(c)
    # vols.f:86-90 zeroes HT2TD for every record; NATCRS refills it from the FW2 PROFILE/MERLEN HT1PRD (fvsvol.f:
    # 337-339 cubic, 484-487 board). R4VOL (MATW) and DVE leave HT1PRD at its input 0.
    fill!(t.merch_top_cf, 0f0); fill!(t.merch_top_bf, 0f0)
    fill!(t.stale_ht2cf, 0f0); fill!(t.stale_ht2bf, 0f0)   # ie/vols.f:86-90 zeroes HT2TD in every MAXTRE slot
    htb = zeros(Float32, 2); bfmax = Ref(0f0)
    iregn = ci_iregn(Int(s.plot.forest_idx))
    ecl = econ_log_capture(s)                        # ie/vols.f ECVOL per-log arrays (ECON units 4/5), else nothing
    @inbounds for i in 1:(t.n + t.ndead)
        d = t.dbh[i]; h = t.height[i]; sp = Int(t.species[i])
        if d < 1f0
            t.cuft_vol[i] = 0f0; t.merch_cuft_vol[i] = 0f0
            t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = 0f0; continue
        end
        eq = veq[sp]
        # ci/vols.f:150-151: BARK=BRATIO(ISPC,DBH_start,H) before `D=D+DG(I)/BARK` ⇒ projected-cycle volumes use the
        # START-of-cycle bark (stashed vol_bark) for MTOPS=TOPD [×BARK until FVS abe179c7] / the FW2 DBTBH; grown-DBH bark at cycle 0 / dead.
        bark = (i <= t.n && t.vol_bark[i] > 0f0) ? t.vol_bark[i] : ci_bratio(sd, sp, d)
        # Top-killed trees: full cubic (VMAX) uses the NORMAL height (norm_ht), then r4_topkill trims (see TT).
        hv = (h >= 4.5f0 && t.trunc[i] > 0 && t.norm_ht[i] > 0) ? Float32(t.norm_ht[i]) / 100f0 : h
        lbf, lft = econ_log_bufs(ecl)                # fvsvol.f:224-230 zeroes LOGDIA/LOGVOL each call
        bfmax[] = 0f0
        tcf, mcf, bf = ci_natcrs(eq, sp, d, hv, bark, iregn, i <= t.n, c, htb; lbf = lbf, lft = lft, bfmax = bfmax)
        t.merch_top_cf[i] = htb[1]; t.merch_top_bf[i] = htb[2]
        # ci/vols.f (== ie/vols.f:187-200): NATCRS returns CTKFLG=BTKFLG=.TRUE. for every family (fvsvol.f:509-531),
        # so a top-killed record (volumed at NORMHT) takes the CFTOPK/BFTOPK trim — MAT, FW2, Behre and DVE alike.
        bfok = west_bf_ok(c, sp, d)                  # ie/vols.f:351-363 (else BFV = 0, no BFTOPK)
        tcf, mcf, bf = r4_topkill(t, i, sp, d, hv, bark, tcf, mcf, bfok ? bf : 0f0, cimerch; sc = s.scratch, bfmax = bfmax[])
        t.cuft_vol[i] = max(tcf, 0f0); t.merch_cuft_vol[i] = max(mcf, 0f0)
        t.saw_cuft_vol[i] = 0f0; t.bdft_vol[i] = bfok ? max(bf, 0f0) : 0f0
        econ_log_store!(ecl, i, t.bdft_vol[i], t.merch_cuft_vol[i], lbf, lft)   # ie/vols.f:348/433 ECVOL
    end
    return s
end
