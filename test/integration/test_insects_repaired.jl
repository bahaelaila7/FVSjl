# test_insects_repaired.jl — the insect options FVS only runs after the repairs of docs/patches/insects_*.patch: the tussock moth, the beetle
# population model (POPDYN), the budworm population model (GENDEFOL) and SETPRBIO; the Douglas-fir beetle in CR and the models in KT, where FVS has
# the data but never linked them; `*_hosts_*`: the models and blister rust in the variants whose host trees come from data/insect_hosts.csv, on stands
# with every species of the variant; `*_ev_*`: the cards of the fire model and the other extensions inside IF … THEN, dated by the event; through whole runs with fire, thinning, NOTRIPLE and 5-year
# cycles, vs FVS{v} built with those patches: the main report, the models' own text files and every output table.
# Agreement with the repaired FVS is all this shows; nothing here says that the predictions are right.
# Goldens: test/fixtures/insects_repaired/make_goldens.py.

using Test, FVSjl, SQLite

const _INR_DIR = joinpath(@__DIR__, "..", "fixtures", "insects_repaired")
const _INR_CASES = sort([f[1:end-7] for f in readdir(_INR_DIR) if endswith(f, ".key.in")])
include(joinpath(@__DIR__, "..", "helpers", "run_goldens.jl"))
const _INR_GOLD = rg_gold(joinpath(_INR_DIR, "tables.sha256"))

function _inr_stands(v, cn)
    for p in (joinpath(_INR_DIR, "..", "insects", "$(v)_stands.db"), joinpath(_INR_DIR, "..", "tiered", v, "stands.db"))
        isfile(p) || continue
        d = SQLite.DB(p); n = length(collect(SQLite.DBInterface.execute(d, "select 1 from FVS_STANDINIT_COND where stand_cn=?", (cn,)))); SQLite.close(d)
        n > 0 && return p
    end
    error("no stand $cn")
end

# INSECTS_VARIANTS=IE,EM… runs part of the variants, INSECTS_CASES a regular expression of cases
const _INR_ONLY = lowercase.(filter(!isempty, split(get(ENV, "INSECTS_VARIANTS", ""), ',')))
const _INR_RE = Regex(get(ENV, "INSECTS_CASES", "."))

@testset "repaired insect models vs FVS{v} with the same repairs" begin
    @test length(_INR_CASES) == 160
    for c in _INR_CASES
        v = String(split(c, '_')[1])
        (isempty(_INR_ONLY) || v in _INR_ONLY) && occursin(_INR_RE, c) || continue
        top = mktempdir(); run = joinpath(top, "run"); mkpath(joinpath(run, "c:", "fvsbin"))
        key = read(joinpath(_INR_DIR, "$c.key.in"), String)
        write(joinpath(run, "s.key"), key); write(joinpath(run, "s.db"), read(_inr_stands(v, String(strip(split(key, '\n')[2])))))
        cp(joinpath(_INR_DIR, "w.dat"), joinpath(top, "w.dat"))
        write(joinpath(top, "raws.fwx"), read(`gzip -dc $(joinpath(_INR_DIR, "raws.fwx.gz"))`))
        for s in ("IDAHO", "MONTANA"); cp(joinpath(_INR_DIR, "state.dat"), joinpath(run, "c:", "fvsbin", "$s.DAT")); end
        out = cd(() -> FVSjl.run_keyfile("s.key"; variant = FVSjl.variant_from_code(uppercase(v)), output = :mainout), run)
        io = IOBuffer(); print(io, "==== s.out\n", rg_mask(out))
        for f in sort(setdiff(readdir(run), ["s.key", "s.db", "out.db", "c:", "s.sum", "s.trl", "fort.20"]))
            print(io, "==== $f\n", rg_mask(read(joinpath(run, f), String)))
        end
        @test (c, rg_first_diff(String(take!(io)), joinpath(_INR_DIR, "$c.txt.gz"))...) == (c, nothing, "")
        db = SQLite.DB(joinpath(run, "out.db"))
        g = joinpath(run, "fort.20")                          # the plot points, unformatted
        @test (c, isfile(g) ? bytes2hex(sha256(read(g))) : "") == (c, get(Dict(_INR_GOLD[c]), "fort.20", ""))
        tables = filter(x -> x[1] != "fort.20", _INR_GOLD[c])
        for (t, h) in tables
            @test (c, t, rg_table_hash(db, t)) == (c, t, h)
        end
        SQLite.close(db)
        if occursin("-nt", c)                                 # the same tables when no main report is asked for
            rm(joinpath(run, "out.db")); cd(() -> FVSjl.run_keyfile("s.key"; variant = FVSjl.variant_from_code(uppercase(v))), run)
            db = SQLite.DB(joinpath(run, "out.db"))
            @test [(c, t, rg_table_hash(db, t)) for (t, _) in tables] == [(c, t, h) for (t, h) in tables]
            SQLite.close(db)
        end
        rm(top; recursive = true, force = true)
    end
end
