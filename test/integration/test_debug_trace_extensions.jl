# test_debug_trace_extensions.jl — the DEBUG text of the extensions against live FVS (docs/testing/DEBUG_TRACE_EXTENSIONS.md).
#   <v>_fire* ie_svs   the fire model, with a fire, treatments, salvage; the SVS files         ie_rd*    root disease
#   <v>_mist           dwarf mistletoe (bc: the BC model)                                      ie_cover* ie_clim   COVER, Climate-FVS
#   <v>_ins_*          the DEBUG cards of the insect blocks; the budworm by name               ie_rust_* blister rust
#   <v>_vol_*          the volume routines in the calls of the fire model, with nothing else asked for
#   ec_split_* the text of EVMON and OPSAME for a stand that is split (ALSOTRY)            ec_land_* bm_wwpb_*  the DEBUG cards of landscape runs and of the Westwide Pine Beetle
# The whole main report is compared, 100 lines at a time. Goldens: test/fixtures/debug/extensions/make_goldens.py. FVS_DEBUG_EXT=<regex> runs a part.
using Test, FVSjl, SHA
isdefined(@__MODULE__, :ppe_norm) || include(joinpath(@__DIR__, "..", "ppe_land_tools.jl"))

const _DXT_FIX = joinpath(@__DIR__, "..", "fixtures")
const _DXT_DIR = joinpath(_DXT_FIX, "debug", "extensions")
const _DXT_CASES = sort([f[1:end-4] for f in readdir(_DXT_DIR) if endswith(f, ".key")])
const _DXT_RE = Regex(get(ENV, "FVS_DEBUG_EXT", "."))
const _DXT_WK = r"(IN BWESIT: OPGET.*WK3=|IN BWESIT: bwebms WK4=.{85}).*"        # whole work arrays, set only in part: that part
const _DXT_FMD = r"(ENTERING FMPOFL .*FMD=)\*{4}"                                 # FMMAIN's FMD, never set in CR, TT and UT without a fire: 0 here
_dxt_mask(t) = [String(rstrip(replace(replace(replace(l, _DXT_WK => s"\1", _DXT_FMD => s"\1   0"), r"(HTTYPE,H,I1 =.*\S) +-?\d+ *$" => s"\1", r"(ENTERING NATCRS .*\S) +[TF] +[TF] +1 *$" => s"\1"),   # I1 is never set (vvolume/fvsvol.f); CTKFLG and BTKFLG at VOLS' first tree are what an earlier, untraced call left
                  r"\d\d-\d\d-\d{4}|\d\d:\d\d:\d\d|RV:\S+|VERSION (ON \()?[0-9a-f]{8}" => "#"))) for l in split(t, '\n')]
_dxt_hash(a) = [bytes2hex(sha256(join(a[i:min(i + 99, end)], '\n')))[1:8] for i in 1:100:length(a)]

function _dxt_run(c, v, kind)
    d = mktempdir(); f(x...) = joinpath(_DXT_FIX, x...)
    write(joinpath(d, "x.key"), read(joinpath(_DXT_DIR, "$c.key")))
    db = kind == "rust" ? f("brust", "$(v)_stands.db") : kind == "cfim" ? f("cfim", "$(v)_stands.db") : f("tiered", v, "stands.db")
    for x in ("stands.db", "s.db"); write(joinpath(d, x), read(db)); end
    tre = joinpath(_DXT_DIR, "$c.tre"); isfile(tre) && cp(tre, joinpath(d, "x.tre"))
    if kind == "ins"
        mkpath(joinpath(d, "c:", "fvsbin"))
        for x in ("IDAHO", "MONTANA"); cp(f("insects_repaired", "state.dat"), joinpath(d, "c:", "fvsbin", "$x.DAT")); end
    end
    return cd(() -> FVSjl.run_keyfile("x.key"; variant = FVSjl.variant_from_code(uppercase(v)), output = :mainout), d)
end

# What the landscape programs of 2014 print otherwise or FVSjl leaves out: the records of the direct access files (ISNKEY too), the CLOSE echo, a mortality rate.
const _DXT_PPE = r"^ IN ([CD]?H?D?STASH|DSTASH|CHDSTH|CHSTSH|GETSTD|PUTSTD: ISTND|SPARLS|MSTRGT|MSTRPT)[:,]|^CLOSE  |INPUT RETURNED TO FILE|^ +PP= +\d+\.;  WB="
# bm_wwpb_3: SDICAL of 2014 adds up the trees in record order, today's by species; the last digits of the mortality and of BMSDIT's basal areas follow.
# IEVACT counts down from the size of the activity table, 2000 in 2014 and 4000 today.
_dxt_ppe(t, c) = [replace(l, r"(ISNKEY\(ISTND,1:4\)=).*" => s"\1", r"(IEVACT\( *\d+,4&5\)=)[\d ]{8}" => s"\1") for l in ppe_norm(t) if !isempty(strip(l)) && !occursin(_DXT_PPE, l) && !(c == "bm_wwpb_3" && startswith(l, " IN BMSDIT: ISTND="))]
# ec_land_econ: the stands of 2014 share their ECON totals (docs/design/PPE_PORT.md), so the two economic reports are left out.
const _DXT_ECON = r"^ +(SPECIES +MIN +MAX|SMALL-END DIB|-------  +---|YEAR = \d{4} - PRETEND|[A-Z]{2} +\d+\.\d +\d+\.\d  +\d|\d{4} +\d+ +(NO|YES) +-?\d|Totals )|^HARVEST VOLUME AND GROSS VALUE REPORT"
function _dxt_land(c, v)
    d = mktempdir(); k = joinpath(d, "e.key"); write(k, read(joinpath(_DXT_DIR, "$c.key")))
    if v == "bm"
        w = joinpath(_DXT_FIX, "wwpb_ppin")
        for x in ("ppst.tre", "dmst.tre", "gfst.tre"); cp(joinpath(w, "drv", x), joinpath(d, x)); end
        cp(joinpath(w, "lpst.tre"), joinpath(d, "lpst.tre"))
    else
        cp(joinpath(PPE_LAND.fix, "ecpp.tre"), joinpath(d, "e.tre"))
    end
    return withenv("PATH" => joinpath(PPE_LAND.fix, "tools") * ":" * ENV["PATH"]) do
        FVSjl.run_landscape(k; variant = FVSjl.variant_from_code(uppercase(v)), date = "12-27-2026", time = "00:00:00").out
    end
end

# as evmon() of make_goldens.py
function _dxt_evmon(t)
    o = String[]
    for l in rstrip.(split(replace(t, '\r' => ""), '\n'))
        (occursin(r"^ IN (EVMON|OPSAME)", l) || (!isempty(o) && occursin(r"^ {11}(\S|$)", l) && (occursin("MAELNK", l) || occursin("SLSET=", o[end]) ||
            (occursin("AGLSET=", o[end]) && !occursin("IN OPSAME", o[end]) && !occursin("IALNK", o[end]))))) && push!(o, l)
    end
    return [replace(l, r"4:5\)=.*?ISCHDS" => "4:5)= # ISCHDS") for l in o]
end

@testset "DEBUG text of the extensions" begin
    @test length(_DXT_CASES) == 53
    for c in _DXT_CASES
        occursin(_DXT_RE, c) || continue
        v, kind = split(c, '_')[1:2]
        if kind == "split"
            a = split(rstrip(read(pipeline(`gzip -dc $(joinpath(_DXT_DIR, "$c.ref.gz"))`), String)), '\n'); b = _dxt_evmon(_dxt_land(c, v))
            @test (c, length(b), [(i, x, y) for (i, (x, y)) in enumerate(zip(a, b)) if x != y]) == (c, length(a), [])
            continue
        end
        if kind in ("land", "wwpb")
            a = _dxt_ppe(read(pipeline(`gzip -dc $(joinpath(_DXT_DIR, "$c.ref.gz"))`), String), c); b = _dxt_ppe(_dxt_land(c, v), c)
            c == "ec_land_econ" && for x in (a, b); filter!(l -> !occursin(_DXT_ECON, l), x); end
            @test (c, length(b), [(i, x, y) for (i, (x, y)) in enumerate(zip(a, b)) if x != y]) == (c, length(a), [])
            continue
        end
        g = split(read(joinpath(_DXT_DIR, "$c.gold"), String)); n = parse(Int, g[1]); stop = g[2] == "stop"; h = String.(g[(stop ? 3 : 2):end])
        a = _dxt_mask(_dxt_run(c, v, kind))
        stop && length(a) > n && resize!(a, n)                          # the reference stops there, FVSjl goes on
        x = _dxt_hash(a)
        @test (c, length(a)) == (c, n)
        @test (c, [i for i in 1:min(length(x), length(h)) if x[i] != h[i]]) == (c, Int[])      # blocks of 100 lines that differ
    end
end
