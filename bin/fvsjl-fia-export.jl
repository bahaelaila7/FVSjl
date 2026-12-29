#!/usr/bin/env julia
# =============================================================================
# fvsjl-fia-export.jl — export FVS-ready FIA plots to standalone stand files.
#
# Given a "FVS-ready" FIA SQLite database (the FVS_STANDINIT_COND / FVS_TREEINIT_COND
# tables, e.g. SQLITE_FIADB_ENTIRE.db) and one or more stand CNs, write for EACH CN a
# self-contained keyword file + tree file that runs standalone (no database needed):
#
#   <outdir>/<CN>.key + <CN>.tre     (legacy fixed-column)   — the default
#   <outdir>/<CN>.yaml + <CN>.csv    (modern readable)       — with --format yaml
#
# The stand's setup cards (STDIDENT / STDINFO / DESIGN / SITECODE / INVYEAR / GROWTH /
# NUMCYCLE) are materialized from the FVS_STANDINIT_COND columns — the SAME fields the
# native reader (`apply_fia_stand!`) consumes, so a re-read reproduces the stand state.
# The tree records come straight from FVS_TREEINIT_COND. The result is portable: it runs
# with `bin/fvsjl-run.jl <CN>.key` (or `.yaml`) with no SQLite dependency, and converts
# with `bin/fvsjl-translate.jl` like any other stand file.
#
# Usage:
#   julia --project bin/fvsjl-fia-export.jl <fia.db> <CN | @cnfile | CN1,CN2,…> [outdir] \
#         [--variant CODE] [--format key|yaml] [--numcycle N] [--validate]
#
#   <cnfile>     a file with one CN per line (blank lines / # comments ignored). A leading
#                '@' marks a file; a bare comma-separated list is also accepted.
#   outdir       output directory (created; default '.').
#   --variant    the variant to use for all stands. Default: the one the database gives for each stand (column VARIANT).
#                Written into the .yaml header; a .key carries no variant (pass --variant to fvsjl-run to run it).
#   --format     key (default; .key + .tre) or yaml (.yaml + .csv).
#   --numcycle   NUMCYCLE cycles to write into each stand (default 10).
#   --validate   after writing, run each exported stand AND the same CN via a DATABASE
#                reader, and report whether their .sum rows match (a faithfulness check).
# =============================================================================
using FVSjl
import SQLite, DBInterface

const STANDSQL = "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = :cn"
const TREESQL  = "SELECT * FROM FVS_TREEINIT_COND  WHERE STAND_CN = :cn"

# The FVS-ready master (e.g. SQLITE_FIADB_ENTIRE.db, ~1.5M rows) has NO index on STAND_CN,
# so a per-CN `WHERE STAND_CN=…` full-scans a huge table. Build a small in-memory working
# copy of ONLY the requested CNs, INDEXED — one scan of the master, then O(log n) lookups.
# The master is ATTACHed read-only and never modified.
function indexed_workset(dbpath, cns)
    inlist = join(["'" * replace(c, "'"=>"''") * "'" for c in cns], ",")
    mem = SQLite.DB()                                        # in-memory
    DBInterface.execute(mem, "ATTACH DATABASE 'file:$(dbpath)?mode=ro&immutable=1' AS m")
    for tbl in ("FVS_STANDINIT_COND", "FVS_TREEINIT_COND")
        DBInterface.execute(mem, "CREATE TABLE $tbl AS SELECT * FROM m.$tbl WHERE STAND_CN IN ($inlist)")
        DBInterface.execute(mem, "CREATE INDEX ix_$tbl ON $tbl(STAND_CN)")
    end
    DBInterface.execute(mem, "DETACH DATABASE m")
    return mem
end

# ---- small helpers over a raw SQLite row (uppercase-keyed Dict) --------------
_present(d, k) = haskey(d, k) && d[k] !== missing && d[k] !== nothing
_num(d, k, dv=nothing) = _present(d, k) ? d[k] : dv
# Render a numeric field as compact text (FVS free-reads inside the 10-col field, so an
# integer-valued float is written without a trailing ".0"). Strings pass through.
function _ftext(x)
    x === nothing && return ""
    x isa AbstractString && return strip(x)
    xf = Float64(x)
    isinteger(xf) && return string(Int(round(xf)))
    t = string(Float32(xf)); digits = 7
    while length(t) > 10 && digits > 0                       # a field of a card has ten columns; a longer number would move those after it
        digits -= 1; t = string(round(xf; digits))
    end
    return t
end

# Open the master DB READ-ONLY (never write/journal the source), fetch a row Dict.
function _rows(db, sql, cn)
    out = Dict{String,Any}[]
    for r in DBInterface.execute(db, sql, (cn = cn,))
        push!(out, Dict{String,Any}(uppercase(String(k)) => v for (k, v) in pairs(r)))
    end
    out
end

# card(name; f1=…, f2=…) → a KeywordRecord with the given 1-based fields set.
function card(name; kwargs...)
    fld = Dict{Int,String}()
    for (k, v) in kwargs
        v === nothing && continue
        t = _ftext(v); isempty(t) && continue
        fld[parse(Int, String(k)[2:end])] = t   # keys look like :f1, :f2, …
    end
    FVSjl._sem_card(uppercase(name), fld)
end
raw(t) = FVSjl._raw_record(String(t))

"The variant's own letters for a species code of the database: a number on a card is a place in the variant's list, not an FIA code."
function site_species(var, code::AbstractString)
    s = StandState(var); load_species_coefficients!(s, var); c = uppercase(strip(FVSjl._fia_spcode(code))); same(a) = lstrip(strip(a), '0') == lstrip(c, '0') && !isempty(strip(a))
    k = findfirst(j -> same(s.species.alpha[j]) || same(s.species.fia[j]) || same(s.species.plants[j]), 1:FVSjl.nspecies(var))
    return k === nothing ? nothing : strip(s.species.alpha[k])
end

# ---- build the setup keyword records from a FVS_STANDINIT_COND row -----------
function stand_setup_records(d::Dict{String,Any}, cn::AbstractString, var; numcycle::Int)
    recs = KeywordRecord[]
    push!(recs, card("STDIDENT")); push!(recs, raw(cn))

    # LOCATION (KODFOR): direct, else REGION*100+FOREST (mirrors apply_fia_stand!).
    loc = _num(d, "LOCATION", 0)
    if (loc === nothing || Int(loc) == 0) && _present(d, "REGION")
        loc = Int(_num(d, "REGION", 0)) * 100 + Int(_num(d, "FOREST", 0))
    end
    # ELEVATION in hundreds of ft; ELEVFT is feet ⇒ /100.
    elev = _present(d, "ELEVATION") ? _num(d, "ELEVATION") :
           (_present(d, "ELEVFT") ? Float64(_num(d, "ELEVFT", 0)) / 100 : nothing)
    # The cards of BC and ON take metres (metric/vbase/initre.f: ARRAY(6)*MtoFT/100); a column ELEVATION is in metres there already.
    var isa Union{BritishColumbia,FVSjl.Ontario} && !_present(d, "ELEVATION") && elev !== nothing && (elev = round(elev * 100 / 3.28084; digits = 2))
    hab = _num(d, var isa Union{Southern,BritishColumbia} && _present(d, "ECOREGION") ? "ECOREGION" : "PV_CODE")
    # BC writes its zone, for example KAM-IDFxh2/01, over fields 1 and 2 (canada/bc/initre.f: KARD(1)//KARD(2)).
    bec = var isa BritishColumbia && hab isa AbstractString ? rpad(strip(hab), 20)[1:20] : nothing
    push!(recs, card("STDINFO";
        f1 = bec !== nothing ? bec[1:10] : (loc === nothing || Int(loc) == 0) ? nothing : Int(loc),   # forest_code
        f2 = bec !== nothing ? bec[11:20] : hab,                        # habitat type; ecological unit in SN
        f3 = _num(d, "AGE"),                                            # stand_age
        f4 = _num(d, "ASPECT"),                                         # aspect (deg)
        f5 = _num(d, "SLOPE"),                                          # slope (%)
        f6 = elev,                                                      # elevation (100 ft)
        f7 = _num(d, "PV_REF_CODE"),                                    # the list from which the habitat code is
        f8 = var isa BritishColumbia ? nothing : _num(d, "ECOREGION"), f9 = _num(d, "STDORGCD")))           # ecoregion; planted or natural
    if _present(d, "LATITUDE") || _present(d, "LONGITUDE")
        push!(recs, card("LOCATE"; f1 = _num(d, "LATITUDE"), f2 = _num(d, "LONGITUDE"), f3 = _num(d, "STATE"), f4 = _num(d, "COUNTY")))
    end

    # DESIGN card: BAF / FPA / BRK / IPTINV / NONSTK / SAMWT / GROSPC.
    push!(recs, card("DESIGN";
        f1 = _num(d, "BASAL_AREA_FACTOR"),
        f2 = _num(d, "INV_PLOT_SIZE"),
        f3 = _num(d, "BRK_DBH"),
        f4 = _num(d, "NUM_PLOTS"),
        f5 = _num(d, "NONSTK_PLOTS"),
        f6 = _num(d, "SAM_WT"),
        f7 = _num(d, "STK_PCNT")))

    # SITECODE: site species (field 1) + site index (field 2).
    if _present(d, "SITE_INDEX")
        push!(recs, card("SITECODE";
            f1 = _present(d, "SITE_SPECIES") ? site_species(var, string(d["SITE_SPECIES"])) : 0,
            f2 = _num(d, "SITE_INDEX")))
    end

    _present(d, "INV_YEAR") && push!(recs, card("INVYEAR"; f1 = _num(d, "INV_YEAR")))

    # GROWTH card (IDG/FINT/IHTG/FINTH/FINTM) when the DB carries measured-growth setup.
    if _present(d, "DG_TRANS") || _present(d, "DG_MEASURE")
        push!(recs, card("GROWTH";
            f1 = _num(d, "DG_TRANS", 0),  f2 = _num(d, "DG_MEASURE", 5),
            f3 = _num(d, "HTG_TRANS", 0), f4 = _num(d, "HTG_MEASURE", 5),
            f5 = _num(d, "MORT_MEASURE", 5)))
    end

    _present(d, "MAX_BA")  && push!(recs, card("BAMAX";  f1 = _num(d, "MAX_BA")))
    _present(d, "MAX_SDI") && push!(recs, card("SDIMAX"; f2 = _num(d, "MAX_SDI")))
    push!(recs, card("NUMCYCLE"; f1 = numcycle))
    push!(recs, card("ECHOSUM"))
    push!(recs, card("TREEDATA"; f2 = 2))                    # with the slope and aspect of the sample plots
    push!(recs, card("PROCESS")); push!(recs, card("STOP"))
    return recs
end

# ---- resolve the CN list from the positional argument -----------------------
function cn_list(arg::AbstractString)
    if startswith(arg, "@") || (!occursin(',', arg) && isfile(arg))    # a long list is no file name
        path = startswith(arg, "@") ? arg[2:end] : arg
        return [strip(l) for l in eachline(path)
                if !isempty(strip(l)) && !startswith(strip(l), "#")]
    end
    return [strip(x) for x in split(arg, ",") if !isempty(strip(x))]
end

function main(args)
    pos = String[]; variant = nothing; fmt = "key"; numcycle = 10; validate = false
    i = 1
    while i <= length(args)
        a = args[i]
        if     a == "--variant";  variant = args[i+1]; i += 2
        elseif a == "--format";   fmt = lowercase(args[i+1]); i += 2
        elseif a == "--numcycle"; numcycle = parse(Int, args[i+1]); i += 2
        elseif a == "--validate"; validate = true; i += 1
        elseif startswith(a, "--variant=");  variant = split(a,"=",limit=2)[2]; i += 1
        elseif startswith(a, "--format=");   fmt = lowercase(split(a,"=",limit=2)[2]); i += 1
        elseif startswith(a, "--numcycle="); numcycle = parse(Int, split(a,"=",limit=2)[2]); i += 1
        else push!(pos, a); i += 1
        end
    end
    if length(pos) < 2
        println(stderr, "usage: fvsjl-fia-export <fia.db> <CN|@cnfile|CN1,CN2,…> [outdir] " *
                        "[--variant CODE] [--format key|yaml] [--numcycle N] [--validate]")
        return 1
    end
    dbpath = pos[1]; cns = cn_list(pos[2]); outdir = length(pos) >= 3 ? pos[3] : "."
    isfile(dbpath) || (println(stderr, "error: no such database: $dbpath"); return 1)
    fmt in ("key", "yaml") || (println(stderr, "error: --format must be key or yaml"); return 1)
    mkpath(outdir)
    keyext = fmt == "yaml" ? ".yaml" : ".key"

    # Build a small INDEXED in-memory working set for the requested CNs (fast on the
    # unindexed master; the master is opened read-only and never modified).
    db = indexed_workset(dbpath, cns)
    nok = 0; nskip = 0; nbad = 0; missing_in_files = Dict{String,Int}()
    try
        for cn in cns
            srows = _rows(db, STANDSQL, cn)
            if isempty(srows); println(stderr, "skip $cn: no FVS_STANDINIT_COND row"); nskip += 1; continue; end
            code = something(variant, _num(srows[1], "VARIANT"), Some(nothing))
            code === nothing && (println(stderr, "skip $cn: the database gives no variant; name one with --variant"); nskip += 1; continue)
            code = uppercase(strip(string(code))); var = variant_from_code(code)
            trows = _rows(db, TREESQL, cn)
            recs  = stand_setup_records(srows[1], cn, var; numcycle = numcycle)
            trees = FVSjl.fia_tree_records(trows)       # as the engine reads them
            keyp  = joinpath(outdir, cn * keyext)
            treep = joinpath(outdir, cn * (fmt == "yaml" ? ".csv" : ".tre"))
            if fmt == "yaml"
                write_keywords_yaml(recs, keyp)
                # Make the .yaml self-describing: prepend a top-level `variant:` the reader
                # (yaml_variant_code) picks up, so it runs as this variant without a --variant flag.
                write(keyp, "variant: $code\n" * read(keyp, String))
                write_trees_csv(trees, treep)
            else
                tf = FVSjl.tree_format_for(trees)                       # crown percent and exact diameters need the wide layout
                k = findfirst(r -> strip(r.name) == "TREEDATA", recs); splice!(recs, k:k-1, FVSjl._treefmt_records(tf))
                write_keyfile(recs, keyp); write_tree_file(trees, treep; fmt = tf)
            end
            nok += 1
            println("wrote $keyp  ($code, $(length(trees)) trees → $treep)")

            gone = [k for k in sort(collect(keys(srows[1]))) if (startswith(k, "FUEL_") || k in ("PHOTO_REF", "PHOTO_CODE", "FOREST_TYPE", "MODEL_TYPE")) && _present(srows[1], k)]
            append!(gone, [k for k in ("CULL", "DECAYCD", "WDLND_STEMS") if any(t -> _present(t, k) && something(FVSjl._fia_num(t[k]), 0) != 0, trows)])
            # GROWTH does not set the period for the calibration of the height growth of small trees, which stays 5 years (initre.f option 13); the database does.
            _present(srows[1], "HTG_MEASURE") && something(FVSjl._fia_num(srows[1]["HTG_MEASURE"]), 5) != 5 && push!(gone, "HTG_MEASURE (small trees)")
            foreach(k -> missing_in_files[k] = get(missing_in_files, k, 0) + 1, gone)

            if validate                                     # the files against the database reader, line by line
                a = _sum_rows(try FVSjl.run_keyfile(keyp; variant = var) catch e; "ERR:$e" end)
                tmp = tempname() * ".key"; write(tmp, _dbreader_key(cn, dbpath))
                b = _sum_rows(try FVSjl.run_keyfile(tmp; variant = var) catch e; "ERR:$e" end)
                rm(tmp; force = true)
                n = count(k -> get(a, k, nothing) == get(b, k, nothing), 1:max(length(a), length(b)))
                if !isempty(a) && n == length(a) == length(b)
                    println("  validate $cn: all $n lines of the summary are the same as from the database")
                else
                    k = findfirst(k -> get(a, k, nothing) != get(b, k, nothing), 1:max(length(a), length(b), 1))
                    println("  validate $cn: DIFFERENT, $n of $(length(b)) lines are the same; first difference\n    files     ", get(a, k, "(none)"), "\n    database  ", get(b, k, "(none)")); nbad += 1
                end
            end
        end
    finally
        SQLite.close(db)
    end
    isempty(missing_in_files) || println("not in the files, because they have no place for them (number of stands): ", join(("$k $n" for (k, n) in sort(collect(missing_in_files))), ", "))
    println(stderr, "exported $nok stand(s) to $outdir/ ($nskip skipped" *
                    (validate ? ", $nbad validation mismatches" : "") * ")")
    return nbad == 0 ? 0 : 2
end

# .sum data rows (year-prefixed) from a run's text output, for the --validate compare.
_sum_rows(txt) = txt isa AbstractString && !startswith(txt, "ERR") ?
    [l for l in split(txt, '\n') if (length(l) >= 4 && (y = tryparse(Int, l[1:4]);
                                     y !== nothing && 1000 <= y <= 3000))] : String[]

# A keyfile that reads the one CN straight from the FIA DB via the DATABASE block.
_dbreader_key(cn, dbpath) = """
STDIDENT
$cn
DATABASE
DSNin
$dbpath
StandSQL
SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'
EndSQL
TreeSQL
SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'
EndSQL
END
NUMCYCLE  10
ECHOSUM
PROCESS
STOP
"""

abspath(PROGRAM_FILE) == @__FILE__() && exit(main(ARGS))
