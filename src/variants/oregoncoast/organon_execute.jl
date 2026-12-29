# =============================================================================
# organon_execute.jl — OC (Oregon Coast) ORGANON per-cycle orchestration + FVS copy-back (chunk C7).
#
# Ties the four validated ORGANON SWO growth components into one per-cycle call in the faithful
# `organon/execute2.f` EXECUTE + `organon/grow.f` GROW order, and ports the FVS-side copy-back seam
# that turns the ORGANON outputs into the FVS tree-record increments:
#   • grow.f growth-1 : DG_SWO           (chunk C3, organon_dg_swo)
#   • grow.f growth-2 : HG_SWO           (chunk C4, organon_hg_swo)
#   • grow.f MORTAL   : PM_SWO/MORTAL_RUN (chunk C6, organon_mortal_swo) — before crown, sets DEADEXP
#   • grow.f CROWGRO  : CROWGRO          (chunk C5, organon_cr_swo)      — consumes DEADEXP survivors
#   • oc/dgdriv.f:446-452 : DGRO → BARK → DIAGR → DDS → WK2  (this file: `oc_bratio` + `oc_organon_dds`)
#   • bin/FVSoc_buildDir/bratio.f : the OC (CA-family) variant bark ratio BRATIO (BARKB(5,29)/JBARK).
#
# GROW sequencing (faithful): DG and HG are computed on the START-of-cycle tree list; MORTALITY runs
# next (needs DGRO for the post-growth BA, produces DEADEXP and reduces EXPAN to survivors); CROWN
# runs last on the survivor stand. So the driver order is dg → hg → mort → cr (mortality BEFORE crown,
# exactly as C5's survivor-expansion finding requires).
#
# The FVS copy-back of DGRO is NOT `DBH += DGRO`: FVS loads `WK2 = ln(DIAGR·(2·DBH·BARK+DIAGR))`
# (DIAGR = DGRO·BARK) then the shared species loop forms the inside-bark increment
# `DG = √((DBH·BARK)² + exp(WK2)) − DBH·BARK` and updates `DBH += DG/BARK`. `oc_organon_dds` produces
# the WK2/DDS FVS loads; `oc_organon_dg` forms the inside-bark DG the StandState apply-loop consumes.
#
# MEASURED bit-exact vs the live FVSoc_clean oracle (scoped `DEBUG 1 / DGDRIV`, stand S248112 / ocmin,
# 17 valid ORGANON trees) — the dgdriv `DGRO,BARK,DIAGR,DDS` dump. See docs/OC_VARIANT_PORT_AUDIT.md.
# =============================================================================

# --- OC bark ratio (bin/FVSoc_buildDir/bratio.f — CA-family BARKB(5,29) + JBARK(50)) -----------
# FVS species index (1..50) → bark-coefficient row (1..29).
const OC_BRATIO_JBARK = Int[
    12, 5,12, 2, 2, 2, 1,13,13,10,
    27,10, 3,10, 4,25,25, 3, 3,26,
    12, 9,29,10, 3,19,18,17,20, 8,
    16,24,21, 6,16,14,23, 7,16,16,
    16,28,16,14,16,16,16,22,16,29]
# BARKB row 1..29: a (col 2), b (col 3), eqn type (col 5). FIA order 202,15,122,116,81,312,431,815,
# 93,108,98,242,263,351,1,818,807,805,801,811,839,981,361,821,117,127,101,631,211.
const OC_BRATIO_A = Float32[0.903563,-0.1593,-0.4448,-0.4448,-0.0549,0.08360,0.15565,-0.30722,0.9,0.9,0.958330,0.949670,0.933710,0.075256,0.933290,-0.26824,-0.17324,-0.19128,-0.75739,-0.78572,0.04817,-0.12791,-0.013484,-0.38289,-0.1429,0.93290,0.93290,-0.26824,0.70120]
const OC_BRATIO_B = Float32[0.989388,0.8911,0.8967,0.8967,0.8374,0.94782,0.90182,0.95956,0.0,0.0,1.0,1.0,1.0,0.94373,1.0,0.95767,0.94403,0.96147,0.93475,0.92472,0.92953,0.96579,0.98155,0.93545,0.8863,0.0,0.0,0.95354,1.04862]
const OC_BRATIO_TYPE = Int[1,2,2,2,2,2,2,2,3,3,1,1,1,2,1,2,2,2,2,2,2,2,2,2,2,3,3,2,1]

"""
    oc_bratio(is, d) -> BRATIO

`bin/FVSoc_buildDir/bratio.f` — the OC (CA-family) bark ratio for FVS species index `is` at DBH `d`.
Eqn 1: DIB=a·Dᵇ; 2: DIB=a+b·D; 3: BRATIO=a. Clamped to [0.80, 0.99]. (`H` is unused in this variant.)
"""
@inline function oc_bratio(is::Integer, d::Float32)
    d <= 0.0f0 && return 0.99f0
    r = OC_BRATIO_JBARK[is]
    a = OC_BRATIO_A[r]; b = OC_BRATIO_B[r]; ty = OC_BRATIO_TYPE[r]
    if ty == 1
        br = (a*fpow(d, b))/d
    elseif ty == 2
        br = (a + b*d)/d
    else
        br = a
    end
    br > 0.99f0 && (br = 0.99f0)
    br < 0.80f0 && (br = 0.80f0)
    return br
end

"""
    oc_organon_dds(is, dbh, dgro) -> (bark, diagr, dds)

`oc/dgdriv.f:446-452` — convert the ORGANON outside-bark diameter growth `dgro` into the FVS WK2
LN(DDS): `BARK=BRATIO`, `DIAGR=DGRO·BARK`, `DDS=ln(DIAGR·(2·DBH·BARK+DIAGR))`, floored at −9.21.
"""
@inline function oc_organon_dds(is::Integer, dbh::Float32, dgro::Float32)
    bark = oc_bratio(is, dbh)
    diagr = dgro*bark
    arg = diagr*(2.0f0*dbh*bark + diagr)
    # oc/dgdriv.f ALOG(arg) traps (SIGFPE) for arg ≤ 0 — a DGRO of 0 from an EXECUTE that stopped in EDIT_RUN; the private
    # FVSoc_dgdfix guards it to the routine's own floor (docs/patches/livecrash_organon_dgdriv_alog.patch).
    dds = arg <= 0f0 ? -9.21f0 : flog(arg)
    dds < -9.21f0 && (dds = -9.21f0)
    return bark, diagr, dds
end

"""
    oc_organon_dg(is, dbh, dds) -> DG (inside-bark 5-yr increment)

The shared FVS large-tree DDS→DG conversion for an ORGANON tree (`oc/dgdriv.f:536-557`, with
XDMULT=WK4=1, OLDRN=0, FRM=1): `D=DBH·BARK`, `DG=√(D²+exp(DDS))−D`. The StandState apply-loop then
grows the outside-bark DBH by `DG/BARK`. (DGBND capping is applied by the shared engine.)
"""
@inline function oc_organon_dg(is::Integer, dbh::Float32, dds::Float32, wk4::Float32 = 1f0, frm::Float32 = 1f0)
    bark = oc_bratio(is, dbh)
    d = dbh*bark
    return sqrt(d*d + fexp(dds)*wk4*frm) - d          # DDS=EXP(WK2)·WK4 (WK4 = CLGMULT, 1 without CLIMATE)
end

"""
    OrganonGrowth

Per-cycle ORGANON SWO growth outputs for the buffer (records 1:n), all deterministic (DGSD=0):
`dgro`/`hgro`/`cr2`/`deadexp` (the C3/C4/C5/C6 per-tree results), `dds` (the FVS WK2 load for the
ORGANON trees), plus the stand quantities `spgrp`,`sba1`,`a1`,`a2` a caller/next cycle needs.
"""
struct OrganonGrowth
    dgro    ::Vector{Float32}
    hgro    ::Vector{Float32}
    cr2     ::Vector{Float32}
    deadexp ::Vector{Float32}
    dds     ::Vector{Float32}
    spgrp   ::Vector{Int32}
    sba1    ::Float32
    a1      ::Float32
    a2      ::Float32
end

"""
    organon_dgdriv_ages(s) -> (stage, bhage)

{oc,op}/dgdriv.f:190-196 (oc :195-201): even-aged (INDS(4)=1) STAGE = IAGE+IY(ICYC)−IY(1), BHAGE = STAGE−5; else 0, 0.
"""
function organon_dgdriv_ages(s::StandState)
    s.control.org_inds[4] == 1 || return 0, 0
    stage = Int(s.plot.stand_age) + current_cycle_year(s) - Int(s.control.cycle_year[1])
    return stage, stage - 5
end

"""
    organon_edit_run_error(buf, spgrp, ib; even, stage, bhage, babt, bart, yst, thin, cyclg, site_1, site_2,
                           msdi_1, msdi_2, msdi_3, acalib) -> Bool

organon/execute2.f EDIT_RUN as EXECUTE calls it each cycle (:153-162): any stand error SERROR(1..34) (:546-658), tree error
TERROR (:668-690) or SERROR(5) (no big-6 BA, :731-735) sets ERROR and EXECUTE RETURNs at once — before it zeroes or writes a
single output. {oc,op}/dgdriv.f only prints IERROR under DEBUG (:369-416), so the cycle then copies back whatever
/ORGANON/ DGRO/HGRO/CR2/MORTEXP last held (`organon_com`), STOR is not updated, and MORTS's SMORMT reads the stale MORTEXP.
Reachable: an ageless stand (SITSET INDS(4)=0) clear-cut in cycle 1 turns even-aged at the bare DGDRIV (INDS(4)=1) and
reaches the next EXECUTE with STAGE=5, BHAGE=0 ⇒ SERROR(6); a second thin booking after a BART(1)=0 one ⇒ SERROR(16).
Not checked (cannot fire from FVS): VERSION (2), NPTS ≤ 0 (3), the FERT/GENETICS/SWISSNC inputs (9-12, 22-31: INDS(8),
INDS(14), INDS(15) and RVARS(6-8) are never set by a keyword), VERSION 4 (32-35), CKSP_RUN (ORGSPC only yields codes it
accepts), SCR1B (always 0).
"""
function organon_edit_run_error(buf::OrganonBuffer, spgrp::AbstractVector{<:Integer}, ib::Int; even::Bool, stage::Int,
        bhage::Int, babt::Float32, bart::AbstractVector{Float32}, yst::AbstractVector{Float32}, thin::Bool, cyclg::Int,
        site_1::Float32, site_2::Float32, msdi_1::Float32, msdi_2::Float32, msdi_3::Float32, acalib::AbstractMatrix{Float32})
    n = buf.ntrees
    (n < 1 || n > MAXTRE) && return true                                         # SERROR(1); 2000 in FVS, see docs/FVS_SOURCE_BUGS.md
    (site_1 <= 0f0 && site_2 <= 0f0) && return true                              # SERROR(4)
    (even && bhage <= 0) && return true                                          # SERROR(6)
    (!even && bhage > 0) && return true                                          # SERROR(7)
    (even && (stage - bhage) < 1) && return true                                 # SERROR(8)
    (thin && bart[1] >= babt) && return true                                     # SERROR(13)
    @inbounds for i in 1:5
        (!thin && (yst[i] != 0f0 || bart[i] != 0f0)) && return true              # SERROR(14)
        if thin
            (even && yst[i] > Float32(stage)) && return true                     # SERROR(15)
            (i > 1 && yst[i] != 0f0 && bart[i] <= 0f0) && return true            # SERROR(16)
            babt <= 0f0 && return true                                           # SERROR(17)
        end
    end
    (thin && yst[1] == Float32(5*cyclg)) && return true                          # SERROR(18): MGEXP is always 0 from DGDRIV
    cyclg < 0 && return true                                                     # SERROR(19)
    @inbounds for j in 1:18, i in 1:3
        (acalib[i, j] > 2f0 || acalib[i, j] < 0.5f0) && return true              # SERROR(20)
    end
    (msdi_1 > 1000f0 || msdi_2 > 1000f0 || msdi_3 > 1000f0) && return true       # SERROR(21)
    @inbounds for i in 1:n                                                       # TERROR(I,2..5)
        (buf.dbh1[i] <= 0.09f0 || buf.ht1or[i] <= 4.5f0 || buf.cr1[i] <= 0f0 || buf.cr1[i] > 1f0 || buf.expan1[i] < 0f0) &&
            return true
    end
    b6sba = 0f0
    @inbounds for i in 1:n
        buf.expan1[i] <= 0f0 && continue
        spgrp[i] <= ib && (b6sba += buf.dbh1[i]^2 * buf.expan1[i])
    end
    return b6sba <= 0f0                                                          # SERROR(5)
end

"""
    organon_common_growth(c, buf, dds_fn) -> OrganonGrowth

The ORGANON outputs a cycle whose EXECUTE stopped in EDIT_RUN copies back: /ORGANON/ DGRO/HGRO/CR2/MORTEXP as the last
completed EXECUTE (or a no-big-6 DGDRIV, for MORTEXP) left them, slot by slot (0 where never written). DDS for an IORG=1
record is {oc,op}/dgdriv.f:432-441 on that DGRO (`dds_fn(isp, dbh, dgro)`).
"""
function organon_common_growth(c, buf::OrganonBuffer, isp_fvs::AbstractVector{<:Integer}, dds_fn)
    n = buf.ntrees; com = c.organon_com
    v(k) = Float32[i <= length(com[k]) ? com[k][i] : 0f0 for i in 1:n]
    dgro, hgro, cr2, mort = v(1), v(2), v(3), v(4)
    dds = zeros(Float32, n)
    @inbounds for i in 1:n
        buf.iorg[i] == 1 && (dds[i] = dds_fn(Int(isp_fvs[i]), buf.dbh1[i], dgro[i])[3])
    end
    return OrganonGrowth(dgro, hgro, cr2, mort, dds, zeros(Int32, n), 0f0, c.organon_stor[3], c.organon_stor[4])
end

"""
    organon_cr2_slot(c, i, cur) -> Float32

/ORGANON/ CR2(I) as {oc,op}/crown.f:279-286 reads it: this cycle's stash when `cur` (slot I written by the cycle's
EXECUTE / PREPARE), else whatever the COMMON last held in that slot (`organon_com[3]`) — zeroed only by a completed
EXECUTE (execute2.f:210) and NOT by {oc,op}/grinit.f (which clears IORG/TREENO/.../TWARNING, not CR2), so an EDIT_RUN-error
or no-big-6 cycle reads the previous EXECUTE's CR2, even one from the previous stand of the run.
"""
organon_cr2_slot(c, i::Integer, cur::Bool) =
    cur ? c.op_cr2[i] : (i <= length(c.organon_com[3]) ? c.organon_com[3][i] : 0f0)

"""
    organon_common_store!(c, g, n; ran, lorganon)

Keep `organon_com` in step with /ORGANON/: a completed EXECUTE writes DGRO/HGRO/MORTEXP(1..NTREES) and CR2(1..NTREES) after
zeroing all of CR2 (execute2.f:210, :411-433); a DGDRIV with no big-6 zeroes MORTEXP(1..ITRN) ({oc,op}/dgdriv.f:216-221);
an EDIT_RUN error writes nothing.
"""
function organon_common_store!(c, g, n::Int; ran::Bool, nobig6::Bool)
    com = c.organon_com
    for k in 1:4
        length(com[k]) < n && append!(com[k], zeros(Float32, n - length(com[k])))
    end
    if ran
        fill!(com[3], 0f0)
        @inbounds for i in 1:n
            com[1][i] = g.dgro[i]; com[2][i] = g.hgro[i]; com[3][i] = g.cr2[i]; com[4][i] = g.deadexp[i]
        end
    elseif nobig6
        @inbounds for i in 1:n; com[4][i] = 0f0; end
    end
    return c
end

"""
    organon_trip_stash(s, trip) -> (stash, corr, pvmlt, vmlt)

{oc,op}/dgdriv.f:111-118 (AUTCOR, in every growth cycle: VMLT is carried) and, when the cycle triples (grincr.f:77 LTRIP: a NUMTRIP
card, ICL4 is 0 in {oc,op}/grinit.f), the places for what the two copies of each record take from DGDRIV, HTGF and REGENT. Without
tripling and a DGSTDEV card every FRM is 1 and OLDRN 0 (DGSD = 0 in {oc,op}/grinit.f, base/dgscor.f); see `organon_dgscor!`.
"""
function organon_trip_stash(s::StandState, trip::Bool)
    t = s.trees; n = t.n
    corr, pvmlt, vmlt = dgdriv_autcor!(s)
    v() = Vector{Float32}(undef, n)
    st = trip && 3n + t.ndead <= length(t.dbh) ? trip_stash(n, v(), v(), v(), v()) : nothing
    st === nothing && s.control.dg_stddev_bound < 1f0 && @inbounds(for i in 1:n; t.old_random[i] = 0f0; end)
    return st, corr, pvmlt, vmlt
end

# {oc,op}/dgdriv.f: the species to which ORGANON itself gives an error term
_organon_own_species(v, sp::Int) = v isa OregonCoast ? sp in (2, 3, 4, 7, 8, 16, 18, 24, 27, 30, 31, 34, 36, 37, 38, 39, 42, 46) :
                                                      sp in (3, 16, 18, 19, 21, 22, 23, 28, 33, 34, 37)

"""
    organon_dgscor!(dds, s, corr, pvmlt, vmlt) -> FRM of each record, or nothing without a DGSTDEV card of 1 or more

{oc,op}/dgdriv.f DO 50 / DO 40 without tripling: DGSCOR for the records in species order, `dds(i)` their WK2; FRM = 1 and OLDRN = 0 for
ORGANON's species while ORGANON is on.
"""
function organon_dgscor!(dds::F, s::StandState, corr::Float32, pvmlt::Float32, vmlt::Float32) where {F}
    sd = s.control.dg_stddev_bound; sd >= 1f0 || return nothing
    t = s.trees; frm = ones(Float32, t.n)
    @inbounds for i in species_major_order(s)
        sp = Int(t.species[i])
        if s.control.lorganon && _organon_own_species(s.variant, sp)
            t.old_random[i] = 0f0
        else
            ssigma, rho, rhocp = dgdriv_sigma(s.calib.vardg[sp], corr, pvmlt, vmlt)
            frm[i] = dgscor!(s.rng, t.old_random, i, ssigma, rho, rhocp, dds(i); dgsd = sd)
        end
    end
    return frm
end

"""
    organon_zzran!(s, trip, xmax) -> ZZRAN[slot, record], or nothing without a DGSTDEV card of 1 or more

{oc,op}/regent.f label 3: one draw for each record with D < XMAX in species order and, when the cycle triples, for its upper and lower copy
right after it (slots 1, 2, 3). ORGANON's trees draw too.
"""
function organon_zzran!(s::StandState, trip::Bool, xmax)
    s.control.dg_sd >= 1f0 || return nothing
    t = s.trees; z = zeros(Float32, 3, t.n)
    @inbounds for i in species_major_order(s)
        t.dbh[i] >= xmax[Int(t.species[i])] && continue
        for l in 1:(trip ? 3 : 1)
            while true; r = bachlo(s.rng, 0f0, 1f0); -2f0 <= r <= 0.5f0 && (z[l, i] = r; break); end
        end
    end
    return z
end

"FRM, FRU and FRL of {oc,op}/dgdriv.f for species `sp`."
@inline function organon_trip_frm(s::StandState, sp::Int, corr::Float32, pvmlt::Float32, vmlt::Float32)
    ssigma, _, rhocp = dgdriv_sigma(s.calib.vardg[sp], corr, pvmlt, vmlt)
    return DG_FM * ssigma * rhocp, DG_FU * ssigma * rhocp, DG_FL * ssigma * rhocp
end

"""
    organon_trip_dg!(bnd, s, stash, i, sp, dib, dds, corr, pvmlt, vmlt, mis, mdg)

{oc,op}/dgdriv.f label 30: DG(I) and the DG of its copies, all from record I's DDS, for every species, ORGANON's too. `mdg` is
MISDGF(I,ISPC) if `mis`, `bnd(dg)` DGBND at DBH(I). Sets OLDRN(I) and the copies' (`stash.rnU`, `rnL`).
"""
@inline function organon_trip_dg!(bnd::F, s::StandState, stash, i::Int, sp::Int, dib::Float32, dds::Float32, corr::Float32,
                                  pvmlt::Float32, vmlt::Float32, mis::Bool, mdg::Float32) where {F}
    t = s.trees; frm, fru, frl = organon_trip_frm(s, sp, corr, pvmlt, vmlt)
    rnpar = t.old_random[i]
    dg(r) = (g = sqrt(dib * dib + dds * fexp(r)) - dib; bnd(mis ? g * _tr_mdg(s, i, mdg) : g))
    r = frm + corr * rnpar; t.old_random[i] = r; t.diam_growth[i] = dg(r)
    r = fru + corr * rnpar; stash.rnU[i] = r; stash.dgU[i] = dg(r)
    r = frl + corr * rnpar; stash.rnL[i] = r; stash.dgL[i] = dg(r)
    return
end

"""
    organon_regent_slots!(f, s, stash, i, d)

The loop of {oc,op}/regent.f over record I and, with LTRIP, its two copies (label 2 to label 23, K = I, ITRN+2I-1, ITRN+2I).
`f(HTG(K), DG(K), slot) -> (HTG(K), DG(K), DBH(K))`, DBH(K) < 0 where REGENT leaves the diameter `d` of record I; slots 1, 2, 3 as in
`organon_zzran!`.
"""
@inline function organon_regent_slots!(f::F, s::StandState, stash, i::Int, d::Float32) where {F}
    t = s.trees
    if stash !== nothing
        c = stash.htg_copy[i]
        hu, gu, du = f(c ? stash.htgU[i] : t.ht_growth[i], stash.dgU[i], 2)
        hl, gl, dl = f(c ? stash.htgL[i] : t.ht_growth[i], stash.dgL[i], 3)
        stash.htgU[i] = hu; stash.dgU[i] = gu; stash.dbhU[i] = du < 0f0 ? d : du
        stash.htgL[i] = hl; stash.dgL[i] = gl; stash.dbhL[i] = dl < 0f0 ? d : dl
        stash.is_small[i] = true
    end
    h, g, b = f(t.ht_growth[i], t.diam_growth[i], 1)
    t.ht_growth[i] = h; t.diam_growth[i] = g; b < 0f0 || (t.dbh[i] = b)
    return
end

"""
    organon_orgtrip!(s, nlive)

organon/orgtrip.f, called by TRIPLE for each copy: IORG(ITFN) = IORG(I). FVS copies nothing else of /ORGANON/, so CROWN finds CR2 = 0
for the copies of an ORGANON tree and gives them a crown of 1 percent, and a DGDRIV whose EXECUTE stops with an input error takes
LOG(0) of their DGRO. The copies get the record's CR2, DGRO, HGRO and MORTEXP here (docs/FVS_SOURCE_BUGS.md, organon_tripling.patch).
"""
function organon_orgtrip!(s::StandState, nlive::Int)
    s.variant isa Union{OregonCoast,Olympic} || return s
    c = s.calib
    for v in (c.op_iorg, c.op_cr2, c.op_mortexp, c.organon_com...)
        length(v) < nlive && continue
        n0 = length(v); n0 < 3nlive && (resize!(v, 3nlive); fill!(view(v, n0+1:3nlive), zero(eltype(v))))
        @inbounds for i in 1:nlive; v[nlive+2i-1] = v[nlive+2i] = v[i]; end
    end
    return s
end

"""
    organon_execute_swo(buf, isp_fvs; si_1, si_2, msdi_1, msdi_2, msdi_3, cyclg=0, mort=true)
        -> OrganonGrowth

The ORGANON SWO per-cycle EXECUTE/GROW orchestration (`organon/execute2.f` + `grow.f`, VERSION=1)
off the C1 `/ORGANON/` buffer. Runs, in the faithful GROW order: DG_SWO (C3) → HG_SWO (C4) →
MORTAL_RUN (C6) → CROWGRO (C5), then the `oc/dgdriv.f` DGRO→DDS copy-back. `isp_fvs[i]` is the FVS
species index (1..50) for the bark ratio. `si_1`/`si_2` are SITE_1−4.5 / SITE_2−4.5. Deterministic;
no RNG (ORGANON serial-corr suppressed, `oc/dgdriv.f:549`).
"""
function organon_execute_swo(buf::OrganonBuffer, isp_fvs::AbstractVector{<:Integer};
        si_1::Float32, si_2::Float32, msdi_1::Float32=0.0f0, msdi_2::Float32=0.0f0,
        msdi_3::Float32=0.0f0, cyclg::Int=0, mort::Bool=true,
        calib1::Union{Nothing,Vector{Float32}}=nothing,
        calib3::Union{Nothing,AbstractVector{Float32}}=nothing, stor::AbstractVector{Float32}=zeros(Float32, 6),
        babt::Float32=0f0, bart::Vector{Float32}=zeros(Float32,5), yt::Vector{Float32}=zeros(Float32,5),
        resubmax::Bool = false)
    n = buf.ntrees
    dgro, spgrp, sba1, bal1, ball1, a1, a2 =
        organon_dg_swo(buf; si_1=si_1, msdi_1=msdi_1, msdi_2=msdi_2, msdi_3=msdi_3, cyclg=cyclg, calib3=calib3,
                       stor=stor, babt=babt, bart=bart, yt=yt, resubmax=resubmax)
    # grow.f:132-196 order: HTGRO1 (big-6) → MORTAL_RUN → HTGRO2 (minor species, survivor expansion) → CROWGRO.
    hgro = organon_hg_swo(buf, dgro, spgrp; si_1=si_1, si_2=si_2, cyclg=cyclg, calib1=calib1, babt=babt, bart=bart, yt=yt)
    surv = zeros(Float32, n)
    deadexp = organon_mortal_swo(buf, dgro, hgro, spgrp, bal1, ball1, a1, a2;
                                 si_1=si_1, cyclg=cyclg, mort=mort, stor=stor,
                                 raage=organon_ra_state(buf, si_1)[2], expan_out=surv)
    organon_hg_swo(buf, dgro, spgrp; si_1=si_1, si_2=si_2, cyclg=cyclg, calib1=calib1, babt=babt, bart=bart, yt=yt,
                   minor_expan=surv, hgro=hgro, big6=false)
    cr2 = organon_cr_swo(buf, dgro, hgro, spgrp, deadexp; si_1=si_1, si_2=si_2, cyclg=cyclg, survivors=surv)
    dds = zeros(Float32, n)
    @inbounds for i in 1:n
        buf.iorg[i] == 1 || continue                 # only valid ORGANON trees get the DDS copy-back
        _, _, dds[i] = oc_organon_dds(Int(isp_fvs[i]), buf.dbh1[i], dgro[i])
    end
    return OrganonGrowth(dgro, hgro, cr2, deadexp, dds, spgrp, sba1, a1, a2)
end
