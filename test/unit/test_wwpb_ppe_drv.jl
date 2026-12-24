# WWPB BMDRV routines driven by the PPE master keyfile (src/engine/wwpb_ppe_drv.jl) — STATE INJECTION vs
# the live FVSppbmp oracle. Each fixtures/wwpb_ppin/drv/<case>.<ROUTINE>.dump holds the BMCOM state of
# every stand before (PRE) and after (PST) each call of ROUTINE in the bmdrv.f year loop (oracle build:
# drv/make_goldens.py). The test reads the case's master keyfile with ppe_read_master (so the GP option
# lists are jl's own), runs the jl routine on each PRE state — carrying the routine's SAVEd locals, the GP
# lists and DENS across calls exactly as the Fortran does — and requires the PST state bit-for-bit.
using Test
using FVSjl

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
        elseif t[1] == "IQPTYP"
            cur["IQPTYP"] = parse.(Int, t[2:end])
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
    return bad
end

const _DRV_FN = Dict("BMCWIN" => FVSjl.bmcwin!, "BMLITE" => FVSjl.bmlite!, "BMOBB" => FVSjl.bmobb!,
                     "BMDFOL" => FVSjl.bmdfol!, "BMQMRT" => FVSjl.bmqmrt!)

# Replays one dump; returns (ncalls, nmoved, mismatches::Vector{String}).
const _DRV_ACTK = Dict("BMCWIN" => 305, "BMLITE" => 306, "BMOBB" => 323, "BMDFOL" => 314, "BMQMRT" => 307)
function _drv_replay(case, routine; fn = _DRV_FN[routine], control::Bool = false)
    m = FVSjl.ppe_read_master(joinpath(_DRV, "$case.key"))
    p = m.wwpb
    # control: the same run without the routine's keyword (its GP lists dropped)
    control && filter!(l -> l.actk != _DRV_ACTK[routine], p.gp.lists)
    recs = _drv_records(joinpath(_DRV, "$case.$routine.dump"))
    miy = [1990, 2000, 2010, 2020]
    FVSjl.gp_cset!(p.gp, miy, 3)
    c = FVSjl.WwpbPpeCtx(p; miy = miy, sarea = Float32[40, 40], micyc = 2, bmend = recs[1]["L"][4])
    lastcyc = 0; ncall = 0; nmoved = 0; bad = String[]
    for i in 1:2:length(recs)
        pre, pst = recs[i], recs[i+1]
        @assert pre["pre"] && !pst["pre"] && pre["istd"] == pst["istd"]
        micyc = pre["L"][1]
        if micyc != lastcyc                                  # gpload.f -> GPCYCL at each master cycle
            c.micyc = micyc
            FVSjl.gp_cycl!(p.gp, miy[micyc-1], miy[micyc]); lastcyc = micyc
        end
        @assert miy[micyc] == pre["L"][2]
        istd = pre["istd"]
        st = _drv_load(pre)
        c.nyr[istd] = Int32(pre["IQPTYP"][3])
        p.rng_s0 = pre["bms0"]                               # the BMRANN stream at entry (other routines draw too)
        p.dens = pre["L"][5]                                 # DENS (BMCOM; only BMLITE writes it)
        ncall += 1
        fn(c, st, istd, pre["iyr"])
        d = _drv_diff(st, pst)
        reinterpret(UInt32, p.dens) == reinterpret(UInt32, pst["L"][5]) || push!(d, "DENS")
        p.rng_s0 == pst["bms0"] || push!(d, "BMS0")
        c.nyr[istd] == pst["IQPTYP"][3] || push!(d, "NYR")
        isempty(d) || push!(bad, "$(pre["iyr"])/$(istd): " * join(d, ","))
        (_drv_diff(_drv_load(pre), pst) != String[] || pre["bms0"] != pst["bms0"]) && (nmoved += 1)
    end
    return ncall, nmoved, bad
end

const _DRV_CASES = [("d_stress", r) for r in ("BMCWIN", "BMLITE", "BMOBB", "BMDFOL", "BMQMRT")] ∪
                   [("d_stress2", r) for r in ("BMLITE", "BMOBB", "BMDFOL", "BMQMRT")] ∪
                   [("d_stress3", r) for r in ("BMLITE", "BMOBB", "BMQMRT")]

@testset "WWPB BMDRV stressors (PPE) state injection vs FVSppbmp" begin
    for (case, routine) in _DRV_CASES
        n, moved, bad = _drv_replay(case, routine)
        isempty(bad) || @info "$case $routine mismatches" bad[1:min(end, 5)]
        @test n == 24
        @test isempty(bad)
        if routine == "BMCWIN"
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
