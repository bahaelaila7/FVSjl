# test_debug_stop.jl — DEBUG text of a run that stops at a stop point and goes on from the restart file (dbg_stop!, dbg_resume!) vs FVS{v}_up: the report
# as the first program leaves it, and as the second one has completed it. Cases and goldens: test/fixtures/debug/stop/make_goldens.py. DEBUG_STOP=<regex> runs a part.
using Test, FVSjl

const _DST_DIR = joinpath(@__DIR__, "..", "fixtures", "debug", "stop")
const _DST_RE = Regex(get(ENV, "DEBUG_STOP", "."))
_dst_gz(f) = read(`gzip -dc $(joinpath(_DST_DIR, f * ".gz"))`)
# Dates and versions; then what FVS prints without having set it: the first error flag of VOLINIT, the last value of the HTTYPE line, ESNUTR's IDT without an activity.
function _dst_norm(b::Vector{UInt8})
    t = String(map(x -> x < 0x80 ? x : 0x20, b))
    return [replace(rstrip(l), r"\d\d-\d\d-\d{4} +\d\d:\d\d(:\d\d)?" => "#", r"RV:\S+" => "RV:#", r"VERSION +[0-9a-f]{8}" => "VERSION #",
                    r"(HTTYPE,H,I1 =.*?) +\S+$" => s"\1", r"(,ERRFLAG=.*?) +\S+$" => s"\1", r"-(0\.0+)(?=\s|$)" => s" \1",
                    r"(CALLING ESTAB: IDT=) *-?\d+" => s"\1", r" +" => " ")
            for l in split(t, '\n') if !isempty(strip(l))]
end
# FMPPUT stores OLDCRW for ITRN records only. In a run without a stop the trees that ESTAB plants after a cut take the places, and the OLDCRW, of cut trees; after
# FVS's restart from point 3 on they have 0 there. FVSjl stores everything, and goes on as without a stop: PSMOKE and TOTLIV(1), TOTSTD, TOTFUL differ by less than one part in a thousand.
function _dst_oldcrw(c, p, f, a, b)
    (c == "ie_thin" && p >= 3 && f == "s") || return false
    x = split(a); y = split(b); k = length(x) == 21 ? (16, 18, 19) : startswith(a, " FMCONS CYCLE = 3 PSMOKE=") ? (length(x),) : ()
    return length(x) == length(y) && all(i -> x[i] == y[i] || (i in k && isapprox(parse(Float64, x[i]), parse(Float64, y[i]); rtol = 1e-3)), eachindex(x))
end
# VOLS does not set CTKFLG and BTKFLG before its first call of NATCRS (ie/vols.f:190). NATCRS prints them and sets them only at its end (fvsvol.f:141, 524): in the first such line after a
# restart their values are chance, T T in one build of FVS and F F in another.
_dst_flags(f, a, b) = f == "s" && startswith(a, " ENTERING NATCRS") && replace(a, r" [FT] [FT] 1$" => "") == replace(b, r" [FT] [FT] 1$" => "")
function _dst_run(d, v, args...)
    cd(d) do
        redirect_stdio(stdout = devnull, stderr = devnull) do
            FVSjl.fvs_main(collect(String, args); variant = FVSjl.variant_from_code(uppercase(v)))
        end
    end
end

@testset "DEBUG text of runs that stop and restart" begin
    for k in sort(filter(endswith(".key"), readdir(_DST_DIR))), p in 1:6
        c = k[1:end-4]; v = c[1:2]; (occursin(_DST_RE, "$c$p") && isfile(joinpath(_DST_DIR, "$c$p.a.gz"))) || continue
        d = mktempdir(); key = read(joinpath(_DST_DIR, k), String); write(joinpath(d, "s.key"), key)
        write(joinpath(d, "stands.db"), read(joinpath(@__DIR__, "..", "fixtures", "tiered", v, "stands.db")))
        year = match(r"^THINBTA +(\d+)"m, key)[1]
        rc = parse.(Int, split(read(joinpath(_DST_DIR, "$c$p.rc"), String)))
        for (f, args) in (("a", ("--keywordfile=s.key", "--stoppoint=$p,$year,st.fvs")), ("s", ("--restart=st.fvs",)))
            @test _dst_run(d, v, args...) == rc[f == "a" ? 1 : 2]
            a = _dst_norm(_dst_gz("$c$p.$f")); b = _dst_norm(read(joinpath(d, "s.out")))
            @test ("$c$p.$f", length(b)) == ("$c$p.$f", length(a))
            @test ("$c$p.$f", [(i, a[i], b[i]) for i in 1:min(length(a), length(b)) if a[i] != b[i] && !_dst_oldcrw(c, p, f, a[i], b[i]) && !_dst_flags(f, a[i], b[i])][1:min(end, 5)]) == ("$c$p.$f", [])
            haskey(ENV, "DEBUG_STOP_SAVE") && (write(joinpath(ENV["DEBUG_STOP_SAVE"], "$c$p.$f.L"), join(a, "\n")); write(joinpath(ENV["DEBUG_STOP_SAVE"], "$c$p.$f.J"), join(b, "\n")))
        end
    end
end
