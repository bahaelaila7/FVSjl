# =============================================================================
# restart_reports.jl — the reports a stand has written so far to FVS's scratch files, which a stop leaves beside the restart file:
#   <key>_RegenRpt.txt   the establishment reports (unit JOREGT), printed at the end of the stand by ESOUT (estb/esout.f);
#   <key>_genrpt.txt     the tables that go through GENRPT (base/genrpt.f), each line with the number of its report (GETID), printed by GENPRT.
# FVSjl keeps both in memory (io/report_tables.jl).
# =============================================================================

# The number of a report by FVSjl's key for it: a variable of the file and its element.
const _GEN_ID = Dict{Symbol,Tuple{Symbol,Int}}(:dm1 => (:IDMSOUT, 1), :dm2 => (:IDMSOUT, 2), :dm3 => (:IDMSOUT, 3), :dm4 => (:IDMSOUT, 4), :strclass => (:IRREF, 1),
    :clim => (:JCLREF, 1), :burn => (:IDBRN, 1), :pot => (:IDPFLM, 1), :carb => (:IDCRPT, 1), :hrv => (:IDCHRV, 1), :cons => (:IDFUL, 1), :mort => (:IDMRT, 1),
    :fuels => (:IDFLAL, 1), :snag => (:ISNGSM, 1), :dwv => (:IDDWRP, 1), :dwc => (:IDDWCV, 1), :soil => (:IDSHEAT, 1))
const _JOSCRT = 93                                                        # genrpt.f

"NRPTS and the reports' numbers (each stand's begin at 1)."
function _w_reports!(c::FvsCommon, K::KeyRun)
    s = K.s::StandState; e = _mrep(s).e; g = get(e, :gen, IOBuffer[]); setval!(c, :NRPTS, length(g))
    for (k, b) in _genids(s)
        (f, j) = get(_GEN_ID, k, (:NONE, 0)); haskey(c, f) && (c[f][j] = findfirst(x -> x === b, g))
    end
    # MISPRT (mistoe/misprt.f): its files, whether it has run, the four species it has chosen
    if gen_has(s, :dm1)
        setval!(c, :FSTMIS, false)
        for (k, f) in ((:dm1, :IMOUT1), (:dm2, :IMOUT2), (:dm3, :IMOUT3), (:dm4, :IMOUT4)); gen_has(s, k) && setval!(c, f, _JOSCRT); end
        top = K.col.kw.dm_top4; setval!(c, :LSORT4, true); for i in 1:min(4, length(top)); c[:ISVSP4][i] = top[i]; end
    end
    haskey(c, :DMRMIN) && s.variant isa BritishColumbia && setval!(c, :DMRMIN, s.mistletoe isa MistletoeState ? s.mistletoe.dmrmin : 0f0)
    return
end

_scratch(stem::AbstractString, k::Symbol) = string(stem, k === :regen ? "_RegenRpt.txt" : "_genrpt.txt")
"What the stand has written to the scratch files."
function _put_scratch(K::KeyRun, stem::AbstractString)
    e = _mrep(K.s::StandState).e; text(b) = String(b.data[1:b.size])
    haskey(e, :regt) && open(io -> write(io, text(e[:regt])), _scratch(stem, :regen), "a")
    g = get(e, :gen, IOBuffer[]); isempty(g) && return
    open(_scratch(stem, :gen), "a") do io
        for (i, b) in enumerate(g), l in eachline(IOBuffer(text(b))); println(io, " ", lpad(i, 5), " ", l); end
    end
    return
end
"GETSTD opens the scratch files again: their text belongs to the stand of the record `c` (ESOUT prints all of the first, GENPRT the reports up to NRPTS)."
function _get_scratch!(K::KeyRun, c::FvsCommon, stem::AbstractString)
    e = _mrep(K.s::StandState).e; f = _scratch(stem, :regen); delete!(e, :regt); delete!(e, :gen); delete!(e, :genid)
    isfile(f) && (b = IOBuffer(); write(b, read(f)); e[:regt] = b)
    n = Int(val(c, :NRPTS)); n > 0 || return
    g = e[:gen] = [IOBuffer() for _ in 1:n]; d = _genids(K.s); raw = false; id = 0
    f = _scratch(stem, :gen)
    isfile(f) && for l in eachline(f)
        mark = rstrip(l) == "\$#*%"
        if raw; mark ? (raw = false) : 1 <= id <= n && println(g[id], l); continue; end          # genrpt.f: a block of lines without their number
        id = something(tryparse(Int, SubString(rpad(l, 6), 2, 6)), 0); t = SubString(l, min(8, ncodeunits(l) + 1))
        rstrip(t) == "\$#*%" ? (raw = true) : 1 <= id <= n && println(g[id], t)
    end
    for (k, (f, j)) in _GEN_ID; haskey(c, f) && 1 <= c[f][j] <= n && (d[k] = g[c[f][j]]); end
    # FVS opens the file when a report asks for its unit (GETLUN), which MISPRT does only once: a stand with no other report loses its mistletoe tables.
    !isempty(d) && all(k -> k in (:dm1, :dm2, :dm3, :dm4), keys(d)) && delete!(e, :gen)
    return
end
"ESOUT and GENPRT delete them when they have printed them."
_drop_scratch(stem::AbstractString) = foreach(k -> rm(_scratch(stem, k); force = true), (:regen, :gen))
