# test_debug_trace_growth_volume.jl — the DEBUG text of the growth routines (DGF, DGDRIV, DGFASP, FINDAG, HTCALC, HTDBH, HTGF) and of the volume
# routines (VOLS, FVSVOL with NATCRS, CFVOL, NBOLT, Ontario's VARVOL, GVRVOL and VOLONT) against live (docs/DEBUG_TRACE_GROWTH_VOLUME.md).
#   <v>_g    growth, one stand of each variant          <v>_v    volume, the same stand
#   <v>_h    HTDBH, called by the fire model            <v>_fia  volume under FIAVBC
#   <v>_old  CFVOL and NBOLT through a VOLUME card      <v>_m5   the DVEE equations of CS, LS and NE        <v>_org  ORGVOLS
#   on_ht    HTONT
#   VOLEQNUM: sn_ck* the old Region 8 Clark equations, ie_jb* 100JB2W, <v>_trf the tarif equations (ca_trf also SN2W), cr_cz3 CZ3W and the refused
#             223DVEW122, cs_r8v 8xxDVEE (cs_r8w: VOLS alone)
# The whole report is compared, 100 lines at a time. Where live stops with a run-time error inside its own trace ("stop"), FVSjl goes on and the
# comparison ends at that line. Goldens: test/fixtures/debug/growth_volume/make_goldens.py. FVS_DEBUG_CASES=ie_g,sn_v runs a selection.
using Test, FVSjl, SHA

const _DGV_FIX = joinpath(@__DIR__, "..", "fixtures")
const _DGV_DIR = joinpath(_DGV_FIX, "debug", "growth_volume")

# the key file of make_goldens.py's `key`
function _dgv_key(src, cyc, ncyc, names)
    s = replace(read(joinpath(_DGV_FIX, src), String), "\r" => "", "@OUT@" => "out.db", "@DB@" => "stands.db")
    out = String[]; seen = false
    for l in split(s, '\n')
        startswith(l, "NUMCYCLE") && ncyc != "-" && (l = "NUMCYCLE  " * lpad(ncyc * ".0", 10))
        if uppercase(strip(l)) == "PROCESS" && !seen
            seen = true
            push!(out, "DEBUG     " * lpad(cyc == "-" ? "" : cyc, 10) * "         1", rstrip(join(rpad(n, 10) for n in names)))
        end
        push!(out, l)
    end
    return join(out, '\n')
end

# make_goldens.py's `norm`
const _DGV_SUB = (r"\d\d-\d\d-20\d\dS? +\d\d:\d\d:\d\d" => "DATE", r"VERSION +[0-9a-f]{8}" => "VERSION", r"VERSION ON \([0-9a-f]{8}" => "VERSION ON (",
                  r"(HTTYPE,H,I1 =.*\S) +-?\d+$" => s"\1", r"(IN VOLS AFTER VOLCAL I,VM,BBFV= +\d+) +\S+" => s"\1")
function _dgv_norm(text)
    lines = split(text, '\n'); out = String[]; first = false; i = 1
    while i <= length(lines)
        l = String(rstrip(lines[i])); i += 1
        occursin(r"^ BFMIND= .* BFTOPD= .* BFSTMP= .* SPECIES=", l) && continue
        if startswith(lstrip(l), "IN BADIST TOTBA")
            while i <= length(lines) && !startswith(lines[i], " TBA BY SPECIES"); i += 1; end
            k = 0
            while i <= length(lines) && occursin(r"^( TBA BY SPECIES =)?( +-?\d+\.\d{4})+$", rstrip(lines[i])); k += count('.', lines[i]); i += 1; end
            k % 11 == 0 && i <= length(lines) && isempty(strip(lines[i])) && (i += 1)
            continue
        end
        if occursin("NUMBER OF RECORDS CODED AS RECENT MORTALITY", l)       # CRATET writes it after DGF's lines: also the base trace's
            isempty(out) || !isempty(out[end]) || pop!(out)
            i < length(lines) && occursin("SPECIES HAVE BEEN DROPPED", lines[i+1]) && (i += 4)
            continue
        end
        for p in _DGV_SUB; l = replace(l, p); end
        occursin("LEAVING VOLS", l) && (first = false)
        if !first && occursin("ENTERING NATCRS", l)
            l = replace(l, r"(ENTERING NATCRS .*\S) +[TF] +[TF]( +-?\d+)$" => s"\1\2"); first = true
        end
        push!(out, l)
    end
    while !isempty(out) && isempty(out[end]); pop!(out); end
    return out
end

function _dgv_run(v, src, key)
    d = mktempdir()
    cp(joinpath(_DGV_FIX, "tiered", v, "stands.db"), joinpath(d, "stands.db"))
    own = joinpath(_DGV_FIX, first(split(src, '.')) * ".stand.db"); isfile(own) && cp(own, joinpath(d, basename(own)))
    write(joinpath(d, "t.key"), key)
    out = cd(() -> run_keyfile("t.key"; variant = FVSjl.variant_from_code(uppercase(v)), output = :mainout), d)
    return out, read(joinpath(d, "t.sum"), String)
end
_dgv_hash(a) = [bytes2hex(sha256(join(a[i:min(i + 99, end)], '\n')))[1:8] for i in 1:100:length(a)]

@testset "DEBUG text of growth and volume vs FVS{v}_up" begin
    only = filter(!isempty, split(get(ENV, "FVS_DEBUG_CASES", ""), ','))
    n = 0
    for l in eachline(joinpath(_DGV_DIR, "cases.txt"))
        l = strip(first(split(l * " ", '#'))); isempty(l) && continue
        case, v, src, cyc, ncyc, names = strip.(split(l, '|'))
        isempty(only) || case in only || continue
        n += 1
        g = readlines(joinpath(_DGV_DIR, case * ".gold")); stop = endswith(g[1], "stop"); len = parse(Int, first(split(g[1])))
        out, _ = _dgv_run(v, src, _dgv_key(src, cyc, ncyc, split(names)))
        a = _dgv_norm(out)
        @testset "$case" begin
            stop ? (@test length(a) > len; a = a[1:min(len, end)]) : @test length(a) == len
            h = _dgv_hash(a); bad = findfirst(i -> get(h, i, "") != get(g, i + 1, ""), 1:max(length(h), length(g) - 1))
            bad === nothing || println("$case: first difference in the lines $(100bad - 99) to $(100bad)")
            @test bad === nothing
        end
    end
    @test n == (isempty(only) ? 78 : length(only))
end

@testset "a DEBUG card changes no result ($v)" for v in ("ie", "sn")
    isempty(get(ENV, "FVS_DEBUG_CASES", "")) || continue
    src = first(filter(l -> startswith(l, "$(v)_g"), readlines(joinpath(_DGV_DIR, "cases.txt")))) |> l -> String(strip(split(l, '|')[3]))
    k = _dgv_key(src, "-", "3", split("DGF DGDRIV HTGF HTDBH VOLS FVSVOL"))
    a = _dgv_run(v, src, k)[2]; b = _dgv_run(v, src, replace(k, r"DEBUG .*\n.*\n" => ""))[2]
    body(t) = split(t, '\n')[2:end]                                 # the first line holds the time
    @test body(a) == body(b) && length(body(a)) > 3
end
