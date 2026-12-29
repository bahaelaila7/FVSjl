# =============================================================================
# keyword.jl — reading keyword (.key) records
#
# Ported from: base/keywd.f  (KEYRDR + UPKEY + PARMS handling).
#
# A keyword record is fixed-column text: columns 1-8 are the keyword name, then up
# to 12 ten-column parameter fields (cols 11-130). A field that looks numeric is
# also parsed to a Float32. The reader skips `!`/`*` comment lines, blank lines,
# and `COMMENT ... END` blocks, and recognizes `STOP` and end-of-file.
#
# This is *just* the lexer — what each keyword DOES (dispatch, supplemental data
# lines, keyword blocks) is the init layer's job (C2). The original KEYRDR also
# echoed records to the listing file; that presentation concern is handled by the
# listing writer, not here, so this stays a pure reader.
# =============================================================================

"Number of 10-column parameter fields in a keyword record (cols 11-130)."
const N_KEY_FIELDS = 12

"""
    KeywordStatus

Outcome of reading one record:
  `KW_OK`   — a normal keyword record
  `KW_EOF`  — end of file
  `KW_STOP` — a `STOP` record
  `KW_PARMS`— a record with a PARMS continuation (see `parms_field`)
"""
@enum KeywordStatus KW_OK KW_EOF KW_STOP KW_PARMS

"""
    KeywordRecord

One parsed keyword record. `fields` are the raw 10-char field texts (Fortran KARD),
`values` their numeric parse (ARRAY; 0 when non-numeric), `present` whether each
field is non-blank (LNOTBK). `parms_field` is the 1-based field where a PARMS
continuation begins (only when `status == KW_PARMS`).
"""
struct KeywordRecord
    name::String
    raw::String
    fields::Vector{String}
    values::Vector{Float32}
    present::Vector{Bool}
    nfields::Int
    status::KeywordStatus
    parms_field::Int
end

"Uppercase a keyword name (UPKEY)."
upkey(s::AbstractString) = uppercase(s)

const IREAD = 15             # the keyword file's unit (blkdat.f)

"""
    KeywordReader(io)

Stateful reader over an open keyword file. `record_count` mirrors Fortran IRECNT
(used in error messages / record numbering). `heading_done` mirrors the inverse of
KEYRDR's `lflag` (the "heading printed yet" flag) — it gates a quirk where blank
lines are skipped before the first keyword but returned as blank-name records after.
"""
mutable struct KeywordReader
    io::IO
    record_count::Int
    heading_done::Bool
    # Run-level Fortran unit state (survives across stands like the Fortran units do): `units` = data-set reference
    # numbers bound by OPEN (keyopn.f MYOPEN; CLOSE unbinds), `istdat` = TREEDATA's input unit ISTDAT (initre.f:628,
    # default 2 = the keyfile-base .tre that filopn.f:176 opens).
    units::Dict{Int,String}
    istdat::Int
    unit_pos::Dict{Int,Int}  # lines already read from each unit (REWIND ⇒ 0): PLOTINFO's cards and TREEDATA's records
    # Root-disease COMMON members that rd/rdinit.f (run per stand, initre.f:188) does NOT reset, so a later stand inherits
    # them (MEASURED FVSie_up 4-stand keyfile: stands without BBOUT/INFSIMS still write the beetle table/rows and the
    # inside-center infection file): IBBOUT (rdin.f:2611 BBOUT ⇒ 999; rdbout.f:109 GETLUN keeps it > 0) and ISDOUT
    # (rdin.f:1096-1100, set only by INFSIMS).
    rd_ibbout::Bool
    rd_isdout::Int32
    rd_imcout::Int32          # IMCOUT (rdin.f:2576 SMCOUT; never reset): RDSOUT's Monte-Carlo spread table unit
    # Blister-rust BLOCK DATA (brblkd*.f) that BRINIT does not reset: BRSS (the last BRSEED), ICFMT (CANFMT), ICIN (CANKDATA).
    br_seed::Float64
    br_icfmt::String          # "" = the BLOCK DATA format
    br_icin::Int32            # 0 = the BLOCK DATA unit
    rep_state::Any            # the stand being read, when a main report is written (KEYRDR echoes comments on JOSTND)
    name::String              # CKEYFN, the keyword file's name on the report
    iread::Int                # IREAD, the unit `io` reads: IREAD, or the one ADDFILE or CLOSE named
    icl1::Int                 # ICL1, the unit to go back to at the end of an ADDFILE file (0 = none)
    streams::Dict{Int,IO}     # the units keywords were read from before, each where it stopped
    insect_note::Bool         # LXN_ON (wsbwe/txnote.f): an insect model block of this run has already been read
    bwe_run::Any              # BweRun: what the budworm model keeps from stand to stand
    written::Set{String}      # the files that hold text of this run (unit_write!)
    at_end::Bool              # KEYRDR met the end of `io`: a second one means a keyword block met it first
    josume::Int               # JOSUME (blkdat.f: 13), the unit of the last CHEAPO card that named one; no stand resets it
    jocalb::Int               # JOCALB: AK's and NC's grinit.f do not set it back to 0, so a CALBSTAT card serves the later stands too
    unit_old::Dict{Int,Bool}  # units connected by an OPEN card: its STATUS was not UNKNOWN (gfortran keeps it as the connection's status)
    jostnd::Int               # JOSTND, the unit of the main report (blkdat.f: 16) until a DEBUG card names another; no stand resets it
    dbstk::Any                # COMMON /DBSTK/ (DbStack, debug_trace.jl): GRINIT's DBINIT leaves the names behind ITOP in place
end
KeywordReader(io::IO, record_count::Int, heading_done::Bool) =
    KeywordReader(io, record_count, heading_done, Dict{Int,String}(), 2, Dict{Int,Int}(), false, Int32(0), Int32(0),
                  55329.0, "", Int32(0), nothing, "", IREAD, 0, Dict{Int,IO}(), false, nothing, Set{String}(), false, 13, 0, Dict{Int,Bool}(), 16, nothing)
function KeywordReader(io::IO)
    # Normalize line endings to LF so `readline` works for every style FVS accepts: LF (Unix),
    # CRLF (DOS, e.g. snt01.key), AND CR-only (old Mac, e.g. net01.key — 0 newlines, all CR). Without
    # this a CR-only keyfile reads as one giant line and the whole parse desyncs.
    content = replace(read(io, String), "\r\n" => "\n", "\r" => "\n")
    KeywordReader(IOBuffer(content), 0, false)
end

"""
    unit_reader(kr, unit) -> next!

Sequential formatted READs of `unit` from where the previous reads left it: `next!()` returns the next line, `nothing` at the end
of the file. `path` = the file bound to the unit; an unconnected unit is gfortran's `fort.<unit>`.
"""
function unit_reader(kr::KeywordReader, unit::Int, path::AbstractString = get(kr.units, unit, "fort.$unit"))
    lines = isfile(path) && !(path in kr.written) ? readlines(path) : String[]      # a unit the run has written to stands at its end
    return function ()
        pos = get(kr.unit_pos, unit, 0) + 1
        pos > length(lines) && return nothing
        kr.unit_pos[unit] = pos
        return lines[pos]
    end
end

"""
    switch_input!(kr, unit)

IREAD = `unit`: the next keywords come from that unit, from where its earlier reads stopped.
"""
function switch_input!(kr::KeywordReader, unit::Int)
    unit == kr.iread && return
    kr.streams[kr.iread] = kr.io
    kr.io = get!(kr.streams, unit) do
        next! = unit_reader(kr, unit); b = IOBuffer()
        while (l = next!()) !== nothing; println(b, l); end
        seekstart(b)
    end
    kr.iread = unit; kr.at_end = false
    return
end

@inline _looks_numeric(field::AbstractString) =
    all(c -> isspace(c) || occursin(c, " .+-eE0123456789"), field)

# keyrdr.f:144 `READ (KARD(I),'(G10.0)',ERR=25) ARRAY(I)` — an internal-file READ, so BLANK='NULL': embedded
# blanks are IGNORED ("0      15." reads 15.0, "0      40." reads 40.0 — a value that straddles its 10-column
# slot, e.g. ont01's STDINFO age). Fortran input also takes a signed exponent without the E ("1.5+2" = 150.).
# A malformed field (ERR=25) leaves ARRAY(I)=0 — returned here as `nothing`.
function _g10_read(field::AbstractString)
    t = replace(field, r"\s" => "")
    isempty(t) && return 0f0
    v = tryparse(Float32, t)
    v === nothing || return v
    m = match(r"^([+-]?(?:\d+\.?\d*|\.\d+))([+-]\d+)$", t)
    m === nothing && return nothing
    mant = tryparse(Float32, m.captures[1] * "e" * m.captures[2])
    return mant
end

# Locate a PARMS continuation in cols 11-73; returns the number of leading fields
# (nf) and whether PARMS was found. Mirrors keywd.f:134-161.
function _scan_parms(rec::AbstractString)
    k = 11
    while k <= 73
        seg = rec[k:min(73, length(rec))]
        ip = findfirst(c -> c == 'P' || c == 'p', seg)
        ip === nothing && break
        pos = k + ip - 1
        if pos + 4 <= length(rec) && uppercase(rec[pos:pos+4]) == "PARMS"
            return div(pos - 11, 10), true       # nf, found
        end
        k += ip
    end
    return N_KEY_FIELDS, false
end

"""
    read_keyword!(reader) -> KeywordRecord

Read the next keyword record. Mirrors keywd.f:KEYRDR control flow exactly so the
keyword stream (and IRECNT record numbering) is identical to Fortran:
  * `!` comment lines are always skipped;
  * blank lines (any) are skipped *before* the first keyword (heading phase);
  * after that, `*` comments and space-padded blanks are skipped, but a truly
    empty (length-0) line is returned as a blank-name record;
  * `COMMENT … END` blocks are consumed; `STOP` and EOF are reported.
"""
function read_keyword!(r::KeywordReader; fmin::Bool = false,     # fmin: FMKEYRDR, which echoes COMMENT under NOECHO too
                       ldebug::Union{Nothing,Bool,String} = nothing)     # LDEBUG: INITRE's DEBUG, a value, or the routine that asked DBCHK
    lcom = false                                              # LCOM: a comment line was the last one echoed
    while true
        eof(r.io) && (r.at_end = true; return _record("", "", N_KEY_FIELDS, false, 0, KW_EOF, 0))
        record = readline(r.io)
        r.record_count += 1

        # ! comment — always skipped (keywd.f:56)
        !isempty(record) && record[1] == '!' && continue
        # blank line before the heading is printed (keywd.f:61)
        !r.heading_done && strip(record) == "" && continue

        head8 = upkey(rpad(length(record) >= 8 ? record[1:8] : record, 8))
        # keyrdr.f:55-59: STOP is matched on the FULL 8-char field (TMP=RECORD(1:8), TMP.EQ.'STOP'), NOT a
        # 4-char prefix (that's END, keyrdr.f:92 TMP(1:4)). So "STOPPED"/"STOPxxx" must NOT trigger STOP.
        stop = head8 == "STOP    " && !fmin             # FMKEYRDR does not know STOP: a keyword like any other
        stop && r.heading_done && rpt(r.rep_state, "(/' STOP')")
        stop && return _record("STOP", record, N_KEY_FIELDS, false, 0, KW_STOP, 0)

        # first non-comment, non-heading-blank record prints the heading (keywd.f:76)
        r.heading_done || rpt_options_heading(r.rep_state, r.name)
        r.heading_done = true

        # * comment or space-padded blank (but NOT a length-0 line) — skipped (keywd.f:89)
        if rpt_on(r.rep_state) && (startswith(record, '*') || strip(record) == "")
            lcom || rpt(r.rep_state, "(/)")
            lcom = true
            rpt(r.rep_state, "(T12,A)", isempty(rstrip(record)) ? " " : rstrip(first(record, 250), ' '))
        else
            lcom = false
        end
        !isempty(record) && (record[1] == '*' || strip(record) == "") && continue

        if head8[1:7] == "COMMENT"                       # consume through END (keywd.f:103)
            echo = rpt_on(r.rep_state) && (fmin || rpt_echo(r.rep_state))
            echo && rpt(r.rep_state, "(/A)", head8)
            while !eof(r.io)
                c = readline(r.io); r.record_count += 1
                if uppercase(rpad(length(c) >= 4 ? c[1:4] : c, 4)) == "END "
                    echo && rpt(r.rep_state, "(/A4)", "END ")
                    break
                end
                echo && rpt(r.rep_state, "(T12,A)", rstrip(first(c, 250), ' '))
            end
            continue
        end

        rec = _decode_keyword(record)                    # length-0 → blank-name record
        if rpt_on(r.rep_state)
            _rpt_card!(r.rep_state, r, rec)
            e = _mrep(r.rep_state).e; e[:kw] = (r, rec); e[:raw] = copy(rec.values)
            (ldebug === nothing ? get(e, :debug, false)::Bool : ldebug isa Bool ? ldebug : dbg(r.rep_state, ldebug)) &&
                _kdmp!(r.rep_state)                          # keyrdr.f:168 IF (LDEBUG) CALL KEYDMP
        end
        return rec
    end
end

# Decode a non-comment record into name + fields (keywd.f:133-208).
function _decode_keyword(record::AbstractString)
    # Non-ASCII free-text lines (an em-dash in a STDIDENT id, a Unicode comment, …) carry no
    # fixed-column keyword fields; the byte-indexed column slicing below would land mid-character
    # and throw. Carry them verbatim as a raw record (name = first ≤8 chars, char-safe — only used
    # for the plain/non-plain test, so `.raw` is re-emitted verbatim). Keyword CARDS are ASCII.
    if !isascii(record)
        nm = upkey(rpad(String(first(record, 8)), 8))
        return KeywordRecord(nm, record, fill(" "^10, N_KEY_FIELDS), zeros(Float32, N_KEY_FIELDS),
                             falses(N_KEY_FIELDS), N_KEY_FIELDS, KW_OK, 0)
    end
    rec = rpad(record, 130)
    nf, found_parms = _scan_parms(rec)

    name = upkey(rpad(rec[1:8], 8))
    fields  = fill(" "^10, N_KEY_FIELDS)
    values  = zeros(Float32, N_KEY_FIELDS)
    present = falses(N_KEY_FIELDS)

    j = 1
    for fi in 1:nf
        j += 10
        field = rpad(rec[j:min(j + 9, length(rec))], 10)
        fields[fi] = field
        if _looks_numeric(field)
            v = _g10_read(field)
            v === nothing || (values[fi] = v)
        end
        present[fi] = strip(field) != ""
    end

    status = KW_OK
    parms_field = 0
    if found_parms && nf < N_KEY_FIELDS
        status = KW_PARMS
        parms_field = nf + 1
        for fi in (nf + 1):7                              # supplemental fields (keywd.f:201)
            j2 = fi * 10 + 1
            fields[fi] = rpad(rec[j2:min(j2 + 9, length(rec))], 10)
        end
    end

    return KeywordRecord(name, record, fields, values, present, nf, status, parms_field)
end

_record(name, raw, nf, _present, _vals, status, pf) = KeywordRecord(
    name, raw, fill(" "^10, N_KEY_FIELDS), zeros(Float32, N_KEY_FIELDS),
    falses(N_KEY_FIELDS), nf, status, pf,
)

# Index of the last present field (so trailing blank fields are dropped on write).
_last_present_field(rec::KeywordRecord) = (i = findlast(rec.present); i === nothing ? 0 : i)

"""
    write_keyfile(records, path) -> path

Write keyword records back to a legacy fixed-column `.key` file: the keyword name in
cols 1-8 and each present field left-justified in its 10-column slot (field `i` at cols
`10i+1`..`10i+10`), trailing blank fields dropped. This reproduces a card that the KEYRDR
reader (`_decode_keyword`) parses back to the same name / values / presence — a *semantic*
round-trip (the original's exact column padding is not meaningful and is not preserved,
matching the YAML form). Lets a modern YAML keyword file be converted back for legacy FVS.
"""
# A "plain" keyword record reconstructs faithfully from name + 10-col fields. Free-form
# supplemental lines (a TREEFMT FORMAT string, inline tree data) do not — they carry
# punctuation in the keyword columns — so those are round-tripped by their raw text.
# A BLANK-name continuation line (e.g. a STDIDENT id / title on its own record) is plain
# ONLY when its content begins in the field region (col 11+). If anything sits in cols 1-10
# (e.g. "         BARE GROUND PLANT" — the 'B' is at col 10), the positional 10-col render
# would DROP it, so it must be carried verbatim as raw. (Was: any blank-name ⇒ plain, which
# silently truncated such ids through the .key→.yaml / .key→.key field round-trip.)
#
# A record read from a file must also give its words back: text in columns 9-10 ("LOBLOLLY01"), a number that runs over
# a field boundary, or a title that starts like a keyword is carried verbatim.
function _is_plain_keyword(rec::KeywordRecord)
    (occursin(r"^[A-Za-z][A-Za-z0-9]*$", strip(rec.name)) ||
     (isempty(strip(rec.name)) && strip(first(rec.raw, 10)) == "")) || return false
    isempty(rec.raw) && return true
    startswith(rec.raw, ' ') && !isempty(strip(first(rec.raw, 10))) && return false
    return split(uppercase(rec.raw)) == split(uppercase(_card_text(rec)))
end

# The fixed-column text of a card: name in columns 1-8, field i in columns 10i+1 .. 10i+10.
_card_text(rec::KeywordRecord) =
    rstrip(rpad(strip(rec.name), 10) * join(rpad(strip(rec.fields[i]), 10) for i in 1:_last_present_field(rec)))

# Render keyword records to fixed-column `.key` text (the inverse of KEYRDR decode).
function _render_keyfile(io::IO, records::AbstractVector{KeywordRecord})
    for rec in records
        if !_is_plain_keyword(rec) && !isempty(rec.raw)
            println(io, rstrip(rec.raw))                # free-form line: emit verbatim
            continue
        end
        println(io, _card_text(rec))
    end
end

"Render keyword records to a `.key`-format string (so a record list can feed `KeywordReader`)."
keyfile_string(records::AbstractVector{KeywordRecord}) =
    (io = IOBuffer(); _render_keyfile(io, records); String(take!(io)))

"`write_keyfile(records, path)`: writes keyword records as a keyword file with FVS's fixed columns."
function write_keyfile(records::AbstractVector{KeywordRecord}, path::AbstractString)
    open(path, "w") do io
        _render_keyfile(io, records)
    end
    return path
end
