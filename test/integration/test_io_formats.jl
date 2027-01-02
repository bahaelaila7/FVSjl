# C1b — modern I/O formats must losslessly round-trip the record schema, and the
# legacy/modern front-ends must agree (so the engine is format-agnostic).

using Test
using FVSjl
using FVSjl: read_tree_records, read_trees_csv, write_trees_csv, read_tree_file,
             convert_tre_to_csv, convert_csv_to_tre, write_tree_file, TreeRecord, TREE_CSV_HEADER,
             write_keyfile, convert_yaml_to_key, translate_io

include(joinpath(@__DIR__, "..", "oracle", "oracle.jl"))

const SNT = joinpath(Oracle.FVSSN_TESTS, "snt01.tre")
const SNT_FMT = "(T24,I4,T1,I4,T31,F2.0,I1,A3,F3.1,F2.1,T45,F3.0,T63,F3.0,T60,F3.1,T48,I1,T52,I2,T66,5I1,T54,7I1,T75,F3.0)"      # the TREEFMT card of snt01.key
_renumbered(r) = (v = Any[getfield(r, f) for f in fieldnames(TreeRecord)]; v[2] = Int32(1000r.plot + r.id); TreeRecord(v...))      # the default format takes the number of the tree from the columns of the plot, too
const SNT_RECS = _renumbered.(FVSjl.read_tree_file(SNT; fmt = SNT_FMT))
const TRE = FVSjl.write_tree_file(SNT_RECS, tempname() * ".tre")      # the same trees in the default format

# CSV stores stripped species codes; normalize for comparison.
strip_sp(r::TreeRecord) = TreeRecord(
    r.plot, r.id, r.tpa, r.history, rpad(strip(r.species_code), 8), r.dbh, r.diam_growth,
    r.height, r.top_height, r.ht_growth, r.crown_pct, r.damage, r.mort_code, r.cut_code,
    r.plot_vars, r.birth_age)

@testset "CSV trees: lossless round-trip" begin
    recs = read_tree_file(TRE)
    @test length(recs) == 30
    @test strip_sp.(recs) == strip_sp.(SNT_RECS)
    @test_throws ErrorException read_tree_file(SNT)              # a file that does not fit the format
    tmp = tempname() * ".csv"
    write_trees_csv(recs, tmp)
    back = read_trees_csv(tmp)
    @test strip_sp.(recs) == strip_sp.(back)
    # header is the documented schema
    @test split(readlines(tmp)[1], ',') == TREE_CSV_HEADER
    rm(tmp; force=true)
end

@testset "format-agnostic loader: .tre and .csv agree" begin
    tmp = tempname() * ".csv"
    convert_tre_to_csv(TRE, tmp)
    from_tre = read_tree_records(TRE)       # legacy path
    from_csv = read_tree_records(tmp)       # modern path
    @test strip_sp.(from_tre) == strip_sp.(from_csv)
    rm(tmp; force=true)
end

# dispatch-relevant signature of a keyword record (what the engine consumes)
kw_sig(r) = (strip(r.name), round.(r.values; digits=4), r.present,
             [strip(f) for f in r.fields], r.status)

@testset "YAML keywords: lossless round-trip + format-agnostic loader" begin
    for keyname in ("sn.key", "snt01.key")
        keypath = joinpath(Oracle.FVSSN_TESTS, keyname)
        isfile(keypath) || continue
        orig = FVSjl.read_keyfile_records(keypath)
        tmp = tempname() * ".yaml"
        FVSjl.convert_key_to_yaml(keypath, tmp)
        back = FVSjl.read_keyword_records(tmp)              # modern path
        @test length(orig) == length(back)
        @test kw_sig.(orig) == kw_sig.(back)
        # legacy loader agrees with direct lexer
        @test kw_sig.(FVSjl.read_keyword_records(keypath)) == kw_sig.(orig)
        rm(tmp; force=true)
    end
end

@testset "reverse translation: modern → legacy round-trips" begin
    # .tre → write back → .tre reproduces the same records (incl. the I4,T1,I7 plot/id overlap)
    recs = read_tree_file(TRE)
    tre2 = tempname() * ".tre"
    write_tree_file(recs, tre2)
    @test strip_sp.(read_tree_file(tre2)) == strip_sp.(recs)
    # full .tre → .csv → .tre chain
    csv = tempname() * ".csv"; tre3 = tempname() * ".tre"
    convert_tre_to_csv(TRE, csv); convert_csv_to_tre(csv, tre3)
    @test strip_sp.(read_tree_file(tre3)) == strip_sp.(recs)
    rm.([tre2, csv, tre3]; force=true)

    # .key → .yaml → .key reproduces the dispatch-relevant keyword signature
    for keyname in ("sn.key", "snt01.key")
        keypath = joinpath(Oracle.FVSSN_TESTS, keyname)
        isfile(keypath) || continue
        orig = FVSjl.read_keyfile_records(keypath)
        yml = tempname() * ".yaml"; key2 = tempname() * ".key"
        FVSjl.convert_key_to_yaml(keypath, yml)
        convert_yaml_to_key(yml, key2)
        @test kw_sig.(FVSjl.read_keyfile_records(key2)) == kw_sig.(orig)
        rm.([yml, key2]; force=true)
    end

    # a keyfile with an inline TREEFMT FORMAT string (free-form supplemental lines) must
    # survive key→yaml→key verbatim — the raw lines are carried, not mangled into keywords.
    fmtkey = joinpath(@__DIR__, "..", "harness", "scenarios", "fire_early.key")
    if isfile(fmtkey)
        orig = FVSjl.read_keyfile_records(fmtkey)
        yml = tempname() * ".yaml"; key2 = tempname() * ".key"
        FVSjl.convert_key_to_yaml(fmtkey, yml); convert_yaml_to_key(yml, key2)
        @test any(occursin("raw:", l) for l in readlines(yml))           # format line stored as raw
        @test kw_sig.(FVSjl.read_keyfile_records(key2)) == kw_sig.(orig)  # incl. the format-string lines
        rm.([yml, key2]; force=true)
    end
end

@testset "translate_io picks direction by extension" begin
    yml = tempname() * ".yaml"; key2 = tempname() * ".key"
    csv = tempname() * ".csv"; tre2 = tempname() * ".tre"
    keypath = joinpath(Oracle.FVSSN_TESTS, "snt01.key")
    if isfile(keypath)
        translate_io(keypath, yml); translate_io(yml, key2)
        @test kw_sig.(FVSjl.read_keyfile_records(key2)) == kw_sig.(FVSjl.read_keyfile_records(keypath))
    end
    translate_io(TRE, csv); translate_io(csv, tre2)
    @test strip_sp.(read_tree_file(tre2)) == strip_sp.(read_tree_file(TRE))
    @test_throws ErrorException translate_io("a.key", "b.csv")   # unsupported cross-kind
    rm.([yml, key2, csv, tre2]; force=true)
end

# Semantic equivalence ignores field-TEXT formatting (the semantic form emits "11", a
# .key may carry "11.0") — same keyword, numeric value and presence is the contract.
sig2(r) = (strip(r.name), round.(r.values; digits=4), r.present)

@testset "semantic stand YAML (format: fvs-stand) unravels to canonical keyword order" begin
    yml = tempname() * ".yaml"
    open(yml, "w") do io
        write(io, """
        format: fvs-stand/v1
        stand:
          stdident: "SN SEMANTIC TEST — em-dash id"
          noautoes: true
          design: { plots: 11, nsc: 1 }
          stdinfo: { forest: 80106, habitat: "231Dd", age: 60, aspect: 315, slope: 30, elev: 7 }
          sitecode: { species: 63, index: 60.0 }
          invyr: 1990
          numcycle: 6
          echosum: true
          treatments:
            - thinsdi: { year: 2010, sdi: 200 }
          treelist:
            format: "(I4,T1,I7,F6.0,I1,A3,F4.1)"
        """)
    end
    recs  = FVSjl.read_keyword_records(yml)
    names = [strip(r.name) for r in recs if !isempty(strip(r.name))]
    # canonical order: STDIDENT(+id) → NOAUTOES → DESIGN → STDINFO → SITECODE → INVYEAR →
    # NUMCYCLE → ECHOSUM → THINSDI → TREEFMT(+fmt) → TREEDATA → PROCESS → STOP
    @test "STDIDENT" in names && names[end] == "STOP"
    @test findfirst(==("NOAUTOES"), names) < findfirst(==("DESIGN"), names)
    @test findfirst(==("DESIGN"),   names) < findfirst(==("THINSDI"), names)
    @test findfirst(==("THINSDI"),  names) < findfirst(==("TREEDATA"), names)
    @test findfirst(==("TREEDATA"), names) < findfirst(==("PROCESS"),  names)
    # the em-dash id rides verbatim (multi-byte UTF-8 must not crash the decoder)
    @test any(r -> occursin("em-dash id", r.raw), recs)
    # the THINSDI card maps year→field1, residual SDI→field2 (FVS-term keys)
    thin = recs[findfirst(r -> strip(r.name) == "THINSDI", recs)]
    @test thin.values[1] == 2010 && thin.values[2] == 200
    # field positions match a hand-written equivalent .key (numeric value + presence)
    key = tempname() * ".key"
    open(key, "w") do io
        write(io, """
        STDIDENT
        SN SEMANTIC TEST
        NOAUTOES
        DESIGN                                        11.0       1.0
        STDINFO        80106   231Dd        60.0     315.0      30.0       7.0
        SITECODE          63      60.
        INVYEAR       1990.0
        NUMCYCLE         6.0
        ECHOSUM
        THINSDI       2010.0     200.0
        TREEFMT
        (I4,T1,I7,F6.0,I1,A3,F4.1)
        TREEDATA
        PROCESS
        STOP
        """)
    end
    kr = FVSjl.read_keyfile_records(key)
    # compare the keyword cards (bare-token names) — drop the free-text id/FORMAT lines,
    # which are emitted verbatim and differ by content (the semantic id has an em-dash).
    cards(rs) = [sig2(r) for r in rs if occursin(r"^[A-Z][A-Z0-9]*$", strip(r.name))]
    @test cards(recs) == cards(kr)
    rm.([yml, key]; force=true)
end

@testset "semantic stand YAML: block cards inside their blocks, the variant's own tree format" begin
    yml = tempname() * ".yaml"
    write(yml, """
    format: fvs-stand/v1
    stand:
      invyr: 1990
      numcycle: 2
      summary: true
      estab: 2000
      sprout: true
      regeneration:
        - plant: { year: 2000, species: LP, tpa: 300, survival: 90 }
      treelist: {}
    """)
    nm(f) = [strip(r.name) for r in f if !isempty(strip(r.name))]
    recs = FVSjl.read_keyword_records(yml); key = tempname() * ".key"
    @test nm(recs) == ["INVYEAR", "NUMCYCLE", "DATABASE", "SUMMARY", "END", "ESTAB", "PLANT", "SPROUT", "END", "TREEDATA", "PROCESS", "STOP"]
    @test recs[findfirst(r -> strip(r.name) == "ESTAB", recs)].values[1] == 2000
    convert_yaml_to_key(yml, key); @test !occursin("TREEFMT", read(key, String))
    csv = splitext(yml)[1] * ".csv"; write(csv, ""); convert_yaml_to_key(yml, key)     # its .tre is written in DEFAULT_TREE_FORMAT
    @test occursin(r"TREEFMT[^\n]*\n\(I4,T1,I7,F6\.0.*\n.*\nTREEDATA", read(key, String))
    rm.([yml, key, csv]; force = true)
end

@testset "semantic multi-stand + raw_keywords escape hatch" begin
    yml = tempname() * ".yaml"
    open(yml, "w") do io
        write(io, """
        format: fvs-stand/v1
        stands:
          - { stdident: "S1", invyr: 1990, numcycle: 6, treelist: { format: "(I4)" } }
          - stdident: "S2"
            invyr: 1990
            numcycle: 6
            treatments: [ { thinbba: { year: 2010, ba: 80 } } ]
            raw_keywords: [ { FMIN: {} }, { END: {} } ]
            treelist: { format: "(I4)" }
        """)
    end
    recs  = FVSjl.read_keyword_records(yml)
    names = [strip(r.name) for r in recs if !isempty(strip(r.name))]
    @test count(==("STDIDENT"), names) == 2     # two stands
    @test count(==("PROCESS"),  names) == 2     # one PROCESS each
    @test count(==("STOP"),     names) == 1     # single terminating STOP, last
    @test names[end] == "STOP"
    @test "FMIN" in names && "THINBBA" in names # escape-hatch keyword rode along
    # FMIN (raw) emits before the modeled THINBBA in the same stand (documented order)
    @test findfirst(==("FMIN"), names) < findlast(==("THINBBA"), names)
    # multi-scenario: a REWIND 2 is emitted before every stand after the first, so stock
    # FVS re-reads the shared tree file (snt01's pattern). One fewer than the stand count.
    rw = [r for r in recs if strip(r.name) == "REWIND"]
    @test length(rw) == 1                       # 2 stands → 1 REWIND
    @test rw[1].values[1] == 2                    # rewinds the tree-data unit (2)
    # the REWIND sits between the two stands (after stand 1's PROCESS, before stand 2)
    @test findfirst(==("PROCESS"), names) < findfirst(==("REWIND"), names) <
          findlast(==("STDIDENT"), names)
    rm(yml; force=true)
end

@testset "multi-scenario example: FVSjl form-invariant + .key conversion has REWIND" begin
    # the committed dedicated example: 4 scenarios (control / 2 thins / thin-twice) on one
    # stand. The converted .key must carry a REWIND 2 before scenarios 2-4 so stock FVS
    # re-reads the shared inventory; FVSjl is invariant to the input form.
    yml = joinpath(@__DIR__, "..", "..", "examples", "multiscenario", "stand.yaml")
    if isfile(yml)
        recs = FVSjl.read_keyword_records(yml)
        names = [strip(r.name) for r in recs if !isempty(strip(r.name))]
        @test count(==("STDIDENT"), names) == 4
        @test count(==("REWIND"),   names) == 3      # before scenarios 2,3,4
        @test count(==("STOP"),     names) == 1
        # FVSjl form-invariance: semantic YAML == its converted .key (every .sum row)
        key = tempname() * ".key"
        FVSjl.write_keyfile(recs, key)
        cp(joinpath(@__DIR__, "..", "..", "examples", "multiscenario", "stand.tre"),
           first(splitext(key)) * ".tre"; force = true)
        rows(t) = [split(l) for l in split(t, "\n") if !occursin("-999", l) && length(split(l)) >= 11]
        a = rows(FVSjl.run_keyfile(yml)); b = rows(FVSjl.run_keyfile(key))
        @test length(a) == 28 && a == b             # 4 scenarios × 7 cycles, identical
        rm(key; force = true); rm(first(splitext(key)) * ".tre"; force = true)
    else
        @test_skip "multiscenario example not available"
    end
end

@testset "YAML `variant:` field selects the model (explicit arg overrides)" begin
    mk(v) = (p = tempname() * ".yaml";
             write(p, "format: fvs-stand/v1\n" * v * "stand:\n  invyr: 1990\n  numcycle: 1\n"); p)
    sn = mk("variant: SN\n"); ne = mk("variant: NE\n"); none = mk("")
    @test FVSjl.yaml_variant_code(sn) == "SN"
    @test FVSjl.yaml_variant_code(none) === nothing
    @test FVSjl.variant_code(FVSjl._resolve_variant(sn, nothing))   == "SN"
    @test FVSjl.variant_code(FVSjl._resolve_variant(ne, nothing))   == "NE"   # NE → Northeast
    @test FVSjl.variant_code(FVSjl._resolve_variant(none, nothing)) == "SN"   # absent → default SN
    @test FVSjl.variant_code(FVSjl._resolve_variant(ne, Southern())) == "SN"  # explicit arg wins
    @test FVSjl.variant_code(FVSjl._resolve_variant("x.key", nothing)) == "SN" # .key has no variant
    @test FVSjl.variant_from_code("ne") isa Northeast                          # case-insensitive
    @test_throws ErrorException FVSjl.variant_from_code("ZZ")
    rm.([sn, ne, none]; force = true)
end

@testset "output format: .sum (default) vs CSV — flag + YAML `output_format:`" begin
    yml = joinpath(@__DIR__, "..", "..", "examples", "multiscenario", "stand.yaml")
    if isfile(yml)
        sumtxt = FVSjl.run_keyfile(yml)                        # default → .sum
        csvtxt = FVSjl.run_keyfile(yml; output = :csv)         # explicit flag → CSV
        @test startswith(sumtxt, "-999")                       # legacy fixed-column
        csvls = split(strip(csvtxt), "\n")
        @test split(csvls[1], ',') == FVSjl.SUM_CSV_HEADER     # named header (incl. StandID/Title)
        @test length(csvls) - 1 == 28                          # 4 scenarios × 7 cycles
        # multi-scenario: the StandID column distinguishes scenarios (the .sum truncates the
        # STDIDENT id to its first token; the description is carried in the Title column).
        ids = unique([split(l, ',')[1] for l in csvls[2:end]])
        @test length(ids) == 4 && all(startswith.(ids, "SCENARIO"))
        @test split(csvls[2], ',')[3] == "control - no action"   # Title column
        # the CSV carries the same numbers as the .sum data rows (Year col 4, Tpa col 6, TCuFt col 12)
        srow = split(strip(split(sumtxt, "\n")[2]))            # first .sum data row (after -999)
        crow = split(csvls[2], ',')                            # first CSV data row
        @test crow[4] == srow[1] && crow[6] == srow[3]         # Year, Tpa match
        @test crow[12] == srow[9]                              # TCuFt matches
    else
        @test_skip "multiscenario example not available"
    end
    # YAML `output_format:` field, with explicit-flag override precedence
    p = tempname() * ".yaml"
    write(p, "format: fvs-stand/v1\noutput_format: csv\nstand:\n  invyr: 1990\n  numcycle: 1\n")
    @test FVSjl.yaml_output_format(p) == "csv"
    @test FVSjl._resolve_output(p, nothing) == :csv            # YAML selects it
    @test FVSjl._resolve_output(p, :sum) == :sum               # explicit flag overrides
    @test FVSjl._resolve_output("x.key", nothing) == :sum      # .key → default sum
    @test_throws ErrorException FVSjl._resolve_output("x.key", "tsv")
    rm(p; force = true)
end

# D19: INLINE tree data (records embedded in the .key after TREEDATA, no external .tre).
# sn.key (the ECON example) has no sn.tre — its 30 tree records follow TREEDATA inline in each of
# its 4 stands. jl's TREEDATA handler must read them from the keyword stream, not just <base>.tre.
# Regression for the fix where jl silently parsed sn.key's 4 stands as 1 (0 trees ⇒ real-filter drop).
@testset "D19 — inline TREEDATA records (sn.key, no external .tre)" begin
    snkey = "/workspace/ForestVegetationSimulator/tests/FVSsn/sn.key"
    if !isfile(snkey)
        @test_skip "sn.key not available"
    else
        @test !isfile("/workspace/ForestVegetationSimulator/tests/FVSsn/sn.tre")  # data IS inline
        stands = collect(FVSjl.each_stand(snkey; variant = FVSjl.Southern()))
        @test length(stands) == 4                     # 4 STDIDENT stands (was 1 before the fix)
        for s in stands
            @test s.trees.n == 27                     # each stand reads its 27 inline tree records
            # D33: sn.key's stands carry a blank/foreign forest code (KODFOR 0 or 118); FVS forkod.f's
            # DEFAULT trap maps any unrecognized SN forest to Talladega NF 80106 (region 8) so it gets
            # the R8 Clark 841CLKE equation. Without the trap jl left IREGN=0 ⇒ zero volume.
            @test s.plot.user_forest_code == 80106
        end
    end
end

# D-robustness: an inline TREEDATA block with NO tree records and NO -999 terminator (a malformed
# keyfile, e.g. `TREEDATA` immediately followed by ECHOSUM/PROCESS/STOP). intree.f ends tree data on
# -999/EOF only, so jl used to swallow the following keyword lines as species-90/DBH-0 phantom trees →
# a NaN crash in crown_ratio. The reader now stops at the next keyword (first char a letter) without
# consuming it ⇒ empty stand + keywords still processed, matching live (0 TPA all cycles).
@testset "inline TREEDATA without -999 stops at next keyword" begin
    ntr = "/workspace/FVSjl/test/harness/scenarios/_tmp_ntr.key"
    if !isfile(ntr)
        @test_skip "_tmp_ntr.key not available"
    else
        stands = collect(FVSjl.each_stand(ntr; variant = FVSjl.Southern()))
        @test length(stands) == 1
        @test stands[1].trees.n == 0                  # no phantom trees (was 3 garbage records → crash)
        # runs to completion (empty stand) instead of crashing
        sum = FVSjl.run_keyfile(ntr; variant = FVSjl.Southern(), output = :sum)
        @test occursin("1990", sum)
    end
end

@testset "a converted tree file keeps every value" begin
    d = mktempdir(); rec(plot, id; dbh = 8.5f0, crown = 5) = TreeRecord(plot, id, 2f0, 1, "DF", dbh, 0f0, 60f0, 0f0, 0f0, crown, (0, 0, 0, 0, 0, 0), 0, 0, (0, 0, 0, 0, 0), 0f0)
    usual, wide = DEFAULT_TREE_FORMAT, FVSjl.WIDE_TREE_FORMAT
    @test FVSjl.tree_format_for([rec(1, 1001), rec(2, 2011), rec(3, 3)]) == usual
    # tree 11 of plot 1 was read back as plot 11, 53 percent crown as 3, 8.55 inches as 8.6
    for r in (rec(1, 11), rec(1, 1001; crown = 53), rec(1, 1001; dbh = 8.55f0))
        @test FVSjl.tree_format_for([r]) == wide && FVSjl.tree_file_keeps([r], wide)
    end
    yml = joinpath(d, "s.yaml"); f = joinpath(@__DIR__, "..", "..", "docs", "guide", "tutorials", "files")
    cp(joinpath(f, "thin.yaml"), yml); cp(joinpath(f, "thin.csv"), joinpath(d, "s.csv"))
    a = cd(() -> FVSjl.run_keyfile("s.yaml"), d); k = mktempdir()
    convert_yaml_to_key(yml, joinpath(k, "s.key")); convert_csv_to_tre(joinpath(d, "s.csv"), joinpath(k, "s.tre"))
    b = cd(() -> FVSjl.run_keyfile("s.key"; variant = FVSjl.InlandEmpire()), k)
    @test split(a, '\n')[2:end] == split(b, '\n')[2:end]
    @test_logs (:warn, r"do not fit") convert_csv_to_tre(joinpath(d, "s.csv"), joinpath(k, "t.tre"); fmt = usual)
end

@testset "a fire with stand pictures in a run that writes the summary only" begin
    f = joinpath(@__DIR__, "..", "..", "docs", "guide", "tutorials", "files"); d = mktempdir()
    cp(joinpath(f, "fire.yaml"), joinpath(d, "s.yaml")); cp(joinpath(f, "fire.csv"), joinpath(d, "s.csv"))
    plain = cd(() -> FVSjl.run_keyfile("s.yaml"), d); n = count(endswith(".svs"), readdir(d))
    @test occursin("2125", plain) && n > 12                                        # used to stop with an error in 2045
    report = cd(() -> FVSjl.run_keyfile("s.yaml"; output = :mainout), d)
    @test occursin("SUMMARY STATISTICS", report) && count(endswith(".svs"), readdir(d)) == n
end
