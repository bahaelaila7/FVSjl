# =============================================================================
# ppe_master.jl — the PPE MASTER keyword file (ppbase/src/ppin.f, the historical bc6e2377^ tree).
#
# A PPE run is driven by one master keyfile: ADDSTAND blocks (each a complete single-stand keyword
# set through PROCESS, read by INSTND → INITRE), landscape keywords (AREALOCS, BMPPIN…END, …),
# PROJECT and STOP. `ppe_read_master` reads the subset the WWPB landscape needs:
#   ADDSTAND … PROCESS   → one member stand (its keyword text + stand id; INSTND → GPADSD(ISTND),
#                          instnd.f:55, appends the stand to every OPEN global-option list)
#   AREALOCS             → SPLARD (splard.f) stand location/area records through -999
#   BMPPIN … END         → kw_bmppin! (wwpb/bmppin.f)
#   PROJECT / STOP       → end of the master keyword stream
# Any other ppin.f master keyword is reported as unsupported (not silently ignored).
# =============================================================================

"""One SPLARD stand location/area record (splard.f): id, X/Y location and area (−99999 = blank)."""
struct PPELocRec
    id::String
    x::Float32
    y::Float32
    area::Float32
end

"""The parsed PPE master keyfile."""
struct PPEMaster
    stand_texts::Vector{String}     # per stand: the ADDSTAND block (through PROCESS)
    stand_ids::Vector{String}       # per stand: the 26-char STDIDENT id (blank when absent)
    locs::Vector{PPELocRec}         # AREALOCS records
    wwpb::Union{Nothing,WwpbPpe}    # BMPPIN state (nothing when no BMPPIN block)
    dumps::Vector{String}           # the bmpdmp.f-format state dump after each BMPPIN block
    project::Bool                   # PROJECT seen
end

# STDIDENT's stand id (kw_stdident!, initre.f option 15): the first blank-delimited token of the
# next record's first 26 columns.
function _ppe_stdident_id(record::AbstractString)
    rec = rpad(record, 250)[1:250]
    i1 = findfirst(c -> c != ' ', rec[1:26])
    i1 === nothing && return " "^26
    i2 = min(something(findnext(==(' '), rec, i1), 27), 27)
    return rpad(rec[i1:min(i2, 26)], 26)[1:26]
end

# SPLARD (splard.f): READ(INPUT,'(A26,T29,3F10.0,T29,3A10)') ID,XL,YL,A,CXL,CYL,CA until -999.
# DMULT/AMULT (AREALOCS fields) scale location/area (<=0 ⇒ 1).
function _ppe_splard!(locs::Vector{PPELocRec}, kr::KeywordReader, dmult::Float32, amult::Float32)
    scloc = dmult <= 0 ? 1.0f0 : dmult; scare = amult <= 0 ? 1.0f0 : amult
    while !eof(kr.io)
        line = readline(kr.io); kr.record_count += 1
        id = _wwpb_col(line, 1, 26)
        occursin("-999", id) && return locs
        id == " "^26 && continue
        cx = _wwpb_col(line, 29, 10); cy = _wwpb_col(line, 39, 10); ca = _wwpb_col(line, 49, 10)
        xl = Float32(_wwpb_fnum(cx, 0)); yl = Float32(_wwpb_fnum(cy, 0)); a = Float32(_wwpb_fnum(ca, 0))
        x, y = (strip(cx) != "" && strip(cy) != "") ? (xl * scloc, yl * scloc) : (-99999.0f0, -99999.0f0)
        ar = strip(ca) != "" ? a * scare : -99999.0f0
        push!(locs, PPELocRec(id, x, y, ar))
    end
    return locs
end

"""
    ppe_read_master(path; dump=false) -> PPEMaster

Read a PPE master keyfile (ppin.f). With `dump=true` the BMPPIN state is serialized after every
BMPPIN block in the bmpdmp.f format (the parse-validation oracle, test/fixtures/wwpb_ppin).
"""
function ppe_read_master(path::AbstractString; dump::Bool = false)
    kr = KeywordReader(IOBuffer(replace(read(path, String), "\r\n" => "\n", "\r" => "\n")), 0, false)
    texts = String[]; ids = String[]; locs = PPELocRec[]; dumps = String[]
    p = nothing; project = false; ncall = 0
    while true
        r = read_keyword!(kr)
        (r.status == KW_EOF || r.status == KW_STOP) && break
        k = strip(r.name)
        isempty(k) && continue
        if k == "ADDSTAND"
            buf = IOBuffer(); id = " "^26; prev_stdident = false
            while !eof(kr.io)
                line = readline(kr.io); kr.record_count += 1
                prev_stdident && (id = _ppe_stdident_id(line))
                head = uppercase(rpad(first(line, 8), 8))
                prev_stdident = head == "STDIDENT"
                println(buf, line)
                head == "PROCESS " && break
            end
            push!(texts, String(take!(buf))); push!(ids, id)
            p === nothing || gp_adsd!(p.gp, length(texts))          # instnd.f:55 GPADSD(ISTND)
        elseif k == "AREALOCS"
            _ppe_splard!(locs, kr, r.present[2] ? r.values[2] : 0.0f0, r.present[3] ? r.values[3] : 0.0f0)
        elseif k == "BMPPIN"
            p === nothing && (p = wwpb_ppe_init(BlueMountains()))
            kw_bmppin!(p, kr; stdids = copy(ids))
            ncall += 1
            dump && push!(dumps, sprint(io -> wwpb_ppin_dump(io, p, ncall)))
        elseif k == "PROJECT"
            project = true
            break
        else
            error("PPE master keyfile: keyword $k is not supported by the FVSjl PPE reader (ppin.f)")
        end
    end
    return PPEMaster(texts, ids, locs, p, dumps, project)
end
