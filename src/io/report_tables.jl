# The tables that follow the ACTIVITY SUMMARY of the main report (fvs.f:300-330: SSTAGE, ESOUT, CVOUT, …, GENPRT). FVS
# collects them on scratch files during the run — unit JOREGT for the regeneration reports, unit 93 for those that go
# through GENRPT — and copies the files to the report at the end.

"The regeneration scratch file (JOREGT), or the report itself when OUTPUT field 2 names the report's unit."
_joregt(s) = Int(get(_mrep(s).e, :joregt, 17))                              # esblkd.f; no stand resets it
_rgt(s) = (m = _mrep(s); _joregt(s) == 16 ? m.out : get!(() -> IOBuffer(), m.e, :regt)::IOBuffer)

# estab.f FORMAT 6012
_regen_head(io, s) = ffmt(io, "(/,76('-'),/,T17,'REGENERATION ESTABLISHMENT MODEL VERSION 2.0',/,T9,'STAND ID: ',A26,5X,'MANAGEMENT CODE: ',A4,/,76('-'))",
                          rpad(first(strip(s.plot.stand_id), 26), 26), rpad(first(s.plot.mgmt_id, 4), 4))
_nsp2(s, sp::Integer) = rpad(first(_nsp(s, Int(sp), 1), 2), 2)

const _REGEN_TREES = "(/,T6,'SUMMARY OF ALL',T30,'SUMMARY OF BEST         TREES <',F4.1,' @U',/,T6,'TREES REGENERATING',T30," *
    "'TREES REGENERATING      BEING PROJECTED BY',/,T6,'DURING THIS TALLY.',T30,'DURING THIS TALLY.      THE PROGNOSIS MODEL',/," *
    "T6,19('-'),5X,19('-'),5X,19('-'),/,13X,'TREES % OF      TREES % OF  AVERAGE     TREES % OF',/,5X," *
    "'SPECIES @A TOTAL     @A TOTAL HEIGHT      @A TOTAL SPECIES',/,5X,7('-'),1X,5('-'),1X,5('-'),5X,5('-'),1X,5('-')," *
    "1X,7('-'),5X,5('-'),1X,5('-'),1X,7('-'))"

"""
    mr_regen!(s, r, site, prob, rows, tot)

The regeneration summary of one ESTAB call (estb/estab.f:1532-1604, ak :2360-2432, strp :722-796, ls, metric/strp).
`site` = (J, K, L, N, NN, ITEMP) of the site preparation, `rows` = the species lines, `tot` = the three totals.
"""
function mr_regen!(s, r::RegenRpt, site::NTuple{6,Int}, prob::Float32, rows::Vector, tot::NTuple{3,Float32})
    m = _mrep(s); m === nothing && return
    io = _rgt(s); natural = r.family === :estb || r.family === :ak; met = r.family === :metric
    ppe = ppe_link(s)
    if r.ntally == 1 || ppe !== nothing                                   # LPPE: every tally of a landscape run has the heading
        _grohed(io, s); _regen_head(io, s)
        ppe === nothing || ppe_pplabs(ppe.P, ppe.istnd, io)
        if natural
            ffmt(io, "(/,T3,'SITE PREP SUMMARY',T$(r.family === :ak ? 38 : 37),'PLOT HABITAT TYPE SUMMARY',/,19('-'),T23,54('-'),/," *
                     "'PREP:NONE MECH BURN   SERIES:<--- DF --> <--- GF -->  C WH <--- AF & MH --->',/,'YEAR:',3(I4,1X)," *
                     "'   GROUP: 1  2  3  4  5  6  7  8  9 10 11 12 13 14 15 16',/,T2,'PCT:',I4,2I5,'   #PLOTS:',I2,15I3)",
                 site..., (r.ihabt[k] ÷ r.idup for k in 1:16)...)
            s.estab.eshap.ipinfo == 3 && ffmt(io, "(/,'NOTE: SOME OR ALL PLOT ID CODES FROM THE TREE DATA FILE DID NOT MATCH',/,T7," *
                                            "'THOSE IN THE PLOTINFO FILE.  STAND VALUES WERE SUBSITUTED.')")
            nonstk = Int(s.plot.nonstockable)
            nonstk > 0 && ffmt(io, "(/,'NOTE:',I3,' NON-STOCKABLE PLOTS EXCLUDED FROM THIS SUMMARY.')", nonstk)
        else
            ffmt(io, "(/,T3,'SITE PREP SUMMARY',/,19('-'),/,'PREP:NONE MECH BURN',/,'YEAR:',3(I4,1X),/,T2,'PCT:',I4,2I5)", site...)
        end
    end
    years = r.kdt + 1 - site[1]
    if natural
        ffmt(io, "(/,'TALLY',I2,' AT',I3,' YEARS.  PROBABILITY OF STOCKING IS ',F6.4,' IN THE FALL OF',I5,'.')", r.ntally, years, prob, r.kdt)
    else
        ffmt(io, "(/,'" * (met ? " " : "") * "TALLY',I2,' AT',I3,' YEARS.  REGENERATION SUMMARY IN THE FALL OF',I5,'.')", r.ntally, years, r.kdt)
    end
    (mode, plants) = get(m.e, :plants, (false, Int[]))
    if mode
        names = isempty(plants) ? ["    "] : ["  " * _nsp2(s, sp) for sp in plants]
        ffmt(io, r.family === :estb ? "(/'NOTE: REPORTED PROBABILITY OF STOCKING DOES NOT INCLUDE TREES FROM PLANT ',/,T7,'AND NATURAL KEYWORDS.  SPECIES= ',20A4,(/,T40,20A4))" :
                 r.family === :ak ? "(/'NOTE: REPORTED PROBABILITY OF STOCKING DOES NOT INCLUDE TREES FROM PLANT ',/,T7,'AND NATURAL KEYWORDS.  SPECIES= ',23A4)" :
                 met ? "(' TREES FROM PLANT AND NATURAL KEYWORDS: SPECIES= ',11A4)" : "('TREES FROM PLANT AND NATURAL KEYWORDS: SPECIES= ',11A4)", names...)
    end
    ffmt(io, replace(_REGEN_TREES, "@U" => met ? "CM DBH" : "IN. DBH", "@A" => met ? "/HA  " : "/ACRE"), _report_regnbk(s))
    for (sp, v) in rows
        ffmt(io, "(T9,A2,2X,2F6.0,4X,2F6.0,1X,F5.1,6X,2F6.0,3X,A2)", _nsp2(s, sp), v..., _nsp2(s, sp))
    end
    ffmt(io, "(T14,5('-'),T30,5('-'),T54,5('-'),/,T12,F7.0,T28,F7.0,T52,F7.0,/)", tot...)
    return
end
_report_regnbk(s) = _regnbk(s.variant)

# estab.f label 258: the report of an ingrowth call
function mr_regen_ingrowth!(s, r::RegenRpt)
    m = _mrep(s); m === nothing && return
    io = _rgt(s); _regen_head(io, s); ak = r.family === :ak
    (mode, _) = get(m.e, :plants, (false, Int[]))
    what = !mode ? "INGROWTH " : s.estab.stoadj > 0f0 ? "INGROWTH, PLANT, AND NATURAL " : "PLANT AND NATURAL "
    ffmt(io, "($(ak ? "F8.1" : "F7.1"),' ',A,'TREES/ACRE ADDED IN THE FALL OF',I5)", r.ttottp, what, r.kdt)
    n = Int(nspecies(s.variant)); sp = [_nsp2(s, i) for i in 1:n]
    if ak
        ffmt(io, "(/,'   SPECIES:',23(2X,A2,1X),/,'TREES/ACRE:',23F5.0,/)", sp..., view(r.tottpa, 1:n)...)
    else
        ffmt(io, "(/('   SPECIES:',20(2X,A2,1X)))", sp...)
        ffmt(io, "(/('TREES/ACRE:',20F5.0))", view(r.tottpa, 1:n)...)
    end
    return
end

"The sprout report of ESUCKR (strp|estb/esuckr.f:355-379, metric/strp/esuckr.f): `rows` = (species, trees, height)."
function mr_sprout_report!(s, year::Int, rows::Vector, total::Float32)
    m = _mrep(s); m === nothing && return
    io = _rgt(s); met = s.variant isa BritishColumbia || s.variant isa Ontario; b = met ? " " : ""
    ffmt(io, "(54('-'),/,'$(b)REGENERATION FROM STUMP & ROOT SPROUTS',//,'$(b)STAND ID: ',A26,'  MANAGEMENT CODE: ',A4,'  YEAR: ',I5,//," *
             "T14,'TREES  AVERAGE',/,T5,'SPECIES  $(met ? "/HA  " : "/ACRE")  HEIGHT',/,T5,'-------  -----  -------')",
         rpad(first(strip(s.plot.stand_id), 26), 26), rpad(first(s.plot.mgmt_id, 4), 4), year)
    for (sp, tpa, ht) in rows; ffmt(io, "(T8,A2,T13,F6.0,T21,F6.1)", _nsp2(s, sp), tpa, ht); end
    ffmt(io, "(T14,'-----',/,T13,F6.0,/,54('-'))", total)
    return
end

"The variant is built with strp/ (sprouting only), not with estb/ (the full establishment model)."
_strp(s) = !(s.variant isa Union{SoutheastAlaska,CentralIdaho,EasternMontana,InlandEmpire,Kootenai})

# HABGROUP (esmsgs.f)
function mr_habgroups!(s)
    rpt_on(s) || return
    write(_rgt(s), "HABITAT TYPE GROUPS USED IN THE REGENERATION ESTABLISHMENT MODEL\n\nGROUP   HABITAT TYPES\n-----   " * "-"^34 * "\n")
    _strp(s) && (write(_rgt(s), "\n"); return)                 # strp/esmsgs.f:14-18 has the heading only
    for (k, t) in enumerate(ES_HABTYP)
        t = k == 15 ? "ABLA/ MEFE, ALSI\n        TSME/ CLUN, XETE, MEFE, STAM" : t
        write(_rgt(s), lpad(k, 4) * "    " * t * "\n")
    end
    return
end

# ESOUT (called with LFG = .TRUE.: no rule before the first record)
function mr_esout!(s)
    m = _mrep(s)
    b = pop!(m.e, :regt, nothing)
    lu = _list_units(s)
    if s.control.es_iprint == 0                                 # nothing is copied, and the file that ESINIT opened stays, with a HABGROUP table in it
        u = _joregt(s); x = b === nothing ? "" : String(take!(b))
        (lu === nothing || u == 16 || ppe_link(s) !== nothing) && return
        f = get(lu.kr.units, u, u == 17 ? _regen_file(lu) : "fort.$u")
        (isempty(x) && f in lu.kr.written) || (isempty(x) && u != 17) || unit_write!(lu.kr, f, x)
        return
    end
    if lu !== nothing && _regen_file(lu) in lu.kr.written                   # what an earlier stand with OUTPUT 0 left
        f = _regen_file(lu); old = read(f, String); rm(f); delete!(lu.kr.written, f)
        b = IOBuffer(old * (b === nothing ? "" : String(take!(b))))
    end
    if lu !== nothing && haskey(lu.kr.units, _joregt(s)) && _joregt(s) != 16                # CLOSE(JOREGT,STATUS='DELETE'), also of the file an OPEN card named
        f = pop!(lu.kr.units, _joregt(s)); (isfile(f) && filesize(f) == 0) && rm(f)
    end
    b === nothing && return
    strp = _strp(s)                                             # strp/esout.f, else estb/esout.f
    for l in eachline(IOBuffer(take!(b))); r = rstrip(first(l, 132)); println(m.out, isempty(r) && strp ? " " : r); end
    return
end

"DATABASE keyword with field 1 = 2: the table goes to the database only (KODE = 0 in the DBS routine)."
mr_dbonly(s, kw::String) = kw in get(_mrep(s).e, :dbonly, ())
function mr_dbonly!(s, kw::String, on::Bool)
    d = get!(() -> Set{String}(), _mrep(s).e, :dbonly)::Set{String}; on ? push!(d, kw) : delete!(d, kw)
    return
end

# ── GENRPT: reports written side by side during the run, printed one after another at the end ────────────────────────
"GETID + GETLUN: the scratch buffer of a new report."
function gen_open!(s)::IOBuffer
    b = IOBuffer(); push!(get!(() -> IOBuffer[], _mrep(s).e, :gen)::Vector{IOBuffer}, b)
    return b
end
# `key`ed reports: GETID runs when the report is requested (`gen_id!`), the rows come later.
_genids(s) = get!(() -> Dict{Symbol,IOBuffer}(), _mrep(s).e, :genid)::Dict{Symbol,IOBuffer}
gen_id!(s, key::Symbol) = (rpt_on(s) && !gen_has(s, key) && (_genids(s)[key] = gen_open!(s)); nothing)
gen_has(s, key::Symbol) = haskey(_genids(s), key)
function gen_open!(s, key::Symbol)
    b = _genids(s)[key]; push!(get!(() -> Tuple{IOBuffer,Int}[], _mrep(s).e, :genlog)::Vector{Tuple{IOBuffer,Int}}, (b, position(b)))
    return b
end
"""
The scratch file as the reports have written it so far, in the order of the writes: a heading of several lines between two `\$#*%` lines, a
row behind the number of its report ("(1X,I5,1X,A)", genrpt.f:75-93).
"""
function _genrpt_text(s)::String
    g = get(_mrep(s).e, :gen, IOBuffer[]); l = get(_mrep(s).e, :genlog, Tuple{IOBuffer,Int}[]); o = IOBuffer()
    txt = IdDict(b => String(copy(b.data[1:b.size])) for b in g); stop = IdDict(b => b.size for b in g); seg = Tuple{Int,String}[]
    for (b, p) in Iterators.reverse(l)
        k = findfirst(x -> x === b, g); k === nothing && continue
        p < stop[b] && push!(seg, (k, String(codeunits(txt[b])[p+1:stop[b]]))); stop[b] = p
    end
    ids = _genids(s)
    for (k, t) in Iterators.reverse(seg)
        id = lpad(k, 6); l = split(chomp(t), '\n')
        h = length(l) == 1 ? 0 : something(findlast(x -> !occursin(r"^ *\d{4} ", x), l), 0)
        h > 0 && any(q -> get(ids, q, nothing) === g[k], (:snag, :carb, :hrv)) && println(o)       # `/1X,I5` (fmssum.f, fmcrbout.f)
        h > 0 && (println(o, id, " \$#*%"); foreach(x -> println(o, x), l[1:h]); println(o, "\$#*%"))
        foreach(x -> println(o, id, " ", x), l[h+1:end])
    end
    return String(take!(o))
end
"GENRPT's scratch file, which FVS opens at its end (genrpt.f:39, :57)."
_genrpt_file(lu) = lu.base * "_genrpt.txt"
"A report writer that calls GETLUN opens the scratch file, also when it writes nothing (econ/eccalc.f:713 with NOTABLE)."
mr_getlun!(s) = (rpt_on(s) && get!(_mrep(s).e, :gen0, ""); nothing)
function mr_genprt!(s)
    m = _mrep(s); g = pop!(m.e, :gen, nothing); d = pop!(m.e, :gen0, nothing); delete!(m.e, :genlog); lu = ppe_link(s) === nothing ? _list_units(s) : nothing
    if g === nothing                                            # NRPTS = 0: GENPRT returns and the file stays (genrpt.f:73)
        (lu === nothing || d === nothing) || open(io -> print(io, d), _genrpt_file(lu), "a")
        return
    end
    lu === nothing || rm(_genrpt_file(lu); force = true)        # CLOSE (unit=JOSCRT,status='delete')
    for b in g, l in eachline(IOBuffer(take!(b))); println(m.out, rstrip(first(l, 140))); end
    return
end

"""
    mr_left_open!(s, kr)

The files that stay when a stand ends before ESOUT and GENPRT: JOREGT's, which ESINIT opened at the first keyword ({v}/esinit.f, strp/esinit.f), and
the scratch file when a keyword asked for a report number.
"""
function mr_left_open!(s, kr::KeywordReader)
    (rpt_on(s) && kr.heading_done && ppe_link(s) === nothing) || return
    lu = _list_units(s); lu === nothing && return
    b = pop!(_mrep(s).e, :regt, nothing)
    haskey(kr.units, _joregt(s)) || unit_write!(kr, _regen_file(lu), b === nothing ? "" : String(take!(b)))
    haskey(_mrep(s).e, :gen) && open(io -> print(io, _genrpt_text(s)), _genrpt_file(lu), "a")
    return
end

# SSTAGE (sstage.f:700-735, metric/base/sstage.f): "Structural statistics", one row before and one after the cycle's cuts.
mr_strclass_on(s) = rpt_on(s) && s.control.strclass_on && get(_mrep(s).e, :strclass, true)::Bool && !mr_dbonly(s, "STRCLSDB")
function mr_strclass_head!(s)      # cycle 1, with or without trees
    (mr_strclass_on(s) && !gen_has(s, :strclass)) || return
    gen_id!(s, :strclass); b = gen_open!(s, :strclass)
    println(b, "\nStructural statistics for stand: ", rpad(first(strip(s.plot.stand_id), 26), 26), "  MgmtID: ", rpad(first(s.plot.mgmt_id, 4), 4), "\n")
    foreach(h -> println(b, h), _SS_REPORT_HEADER)
    return
end
function mr_strclass!(s, year::Int, cd::Int, rep)
    (mr_strclass_on(s) && gen_has(s, :strclass)) || return
    println(gen_open!(s, :strclass), structure_report_row(rep, s.coef, year, cd; metric = _metric_variant(s.variant)))
    return
end

mr_climrept(s) = rpt_on(s) && get(_mrep(s).e, :climrept, false)::Bool
# CLAUESTB (clim/base/clauestb.f:117-166): the climate viability report of CLIMREPT.
function mr_climate!(s, year::Int, rows::Vector)
    mr_climrept(s) || return
    met = _metric_variant(s.variant)          # metric/clim/clauestb.f (BC): per hectare, the regeneration too: docs/patches/clauestb_tph.patch
    first_call = !gen_has(s, :clim); gen_id!(s, :clim); io = gen_open!(s, :clim)
    if first_call
        ffmt(io, "(/T8,'CLIMATE-FVS VERSION 2.0 VIABILITY AND EFFECTS REPORT'/,69('-')/T11,'SP VIA-',14X,'VIAB. dCLIM GROWTH SITE MXDEN AUTOESTB'/" *
                 (met ? "'YEAR SPEC BILITY  BA/HA   TPH   MORT  MORT MULT   MULT  MULT   TPH'/" : "'YEAR SPEC BILITY  BA/A    TPA   MORT  MORT MULT   MULT  MULT   TPA'/") *
                 "'---- ---- ------ ------ ------ ----- ----- ----- ----- ----- --------')")
    else
        println(io)
    end
    for r in rows
        ffmt(io, "(I4,3X,A2,F7.3,F7.2,F7.1,5F6.3,F9.1)", year, r.sp == 0 ? "--" : rpad(_jsp(s.coef, r.sp), 2), r.viab, met ? r.ba * FT2PACRE_TO_M2PHA : r.ba, met ? r.tpa / ACRE_TO_HA : r.tpa,
             r.mort1, r.mort2, r.gmult, r.sitgm, r.mxden, met ? r.potestab / ACRE_TO_HA : r.potestab)
    end
    return
end

"The reports after the ACTIVITY SUMMARY, in FVS's order (fvs.f:307-329)."
function mr_tables!(s)
    _mrep(s) === nothing && return
    if dbg_any(s) && !s.control.fatal                                    # MAIN's SVOUT comes before ESOUT (fvs.f:463)
        svs_end!(s); _mrep(s).e[:tr_svsend] = true
    end
    mr_esout!(s)
    mr_fire_tables!(s)          # (GENPRT itself runs after COVER's and the insects' tables: `mr_genprt!` in simulate.jl)
    return
end
