# gen_api_page.jl — writes docs/guide/API.md from the documentation in the source.   julia --project tools/gen_api_page.jl [--check]
module ApiPage
using FVSjl
const OUT = joinpath(@__DIR__, "..", "docs", "guide", "API.md")
const GROUPS = [
    "Run stands" => "Start here: `run_keyfile` does a whole run.\n\n```julia\nusing FVSjl\nprint(run_keyfile(\"grow.yaml\"; output = :csv))\n```" => [:run_keyfile, :run_landscape, :run_landscape_files, :each_stand, :fvs_main],
    "Convert files" => "Between FVS's own files and the readable ones. [File formats](FORMATS.md) describes them." => [:translate_io, :convert_key_to_yaml, :convert_yaml_to_key, :convert_tre_to_csv, :convert_csv_to_tre, :read_keyword_records, :read_tree_records, :read_tree_file, :write_tree_file, :read_trees_csv, :write_trees_csv, :read_keywords_yaml, :write_keywords_yaml, :read_keyfile_records, :write_keyfile],
    "Step through a run" => "A session stops where you say and can be asked and changed there. [Tutorial 18](tutorials/18-step-through.md) shows how. The names are those of FVS's own interface." => [:FvsSession, :fvs_step!, :fvs_stand, :fvsSetCmdLine, :fvsSetStoppointCodes, :fvsGetStoppointCodes, :fvsStopPoint, :fvsGetRestartCode, :fvsRestart, :fvsRestartLastStand, :fvsGetRtnCode, :fvsSetRtnCode, :fvsGetICCode, :fvsGetKeywordFileName],
    "Ask and change the stand" => "Use these while a session stands still." => [:fvsStandID, :fvsDimSizes, :fvsSummary, :fvsTreeAttr, :fvsAddTrees, :fvsSpeciesAttr, :fvsSpeciesCode, :fvsEvmonAttr, :fvsAddActivity, :fvsFFEAttrs, :fvsSVSDimSizes, :fvsSVSObjData, :fvsCutTrees, :fvsUnitConversion],
    "Tables in memory" => "The output tables without a database file." => [:fvsSetMemoryTables, :fvsTableList, :fvsTableDims, :fvsTableColumns, :fvsTableNum, :fvsTableTxt, :fvsClearTable],
    "Variants" => "Give one of these as `variant`, for example `run_keyfile(\"a.key\"; variant = Southern())`, or find it by its two letters." => [:variant_from_code, :variant_code],
    "Measure a stand" => "For a stand state, as `fvs_stand` returns it." => [:stand_tpa, :stand_ba, :stand_qmd, :stand_sdi, :stand_ccf, :stand_top_height],
]
"The documentation of a name as written in the source, with plain Markdown headings removed."
function text(n)
    d = Base.Docs.meta(FVSjl); b = Base.Docs.Binding(FVSjl, n); haskey(d, b) || return ""
    m = d[b]; t = join((strip(join(m.docs[k].text)) for k in m.order), "\n\n"); t = replace(t, r"^#+ (.+)$"m => s"**\1**")
    startswith(t, string(n)) && !startswith(t, "    ") && (t = replace(t, r"\A(.+)" => s"`\1`"; count = 1))
    return replace(t, r"\A((?: {4}[^\n]*\n?)+)" => x -> "```julia\n" * join((l[5:end] for l in split(rstrip(x), '\n')), "\n") * "\n```\n")
end
function page()
    io = IOBuffer(); print(io, "# Functions\n\nEverything a program normally needs. The [library guide](LIBRARY.md) explains how it fits together, also from Python and R.\nThis page is written by `tools/gen_api_page.jl` from the documentation in the source; in Julia, `?run_keyfile` shows the same.\n")
    missing = Symbol[]
    for (title, (intro, names)) in GROUPS
        print(io, "\n## ", title, "\n\n", intro, "\n")
        for n in names
            t = text(n); isempty(t) && (push!(missing, n); continue)
            print(io, "\n### ", n, "\n\n", t, "\n")
        end
    end
    isempty(missing) || println("without documentation: ", join(missing, ", "))
    String(take!(io))
end
function main(args)
    p = page()
    if "--check" in args; ok = isfile(OUT) && read(OUT, String) == p; ok || println("docs/guide/API.md is out of date: run tools/gen_api_page.jl"); return ok ? 0 : 1; end
    write(OUT, p); return 0
end
end
abspath(PROGRAM_FILE) == @__FILE__() && exit(ApiPage.main(ARGS))
