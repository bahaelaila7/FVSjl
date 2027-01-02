# =============================================================================
# treedata.jl — reading tree-data (.tre) records
#
# Ported from: base/intree.f  (the FORTRAN-format machinery + record parse).
#
# Tree records are fixed-column text whose layout is given by a Fortran FORMAT
# string (TREFMT). We (1) parse that FORMAT string into a list of column fields,
# then (2) slice each data line by those fields. Both steps are pure functions —
# no globals, no I/O — so they unit-test trivially against Oracle A.
#
# The default Southern layout (sn/blkdat.f) is:
#   (I4,T1,I7,F6.0,I1,A3,F4.1,F3.1,2F3.0,F4.1,I1,3(I2,I2),2I1,I2,2I3,2I1,F3.0)
# Note the `T1` tab: I4 reads cols 1-4, then the column pointer resets to 1 and I7
# reads cols 1-7 — i.e. the id field overlaps the plot field. This is intentional
# in FVS and the parser reproduces it.
# =============================================================================

"Default Southern-variant tree-record FORMAT string (sn/blkdat.f)."
const DEFAULT_TREE_FORMAT =
    "(I4,T1,I7,F6.0,I1,A3,F4.1,F3.1,2F3.0,F4.1,I1,3(I2,I2),2I1,I2,2I3,2I1,F3.0)"

"A layout with room for every value, for trees that do not fit `DEFAULT_TREE_FORMAT` (see `tree_format_for`)."
const WIDE_TREE_FORMAT =
    "(I6,I9,F13.0,I2,1X,A8,5F11.0,I4,6I6,I3,I3,5I6,F8.0)"

"One column field extracted from a Fortran FORMAT string."
struct FormatField
    col1::Int        # first column (1-based, inclusive)
    col2::Int        # last column (inclusive)
    kind::Symbol     # :int | :float | :string
    decimals::Int    # implied decimal places (F descriptor) when text has no '.'
end

# Split a FORMAT body on top-level commas (not inside parens).
function _split_format(s::AbstractString)
    toks = String[]; depth = 0; start = 1
    for (i, c) in enumerate(s)
        if c == '('; depth += 1
        elseif c == ')'; depth -= 1
        elseif c == ',' && depth == 0
            push!(toks, s[start:i-1]); start = i + 1
        end
    end
    push!(toks, s[start:end])
    return toks
end

function _expand_format!(fields::Vector{FormatField}, s::AbstractString, col::Base.RefValue{Int})
    for tok in _split_format(s)
        tok = strip(tok)
        isempty(tok) && continue
        up = uppercase(tok)
        if (m = match(r"^(\d+)\((.+)\)$", tok)) !== nothing      # repeated group  n(...)
            for _ in 1:parse(Int, m.captures[1])
                _expand_format!(fields, m.captures[2], col)
            end
        elseif (m = match(r"^(\d+)([IFA])(.*)$", up)) !== nothing # repeated descriptor nXw
            for _ in 1:parse(Int, m.captures[1])
                _single_format!(fields, m.captures[2] * m.captures[3], col)
            end
        elseif (m = match(r"^(\d+)X$", up)) !== nothing           # nX: skip n columns
            col[] += parse(Int, m.captures[1])
        else
            _single_format!(fields, up, col)
        end
    end
end

function _single_format!(fields::Vector{FormatField}, tok::AbstractString, col::Base.RefValue{Int})
    if startswith(tok, "T")            # tab — set absolute column
        col[] = parse(Int, tok[2:end])
    elseif startswith(tok, "I")
        w = parse(Int, tok[2:end])
        push!(fields, FormatField(col[], col[] + w - 1, :int, 0)); col[] += w
    elseif startswith(tok, "F")
        m = match(r"^F(\d+)\.(\d+)$", tok)
        if m !== nothing
            w = parse(Int, m.captures[1]); d = parse(Int, m.captures[2])
            push!(fields, FormatField(col[], col[] + w - 1, :float, d)); col[] += w
        end
    elseif startswith(tok, "A")
        w = parse(Int, tok[2:end])
        push!(fields, FormatField(col[], col[] + w - 1, :string, 0)); col[] += w
    elseif startswith(tok, "X")        # horizontal skip
        col[] += length(tok) > 1 ? parse(Int, tok[2:end]) : 1
    end
end

"""
    parse_tree_format(fmt) -> Vector{FormatField}

Parse a Fortran FORMAT string into ordered column fields. Pure.
"""
function parse_tree_format(fmt::AbstractString)
    s = strip(fmt)
    if !isempty(s) && s[1] == '('       # strip the outer parens
        depth = 0
        for (i, c) in enumerate(s)
            c == '(' && (depth += 1)
            c == ')' && (depth -= 1)
            if depth == 0
                s = strip(s[2:i-1]); break
            end
        end
    end
    fields = FormatField[]
    _expand_format!(fields, s, Ref(1))
    return fields
end

# --- field extractors (Fortran implied-decimal semantics for F) ---------------
# intree.f:185 `READ (RECORD,TREFMT)` is an internal READ with the default BLANK='NULL': blanks INSIDE a numeric field
# are ignored, not a parse error. FVS's default TREEFMT reads IDTREE as `T1,I7` over the plot+tree columns, so a
# record "   1  3 ..." has IDTREE 13 (live FVS_TreeList TreeId '13'); jl's strict parse gave 0.
@inline _bn(s::AbstractString) = occursin(' ', s) ? replace(s, ' ' => "") : s

@inline function _field_int(rec::AbstractString, f::FormatField)::Int32
    f.col1 > length(rec) && return Int32(0)
    s = _bn(strip(rec[f.col1:min(f.col2, length(rec))]))
    isempty(s) && return Int32(0)
    v = tryparse(Int32, s); v === nothing ? Int32(0) : v
end

"A number as Fortran reads it in an F field (1.5, 1.5D2, 1.5+2, a sign or a point alone is 0), or `nothing`."
function _fortran_real(s::AbstractString)
    m = match(r"^([+-]?)(\d*\.?\d*)(?:[EeDdQq]?([+-]?\d+))?$", s)
    (m === nothing || isempty(s) || isempty(m[2]) && m[3] !== nothing) && return nothing
    return parse(Float32, string(m[1], m[2] in ("", ".") ? "0" : m[2], "e", something(m[3], "0")))
end

@inline function _field_float(rec::AbstractString, f::FormatField)::Float32
    f.col1 > length(rec) && return 0.0f0
    s = _bn(strip(rec[f.col1:min(f.col2, length(rec))]))
    isempty(s) && return 0.0f0
    v = something(tryparse(Float32, s), _fortran_real(s), 0f0)
    # explicit decimal point overrides the format's implied decimals
    (occursin('.', s) || f.decimals == 0) ? v : v / Float32(10.0^f.decimals)
end

@inline function _field_str(rec::AbstractString, f::FormatField, width::Int)::String
    f.col1 > length(rec) && return " "^width
    rpad(strip(rec[f.col1:min(f.col2, length(rec))]), width)
end

"""
    TreeRecord

One parsed tree-data record, with readable field names (Fortran name in comment).
`species_code` is the raw 8-char species text (alpha/FIA/PLANTS) — it is resolved
to a species index later, in INTREE, against the variant's species tables.
"""
struct TreeRecord
    plot::Int32              # point/plot number              (ITREI)
    id::Int32                # tree id                        (IDTREE)
    tpa::Float32             # trees per acre                 (PROB)
    history::Int32           # history/status code            (ITH)
    species_code::String     # raw species text (8 wide)      (CSPI)
    dbh::Float32             # diameter breast height         (DBH)
    diam_growth::Float32     # measured diameter growth       (DG)
    height::Float32          # total height                   (HT)
    top_height::Float32      # height to top (broken/dead)    (THT)
    ht_growth::Float32       # measured height growth         (HTG)
    crown_pct::Int32         # crown ratio percent            (ICR)
    damage::NTuple{6,Int32}  # 3 damage-agent/severity pairs  (IDAMCD)
    mort_code::Int32         # mortality code                 (IMC1)
    cut_code::Int32          # cut/removal code               (KUTKOD)
    plot_vars::NTuple{5,Int32} # plot site data: slope, aspect, habitat, topographic position, site prep (IPVARS; intree.f:113)
    birth_age::Float32       # age at birth, if supplied      (ABIRTH)
    cull::Float32            # percent cull (DB CULL column)  (CULL)
    decay::Int32             # decay class (DB DECAYCD)       (DECAYCD)
    wdld_stems::Int32        # woodland stems (DB WDLND_STEMS) (WDLDSTEM)
    has_age::Bool            # the record has an age (LBIRTH): in a tree file one above 0 (intree.f:190-195), in a database any that is not empty (dbstreesin.f:209-213)
end
# The tree-file / CSV / ORGANON readers carry no CULL/DECAYCD/WDLND_STEMS: dbstreesin.f zeroes them (RCULL=0, …) and only
# a DATABASE tree table fills them.
TreeRecord(plot, id, tpa, history, species_code, dbh, diam_growth, height, top_height, ht_growth, crown_pct, damage,
           mort_code, cut_code, plot_vars, birth_age) =
    TreeRecord(plot, id, tpa, history, species_code, dbh, diam_growth, height, top_height, ht_growth, crown_pct, damage,
               mort_code, cut_code, plot_vars, birth_age, 0f0, Int32(0), Int32(0), birth_age > 0f0)

"Text where a number belongs ends the run, as in FVS (Fortran: Bad value during integer read). Mostly TREEFMT does not fit the file."
function _check_number(rec::AbstractString, f::FormatField)
    f.kind === :string && return
    s = _bn(strip(rec[f.col1:min(f.col2, length(rec))]))
    ok = isempty(s) || (f.kind === :int ? tryparse(Int32, s) !== nothing : _fortran_real(s) !== nothing)
    ok || error("tree record \"$(rstrip(rec))\": \"$s\" in columns $(f.col1)-$(f.col2) is not $(f.kind === :int ? "a whole" : "a") number. Does TREEFMT fit the tree file?")
    return
end

"""
    parse_tree_record(fields, line) -> TreeRecord | nothing

Slice one tree-data `line` using pre-parsed `fields`. Returns `nothing` if the
format yields too few fields, and ends with an error at text where a number belongs. Field order matches intree.f lines 185-188.
"""
function parse_tree_record(fields::Vector{FormatField}, line::AbstractString)
    nf = length(fields)
    nf == 0 && return nothing
    maxcol = maximum(f.col2 for f in fields)
    rec = rpad(line, max(maxcol, 80))
    for f in fields; _check_number(rec, f); end
    fi(n) = _field_int(rec, fields[n])
    ff(n) = _field_float(rec, fields[n])
    return TreeRecord(
        fi(1), fi(2), ff(3), fi(4), _field_str(rec, fields[5], 8),
        ff(6), ff(7), ff(8), ff(9), ff(10), fi(11),
        (fi(12), fi(13), fi(14), fi(15), fi(16), fi(17)),
        fi(18), fi(19),
        (fi(20), fi(21), fi(22), fi(23), fi(24)),
        nf >= 25 ? ff(25) : 0.0f0,
    )
end

"Parse every line of a `.tre` file using `fmt` (defaults to the SN layout)."
function read_tree_file(path::AbstractString; fmt::AbstractString = DEFAULT_TREE_FORMAT)
    fields = parse_tree_format(fmt)
    recs = TreeRecord[]
    for line in eachline(path)
        startswith(line, '*') && continue
        r = parse_tree_record(fields, line)
        r === nothing || push!(recs, r)
    end
    return recs
end

# The 25 record fields in FORMAT order (intree.f:185-188), matching `parse_tree_record`.
_tree_field_values(r::TreeRecord) = (
    r.plot, r.id, r.tpa, r.history, r.species_code, r.dbh, r.diam_growth, r.height,
    r.top_height, r.ht_growth, r.crown_pct, r.damage..., r.mort_code, r.cut_code,
    r.plot_vars..., r.birth_age,
)

# Render one field value to text. Floats use Fortran implied decimals (no point,
# value×10^d) so the reader recovers them exactly; ints/floats are digit strings,
# strings are the (trimmed) text. Returns "" to skip placement (string at col1).
function _tree_field_text(f::FormatField, val)::String
    if f.kind == :string
        w = f.col2 - f.col1 + 1
        return first(rpad(strip(string(val)), w), w)
    elseif f.kind == :int
        return string(round(Int, val))
    else
        t = string(Float32(val))                                     # with its decimal point, as short as it reads back exactly, in fields without implied decimals
        f.decimals == 0 && !isinteger(val) && length(t) <= f.col2 - f.col1 + 1 && return t
        return string(round(Int, Float64(val) * 10.0^f.decimals))   # implied-decimal integer
    end
end

"""
    tree_format_for(records) -> String

The layout in which the trees can be written without losing anything: `DEFAULT_TREE_FORMAT`, FVS's own, or `WIDE_TREE_FORMAT`. The usual one
has one column for the crown (a class, not percent), one decimal for the diameter, and the same columns for plot and tree number.
A keyword file whose trees are in the wide layout needs a TREEFMT card, which `convert_yaml_to_key` writes.
"""
tree_format_for(records::AbstractVector{TreeRecord})::String = tree_file_keeps(records, DEFAULT_TREE_FORMAT) ? DEFAULT_TREE_FORMAT : WIDE_TREE_FORMAT

"Whether trees written in FORMAT `fmt` are read back as they were."
function tree_file_keeps(records::AbstractVector{TreeRecord}, fmt::AbstractString)::Bool
    p = tempname()
    try
        back = read_tree_file(write_tree_file(records, p; fmt = fmt); fmt = fmt); same(a, b) = a == b || a isa AbstractString && strip(a) == strip(b)
        return length(back) == length(records) && all(all(same.(_tree_field_values(a), _tree_field_values(b))) for (a, b) in zip(records, back))
    finally
        rm(p; force = true)
    end
end

"""
    write_tree_file(records, path; fmt=DEFAULT_TREE_FORMAT) -> path

Write tree records back to a legacy fixed-column `.tre` file using FORMAT `fmt`. Each
field is placed at its FORMAT column span; floats use Fortran implied decimals so
`read_tree_file` recovers the same value. Strings are left-justified at the field start;
numbers are right-justified to the field end — except where fields share a start column
(the SN `I4,T1,I7` plot/id overlap), where the value is anchored to the *narrowest*
overlapping field's end (the column convention FVS uses: a small id sits in the plot's
columns, a full-width id fills the I7). Narrower fields are written last so their value
wins the shared columns. A *semantic* round-trip, like the CSV form; useful for feeding a
CSV-edited stand back to legacy FVS.
"""
function write_tree_file(records::AbstractVector{TreeRecord}, path::AbstractString;
                         fmt::AbstractString = DEFAULT_TREE_FORMAT)
    fields = parse_tree_format(fmt)
    width = isempty(fields) ? 0 : maximum(f.col2 for f in fields)
    # for each field, the smallest col2 among fields sharing its start column (overlap anchor)
    minc2 = [minimum(g.col2 for g in fields if g.col1 == f.col1) for f in fields]
    # write widest-span fields first so the narrower overlapping field's value wins
    order = sortperm(eachindex(fields); by = n -> -(fields[n].col2 - fields[n].col1))
    # plot and tree number that share columns (`I4,T1,I7`)
    shared = length(fields) >= 2 && fields[1].kind == :int && fields[2].kind == :int && fields[1].col1 == fields[2].col1 && fields[1].col2 < fields[2].col2
    open(path, "w") do io
        for r in records
            vals = _tree_field_values(r)
            buf = fill(' ', width)
            for n in order
                n > length(vals) && continue
                f = fields[n]; txt = _tree_field_text(f, vals[n])
                isempty(txt) && continue
                if f.kind == :string
                    start = f.col1                                    # left-justified
                else
                    # right-justify (FVS Iw/Fw). A small value nested in a wider overlapping field
                    # anchors to the narrowest-overlap end (minc2 — the id-in-plot convention); a value
                    # that OVERFLOWS that narrow span right-justifies to the field's OWN end (col2)
                    # instead of spilling left. The latter fixes an F-field that shares a start column
                    # with a packed nI1 field (e.g. _TR_SNFMT's T54,7I1 / T60,F3.1 boundary at col 60):
                    # the F3.1 must sit in its own cols, not be pulled under the I1.
                    narrow = minc2[n] - f.col1 + 1
                    redge = length(txt) <= narrow ? minc2[n] : f.col2
                    shared && n == 2 && vals[2] != vals[1] && (redge = f.col2)             # plot, then the tree within it: `   1` `001`
                    start = redge - length(txt) + 1
                end
                for (k, c) in enumerate(txt)
                    col = start + k - 1
                    1 <= col <= width && (buf[col] = c)
                end
            end
            println(io, rstrip(String(buf)))
        end
    end
    return path
end
