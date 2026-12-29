# Zip archives (read and write) and simple .xlsx workbooks.

const _CRC = let t = Vector{UInt32}(undef, 256)
    for i in 0:255
        c = UInt32(i)
        for _ in 1:8; c = isodd(c) ? (c >> 1) ⊻ 0xedb88320 : c >> 1; end
        t[i+1] = c
    end
    t
end
function crc32(b)
    c = 0xffffffff
    for x in b; c = _CRC[((c ⊻ x) & 0xff) + 1] ⊻ (c >> 8); end
    return ~c
end

"A zip archive of `name => bytes` pairs."
function zip_bytes(files)
    io = IOBuffer(); dir = IOBuffer(); n = 0
    u16(o, x) = write(o, htol(UInt16(x))); u32(o, x) = write(o, htol(UInt32(x)))
    d = now(); time = (hour(d) << 11) | (minute(d) << 5) | (second(d) >> 1); date = ((year(d) - 1980) << 9) | (month(d) << 5) | day(d)
    for (name, content) in files
        raw = content isa AbstractString ? Vector{UInt8}(codeunits(content)) : content
        z = transcode(DeflateCompressor, raw); c = crc32(raw); nm = Vector{UInt8}(codeunits(name)); at = position(io)
        head(o) = (u16(o, 20); u16(o, 0x0800); u16(o, 8); u16(o, time); u16(o, date); u32(o, c); u32(o, length(z)); u32(o, length(raw)); u16(o, length(nm)); u16(o, 0))
        u32(io, 0x04034b50); head(io); write(io, nm); write(io, z)
        u32(dir, 0x02014b50); u16(dir, 20); head(dir); u16(dir, 0); u16(dir, 0); u16(dir, 0); u32(dir, 0); u32(dir, at); write(dir, nm)
        n += 1
    end
    at = position(io); d = take!(dir); write(io, d)
    u32(io, 0x06054b50); u16(io, 0); u16(io, 0); u16(io, n); u16(io, n); u32(io, length(d)); u32(io, at); u16(io, 0)
    return take!(io)
end

"The files of a zip archive, `name => bytes`. `limit`: most bytes to unpack."
function unzip(b::Vector{UInt8}; limit = 2_000_000_000)
    bad() = throw(Problem(400, "This is not a zip file that can be read."))
    g16(p) = p + 1 <= length(b) ? Int(b[p]) | Int(b[p+1]) << 8 : bad()
    g32(p) = g16(p) | g16(p + 2) << 16
    e = findlast(i -> b[i] == 0x50 && b[i+1] == 0x4b && b[i+2] == 0x05 && b[i+3] == 0x06, 1:max(0, length(b) - 21))
    e === nothing && bad()
    n = g16(e + 10); p = g32(e + 16) + 1; out = Pair{String,Vector{UInt8}}[]; total = 0
    for _ in 1:n
        g32(p) == 0x02014b50 || bad()
        method = g16(p + 10); packed = g32(p + 20); size = g32(p + 24); ln = g16(p + 28); lx = g16(p + 30); lc = g16(p + 32); at = g32(p + 42) + 1
        p + 45 + ln <= length(b) || bad()
        name = String(b[p+46:p+45+ln]); p += 46 + ln + lx + lc
        endswith(name, "/") && continue
        total += size; total > limit && throw(Problem(413, "The zip file is too large when unpacked."))
        q = at + 30 + g16(at + 26) + g16(at + 28); q + packed - 1 <= length(b) || bad()
        raw = b[q:q+packed-1]
        if method == 8
            s = DeflateDecompressorStream(IOBuffer(raw)); raw = try read(s, size + 1) catch; bad() finally close(s) end      # no more than it says
        elseif method != 0
            throw(Problem(400, "The zip file uses a compression that this app cannot read."))
        end
        length(raw) == size || bad()
        push!(out, name => raw)
    end
    return out
end

_xml(s) = replace(filter(c -> c >= ' ' || c in "\t\n", string(s)), "&" => "&amp;", "<" => "&lt;", ">" => "&gt;", "\"" => "&quot;")
_unxml(s) = replace(s, r"&#x([0-9a-fA-F]+);" => m -> string(Char(parse(UInt32, m[4:end-1]; base = 16))), r"&#([0-9]+);" => m -> string(Char(parse(UInt32, m[3:end-1]))),
    "&lt;" => "<", "&gt;" => ">", "&quot;" => "\"", "&apos;" => "'", "&amp;" => "&")
_col(n) = n <= 26 ? string('A' + n - 1) : _col((n - 1) ÷ 26) * string('A' + (n - 1) % 26)

"A workbook with one sheet for each `name => (columns, rows)`."
function xlsx_bytes(sheets)
    f = Pair{String,Any}[]; names = String[]
    for (name, (cols, rows)) in sheets
        s = first(replace(name, r"[\\/*?:\[\]']" => "_"), 31); base = s; k = 2
        while lowercase(s) in lowercase.(names); s = first(base, 28) * "_" * string(k); k += 1; end
        push!(names, s)
        io = IOBuffer()
        print(io, """<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>""")
        for (i, row) in enumerate(Iterators.flatten(((cols,), rows)))
            print(io, "<row r=\"", i, "\">")
            for (j, v) in enumerate(row)
                (v === nothing || v === missing) && continue
                if v isa Real && !(v isa Bool) && isfinite(v); print(io, "<c r=\"", _col(j), i, "\"><v>", v, "</v></c>")
                else print(io, "<c r=\"", _col(j), i, "\" t=\"inlineStr\"><is><t xml:space=\"preserve\">", _xml(v), "</t></is></c>"); end
            end
            print(io, "</row>")
        end
        print(io, "</sheetData></worksheet>")
        push!(f, "xl/worksheets/sheet$(length(names)).xml" => take!(io))
    end
    rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"; pk = "http://schemas.openxmlformats.org/package/2006"
    head = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"""
    n = eachindex(names)
    push!(f, "xl/workbook.xml" => head * """<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="$rel"><sheets>""" *
        join("""<sheet name="$(_xml(names[i]))" sheetId="$i" r:id="rId$i"/>""" for i in n) * "</sheets></workbook>")
    push!(f, "xl/_rels/workbook.xml.rels" => head * """<Relationships xmlns="$pk/relationships">""" *
        join("""<Relationship Id="rId$i" Type="$rel/worksheet" Target="worksheets/sheet$i.xml"/>""" for i in n) * "</Relationships>")
    push!(f, "_rels/.rels" => head * """<Relationships xmlns="$pk/relationships"><Relationship Id="rId1" Type="$rel/officeDocument" Target="xl/workbook.xml"/></Relationships>""")
    push!(f, "[Content_Types].xml" => head * """<Types xmlns="$pk/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>""" *
        join("""<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>""" for i in n) * "</Types>")
    return zip_bytes(f)
end

"The sheets of a workbook, `name => rows`; a cell is a number, a text or nothing."
function read_xlsx(b)
    z = Dict(unzip(b)); text(n) = haskey(z, n) ? String(copy(z[n])) : ""
    plain(x) = _unxml(join(m[1] for m in eachmatch(r"<(?:\w+:)?t(?:\s[^>]*)?>(.*?)</(?:\w+:)?t>"s, x)))
    shared = [plain(m[1]) for m in eachmatch(r"<(?:\w+:)?si>(.*?)</(?:\w+:)?si>"s, text("xl/sharedStrings.xml"))]
    attr(s, k) = (m = match(Regex("(?:^|\\s)" * k * "=\"([^\"]*)\""), s); m === nothing ? "" : _unxml(m[1]))
    target = Dict(attr(m[1], "Id") => attr(m[1], "Target") for m in eachmatch(r"<Relationship\s([^>]*?)/?>", text("xl/_rels/workbook.xml.rels")))
    out = Pair{String,Vector{Vector{Any}}}[]
    for m in eachmatch(r"<(?:\w+:)?sheet\s([^>]*?)/?>", text("xl/workbook.xml"))
        t = get(target, attr(m[1], "r:id"), ""); path = startswith(t, "/") ? t[2:end] : "xl/" * t
        rows = Vector{Any}[]
        for r in eachmatch(r"<(?:\w+:)?row[\s>].*?</(?:\w+:)?row>"s, text(path))
            row = Any[]
            for c in eachmatch(r"<(?:\w+:)?c(\s[^>]*?)?(?:/>|>(.*?)</(?:\w+:)?c>)"s, r.match)
                a = something(c[1], ""); at = match(r"\sr=\"([A-Z]+)", a)
                k = at === nothing ? length(row) + 1 : foldl((x, ch) -> 26x + Int(ch - 'A') + 1, at[1]; init = 0)
                k > 16384 && continue
                while length(row) < k; push!(row, nothing); end
                body = something(c[2], ""); kind = attr(a, "t"); v = match(r"<(?:\w+:)?v>(.*?)</(?:\w+:)?v>"s, body)
                row[k] = kind == "inlineStr" ? plain(body) : v === nothing ? nothing :
                    kind == "s" ? get(shared, something(tryparse(Int, v[1]), -1) + 1, "") : kind in ("str", "e") ? _unxml(v[1]) :
                    (x = tryparse(Float64, v[1]); x === nothing ? _unxml(v[1]) : isinteger(x) && abs(x) < 1e15 ? Int(x) : x)
            end
            push!(rows, row)
        end
        push!(out, attr(m[1], "name") => rows)
    end
    return out
end
