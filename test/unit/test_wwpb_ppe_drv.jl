# WWPB BMDRV routines driven by the PPE master keyfile (src/engine/wwpb_ppe_drv.jl) — STATE INJECTION vs
# the live FVSppbmp oracle. Each fixtures/wwpb_ppin/drv/<case>.<ROUTINE>.dump holds the BMCOM state of
# every stand before (PRE) and after (PST) each call of ROUTINE in the bmdrv.f year loop (oracle build:
# drv/make_goldens.py). The test reads the case's master keyfile with ppe_beetle_keys (ppe_land_tools.jl) (so the GP option
# lists are jl's own), runs the jl routine on each PRE state — carrying the routine's SAVEd locals, the GP
# lists and DENS across calls exactly as the Fortran does — and requires the PST state bit-for-bit.
using Test
using FVSjl
isdefined(@__MODULE__, :PPE_LAND) || include(joinpath(@__DIR__, "..", "ppe_land_tools.jl"))

const _DRV = joinpath(@__DIR__, "..", "fixtures", "wwpb_ppin", "drv")

_h32(s) = reinterpret(Float32, parse(UInt32, s; base = 16))

# record = (pre::Bool, iyr, istd, bms0::Float64, L::(micyc, miyc, stock, bmend, dens, sdd), fields::Dict)
function _drv_records(path)
    recs = Any[]; cur = nothing
    for ln in eachline(path)
        isempty(ln) && continue
        t = split(ln)
        if t[1] == "S"
            cur = Dict{String,Any}("pre" => t[2] == "PRE", "iyr" => parse(Int, t[3]), "istd" => parse(Int, t[4]),
                                   "bms0" => reinterpret(Float64, parse(UInt64, t[5]; base = 16)))
            push!(recs, cur)
        elseif t[1] == "L"
            cur["L"] = (parse(Int, t[2]), parse(Int, t[3]), t[4] == "T", parse(Int, t[5]), _h32(t[6]), _h32(t[7]))
        elseif t[1] == "F"
            cur["F"] = (parse(Int, t[2]), parse(Int, t[3]), parse(Int, t[4]), reinterpret(Float32, parse(UInt32, t[5]; base = 16)))
        elseif t[1] == "Q"
            cur["Q"] = (parse(Int, t[2]), parse(Int, t[3]), t[4] == "T", t[5] == "T", parse(Int, t[6]))
        elseif t[1] == "B"
            cur["B"] = (parse(Int, t[2]), parse(Int, t[3]), parse(Int, t[4]), parse(Int, t[5]), t[6] == "T", parse(Int, t[7]))
            length(t) >= 9 && (cur["B2"] = (_h32(t[8]), _h32(t[9])))        # STKACR, BKPA(ISTD)
        elseif t[1] == "G"
            cur["G"] = (t[2] == "T", t[3] == "T", _h32.(t[4:end])...)
        elseif t[1] == "IQPTYP"
            cur["IQPTYP"] = parse.(Int, t[2:end])
        elseif t[1] in ("K", "H", "T", "W", "X", "x")  # BMSDIT / BMKILL tree inputs, BTKL (see _sdit_blocks, _kill_replay)
            continue
        else
            cur[t[1]] = _h32.(t[2:end])
        end
    end
    return recs
end

# Field map: dump tag => the WwpbStand arrays (Fortran column-major order == Julia vec order).
function _drv_slots(st::FVSjl.WwpbStand)
    return Dict{String,Vector{Any}}(
        "TREE" => [st.tree], "BAH" => [st.bah], "BANH" => [st.banh], "HTS" => [st.hts], "CRS" => [st.crs],
        "HGS" => [st.hgs], "TVOL" => [st.tvol], "OTPA" => [st.otpa], "OAKILL" => [st.oakill],
        "PBKILL" => [st.pbkill], "ALLKLL" => [st.allkll], "SCORCH" => [st.scorch], "TPBK" => [st.tpbk],
        "GRF" => [st.grf], "SDMR" => [st.sdmr], "SRR" => [st.srr], "SSR" => [st.ssr], "OTHATT" => [st.othatt],
        "TOPKLL" => [st.topkll], "STRIKE" => [st.strike], "RVDSC" => [st.rvdsc], "RVDFOL" => [st.rvdfol],
        "TRURVD" => [st.trurvd], "STRIP" => [st.strip], "PITCH" => [st.pitch], "SPCLT" => [st.spclt],
        "FINAL" => [st.final], "PSLASH" => [st.pslash], "DWPHOS" => [st.dwphos], "DDWP" => [st.ddwp],
        "SDWP" => [st.sdwp], "SCDBH" => [st.scdbh], "DNSTD" => [st.dnstd], "DVRV" => [st.dvrv], "FASTK" => [st.fastk])
end
const _DRV_SCAL = (:grfstd, :rvdnst, :bastd, :bkp, :bkpips)
const _DRV_MISC = (:spray, :spray2, :ssbatk, :oldbkp, :wet, :high, :bmsdi, :avdbh, :sddbh, :sremov)

function _drv_load(r)
    st = FVSjl.WwpbStand()
    for (k, arrs) in _drv_slots(st)
        copyto!(vec(arrs[1]), r[k])
    end
    for (i, s) in enumerate(_DRV_SCAL); setfield!(st, s, r["SCAL"][i]); end
    for (i, s) in enumerate(_DRV_MISC); setfield!(st, s, r["MISC"][i]); end
    a = r["ATT"]
    st.numer .= a[1:2]; st.tfood .= a[3:4]; st.attc .= a[5:6]; st.attbyk .= a[7:8]; st.atrphe = a[9]; st.repphe = a[10]
    st.iqptyp .= Int32.(r["IQPTYP"][1:2])
    if haskey(r, "R")
        v = r["R"]
        st.volrem .= v[1:2]; st.cvolrem .= v[3:4]; st.rembkp = v[5]
        st.arems .= v[6:16]; st.aarems .= v[17:26]; st.atreei .= v[27:37]
    end
    haskey(r, "Q") && (st.mylsts = Int32(r["Q"][5]))
    if haskey(r, "F")
        st.habtyp = Int32(r["F"][1]); st.isph .= Int32[r["F"][2], r["F"][3]]; st.slp = r["F"][4]
    end
    return st
end

# bitwise field diff (=== on Float32 vectors compares bits incl. -0.0 / NaN payloads)
function _drv_diff(st, r)
    bad = String[]
    for (k, arrs) in _drv_slots(st)
        reinterpret(UInt32, vec(Float32.(arrs[1]))) == reinterpret(UInt32, r[k]) || push!(bad, k)
    end
    reinterpret(UInt32, Float32[getfield(st, s) for s in _DRV_SCAL]) == reinterpret(UInt32, r["SCAL"]) || push!(bad, "SCAL")
    reinterpret(UInt32, Float32[getfield(st, s) for s in _DRV_MISC]) == reinterpret(UInt32, r["MISC"]) || push!(bad, "MISC")
    att = Float32[st.numer; st.tfood; st.attc; st.attbyk; st.atrphe; st.repphe]
    reinterpret(UInt32, att) == reinterpret(UInt32, r["ATT"]) || push!(bad, "ATT")
    if haskey(r, "R")
        rv = Float32[st.volrem; st.cvolrem; st.rembkp; st.arems; st.aarems; st.atreei]
        reinterpret(UInt32, rv) == reinterpret(UInt32, r["R"]) || push!(bad, "R")
    end
    haskey(r, "Q") && (st.mylsts == r["Q"][5] || push!(bad, "MYLSTS"))
    return bad
end

const _DRV_FN = Dict("BMCWIN" => FVSjl.bmcwin!, "BMLITE" => FVSjl.bmlite!, "BMOBB" => FVSjl.bmobb!,
                     "BMDFOL" => FVSjl.bmdfol!, "BMQMRT" => FVSjl.bmqmrt!,
                     "BMPHER" => FVSjl.bmpher!, "BMAPH" => FVSjl.bmaph!, "BMPSTC" => FVSjl.bmpstc!,
                     "BMDRGT" => FVSjl.bmdrgt!, "BMAGDW" => FVSjl.bmagdw!,
                     "BMMORTF" => FVSjl.bmmortf_ppe!, "BMMORTS" => FVSjl.bmmorts_ppe!, "BMCGRF" => FVSjl.bmcgrf_ppe!,
                     "BMCBKP" => FVSjl.bmcbkp_ppe!, "BMCNUM" => FVSjl.bmcnum_ppe!, "BMISTD" => FVSjl.bmistd_ppe!,
                     "BMATCT" => FVSjl.bmatct_ppe!, "BMSETP" => FVSjl.bmsetp!, "BMIPS" => FVSjl.bmips!,
                     "BMSANI" => FVSjl.bmsani!, "BMSALV" => FVSjl.bmsalv!, "BMSMGT" => FVSjl.bmsmgt!,
                     "BMFIRE" => FVSjl.bmfire!)
const _DRV_LANDSCAPE = ("BMPHER", "BMAPH", "BMPSTC", "BMDRGT", "BMATCT", "BMSETP", "BMSANI", "BMSALV", "BMSMGT")   # called once per year with all stands
const _DRV_ACTK = Dict("BMCWIN" => 305, "BMLITE" => 306, "BMOBB" => 323, "BMDFOL" => 314, "BMQMRT" => 307,
                       "BMPHER" => 302, "BMAPH" => 303, "BMPSTC" => 304, "BMDRGT" => 309, "BMAGDW" => 0, "BMSETP" => 301, "BMSANI" => 308, "BMSALV" => 318, "BMSMGT" => 315, "BMFIRE" => 313)

_g(c, p) = (c.dryon, p.wasdry, p.rvod, c.avhigh, c.sdhigh, c.avsdi, c.sdsdi, c.avwet, c.sdwet, c.sdd)
function _g!(c, p, g)
    c.dryon, p.wasdry, p.rvod, c.avhigh, c.sdhigh, c.avsdi, c.sdsdi, c.avwet, c.sdwet, c.sdd = g
end
_gbits(g) = (g[1], g[2], reinterpret.(UInt32, Float32[g[3:end]...])...)

# Replays one dump; returns (ncalls, nmoved, mismatches::Vector{String}).
function _drv_replay(case, routine; fn = _DRV_FN[routine], control::Bool = false, drop = (), tweak = nothing)
    m = ppe_beetle_keys(joinpath(_DRV, "$case.key"))
    p = m.wwpb
    # control: the same run without the routine's keyword (its GP lists dropped)
    control && filter!(l -> l.actk != _DRV_ACTK[routine], p.gp.lists)
    filter!(l -> !(l.actk in drop), p.gp.lists)
    tweak === nothing || tweak(p)
    recs = _drv_records(joinpath(_DRV, "$case.$routine.dump"))
    miy = [1990, 2000, 2010, 2020]
    FVSjl.gp_cset!(p.gp, miy, 3)
    nstd = maximum(r["istd"] for r in recs)
    # SPLAAR: the AREALOCS area of each stand (stand order == AREALOCS order in these cases)
    area = Dict(strip(l.id) => l.area for l in m.locs)
    loc = Dict(strip(l.id) => l for l in m.locs)
    ids = [strip(id) for id in m.stand_ids[1:nstd]]
    c = FVSjl.WwpbPpeCtx(p; miy = miy, sarea = Float32[area[id] for id in ids],
                         xloc = Float32[loc[id].x for id in ids], yloc = Float32[loc[id].y for id in ids],
                         micyc = 2, bmend = recs[1]["L"][4],
                         stdids = [strip(x) for x in m.stand_ids], locids = [strip(l.id) for l in m.locs])
    c.bmsdix = collect(1:nstd)                               # DISPERSE lists every stand, in order (BMSDIX = 1..N)
    land = routine in _DRV_LANDSCAPE
    lastcyc = 0; ncall = 0; nmoved = 0; bad = String[]
    i = 1
    while i <= length(recs)
        nb = land ? nstd : 1                                 # BMSDML dumps all stands PRE, then all PST
        pres = recs[i:i+nb-1]; psts = recs[i+nb:i+2nb-1]; i += 2nb
        @assert all(r["pre"] for r in pres) && !any(r["pre"] for r in psts)
        pre1 = pres[1]
        micyc = pre1["L"][1]
        if micyc != lastcyc                                  # gpload.f -> GPCYCL at each master cycle
            c.micyc = micyc
            FVSjl.gp_cycl!(p.gp, miy[micyc-1], miy[micyc]); lastcyc = micyc
        end
        @assert miy[micyc] == pre1["L"][2]
        sts = [_drv_load(r) for r in pres]
        for r in pres
            c.nyr[r["istd"]] = Int32(r["IQPTYP"][3]); c.stock[r["istd"]] = r["L"][3]
        end
        p.rng_s0 = pre1["bms0"]                              # the BMRANN stream at entry (other routines draw too)
        p.dens = pre1["L"][5]                                # DENS (BMCOM; only BMLITE writes it)
        haskey(pre1, "G") && _g!(c, p, pre1["G"])
        haskey(pre1, "Q") && ((c.minscs, c.maxscs, c.loks, c.loks1) = pre1["Q"][1:4])
        if haskey(pre1, "B") && routine != "BMSETP"            # BMSETP outputs; injected for the others
            p.ibmyr1, p.ibmyr2, p.bmstnd, c.bmend, p.lbmspr, p.bmcnt = pre1["B"]
            haskey(pre1, "B2") && (c.stkacr = pre1["B2"][1])
        end
        ncall += 1
        land ? fn(c, sts, pre1["iyr"]) : fn(c, sts[1], pre1["istd"], pre1["iyr"])
        d = String[]
        for (st, r) in zip(sts, psts)
            append!(d, _drv_diff(st, r))
            c.nyr[r["istd"]] == r["IQPTYP"][3] || push!(d, "NYR")
        end
        pst1 = psts[1]
        reinterpret(UInt32, p.dens) == reinterpret(UInt32, pst1["L"][5]) || push!(d, "DENS")
        p.rng_s0 == pst1["bms0"] || push!(d, "BMS0")
        haskey(pst1, "G") && (_gbits(_g(c, p)) == _gbits(pst1["G"]) || push!(d, "G"))
        haskey(pst1, "Q") && ((c.minscs, c.maxscs, c.loks, c.loks1) == pst1["Q"][1:4] || push!(d, "Q"))
        haskey(pst1, "B") && ((p.ibmyr1, p.ibmyr2, p.bmstnd, c.bmend, p.lbmspr, p.bmcnt) == pst1["B"] || push!(d, "B"))
        haskey(pst1, "B2") && (reinterpret(UInt32, c.stkacr) == reinterpret(UInt32, pst1["B2"][1]) || push!(d, "STKACR"))
        for r in psts
            c.stock[r["istd"]] == r["L"][3] || push!(d, "STOCK")
        end
        isempty(d) || push!(bad, "$(pre1["iyr"])/$(pre1["istd"]): " * join(unique(d), ","))
        moved = any(_drv_diff(_drv_load(a), b) != String[] for (a, b) in zip(pres, psts)) ||
                pre1["bms0"] != pst1["bms0"] || (haskey(pre1, "G") && _gbits(pre1["G"]) != _gbits(pst1["G"]))
        moved && (nmoved += 1)
    end
    return ncall, nmoved, bad
end

# replayed calls per dump: years in the dump window × (1 landscape call | 2 stand calls)
_drv_years(case) = case in ("d_land3", "d_ips", "d_ips3", "d_ips4", "d_ips5", "d_mgmt", "d_cov", "d_ow") ? 6 : case == "d_bkpk" ? 7 : case == "d_core" ? 5 :
                    case == "d_fire" ? 13 : case == "d_fire2" ? 7 : 12
const _DRV_NCALL = Dict((c, l) => _drv_years(c) * (l ? 1 : 2) for c in ("d_stress", "d_stress2", "d_stress3",
                        "d_land", "d_land2", "d_land3", "d_core", "d_ips", "d_ips3", "d_mgmt", "d_fire", "d_fire2", "d_cov", "d_bkpk", "d_ow", "d_ips4", "d_ips5") for l in (false, true))
const _DRV_CASES = [("d_stress", r) for r in ("BMCWIN", "BMLITE", "BMOBB", "BMDFOL", "BMQMRT")] ∪
                   [("d_stress2", r) for r in ("BMLITE", "BMOBB", "BMDFOL", "BMQMRT")] ∪
                   [("d_stress3", r) for r in ("BMLITE", "BMOBB", "BMQMRT", "BMAGDW")] ∪
                   [("d_land", r) for r in ("BMPHER", "BMAPH", "BMPSTC", "BMDRGT", "BMAGDW")] ∪ [("d_land2", "BMDRGT")] ∪
                   [("d_land3", "BMPHER")] ∪
                   [("d_core", r) for r in ("BMSETP", "BMMORTF", "BMCGRF", "BMCBKP", "BMCNUM", "BMATCT", "BMISTD", "BMMORTS")] ∪
                   [("d_nstk", "BMSETP")] ∪
                   [(c, r) for c in ("d_ips", "d_ips3") for r in ("BMSETP", "BMCBKP", "BMIPS")] ∪ [("d_ips4", "BMIPS"), ("d_ips5", "BMIPS")] ∪
                   [("d_mgmt", r) for r in ("BMSANI", "BMSALV", "BMSMGT")] ∪
                   [("d_fire", "BMFIRE"), ("d_fire2", "BMFIRE")] ∪
                   [("d_cov", "BMLITE"), ("d_cov", "BMOBB")] ∪
                   [("d_bkpk", "BMCBKP"), ("d_ow", "BMATCT")]

@testset "WWPB BMDRV stressors (PPE) state injection vs FVSppbmp" begin
    for (case, routine) in _DRV_CASES
        n, moved, bad = _drv_replay(case, routine)
        isempty(bad) || @info "$case $routine mismatches" bad[1:min(end, 5)]
        @test n == (routine == "BMSETP" ? (case == "d_nstk" ? 3 : 1) : _DRV_NCALL[(case, routine in _DRV_LANDSCAPE)])
        @test isempty(bad)
        if routine in ("BMAGDW", "BMMORTF", "BMCGRF", "BMCBKP", "BMCNUM", "BMATCT", "BMISTD", "BMMORTS", "BMIPS")
            @test moved > 0                                   # runs every year, no keyword (no control)
        elseif case == "d_land3"
            # RPHERO screens (bmpher.f:94-96): STAND1 > 10% infested, STAND2 only 2 acres => REPPHE stays 1
            @test all(isempty(_drv_replay(case, routine; control = true)[3]))
        elseif routine == "BMPSTC"
            # SPRAY is INERT in FVS: BMPPIN's SPRAY stand-list read (bmppin.f) tests a stale SUPLRECS, so
            # the GP 304 list never holds a stand; BMPSTC only shifts SPRAY(,2) -> SPRAY(,1) each year.
            @test moved == 0
        elseif routine == "BMCWIN"
            # QWINDTH is INERT in FVS: bmppin.f:898 files NPARMS=3, so bmcwin.f reads CRASH from its own
            # never-written PRMS(4) = 0 and returns before any windthrow (no call changes the state).
            @test moved == 0
            @test isempty(_drv_replay(case, routine; control = true)[3])
        else
            @test moved > 0
            # MOVES vs the no-keyword control: dropping the keyword's GP list breaks bit-identity
            @test !isempty(_drv_replay(case, routine; control = true)[3])
        end
    end
end

# ---- BMSDIT (FVS -> WWPB tree bridge) + BMDAMAGE (bmdam.f LBMDAM seed) ------------------------------------
# FVSppbmp_sdmp brackets bmsdit.f (instr_bmsdit.py): PRE/PST state + K (stand, year, MICYC, SLOPE, KODTYP),
# H (HSPEC per species) and T (each tree in the routine's ISCT/IND1 species-major order) lines.
function _sdit_blocks(path)
    blocks = Dict{Tuple{Int,Int},Dict{String,Any}}()
    recs = _drv_records(path)
    tre = Dict{Tuple{Int,Int},Any}()
    cur = nothing
    for line in eachline(path)
        t = split(line)
        isempty(t) && continue
        if t[1] == "S"
            cur = (parse(Int, t[3]), parse(Int, t[4]))
            t[2] == "PRE" && (tre[cur] = Dict{String,Any}("T" => Any[], "H" => Dict{Int,NTuple{3,Int}}()))
            t[2] == "PST" && (cur = nothing)
        elseif cur !== nothing && t[1] == "K"
            tre[cur]["K"] = (parse(Int, t[4]), reinterpret(Float32, parse(UInt32, t[5]; base = 16)), parse(Int, t[6]))
        elseif cur !== nothing && t[1] == "H"
            tre[cur]["H"][parse(Int, t[2])] = (parse(Int, t[3]), parse(Int, t[4]), parse(Int, t[5]))
        elseif cur !== nothing && t[1] == "T"
            h(x) = reinterpret(Float32, parse(UInt32, x; base = 16))
            push!(tre[cur]["T"], (i = parse(Int, t[2]), sp = parse(Int, t[3]), icr = parse(Int, t[4]), dbh = h(t[5]),
                                  prob = h(t[6]), ht = h(t[7]), htg = h(t[8]), cfv = h(t[9]), lbm = t[10] == "T",
                                  imc = parse(Int, t[11])))
        end
    end
    return recs, tre
end

function _sdit_replay(case; damage = true)
    recs, tre = _sdit_blocks(joinpath(_DRV, "$case.BMSDIT.dump"))
    m = ppe_beetle_keys(joinpath(_DRV, "$case.key")); p = m.wwpb
    c = FVSjl.WwpbPpeCtx(p; miy = [1990, 2000, 2010, 2020], sarea = Float32[40, 40])
    FVSjl._wwpb_w!(c)
    n = 0; bad = String[]; moved = 0
    for k in 1:2:length(recs)
        pre, pst = recs[k], recs[k+1]
        key = (pre["iyr"], pre["istd"]); tr = tre[key]
        st = _drv_load(pre)
        T = tr["T"]
        t = (n = length(T), tpa = Float32[x.prob for x in T], species = Int32[x.sp for x in T], dbh = Float32[x.dbh for x in T],
             height = Float32[x.ht for x in T], crown_pct = Int32[x.icr for x in T], ht_growth = Float32[x.htg for x in T],
             cuft_vol = Float32[x.cfv for x in T])
        H = tr["H"]; pb = Int(p.pbspec)
        is_host = sp -> begin
            h = H[sp]
            ((pb == 1 || pb == 4) && h[1] == 1) || ((pb == 2 || pb == 4) && h[2] == 1) || (pb == 3 && h[3] == 1)
        end
        micyc, slope, kodtyp = tr["K"]
        FVSjl.bmsdit!(st, t, c.w, is_host; ispfll = p.ispfll, habtyp = kodtyp, slope = slope, order = 1:t.n,
                      lbmdam = damage ? Bool[x.lbm for x in T] : nothing, micyc = micyc)
        n += 1
        d = _drv_diff(st, pst)
        (st.habtyp, st.isph[1], st.isph[2], st.slp) == pst["F"] || push!(d, "F")
        st.iqptyp == Int32.(pst["IQPTYP"][1:2]) || push!(d, "IQPTYP")
        isempty(_drv_diff(_drv_load(pre), pst)) || (moved += 1)
        append!(bad, ["$(key[1])/$(key[2]): $x" for x in d])
    end
    return n, moved, bad, tre
end

@testset "WWPB BKPKILL / OWVALUES / OWIPSDV / OWTYPE move BMCBKP / BMATCT vs FVSppbmp" begin
    @test !isempty(_drv_replay("d_bkpk", "BMCBKP"; drop = (317,))[3])          # bad years (both beetle types)
    @test !isempty(_drv_replay("d_bkpk", "BMCBKP"; tweak = p -> filter!(l -> !(l.actk == 317 && l.prms[2] == 3f0), p.gp.lists))[3])
    @test !isempty(_drv_replay("d_ow", "BMATCT"; drop = (310,))[3])            # OWVALUES
    @test !isempty(_drv_replay("d_ow", "BMATCT"; drop = (311,))[3])            # OWIPSDV
    q = ppe_beetle_keys(joinpath(_DRV, "d_bkpk.key")).wwpb             # FVS defaults (no OWTYPE)
    @test !isempty(_drv_replay("d_ow", "BMATCT"; tweak = p -> (p.outoff = q.outoff; p.ufloat = q.ufloat; p.stocko = q.stocko))[3])
end

@testset "WWPB BMSDIT tree bridge + BMDAMAGE seed vs FVSppbmp" begin
    n, moved, bad, tre = _sdit_replay("d_dam")
    isempty(bad) || @info "BMSDIT mismatches" n moved bad[1:min(end, 8)]
    @test n == 6 && moved == 6 && isempty(bad)
    # BMDAMAGE moves the outcome: without the LBMDAM seed STAND1's first-cycle PBKILL differs
    _, _, badc, _ = _sdit_replay("d_dam"; damage = false)
    @test !isempty(badc) && all(occursin("1990/1", x) for x in badc)
    # bmdam.f reproduces the oracle's LBMDAM from the damage codes written into dmst.tre (cols 40-51)
    lines = readlines(joinpath(_DRV, "dmst.tre"))
    codes(l) = length(l) >= 51 ? [parse(Int, l[c:c+1]) for c in 40:2:50] : zeros(Int, 6)
    T1 = tre[(1990, 1)]["T"]
    @test count(x -> x.lbm, T1) > 0
    for x in T1
        x.i <= length(lines) || continue        # records past 75 are cycle-1 tripling copies (no damage codes)
        @test FVSjl.bmdam(codes(lines[x.i]), x.imc; linvon = true, dedyrs = 2, miy1 = 1990, iy1 = 1990) == x.lbm
    end
    @test !FVSjl.bmdam([2, 0, 0, 0, 0, 0], 1; linvon = false, dedyrs = 2, miy1 = 1990, iy1 = 1990)
    @test !FVSjl.bmdam([2, 0, 0, 0, 0, 0], 1; linvon = true, dedyrs = 2, miy1 = 1995, iy1 = 1990)
    @test !FVSjl.bmdam([2, 0, 0, 0, 0, 0], 8; linvon = true, dedyrs = 2, miy1 = 1990, iy1 = 1990)
end

# ---- BMOUT: the .bml (landscape, yearly) / .bmc (per stand, per master cycle) files, byte-exact -----------
function _bmout_replay(case; lpy = nothing, cyc = nothing)
    recs = _drv_records(joinpath(_DRV, "$case.BMOUT.dump"))
    m = ppe_beetle_keys(joinpath(_DRV, "$case.key")); p = m.wwpb
    lpy === nothing || (p.lbmlpy = lpy); cyc === nothing || (p.lbmcyc = cyc)
    area = Dict(strip(l.id) => l.area for l in m.locs)
    sarea = Float32[area[strip(x)] for x in m.stand_ids]
    c = FVSjl.WwpbPpeCtx(p; miy = [1990, 2000, 2010, 2020], sarea = sarea)
    n = length(sarea)
    c.ls = FVSjl.WwpbLandscape(zeros(Float32, n), zeros(Float32, n), sarea, fill(true, n))
    for (i, x) in enumerate(m.stand_ids); p.bmstds[i] = rpad(x, 26); end
    bad = String[]; ncall = 0
    for k in 1:2:length(recs)
        pre, pst = recs[k], recs[k+1]
        istd = pre["istd"]; iyr = pre["iyr"]
        c.micyc = pre["L"][1]; c.bmend = pre["L"][4]
        c.stkacr, c.ls.bkpa[istd] = pre["B2"]
        st = _drv_load(pre)
        FVSjl.bmout!(c, st, istd, iyr)
        ncall += 1
        append!(bad, ["$iyr/$istd: $x" for x in _drv_diff(st, pst)])   # BMOUT writes no BMCOM state
    end
    return ncall, bad, String(take!(c.bml)), String(take!(c.bmc)), maximum(r["iyr"] for r in recs)
end
_bmout_lines(path, lasty, col) = isfile(path) ?
    [l for l in readlines(path) if (y = tryparse(Int, strip(l[col]))) === nothing || y <= lasty] : String[]

@testset "WWPB BMOUT .bml/.bmc output files byte-exact vs FVSppbmp" begin
    for case in ("d_out", "d_out2")
        ncall, bad, bml, bmc, lasty = _bmout_replay(case)
        isempty(bad) || @info "BMOUT state" case bad[1:min(end, 5)]
        @test ncall == 40 && isempty(bad)
        gbml = _bmout_lines(joinpath(_DRV, "$case.bml"), lasty, 2:5)
        gbmc = _bmout_lines(joinpath(_DRV, "$case.bmc"), lasty, 7:10)
        jbml = split(bml, '\n'; keepempty = false); jbmc = split(bmc, '\n'; keepempty = false)
        @test jbml == gbml
        @test jbmc == gbmc
        @test case == "d_out" ? (length(gbml) == 21 && length(gbmc) == 5) : (isempty(gbml) && length(gbmc) == 5)
        # moves vs control: without BMOUT/BMTOTALS (LBMLPY = LBMCYC = false) nothing is written
        _, _, b0, c0, _ = _bmout_replay(case; lpy = false, cyc = false)
        @test isempty(b0) && isempty(c0)
    end
    # gfortran-16 Fw.d edge cases (exact ties to even, leading-zero drop, "-0.00", overflow) as printed by
    # gfortran-16 -std=legacy: [ 0.12] [0.38] [.25] [ -0.00] [*****]
    @test FVSjl._fortran_f(0.125f0, 5, 2) == " 0.12" && FVSjl._fortran_f(0.375f0, 4, 2) == "0.38"
    @test FVSjl._fortran_f(0.25f0, 3, 2) == ".25"
    @test FVSjl._fortran_f(-0.001f0, 6, 2) == " -0.00" && FVSjl._fortran_f(12345.6f0, 5, 1) == "*****"
end

# ---------------------------------------------------------------------------------------------------------
# Whole-year replay of bmdrv.f (bmdrv_ppe_year!: every landscape + DO 40 + BMATCT + DO 45 routine in FVS
# order). The state is injected only at the first BM year of each master cycle (the PRE-BMPHER dump, i.e.
# after BMSETP/BMSDIT and bmdrv.f's DO 10/20 resets); every later year of the cycle starts from the jl state
# the previous year left and is compared bit-for-bit with the oracle's PRE-BMPHER dump of that year. The
# .bml/.bmc output files written over the whole run must equal the oracle's byte for byte.
function _year_replay(case; drop = (), tweak = nothing)
    m = ppe_beetle_keys(joinpath(_DRV, "$case.key")); p = m.wwpb
    filter!(l -> !(l.actk in drop), p.gp.lists)
    tweak === nothing || tweak(p)
    recs = _drv_records(joinpath(_DRV, "$case.BMPHER.dump"))
    miy = [1990, 2000, 2010, 2020]
    FVSjl.gp_cset!(p.gp, miy, 3)
    nstd = maximum(r["istd"] for r in recs)
    area = Dict(strip(l.id) => l.area for l in m.locs); loc = Dict(strip(l.id) => l for l in m.locs)
    ids = [strip(id) for id in m.stand_ids[1:nstd]]
    c = FVSjl.WwpbPpeCtx(p; miy = miy, sarea = Float32[area[id] for id in ids],
                         xloc = Float32[loc[id].x for id in ids], yloc = Float32[loc[id].y for id in ids],
                         micyc = 2, bmend = recs[1]["L"][4],
                         stdids = [strip(x) for x in m.stand_ids], locids = [strip(l.id) for l in m.locs])
    for (i, x) in enumerate(m.stand_ids); p.bmstds[i] = rpad(x, 26); end
    lastcyc = 0; nyear = 0; nchained = 0; bad = String[]; sts = FVSjl.WwpbStand[]
    for i in 1:2nstd:length(recs)
        pres = recs[i:i+nstd-1]; pre1 = pres[1]; iyr = pre1["iyr"]; micyc = pre1["L"][1]
        if micyc != lastcyc                                  # cycle start: inject the post-BMSETP state
            c.micyc = micyc; FVSjl.gp_cycl!(p.gp, miy[micyc-1], miy[micyc]); lastcyc = micyc
            sts = [_drv_load(r) for r in pres]
            for r in pres
                c.nyr[r["istd"]] = Int32(r["IQPTYP"][3]); c.stock[r["istd"]] = r["L"][3]
            end
            p.rng_s0 = pre1["bms0"]; p.dens = pre1["L"][5]
            haskey(pre1, "G") && _g!(c, p, pre1["G"])
            haskey(pre1, "Q") && ((c.minscs, c.maxscs, c.loks, c.loks1) = pre1["Q"][1:4])
            p.ibmyr1, p.ibmyr2, p.bmstnd, c.bmend, p.lbmspr, p.bmcnt = pre1["B"]
            c.stkacr = pre1["B2"][1]
            c.bmsdix = collect(1:Int(p.bmstnd))                  # DISPERSE lists every stand, in order
            # bmdrv.f DO 10/20 reproduces the dumped ledgers from garbage
            for st in sts
                st.cvolrem .= 7f0; st.sremov = 7f0; st.mylsts = 7; st.atreei .= 7f0; st.arems .= 7f0
            end
            FVSjl.bmdrv_ppe_reset!(c, sts)
            for (st, r) in zip(sts, pres)
                d = _drv_diff(st, r); isempty(d) || push!(bad, "$iyr/$(r["istd"]) reset: " * join(d, ","))
            end
        else                                                 # chained year: compare the jl state
            nchained += 1
            d = String[]
            for (st, r) in zip(sts, pres)
                append!(d, _drv_diff(st, r))
                c.nyr[r["istd"]] == r["IQPTYP"][3] || push!(d, "NYR")
                c.stock[r["istd"]] == r["L"][3] || push!(d, "STOCK")
            end
            reinterpret(UInt32, p.dens) == reinterpret(UInt32, pre1["L"][5]) || push!(d, "DENS")
            p.rng_s0 == pre1["bms0"] || push!(d, "BMS0")
            haskey(pre1, "G") && (_gbits(_g(c, p)) == _gbits(pre1["G"]) || push!(d, "G"))
            haskey(pre1, "Q") && ((c.minscs, c.maxscs, c.loks, c.loks1) == pre1["Q"][1:4] || push!(d, "Q"))
            (p.ibmyr1, p.ibmyr2, p.bmstnd, c.bmend, p.lbmspr, p.bmcnt) == pre1["B"] || push!(d, "B")
            isempty(d) || push!(bad, "$iyr: " * join(unique(d), ","))
        end
        FVSjl.bmdrv_ppe_year!(c, sts, iyr)
        nyear += 1
    end
    return nyear, nchained, bad, String(take!(c.bml)), String(take!(c.bmc)), maximum(r["iyr"] for r in recs)
end

@testset "WWPB bmdrv.f whole-year replay (every keyword family) vs FVSppbmp" begin
    nyear, nchained, bad, bml, bmc, lasty = _year_replay("d_year")
    isempty(bad) || @info "whole-year replay" bad[1:min(end, 8)]
    @test nyear == 21 && nchained == 18
    @test isempty(bad)
    gbml = _bmout_lines(joinpath(_DRV, "d_year.bml"), lasty, 2:5)
    gbmc = _bmout_lines(joinpath(_DRV, "d_year.bmc"), lasty, 7:10)
    @test split(bml, '\n'; keepempty = false) == gbml
    @test split(bmc, '\n'; keepempty = false) == gbmc
    @test !isempty(gbml) && !isempty(gbmc)
end

# ---------------------------------------------------------------------------------------------------------
# BMKILL (ppmain.f:314, phase 2): the WWPB kill handed back to the FVS WK2 per tree, the extra Prognosis
# mortality routed to the dead-wood pools (SAVEd DMX), the sanitation (LOKS) removals. Each master cycle's
# PRE states of every stand are injected (MYLSTS of the other stands matter), the stands are run in PPE
# order with DMX carried from the first call; WK2, SDWP/DDWP and DMX must equal the oracle's bit-for-bit.
function _kill_blocks(path)
    blocks = Dict{Tuple{String,Int,Int},Any}(); cur = nothing
    for l in eachline(path)
        t = split(l)
        if t[1] == "K"
            cur = Dict{String,Any}("K" => (parse(Int, t[3]), parse(Int, t[4]), parse(Int, t[5]), parse(Int, t[6]),
                                           parse(Int, t[7]), _h32(t[8])), "H" => [], "W" => [])
            blocks[(String(t[2]), parse(Int, t[5]), parse(Int, t[4]))] = cur
        elseif t[1] == "H" && cur !== nothing
            push!(cur["H"], parse.(Int, t[2:6]))
        elseif t[1] == "W" && cur !== nothing
            push!(cur["W"], (parse(Int, t[2]), parse(Int, t[3]), _h32.(t[4:7])...))
        end
    end
    return blocks
end

# bmkill.f:309's SVMORT(2, BTKL, …) argument after each call: 'X' ISTND ISTD IYR ITRN MAXTREE, then 'x' I BTKL(I)
function _btkl_blocks(path)
    blocks = Dict{Tuple{Int,Int},Any}(); cur = nothing
    for l in eachline(path)
        t = split(l)
        if t[1] == "X"
            cur = (itrn = parse(Int, t[5]), maxtree = parse(Int, t[6]), v = Float32[])
            blocks[(parse(Int, t[4]), parse(Int, t[2]))] = cur
        elseif t[1] == "x" && cur !== nothing
            push!(cur.v, _h32(t[3]))
        end
    end
    return blocks
end

function _kill_replay(case; tweak = nothing, noloks::Bool = false, nodw::Bool = false, freshbtkl::Bool = false)
    recs = _drv_records(joinpath(_DRV, "$case.BMKILL.dump"))
    blk = _kill_blocks(joinpath(_DRV, "$case.BMKILL.dump"))
    btk = _btkl_blocks(joinpath(_DRV, "$case.BMKILL.dump"))
    m = ppe_beetle_keys(joinpath(_DRV, "$case.key")); p = m.wwpb
    tweak === nothing || tweak(p)
    nstd = maximum(r["istd"] for r in recs)
    c = FVSjl.WwpbPpeCtx(p; miy = [1990, 2000, 2010, 2020], sarea = fill(40f0, nstd))
    FVSjl._wwpb_w!(c)
    pres = [r for r in recs if r["pre"]]; psts = [r for r in recs if !r["pre"]]
    first = true; ncall = 0; bad = String[]; nmoved = 0
    for y in sort(unique(r["iyr"] for r in pres))
        py = [r for r in pres if r["iyr"] == y]; sy = [r for r in psts if r["iyr"] == y]
        sts = [_drv_load(r) for r in sort(py, by = r -> r["istd"])]
        r1 = py[1]
        p.ibmyr1, p.ibmyr2, p.bmstnd, c.bmend, p.lbmspr, p.bmcnt = r1["B"]
        c.bmsdix = collect(1:Int(p.bmstnd)); c.stock = [r["L"][3] for r in sort(py, by = r -> r["istd"])]
        (c.minscs, c.maxscs, c.loks, c.loks1) = r1["Q"][1:4]
        noloks && (c.loks = false)
        for (r, ps) in zip(py, sy)                                  # PPE phase-2 order (dump order)
            b = blk[("PRE", y, r["istd"])]; bp = blk[("PST", y, r["istd"])]
            istnd, ibmstd, _, _, ibmmrt, dmx = b["K"]
            c.ibmmrt = nodw ? 0 : ibmmrt
            first && (c.kl_dmx = dmx; first = false)
            W = b["W"]; n = maximum(w[1] for w in W)
            dbh = zeros(Float32, n); tpa = zeros(Float32, n); cfv = zeros(Float32, n); wk2 = zeros(Float32, n)
            for w in W; dbh[w[1]] = w[3]; tpa[w[1]] = w[4]; cfv[w[1]] = w[5]; wk2[w[1]] = w[6]; end
            order = Tuple{Int,Vector{Int}}[]
            for w in W
                (isempty(order) || order[end][1] != w[2]) && push!(order, (w[2], Int[]))
                push!(order[end][2], w[1])
            end
            hspec = zeros(Int, 3, 64); ispfll = copy(p.ispfll)
            for h in b["H"]; hspec[:, h[1]] .= h[2:4]; @assert ispfll[h[1]] == h[5]; end
            trees = (n = n, dbh = dbh, tpa = tpa, cuft_vol = cfv)
            wk0 = copy(wk2)
            freshbtkl && fill!(c.btkl, 0f0)          # mutation: the intended `DO I = 1, MAXTRE` zeroing
            ov = FVSjl.bmkill_ppe!(c, sts, istnd, trees, wk2; order = order, hspec = hspec)
            ncall += 1
            d = _drv_diff(sts[ibmstd], ps)
            exp = Dict(w[1] => w[6] for w in bp["W"])
            all(reinterpret(UInt32, wk2[i]) == reinterpret(UInt32, v) for (i, v) in exp) || push!(d, "WK2")
            reinterpret(UInt32, c.kl_dmx) == reinterpret(UInt32, bp["K"][6]) || push!(d, "DMX")
            c.loks1 == ps["Q"][4] || push!(d, "LOKS1")
            ov == (ps["R"][3], ps["R"][4]) || push!(d, "OCVREM7")
            bk = btk[(y, istnd)]
            (bk.maxtree == 0 && bk.itrn == n && length(bk.v) == n) || push!(d, "BTKL-hdr")
            all(reinterpret(UInt32, c.btkl[i]) == reinterpret(UInt32, bk.v[i]) for i in 1:min(n, length(bk.v))) ||
                push!(d, "BTKL")
            (any(wk0[i] != v for (i, v) in exp) || !isempty(_drv_diff(_drv_load(r), ps)) || b["K"][6] != bp["K"][6]) && (nmoved += 1)
            isempty(d) || push!(bad, "$y/$(r["istd"]): " * join(d, ","))
        end
    end
    return ncall, nmoved, bad
end

@testset "WWPB BMKILL (beetle kill -> FVS WK2, dead wood, sanitation) vs FVSppbmp" begin
    for (case, n) in (("d_year", 6), ("d_mgmt", 2), ("d_stress", 4), ("d_stress2", 4), ("d_ips4", 2), ("d_svs", 6))
        ncall, nmoved, bad = _kill_replay(case)
        isempty(bad) || @info "BMKILL" case bad[1:min(end, 6)]
        @test ncall == n && isempty(bad)
        @test nmoved == n
    end
    # the sanitation removals (LOKS, MYLSTS) and the extra-Prognosis dead wood each move the result
    @test !isempty(_kill_replay("d_mgmt"; noloks = true)[3])
    @test !isempty(_kill_replay("d_year"; nodw = true)[3])
    # BTKL is never zeroed (bmkill.f:88 loops to the undeclared MAXTREE = 0): the non-host and past-ITRN entries keep
    # the previous stand's / cycle's values, and that stale argument is what SVMORT(2) gets
    @test any(occursin("BTKL", b) for b in _kill_replay("d_year"; freshbtkl = true)[3])
    # Unreachable in FVS (documented, not mutation-killable): the slow-kill give-way `MSLOW = MSLOW-(MSUM-MPRG)`
    # (bmkill.f:152) needs TPBK(,,2) > 0, but every OAKILL writer (bmcwin/bmfmrt/bmqmrt) runs before the FAST
    # BMMORT, which zeroes OAKILL, so the slow pass always adds 0; and the age class past UPAGE(4)=10 needs
    # IBMMRT > 10 (a master cycle longer than 10 years).
end
