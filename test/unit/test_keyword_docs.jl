# Every keyword of FVS has an entry in docs/guide/keywords/*.md, in the section of its block: a heading, or the first cell of a table row;
# and a row in the A-Z list of docs/guide/KEYWORDS.md (tools/gen_keyword_index.py writes it).
# test/fixtures/fvs_keywords.txt holds the option tables of the Fortran source (keywds.f and the reader of each block), read from the
# source the oracles were built from. The tables FVSjl itself keeps must hold no keyword the list lacks.
using Test, FVSjl

const _KWDOC = joinpath(@__DIR__, "..", "..", "docs", "guide")
_kwdoc_pages() = [joinpath(_KWDOC, "keywords", f) for f in sort(readdir(joinpath(_KWDOC, "keywords"))) if endswith(f, ".md")]

@testset "every FVS keyword is documented" begin
    root = joinpath(@__DIR__, "..", "..")
    tables = Dict{String,Vector{String}}()
    for l in eachline(joinpath(root, "test", "fixtures", "fvs_keywords.txt"))
        startswith(l, "#") && continue
        b, w = split(l, ": ")
        tables[b] = split(w)
    end
    @test sum(length, values(tables)) == 632

    # the documented names: of each page (by its file name), and of each "## " section
    sections = Dict{String,Set{String}}(); code = false
    for p in _kwdoc_pages()
        page = splitext(basename(p))[1]; sections[page] = Set{String}(); cur = page
        for l in eachline(p)
            startswith(l, "```") && (code = !code)
            (code || startswith(l, "# ")) && continue
            startswith(l, "## ") && (cur = l[4:end]; sections[cur] = Set{String}())
            w = startswith(l, "#") ? [m.match for m in eachmatch(r"\b[A-Z][A-Z0-9_]+\b", l)] :
                startswith(l, "| `") ? [m[1] for m in eachmatch(r"`([A-Z][A-Z0-9_]*)`", split(l, '|')[2])] : String[]
            union!(sections[cur], w); union!(sections[page], w)
        end
    end
    # the A-Z list: every keyword, and nothing else
    listed = Set(m[1] for l in eachline(joinpath(_KWDOC, "KEYWORDS.md")) for m in eachmatch(r"^\| \[`([A-Z][A-Z0-9_]*)`\]\(keywords/", l))
    @test sort!([k for k in union(values(tables)...) if !(k in listed) && !(k in ("END", "COMMENT", "xSALVAGE"))]) == String[]
    @test sort!([k for k in listed if k != "STOP" && !any(k in v for v in values(tables))]) == String[]
    everywhere = union(values(sections)...)
    at = Dict("ESTAB" => ["regeneration"], "DATABASE" => ["output"], "COVER" => ["cover"], "CLIMATE" => ["climate"], "DFB" => ["insects"],
        "DFTM" => ["insects"], "MPB" => ["insects"], "WSBW" => ["insects"], "FMIN" => ["fire"], "landscape" => ["landscape"], "RDIN" => ["root-disease"],
        "MISTOE" => ["mistletoe", "pine-beetle"], "BMPPIN" => ["pine-beetle"], "BMIN" => ["pine-beetle"], "ORGANON" => ["organon"],
        "BRUST" => ["blister-rust"], "ECON" => ["economics"])
    for (b, ks) in sort!(collect(tables); by = first)
        known = b == "main" ? everywhere : union((sections[t] for t in at[b])...)
        # 'xSALVAGE' (keywds.f:27) matches no card; END closes a block
        missing_ = [k for k in ks if !(k in known) && k != "END" && k != "xSALVAGE"]
        @test (b, missing_) == (b, String[])
    end

    ours = Dict("main" => setdiff(FVSjl.FVS_BASE_KEYWORDS, ["SALVAGE"]), "DATABASE" => FVSjl._DBSIN_TABLE, "ECON" => FVSjl._ECON_KEYWORDS,
        "ORGANON" => FVSjl._ORIN_KEYWORDS, "MISTOE" => FVSjl._MISIN_KEYWORDS_BC, "DFB" => filter(!isempty, FVSjl.DFBIN_TABLE),
        "MPB" => FVSjl.MPBIN_TABLE, "WSBW" => FVSjl.BWEIN_TABLE, "BMPPIN" => FVSjl.WWPB_PPIN_TABLE)
    for (b, ks) in sort!(collect(ours); by = first)
        @test (b, sort!([k for k in ks if !(k in tables[b])])) == (b, String[])
        @test (b, sort!([k for k in tables[b] if !(k in ks) && k != "xSALVAGE"])) == (b, String[])
    end
end

# The cards of a keyword file: name, then the ten-column fields, numbers as numbers.
_doc_cards(p) = [[strip(SubString(rpad(l, 130), 1, 10)); [(t = strip(SubString(rpad(l, 130), 10i + 1, 10i + 10)); something(tryparse(Float64, t), t)) for i in 1:12]]
                 for l in map(rstrip, p)]

@testset "every example of docs/guide/keywords/*.md and docs/guide/FORMATS.md" begin
    d = mktempdir(); y = joinpath(d, "a.yaml"); k = joinpath(d, "b.key")
    function cards(block)                            # a YAML example: whole document, section list, or entries
        whole = occursin(r"^(stand|stands|format|keywords):"m, block)
        section = occursin(r"^- [a-z_]+:[ ]*(#.*)?$"m, block)
        write(y, whole ? block : (section ? "stand:\n" : "stand:\n  - x:\n") * join(((section ? "  " : "      ") * l for l in split(block, '\n')), '\n'))
        FVSjl.convert_yaml_to_key(y, k); readlines(k)
    end
    doc = join((read(p, String) for p in [_kwdoc_pages(); joinpath(_KWDOC, "YAML_KEYWORDS.md")]), "\n"); n = 0
    for m in eachmatch(r"(?:```text\n((?:(?!```).)*?)\n```\n)?```yaml\n((?:(?!```).)*?)```"s, doc)
        got = try cards(m[2]) catch e; sprint(showerror, e) end
        if got isa String || m[1] === nothing
            @test (m[2], got isa Vector) == (m[2], true)
        else                                        # the .key form beside it: same cards, or the same text for free-form lines
            want = split(m[1], '\n'); n += 1
            same = length(got) == length(want) && all(rstrip(a) == rstrip(b) || _doc_cards([a]) == _doc_cards([b]) for (a, b) in zip(got, want))
            @test (m[1], same ? m[1] : join(got, '\n')) == (m[1], m[1])
        end
    end
    @test n > 235
    for m in eachmatch(r"```yaml\n((?:(?!```).)*?)```"s, read(joinpath(@__DIR__, "..", "..", "docs", "guide", "FORMATS.md"), String))
        occursin("...", m[1]) && continue            # a sketch of the shape
        got = try cards(m[1]) catch e; sprint(showerror, e) end
        @test (m[1], got isa Vector) == (m[1], true)
    end
end

@testset "YAML parameter names" begin
    d = mktempdir(); y = joinpath(d, "a.yaml"); k = joinpath(d, "b.key")
    tokey(s) = (write(y, s); FVSjl.convert_yaml_to_key(y, k); readlines(k))
    toyaml(s) = (write(k, s); FVSjl.convert_key_to_yaml(k, y); read(y, String))
    # one name per keyword and field is unique, and a name means one field
    for (kw, L) in FVSjl._KW_SCHEMA
        @test (kw, allunique(first.(L))) == (kw, true)
    end
    # a name the keyword lacks stops the run, in both forms
    @test_throws "THINBBA has no parameter `speces`" tokey("stand:\n  - x:\n      - THINBBA: { year: 2010, speces: 3 }\n")
    @test_throws "thinbba has no parameter `species`" tokey("format: fvs-stand/v1\nstand:\n  treatments:\n    - thinbba: { year: 2010, ba: 80, species: 3 }\n")
    @test_throws "unknown entry `thinning` of `stand:`" tokey("format: fvs-stand/v1\nstand:\n  thinning:\n    - thinbba: { year: 2010, ba: 80 }\n")
    # initre.f: the species of THINSDI is field 4, the diameters 5 and 6, the direction 7
    @test tokey("format: fvs-stand/v1\nstand:\n  treatments:\n    - thinsdi: { year: 2010, sdi: 200, species: 3, dmin: 5, dmax: 9, direction: 1 }\n")[1] ==
          "THINSDI   2010      200                 3         5         9         1"
    @test tokey("stand:\n  - x:\n      - SPECPREF: { year: 2010, species: 3, preference: 50 }\n") == ["SPECPREF  2010      3         50"]
    # older names and `year` / `date` are both read; one name is written
    @test tokey("stand:\n  - x:\n      - FIXMORT: { year: 2010, rate: 0.5 }\n") == tokey("stand:\n  - x:\n      - FIXMORT: { date: 2010, mort_rate: 0.5 }\n")
    s = toyaml("FIXMORT         2010                 0.5\n")
    @test occursin("date: 2010", s) && !occursin("year:", s) && occursin("mort_rate: 0.5", s) && !occursin(" rate:", s)
    # an identifier of more than eight letters, a title, and a number over a field boundary keep their text both ways
    for t in ("LOBLOLLY01", "LOBLOLLY  my   loblolly pine plot", "FIXDG         2000.0       0.0       0.55")
        toyaml(t * "\n"); FVSjl.convert_yaml_to_key(y, k)
        @test split(only(readlines(k))) == split(t)
    end
    @test tokey("stand:\n  - x:\n      - STDIDENT: { id: LOBLOLLY01 }\n") == ["STDIDENT", "LOBLOLLY01"]
end

# MINHARV has other fields in BC and ON (metric/vbase/initre.f, canada/bc/initre.f): a name stands for the field of the variant's card
@testset "YAML parameter names of the cards of BC and ON" begin
    d = mktempdir(); y = joinpath(d, "a.yaml"); k = joinpath(d, "b.key"); five = "year: 2030, cf_min: 1, bf_min: 2, ba_min: 3, tcf_min: 4"
    fields(s, v = nothing) = (write(y, s); r = only(FVSjl.read_keywords_yaml(y; variant = v)); [f for (f, p) in zip(r.values, r.present) if p])
    plain = "stand:\n  - x:\n      - MINHARV: { $five }\n"
    for v in (FVSjl.BritishColumbia(), FVSjl.Ontario()); @test fields(plain, v) == [2030, 1, 2, 3, 4]; end
    for c in ("BC", "ON"); @test fields("variant: $c\n" * plain) == [2030, 1, 2, 3, 4]; end
    @test fields(plain) == fields(plain, FVSjl.InlandEmpire()) == fields("variant: IE\n" * plain) == [2030, 3, 4, 1, 2]        # the US card: field 5, sawtimber, is not given
    @test_throws "MINHARV has no parameter `scf_min`" fields("stand:\n  - x:\n      - MINHARV: { year: 2030, scf_min: 4 }\n", FVSjl.Ontario())
    # the writer gives this card with its fields, which are the same in every variant
    write(k, "MINHARV         2030" * " "^27 * "8.0\n"); FVSjl.convert_key_to_yaml(k, y)
    for v in (nothing, FVSjl.BritishColumbia()); @test [r.values[4] for r in FVSjl.read_keywords_yaml(y; variant = v)] == [8]; end
end
