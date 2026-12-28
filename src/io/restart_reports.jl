# =============================================================================
# restart_reports.jl — the reports a stand has written so far to FVS's scratch files, which a stop leaves beside the restart file:
#   <key>_RegenRpt.txt   the establishment reports (unit JOREGT), printed at the end of the stand by ESOUT (estb/esout.f);
#   <key>_genrpt.txt     the tables that go through GENRPT (base/genrpt.f), each line with the number of its report (GETID), printed by GENPRT.
# FVSjl keeps both in memory (io/report_tables.jl).
# =============================================================================

# The number of a report by FVSjl's key for it: a variable of the file and its element.
const _GEN_ID = Dict{Symbol,Tuple{Symbol,Int}}(:dm1 => (:IDMSOUT, 1), :dm2 => (:IDMSOUT, 2), :dm3 => (:IDMSOUT, 3), :dm4 => (:IDMSOUT, 4), :strclass => (:IRREF, 1),
    :clim => (:JCLREF, 1), :burn => (:IDBRN, 1), :pot => (:IDPFLM, 1), :carb => (:IDCRPT, 1), :hrv => (:IDCHRV, 1), :cons => (:IDFUL, 1), :mort => (:IDMRT, 1),
    :fuels => (:IDFLAL, 1), :snag => (:ISNGSM, 1), :dwv => (:IDDWRP, 1), :dwc => (:IDDWCV, 1), :soil => (:IDSHEAT, 1),
    :ec_sum => (:SUMTABLEID, 1), :ec_log => (:LOGTABLEID, 1),
    :pr => (:IDRDOUT_1, 1), :det => (:IDRDOUT_2, 1), :bb => (:IDRDOUT_3, 1))
const _JOSCRT = 93                                                        # genrpt.f

"NRPTS and the reports' numbers. They go on from the stand before, `first`, when that one has stopped, too: GENPRT, which begins anew, runs at a stand's end."
function _w_reports!(c::FvsCommon, K::KeyRun, first::Int)
    s = K.s::StandState; e = _mrep(s).e; g = get(e, :gen, IOBuffer[]); setval!(c, :NRPTS, first + length(g))
    for k in keys(_genids(s))
        b = _gen_buf(s, k); (f, j) = get(_GEN_ID, k, (:NONE, 0)); haskey(c, f) && (c[f][j] = first + findfirst(x -> x === b, g))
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
# The fire model's tables, which FVSjl writes when the stand ends and FVS row by row, and FVS's note that it has printed the heading.
const _FM_PAS = (burn = :IBRPAS, cons = :IFLPAS, mort = :IMRPAS, pot = :IPFPAS, fuels = :IFAPAS, dwv = :IDWPAS, dwc = :IDCPAS, snag = :ISNGSM, carb = :ICRPAS, hrv = :ICHPAS)
"The table `key` as far as it goes, without the heading when that was there before the restart; `nothing` when it has no row."
function _fm_text(s::StandState, key::Symbol)::Union{Nothing,String}
    e = _mrep(s).e; o = get(e, :ffe, nothing); (f!, kw) = _FM_REPORTS[key]
    (o !== nothing && s.fire isa FireState && s.fire.active && gen_has(s, key) && !mr_dbonly(s, kw)) || return nothing
    rows = key in (:burn, :cons, :mort) ? s.fire.burn_reports : key === :pot ? o.pf : key === :hrv ? o.hc : o.carb
    (rows === nothing || isempty(rows)) && return nothing
    b = IOBuffer(); f!(b, s, rows); t = String(take!(b)); return key in get(e, :fm_headed, ()) ? _below_head(t) : t
end
"Where the text of report `k` is: the tables that go on after a restart have their new rows elsewhere until the stand ends (`restart_tables!`)."
_gen_buf(s, k::Symbol) = get(get(_mrep(s).e, :fm_old, _NO_BUF), k, _genids(s)[k])
const _NO_BUF = Dict{Symbol,IOBuffer}()
"At the end of a stand that was read from its record: the tables whose heading FVS has printed go on below it."
function restart_tables!(K::KeyRun)
    m = _mrep(K.s::StandState); m === nothing && return; g = get(m.e, :gen, IOBuffer[])
    pop!(m.e, :gen_idle, -1) == length(g) && (delete!(m.e, :gen); delete!(m.e, :gen_later); return)
    # A report that got its number after the restart: the lines a later stand of the file has under the same number come first.
    for (i, t) in pop!(m.e, :gen_later, ()); i <= length(g) && (b = take!(g[i]); print(g[i], t); write(g[i], b)); end
    old = pop!(m.e, :fm_old, nothing); old === nothing && return
    for (k, b) in old; t = String(take!(_genids(K.s)[k])); isempty(t) || print(b, _below_head(t)); end
    return
end
function _below_head(t::String)
    l = split(t, '\n'); k = findlast(x -> length(x) > 60 && '-' in x && all(in("- "), x), l)          # the heading ends with a rule
    return join(view(l, something(k, 0)+1:length(l)), '\n')
end

"What the stand has written to the scratch files."
function _put_scratch(K::KeyRun, stem::AbstractString, first::Int)
    s = K.s::StandState; e = _mrep(s).e; text(b) = String(b.data[1:b.size])
    haskey(e, :regt) && open(io -> write(io, text(e[:regt])), _scratch(stem, :regen), "a")
    g = get(e, :gen, IOBuffer[]); isempty(g) && return
    fire = [(k, _gen_buf(s, k)) for k in keys(_FM_PAS) if gen_has(s, k)]
    rd = s.root_disease; root = Tuple{IOBuffer,Vector{String}}[]
    rd isa RootDiseaseState && for (k, l) in ((:pr, rd.pr_lines), (:det, rd.det_lines), (:bb, rd.bbout_lines)); gen_has(s, k) && push!(root, (_gen_buf(s, k), l)); end
    more(b) = (for (x, l) in root; x === b && return join(l .* '\n'); end; i = findfirst(x -> x[2] === b, fire); i === nothing ? "" : something(_fm_text(s, fire[i][1]), ""))
    open(_scratch(stem, :gen), "a") do io
        for (i, b) in enumerate(g), l in eachline(IOBuffer(text(b) * more(b))); println(io, " ", lpad(first + i, 5), " ", l); end
    end
    return
end
"GETSTD opens the scratch files again: their text belongs to the stand of the record `c` (ESOUT prints all of the first, GENPRT the reports up to NRPTS)."
function _get_scratch!(K::KeyRun, c::FvsCommon, stem::AbstractString)
    e = _mrep(K.s::StandState).e; f = _scratch(stem, :regen); delete!(e, :regt); delete!(e, :gen); delete!(e, :genid)
    isfile(f) && (b = IOBuffer(); write(b, read(f)); e[:regt] = b)
    n = Int(val(c, :NRPTS)); n > 0 || return
    g = e[:gen] = [IOBuffer() for _ in 1:n]; d = _genids(K.s); raw = false; id = 0; later = Dict{Int,IOBuffer}()
    to(i) = i <= n ? g[i] : get!(IOBuffer, later, i)
    f = _scratch(stem, :gen)
    isfile(f) && for l in eachline(f)
        mark = rstrip(l) == "\$#*%"
        if raw; mark ? (raw = false) : id >= 1 && println(to(id), l); continue; end          # genrpt.f: a block of lines without their number
        id = something(tryparse(Int, SubString(rpad(l, 6), 2, 6)), 0); t = SubString(l, min(8, ncodeunits(l) + 1))
        rstrip(t) == "\$#*%" ? (raw = true) : id >= 1 && println(to(id), t)
    end
    isempty(later) || (e[:gen_later] = [(i, String(take!(b))) for (i, b) in later])
    for (k, (f, j)) in _GEN_ID; haskey(c, f) && 1 <= c[f][j] <= n && (d[k] = g[c[f][j]]); end
    for k in get(e, :fm_headed, ()); haskey(d, k) && (get!(() -> Dict{Symbol,IOBuffer}(), e, :fm_old)[k] = d[k]; d[k] = IOBuffer()); end
    # FVS opens the file when a report asks for its unit (GETLUN), which MISPRT does only once: a stand in which none does it any more loses the text.
    all(k -> k in (:dm1, :dm2, :dm3, :dm4), keys(d)) && (e[:gen_idle] = n)
    return
end
"ESOUT and GENPRT delete them when they have printed them."
_drop_scratch(stem::AbstractString) = foreach(k -> rm(_scratch(stem, k); force = true), (:regen, :gen))
