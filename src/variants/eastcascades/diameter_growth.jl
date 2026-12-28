# =============================================================================
# diameter_growth.jl (eastcascades) — EC large-tree DDS (ec/dgf.f). Chunk 3.
#
# EC's dgf.f is NOT group-compressed: every coefficient array is length MAXSP=32, indexed directly by
# ISPC (identity MAPSPC). Relative to WC/PN it carries FIVE extra terms — DGDUM (SF/GF/WF dummy),
# DGHCCF (relht·pccf), DGCCFA (pccf²), OBSERV (calibration attenuation), SL0DUM (slope==0 SASP override)
# — and THREE DDS branches (no Redwood): EC-native {1:10,12,16,31}, WC-variant {11,13:15,17:21,23:30,32},
# RED ALDER (22, byte-identical to WC/PN RA). MEASURED bit-exact vs FVSec_g16 dgf per-tree LN(DDS).
# =============================================================================

# ── EC per-species scalar coefficients (ec/dgf.f DATA), length 32, index = ISPC.
const EC_DGLD   = Float32[1.32610,0.609098,0.855516,0.980383,0.58705,1.042583,0.554261,0.823082,0.816917,0.665401,0.722462,0.580156,0.879338,0.879338,0.904253,1.042583,0.879338,0.816880,0.889596,1.024186,1.024186,0.0,0.889596,0.889596,0.889596,0.889596,0.889596,1.66609,0.889596,0.889596,0.580156,0.889596]
const EC_DGCR   = Float32[1.29730,1.158355,2.009866,1.709846,1.29360,2.182084,1.423849,1.263610,1.119493,1.671186,2.160348,1.212069,1.970052,1.970052,4.123101,2.182084,1.970052,2.471226,1.732535,0.459387,0.459387,0.0,1.732535,1.732535,1.732535,1.732535,1.732535,0.0,1.732535,1.732535,1.212069,1.732535]
const EC_DGCRSQ = Float32[0.0,0.0,-0.44082,0.0,0.0,-0.843518,0.0,0.0,0.0,0.0,-0.834196,0.0,0.0,0.0,-2.689340,-0.843518,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0]
const EC_DGSITE = Float32[0.86756,0.351929,1.119725,0.323625,0.0,0.782092,0.458662,0.290959,0.231960,0.921987,0.380416,0.346907,0.252853,0.252853,0.684939,0.782092,0.252853,0.244694,0.227307,1.965888,1.965888,0.0,0.227307,0.227307,0.227307,0.227307,0.227307,0.14995,0.227307,0.227307,0.346907,0.227307]
const EC_DGDBAL = Float32[-0.00239,-0.004253,-0.003075,-0.000261,-0.02284,-0.001323,-0.004803,-0.005163,-0.000702,-0.008065,-0.004065,0.0,-0.004215,-0.004215,-0.006368,-0.001323,-0.004215,-0.005950,-0.001265,-0.010222,-0.010222,0.0,-0.001265,-0.001265,-0.001265,-0.001265,-0.001265,0.0,-0.001265,-0.001265,0.0,-0.001265]
const EC_DGDUM  = Float32[0.0,0.0,0.0,-0.799079,0.0,0.522079,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.522079,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0]
const EC_DGHCCF = Float32[0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.156459,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.156459,0.0]
const EC_DGPCCF = Float32[-0.00044,-0.000568,-0.000441,-0.000643,-0.00094,-0.001574,-0.000627,-0.000883,-0.001102,0.00112,0.0,-0.001221,0.0,0.0,-0.000471,-0.001574,0.0,0.0,0.0,-0.000757,-0.000757,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,-0.001221,0.0]
const EC_DGCCFA = Float32[0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,-0.003183,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0]
const EC_DGBA   = Float32[0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,-0.000173,-0.000173,0.0,0.0,-0.000173,-0.000147,-0.000981,0.0,0.0,0.0,-0.000981,-0.000981,-0.000981,-0.000981,-0.000981,-0.00204,-0.000981,-0.000981,0.0,-0.000981]
const EC_DGEL   = Float32[0.0,0.004379,-0.021091,-0.015087,-0.00175,0.023020,-0.001124,-0.014944,-0.009430,-0.005345,-0.040067,0.012082,0.0,0.0,-0.069045,0.023020,0.0,0.0,-0.075986,-0.012111,-0.012111,0.0,-0.075986,-0.075986,-0.075986,-0.075986,-0.075986,0.0,-0.075986,-0.075986,0.012082,-0.075986]
const EC_DGEL2  = Float32[0.0,0.0,0.000225,0.0,-0.000067,-0.000364,0.0,0.0,0.0,0.0,0.000395,0.0,0.0,0.0,0.000608,-0.000364,0.0,0.0,0.001193,0.0,0.0,0.0,0.001193,0.001193,0.001193,0.001193,0.001193,0.0,0.001193,0.001193,0.0,0.001193]
const EC_DGSASP = Float32[-0.17911,0.258712,0.029947,-0.128126,0.05534,-0.185520,-0.142328,0.216231,0.002810,-0.149848,0.0,0.037062,0.0,0.0,-0.207659,-0.185520,0.0,0.679903,-0.863980,0.0,0.0,0.0,-0.863980,-0.863980,-0.863980,-0.863980,-0.863980,0.0,-0.863980,-0.863980,0.037062,-0.863980]
const EC_DGCASP = Float32[0.38002,-0.156235,-0.092151,-0.059062,-0.06625,-0.239156,-0.064328,-0.055587,-0.049761,-0.181022,0.0,-0.097288,0.0,0.0,-0.374512,-0.239156,0.0,-0.023186,0.085958,0.0,0.0,0.0,0.085958,0.085958,0.085958,0.085958,0.085958,0.0,0.085958,0.085958,-0.097288,0.085958]
const EC_DGSLOP = Float32[-0.81780,-0.635704,-0.309511,0.240178,0.11931,1.466089,-0.097297,-0.000577,1.160345,-0.252705,0.421486,0.089774,0.0,0.0,0.400223,1.466089,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.089774,0.0]
const EC_DGSLSQ = Float32[0.84368,0.0,0.0,0.131356,0.0,-1.817050,0.094464,0.0,-1.740114,0.0,-0.693610,0.0,0.0,0.0,0.0,-1.817050,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0]
const EC_SL0DUM = Float32[0.0,-0.290174,0.0,-0.174404,0.0,-0.360203,0.0,0.0,-0.278601,0.0,0.0,-0.099908,0.0,0.0,0.0,-0.360203,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,-0.099908,0.0]
const EC_OBSERV = Float32[1185.,591.,6249.,1210.,100.,1950.,1478.,652.,723.,4021.,4836.,1370.,475.,475.,1467.,1950.,475.,0.0,220.,78.,78.,125.,220.,220.,220.,220.,220.,2144.,220.,220.,1370.,220.]

# DGFOR[ispc, isfor] (ec/dgf.f DATA DGFOR(6,32) → jl [ispc,isfor]; ISPFOR∈1..3).
const EC_DGFOR = Float32[
    -4.64535   0.0        0.0        0.0  0.0  0.0;
    -0.605649  0.0        0.0        0.0  0.0  0.0;
    -4.081038 -3.965956   0.0        0.0  0.0  0.0;
    -0.441408 -0.538987   0.0        0.0  0.0  0.0;
     1.49419   0.0        0.0        0.0  0.0  0.0;
    -3.811100 -3.673109   0.0        0.0  0.0  0.0;
    -1.084679 -1.172470   0.0        0.0  0.0  0.0;
    -0.098284  0.117987   0.0        0.0  0.0  0.0;
    -0.420205 -0.312955   0.0        0.0  0.0  0.0;
    -3.102028  0.0        0.0        0.0  0.0  0.0;
    -0.147675 -0.298310   0.0        0.0  0.0  0.0;
    -1.407548 -1.131934  -1.539078   0.0  0.0  0.0;
    -1.310067  0.0        0.0        0.0  0.0  0.0;
    -1.310067  0.0        0.0        0.0  0.0  0.0;
    -1.127977 -1.401865   0.0        0.0  0.0  0.0;
    -3.811100 -3.673109   0.0        0.0  0.0  0.0;
    -1.310067  0.0        0.0        0.0  0.0  0.0;
    -1.277664  0.0        0.0        0.0  0.0  0.0;
    -0.107648  0.0        0.0        0.0  0.0  0.0;
    -7.753469  0.0        0.0        0.0  0.0  0.0;
    -7.753469  0.0        0.0        0.0  0.0  0.0;
     0.0       0.0        0.0        0.0  0.0  0.0;
    -0.107648  0.0        0.0        0.0  0.0  0.0;
    -0.107648  0.0        0.0        0.0  0.0  0.0;
    -0.107648  0.0        0.0        0.0  0.0  0.0;
    -0.107648  0.0        0.0        0.0  0.0  0.0;
    -0.107648  0.0        0.0        0.0  0.0  0.0;
    -1.33299   0.0        0.0        0.0  0.0  0.0;
    -0.107648  0.0        0.0        0.0  0.0  0.0;
    -0.107648  0.0        0.0        0.0  0.0  0.0;
    -1.407548 -1.131934  -1.539078   0.0  0.0  0.0;
    -0.107648  0.0        0.0        0.0  0.0  0.0]

# MAPLOC[ispc, ifor] (ec/dgf.f DATA MAPLOC(7,32) → jl [ispc,ifor]; loc class 1..3, IFOR raw).
const EC_MAPLOC = Int[
    1 1 1 1 1 1 1;  1 1 1 1 1 1 1;  1 2 1 2 1 1 1;  1 2 1 1 1 1 1;
    1 1 1 1 1 1 1;  1 1 1 2 1 1 1;  1 1 2 1 1 1 1;  1 1 1 2 2 1 1;
    1 1 1 2 1 1 1;  1 1 1 1 1 1 1;  1 2 2 2 1 1 1;  1 2 3 3 1 1 1;
    1 1 1 1 1 1 1;  1 1 1 1 1 1 1;  1 2 2 2 1 1 1;  1 1 1 2 1 1 1;
    1 1 1 1 1 1 1;  1 1 1 1 1 1 1;  1 1 1 1 1 1 1;  1 1 1 1 1 1 1;
    1 1 1 1 1 1 1;  1 1 1 1 1 1 1;  1 1 1 1 1 1 1;  1 1 1 1 1 1 1;
    1 1 1 1 1 1 1;  1 1 1 1 1 1 1;  1 1 1 1 1 1 1;  1 1 1 1 1 1 1;
    1 1 1 1 1 1 1;  1 1 1 1 1 1 1;  1 2 3 3 1 1 1;  1 1 1 1 1 1 1]
# MAPDSQ(7,32) — all ones in ec/dgf.f ⇒ DGDSQ always uses DGDS col 1.
const EC_MAPDSQ = ones(Int, 32, 7)
# DGDS[ispc, idsq] (ec/dgf.f DATA DGDS(4,32) → jl [ispc,idsq]; only col 1 nonzero).
const EC_DGDS = Float32[
    0.0        0.0 0.0 0.0;  -0.0001683  0.0 0.0 0.0;  -0.000261   0.0 0.0 0.0;
   -0.0002189  0.0 0.0 0.0;   0.0        0.0 0.0 0.0;  -0.0003694  0.0 0.0 0.0;
    0.0        0.0 0.0 0.0;  -0.0002039  0.0 0.0 0.0;   0.0        0.0 0.0 0.0;
   -0.0002468  0.0 0.0 0.0;  -0.0001546  0.0 0.0 0.0;  -0.0000192  0.0 0.0 0.0;
   -0.0001323  0.0 0.0 0.0;  -0.0001323  0.0 0.0 0.0;  -0.0003996  0.0 0.0 0.0;
   -0.0003694  0.0 0.0 0.0;  -0.0001323  0.0 0.0 0.0;  -0.0002536  0.0 0.0 0.0;
    0.0        0.0 0.0 0.0;  -0.0001737  0.0 0.0 0.0;  -0.0001737  0.0 0.0 0.0;
    0.0        0.0 0.0 0.0;   0.0        0.0 0.0 0.0;   0.0        0.0 0.0 0.0;
    0.0        0.0 0.0 0.0;   0.0        0.0 0.0 0.0;   0.0        0.0 0.0 0.0;
   -0.00154    0.0 0.0 0.0;   0.0        0.0 0.0 0.0;   0.0        0.0 0.0 0.0;
   -0.0000192  0.0 0.0 0.0;   0.0        0.0 0.0 0.0]

# EC species index sets for the DDS branches (ec/dgf.f SELECT CASE).
const EC_NATIVE_SP = Set{Int}([1,2,3,4,5,6,7,8,9,10,12,16,31])  # EC-native equations
const EC_DUMMY_SP  = (4, 6, 16)                                  # DUMMY=1 (SF/GF/WF)
const EC_SL0_SP    = Set{Int}([1,2,3,4,5,6,7,8,9,10,12,16,31])   # slope==0 → SASP=SL0DUM
const EC_ELCAP_SP  = Set{Int}([19,23,24,25,26,27,29,30,32])      # TEMEL capped at 30

# ec/dgf.f ENTRY DGCONS — per-species DGCON. IFOR used directly (no JFOR remap).
function ec_dgcons!(s::StandState)
    c = s.calib; p = s.plot
    ifor = Int(p.forest_idx)
    elev = p.elevation; slope = p.slope; asp = p.aspect
    sina = fsin(asp); cosa = fcos(asp)
    D = dbg(s, "DGF"); q = D ? dbg_rcon_open(s) : 0
    @inbounds for isp in 1:32
        si = p.sp_site_index[isp]
        isfor = EC_MAPLOC[isp, ifor]
        if (isp in EC_SL0_SP) && slope == 0f0
            sasp = EC_SL0DUM[isp]
        else
            sasp = (EC_DGSASP[isp] * sina + EC_DGCASP[isp] * cosa + EC_DGSLOP[isp]) * slope +
                   EC_DGSLSQ[isp] * slope * slope
        end
        xsite = si
        (isp == 12 || isp == 31) && (xsite = xsite * 3.281f0)                       # MH/OS: m→ft
        if isp == 28                                                                 # WO King's DF SI
            x = 1f0 - fpow(xsite / 114.24569f0, 0.4444f0)
            xsite = x <= 0f0 ? 125f0 : -37.60812f0 * flog(x)
        end
        temel = elev
        (isp in EC_ELCAP_SP && temel > 30f0) && (temel = 30f0)
        dgcon = EC_DGFOR[isp, isfor] + EC_DGEL[isp] * temel + EC_DGEL2[isp] * temel * temel +
                EC_DGSITE[isp] * flog(max(xsite, 1f0)) + sasp
        isp == 9 && (dgcon += 0.3835f0)                                             # AF constant
        c.dg_const[isp] = dgcon
        D && dbg_dgcons_9030!(s, isp, (EC_DGFOR[isp, isfor], EC_DGEL[isp], EC_DGEL2[isp], EC_DGSASP[isp], EC_DGCASP[isp], EC_DGSLOP[isp], EC_DGSITE[isp]),
                              sasp, xsite)
    end
    D && dbg_rcon_close(s, q)
    # ec/dgf.f:640 ATTEN(ISPC)=OBSERV(ISPC) — the calibrated-SIGMA pooling weight (dgdriv.f:554).
    @inbounds for isp in 1:32
        c.atten[isp] = EC_OBSERV[isp]
    end
    apply_ldcor2_dgcon!(s, ())   # ec/dgf.f:652-653: READCORD/REUSCORD (LDCOR2) ⇒ DGCON += ALOG(COR2)
    return s
end

# ec/dgf.f main body — per-tree WK2 = LN(DDS). 3 branches: EC-native, WC-variant, RED ALDER(22).
function dgf!(s::StandState, ::EastCascades)
    p, t, c = s.plot, s.trees, s.calib
    dens = s.density; sd = s.coef.species
    wk2 = view(s.scratch.wk, 2, :)
    ba = p.basal_area; avh = p.avg_height
    rmai = s.plot.mai_adj; relden = s.plot.relative_density  # MH/OS CONSPP adjust (RMAI/RELDEN)
    D = dbg(s, "DGF"); ord = dbg_ord(s, D)
    D && dbg_dgf_head!(s, view(EC_DGDS, 1:32, 1))
    @inbounds for k in 1:t.n
        i = D ? Int(ord[k]) : k
        d = t.dbh[i]; d <= 0f0 && continue
        isp = Int(t.species[i])
        pt_i = Int(t.plot_id[i])
        pccf = (1 <= pt_i <= length(dens.point_ccf)) ? dens.point_ccf[pt_i] : 0f0
        cr = Float32(t.crown_pct[i]) * 0.01f0
        pctfrac = 1f0 - t.crown_ratio[i] / 100f0
        bal = pctfrac * ba
        cor = c.dg_cor[isp]
        conspp = c.dg_const[isp] + cor
        (isp == 12 || isp == 31) && (conspp -= 0.000021f0 * rmai * relden)
        relht = avh > 0f0 ? min(t.height[i] / avh, 1.5f0) : 0f0
        if isp == 22                                          # RED ALDER (ec/dgf.f DIAGR eq == WC)
            et = Int(sd[:bark_imap][22]); brat = wc_bratio(sd[:bark1][22], sd[:bark2][22], et, d)
            const0 = 3.250531f0 - 0.003029f0 * ba
            diagr = d <= 18f0 ? const0 - 0.166496f0 * d + 0.004618f0 * d * d :
                                const0 - (const0 / 10f0) * (d - 18f0)
            diagr < 0.1f0 && (diagr = 0.1f0)
            dds = flog(diagr * (2f0 * d * brat + diagr)) + flog(cor2_of(s, isp)) + cor
        elseif isp in EC_NATIVE_SP                            # EC-native equations
            dummy = (isp == 4 || isp == 6 || isp == 16) ? 1f0 : 0f0
            dgdsq = EC_DGDS[isp, 1]
            dds = conspp + EC_DGLD[isp] * flog(d) + EC_DGDUM[isp] * dummy +
                  cr * (EC_DGCR[isp] + cr * EC_DGCRSQ[isp]) +
                  dgdsq * d * d + EC_DGDBAL[isp] * bal / flog(d + 1f0) +
                  EC_DGPCCF[isp] * pccf + EC_DGHCCF[isp] * relht * pccf / 100f0 +
                  EC_DGCCFA[isp] * pccf * pccf / 1000f0
            isp == 1 && (dds += 0.49649f0 * relht)            # WP relht bonus
        else                                                  # WC-variant equations
            dgdsq = EC_DGDS[isp, 1]
            dds = conspp + EC_DGLD[isp] * flog(d) + cr * (EC_DGCR[isp] + cr * EC_DGCRSQ[isp]) +
                  dgdsq * d * d + EC_DGDBAL[isp] * bal / flog(d + 1f0) +
                  EC_DGPCCF[isp] * pccf + EC_DGBA[isp] * ba
            isp == 11 && (dds -= 0.000358f0 * relht)          # WH penalty
            isp == 28 && (dds -= 0.00326f0 * bal)             # WO BAL penalty
        end
        D && rpt(s, "('0','IN DGF 8000F',2I5,10F11.4)", i, isp, conspp, d, ba, cr, bal, pccf, relden, t.height[i], avh, dds)
        dds < -9.21f0 && (dds = -9.21f0)
        wk2[i] = dds
        D && dbg_dgf_9001!(s, i, isp, dds)
    end
    D && _dbg_dgf_leave!(s)
    return s
end
