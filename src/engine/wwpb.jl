# =============================================================================
# wwpb.jl — the Westwide Pine Beetle model (wwpb/*.f, prefix "bm"), stand part: the keyword block BMIN (bmin.f), the random numbers
# (bmrann.f) and the defaults (bminit.f, bmblkd*.f).
#
# The beetles (mountain pine beetle, western pine beetle, Ips) live on a landscape: in FVS they run only under the Parallel Processing Extension.
#   BMIN    one stand's block; it only asks for output tables (MAINOUT, TREEOUT, BKPOUT, VOLOUT).
#   BMPPIN  the landscape's block among the PPE master keywords (wwpb_ppin.jl); DISPERSE there starts the outbreak.
#   BMDRV, BMKILL  the yearly model and its mortality (wwpb_ppe_drv.jl), called by the landscape run (ppe_interact.jl).
# In an ordinary run the stand is a landscape of its own: BMPPIN and AREALOCS stand among its keywords (wwpb_one.jl).
#
# Every real number is Float32, as in the Fortran.
# =============================================================================

# -----------------------------------------------------------------------------
# BLOCK DATA (bmblkd*.f) / BMINIT defaults.
# -----------------------------------------------------------------------------
# UPSIZ(NSCL=10) — the DBH size-class upper breakpoints shared by every variant
# BLOCK DATA (bmblkdbm.f:73 …). Transcribed in DATA order.
const WWPB_UPSIZ_DEFAULT = Float32[3, 6, 9, 12, 15, 18, 21, 25, 30, 50]

# WPSIZ(MXDWSZ=3) — dead-wood pool DBH classes (bmblkd*.f).
const WWPB_WPSIZ_DEFAULT = Float32[10, 20, 60]

# ISCMIN(NPBSP) — smallest attractive size class per beetle {MPB, WPB, Ips}
# (bmblkd*.f:96): MPB/WPB won't enter stands < class 3 (6"); Ips needs class ≥ 2.
const WWPB_ISCMIN_DEFAULT = Int32[3, 3, 2]

const WWPB_DEFAULT_SEED = 55329.0f0   # bmblkd*.f DATA BMS0/55329D0/, BMSS/55329./ (odd)

# BMIN output-activity codes (bmin.f OPNEW MYACT), for reference / reproduction.
const WWPB_MYACT_MAINOUT = Int32(2701)
const WWPB_MYACT_TREEOUT = Int32(2702)
const WWPB_MYACT_BKPOUT  = Int32(2703)
const WWPB_MYACT_VOLOUT  = Int32(2704)

"""
    WwpbOutReq

One scheduled WWPB stand-level output request (bmin.f MAINOUT/TREEOUT/BKPOUT/
VOLOUT). `myact` is the OPNEW activity code (2701..2704); `idt` the start
date/cycle (field 1, default 1); `nyears` the number of years to print (PRMS(1),
default 100); `incr` the year increment (PRMS(2), default 5). A landscape run prints them (bmout.f).
"""
struct WwpbOutReq
    myact::Int32
    idt::Int32
    nyears::Int32
    incr::Int32
end

"""
    WwpbState

What `kw_wwpbin!` reads from a stand's BMIN block, and the BMINIT defaults with the state of the beetle's random numbers, which a
landscape run uses for its one beetle model.
"""
mutable struct WwpbState <: AbstractWwpbState
    active::Bool                       # a BMIN block was read (engine seam gate)
    # --- BMIN stand-level output requests (bmin.f) ---
    lbmain::Bool                       # LBMAIN — MAINOUT requested (.bmm)
    lbmtre::Bool                       # LBMTRE — TREEOUT requested (.bmt)
    lbmbkp::Bool                       # LBMBKP — BKPOUT  requested (.bmb)
    lbmvol::Bool                       # LBMVOL — VOLOUT  requested (.bmv)
    outreqs::Vector{WwpbOutReq}        # the OPNEW-scheduled output activities, in read order
    # --- BLOCK-DATA / BMINIT deterministic defaults (not yet seam-consumed) ---
    pbspec::Int32                      # PBSPEC — beetle selector 1=MPB 2=WPB 3=Ips 4=MPB+WPB (default 1)
    upsiz::Vector{Float32}             # UPSIZ(NSCL) — DBH size-class breakpoints
    iscmin::Vector{Int32}             # ISCMIN(NPBSP) — min attractive class per beetle
    # --- BMRANN LCG state (COMMON /BMRNCM/) ---
    rng_s0::Float64                    # BMS0 — current generator state (double, exact mod)
    rng_ss::Float32                    # BMSS — the reseed default (BMRNSD LSET=false resets to it)
    one::Any                           # ordinary run: the landscape of this one stand (WwpbOne, wwpb_one.jl), from BMPPIN and AREALOCS
end

"""
    wwpb_defaults!(variant) -> WwpbState

FVS BMINIT (bminit.f) + BLOCK DATA (bmblkd*.f): the WWPB run-time defaults.
Called when the first BMIN keyword is seen. Seed 55329 (odd), PBSPEC=1 (MPB),
the shared UPSIZ/ISCMIN tables. `variant` is accepted for parity with the other
extensions (the per-variant BLOCK DATA differs only in the species-list length
and ISPFLL/HSPEC shapes, none of which the BMIN beachhead consumes).
"""
function wwpb_defaults!(variant)
    return WwpbState(
        false,                                  # active
        false, false, false, false,             # lbmain, lbmtre, lbmbkp, lbmvol
        WwpbOutReq[],                            # outreqs
        Int32(1),                               # pbspec (MPB)
        copy(WWPB_UPSIZ_DEFAULT), copy(WWPB_ISCMIN_DEFAULT),   # upsiz, iscmin
        Float64(WWPB_DEFAULT_SEED), WWPB_DEFAULT_SEED,         # rng_s0, rng_ss
        nothing,
    )
end

# -----------------------------------------------------------------------------
# BMRANN (bmrann.f) — the WWPB model's own double-precision Lehmer/MINSTD LCG.
# -----------------------------------------------------------------------------
"""
    wwpb_rand!(w) -> Float32

FVS `BMRANN`: `BMS1 = DMOD(16807·BMS0, 2147483647)`; `SEL = REAL(BMS1/2147483648)`;
`BMS0 = BMS1`. `BMS0`/`BMS1` are DOUBLE, so the modular step is exact integer
arithmetic (values < 2^31); only the returned uniform `SEL` truncates to Float32.
IDENTICAL algorithm to DFTM's TMRANN and DFB's DFBRAN. Default seed 55329.
NEVER FFI'd. Golden-validated bit-exact (test/oracle/drivers/wwpb/driver_bmrann.f).
"""
@inline function wwpb_rand!(w::WwpbState)::Float32
    s1 = rem(16807.0 * w.rng_s0, 2147483647.0)   # DMOD (exact, values < 2^31)
    w.rng_s0 = s1
    return Float32(s1 / 2147483648.0)            # SEL = REAL(BMS1 / 2^31)
end

"""
    wwpb_seed!(w, seed, present)

FVS `BMRNSD(LSET, SEED)` (bmrann.f ENTRY). RANNSEED with a value (`present`):
force an ODD seed, store it as both the working state `BMS0` and the reseed
default `BMSS`. RANNSEED with no value (`present=false`): reset `BMS0` to `BMSS`.
"""
function wwpb_seed!(w::WwpbState, seed::Float32, present::Bool)
    if !present
        w.rng_s0 = Float64(w.rng_ss)             # LSET=false: SEED=BMSS; BMS0=BMSS
        return nothing
    end
    (seed % 2.0f0 == 0.0f0) && (seed += 1.0f0)   # AMOD(SEED,2)==0 → SEED+1 (odd)
    w.rng_ss = seed
    w.rng_s0 = Float64(seed)
    return nothing
end

# -----------------------------------------------------------------------------
# kw_wwpbin! (bmin.f) — WWPB stand-level keyword-block reader (keywds.f opt 126).
# -----------------------------------------------------------------------------
"""
    kw_wwpbin!(s, rec, kr)

Parse the `BMIN … END` block (wwpb/bmin.f). The block is entered by the
top-level BMIN keyword (keywds.f option 126, initre.f `CALL BMIN`). Its TABLE has
only the four output-scheduling keywords plus END:

* `MAINOUT` — stand main-summary report (.bmm), OPNEW activity 2701.
* `TREEOUT` — detailed by-size-class tree report (.bmt), activity 2702.
* `BKPOUT`  — detailed beetle-killing-potential/brood report (.bmb), activity 2703.
* `VOLOUT`  — detailed volume report (.bmv), activity 2704.
* `END`     — end of the single-stand WWPB option block.

Each output keyword takes 3 optional fields: field1 = start date/cycle `IDT`
(default 1); field2 = number of years `PRMS(1)` (default 100); field3 = year
increment `PRMS(2)` (default 5) — exactly as bmin.f reads them (INT-truncated).

A landscape run looks for these activities each master cycle (`ppe_bmsdit!`, `bmout!`).
"""
function kw_wwpbin!(s::StandState, rec, kr::KeywordReader)
    s.wwpb === nothing && (s.wwpb = wwpb_defaults!(s.variant))
    w = s.wwpb
    w.active = true

    while true
        r = read_keyword!(kr)
        (r.status == KW_EOF || r.status == KW_STOP) && break
        k = strip(r.name)
        isempty(k) && continue
        o = findfirst(==(k), ("MAINOUT", "TREEOUT", "BKPOUT", "VOLOUT"))
        o === nothing || _wwpb_bmin_echo(s, String(k), o, _wwpb_outreq(Int32(2700 + o), r))
        if k == "END"                       # option 5 — end of block
            ke(s, "(/1X,A8,'   END OF SINGLE-STAND WWPB OPTIONS.')", "END     ")
            break
        elseif k == "MAINOUT"               # option 1
            w.lbmain = true
            push!(w.outreqs, _wwpb_outreq(WWPB_MYACT_MAINOUT, r))
        elseif k == "TREEOUT"               # option 2
            w.lbmtre = true
            push!(w.outreqs, _wwpb_outreq(WWPB_MYACT_TREEOUT, r))
        elseif k == "BKPOUT"                # option 3
            w.lbmbkp = true
            push!(w.outreqs, _wwpb_outreq(WWPB_MYACT_BKPOUT, r))
        elseif k == "VOLOUT"                # option 4
            w.lbmvol = true
            push!(w.outreqs, _wwpb_outreq(WWPB_MYACT_VOLOUT, r))
        else
            # options 6..10 are blank placeholders in bmin.f (GOTO 10); any other
            # token is an unrecognized WWPB sub-keyword.
            errgro!(s, 1; irecnt = kr.record_count)
        end
    end
    return nothing
end

# The echo of bmin.f and the option's activity (OPNEW), which BMSDIT looks for each cycle of a landscape run. The unit numbers (JBMAIN, JBMTRE,
# JBMBKP, JBMVOL) are 0 until BMINIT (bminit.f:248-252) sets them, which the first BMPPIN calls (bmppin.f:141).
function _wwpb_bmin_echo(s, k::String, o::Int, q::WwpbOutReq)
    f = String(s.control.keyword_file) * (".bmm", ".bmt", ".bmb", ".bmv")[o]
    l = ppe_link(s); u = l !== nothing && l.P.wwpb === nothing ? 0 : (26, 27, 28, 30)[o]
    w = ("*MAIN*", "*DETAILED TREE*", "*DETAILED BKP*", "*DETAILED VOLUME*")[o]
    ke(s, "(/1X,A8,'   THE WWPB MODEL " * w * " OUTPUT FILE: ',A,'(UNIT REFERENCE #: ',I3,')'/T13,'WILL BEGIN',' PRINTING IN DATE/CYCLE ',I4,', FOR ',I4," *
          "' YEARS USING ',I2,' YEAR INCREMENTS.')", rpad(k, 8), rpad(basename(f), 250), u, Int(q.idt), Int(q.nyears), Int(q.incr))
    op_new!(s, q.idt, q.myact, Float32[q.nyears, q.incr])
    return
end

# bmin.f field decode: IDT=INT(ARRAY(1)) def 1; PRMS(1)=INT(ARRAY(2)) def 100;
# PRMS(2)=INT(ARRAY(3)) def 5. INT truncates toward zero (trunc).
@inline function _wwpb_outreq(myact::Int32, r)::WwpbOutReq
    idt    = r.present[1] ? Int32(trunc(Int, r.values[1])) : Int32(1)
    nyears = r.present[2] ? Int32(trunc(Int, r.values[2])) : Int32(100)
    incr   = r.present[3] ? Int32(trunc(Int, r.values[3])) : Int32(5)
    return WwpbOutReq(myact, idt, nyears, incr)
end
