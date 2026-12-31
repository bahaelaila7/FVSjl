# test_kwmethods.jl — keyword methods, slots and report rows found by the 2026-12-25 docs comb, vs the strict live oracles FVS{v}_up.
#
#   {ut,tt,ak,wc,pn}_sdi  SDICALC: LZEIDE / DBHZEIDE / DBHSTAGE in every variant's MORTS (wc_sdi0: the control without the card)
#   ie_fertparms, ie_defparms, ie_defdates  PARMS and date order for FERTILIZ, MCDEFECT, BFDEFECT (volkey.f, in UPDATE's VOLS)
#   ie_carryrd   RDPR's Live_Merch_CuFt reads WK1 of the dead records' slots, which the previous stand's DGDRIV left
#   ci_carrypct  the second stand has dead trees only: their BAPctile is 0, not the PCT that the stand before left (fvs_tree_values_of_earlier_stand.patch)
#   ws_carryhtg, ws_carry3  WS HTGF reads HTG in the slots above ITRN: the previous stand's
#   ws_rejslot              a rejected last tree record (no DBH, IMC 8, HISTORY 6, site tree) keeps its HTG in slot ITRN+1; FVS35 before FVS14
#   bc_mistsize  FVS_DM_Sz_Sum_Metric    bc_stats, on_stats  the metric STATS table (metric/base/stats.f)
#   bc_dbfuel, on_dbfuel  FVS_StandInit's metric FUEL_ columns (cm names, tonnes/ha)
#   ie_words*    unknown words and rejected fields inside ESTAB / RDIN / MISTOE blocks ⇒ FVS01 / FVS04
#   ie_covthin   COVER: POST-THIN rows, CANOPY 1 (the tree-age equations), SHOWSHRB, CVNOHEAD, IFOR ⇒ INF
#   ie_covlate   COVER from 2020 on, a thin and RESETAGE (SAGE)   ie_covshrub  SHRUBS alone, SHRBLAYR calibration, a thin
#   ie_covcanopy CANOPY alone with a thin and a SIMFIRE; unknown word and shrub names ⇒ FVS01
#   *_tcond*     TCONDMLT's point weights PBAWT / PCCFWT / PTPAWT in every thin that ranks records (cuts.f:1074), before and after the thin
#   *_cm2        COMPRESS inside the first cycle: COMPRS classifies on the DG that dgdriv.f DO 220 left (SN NE CS LS CA OC OP)
#   sn_salvhard  SALVAGE's OKSOFT = 1 default leaves snags whose HARD flag has turned soft (fmsalv.f:225); shortleaf bark in FMBRKT
#   ls_deadread  CRATET's backdated BA with the dead at their read positions (dense.f, intree.f LNKCHN) ⇒ HCOR
#   ie_cvn*      a COVER date that never comes prints the CVSUM arrays as they stand: the stand before's   ie_showblank  a blank SHOWSHRB field
#   ie_evx*      an event-monitor function given an undefined argument reads the register the stand before left
#   ie_cas*      FVS_Cases as an immediate SQLOUT finds it while the keywords are read; ie_cas4: the stand before has run by then
#   ut_carB      a sampling weight on an exact tie in the .sum header (E15.7)
#   ie_cutht2    a height-ranked thin resets the priorities for the next ones
#   ie_cutorder  thins and SPECPREF / SPLEAVE out of date order   ie_cutht  a height range narrower than the DBH range ranks by HT (LPDBH)
#   ie_ecgrp*    HRVRVN for species groups by name: ecin.f:43 dimensions ISPGRP (10,52), not (30,92), so other species get the price;
#                units 2-5, twelve groups (upstream issue 115)
#   {sn,ie,wc}_spf*  the species field of the fire model's cards (spdecd.f): blank, unknown code, code, species group, FUELPOOL;
#                a group writes to its own array slot (fmin.f), so SNAGFALL / SNAGDCAY by group change nothing
#   {sn,ie,wc}_spb*  the same field on the base model's cards; ie_spbbad2: CWEQN, DEFECT, LBSCFV
#   {ie,bc,on}_dwdsnag  a fire with the snag, down wood, fuel and canopy profile tables, in both systems of units   ie_stats  FVS_Stats_Species, FVS_Stats_Stand
#   ie_sym*      `=`, `&`, `|` alone in an expression (COMPUTE, IF, PARMS); ie_sym1 ends with FVS39 and has no summary
#   ie_timeall   TIMEINT 0 after a TIMEINT for one cycle
#   ie_ipvec     a stand without trees after one with trees: ActPt of its planted trees is the plot number of the stand before (IPVEC)
#   ie_dbreal    REAL cells in the integer columns INV_YEAR, AGE and NUM_PLOTS are cut off
#   ie_ecgrplb   LBSCFV for a species group: the weight goes to the species ecin.f reads there
#   ie_spfblk50  SNAGBRK with the 50 % years blank: they are read back from HTX (fmin.f:533)
#   ie_fadj*     FLAMEADJ: multiplier, percent crowning, both, a given flame length (fmburn.f:500-583)
#   ie_spfgrp15  SNAGBRK for groups 14 and 15 = the height loss of species MAXSP-g (AF, ES), which the stand has
#   {sn,ie}_fix*  FIXMORT's options replace, add, max, multiply with the kill concentrated on points, on small or on large trees (field 7)
#   *_formdef    MCFDLN and BFFDLN with coefficients other than 0 and 1
#   {sn,ie}_evfire*  SIMFIRE of an event behind dated ones: which fire belongs to the event; ie_evfirep: with PARMS
# KWMETHODS_CASES=<regular expression> runs some cases only.
# Goldens: test/fixtures/kwmethods/make_goldens.py, 2026-12-25; ie_ecgrp*, *_spf*, *_spb* 2026-12-27.

using Test, FVSjl, SQLite, SHA

const _KWT_DIR = joinpath(@__DIR__, "..", "fixtures", "kwmethods")
const _KWT_CASES = sort([f[1:end-7] for f in readdir(_KWT_DIR) if endswith(f, ".key.in") && occursin(Regex(get(ENV, "KWMETHODS_CASES", "")), f[1:end-7])])
_kwt_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_kwt_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_kwt_field(v::Integer) = string(v)
_kwt_field(v::AbstractString) = String(v)
_kwt_field(::Missing) = "N"

function _kwt_table_hash(d, table)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    q = join(("\"$c\"" for c in cols), ',')
    order = table == "FVS_Error" ? "rowid" : q
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $q from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_kwt_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _KWT_GOLD = Dict{String,Vector{Pair{String,String}}}()
for l in eachline(joinpath(_KWT_DIR, "tables.sha256"))
    c, t, h = split(l)
    push!(get!(_KWT_GOLD, String(c), Pair{String,String}[]), String(t) => String(h))
end

# The COVER tables as make_goldens.py keeps them.
function _kwt_cover(txt)
    out = String[]; on = false
    for l in rstrip.(split(txt, '\n'))
        occursin(r"^-{40,}  (CANOPY COVER STAT|SHRUB MODEL CALIB|SHRUB STATISTICS|CANOPY AND SHRUBS|SHRUB-SMALL CON)", l) && (on = true)
        on && !isempty(l) && !startswith(l, "STAND ID:") && push!(out, String(l))
    end
    return out
end

@testset "SDICALC, PARMS, slot carry-over, metric tables, COVER vs FVS{v}_up" begin
    haskey(ENV, "KWMETHODS_CASES") || @test length(_KWT_CASES) == 145
    d = mktempdir()
    for c in _KWT_CASES
        v = FVSjl.variant_from_code(uppercase(split(c, '_')[1]))
        key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
        write(key, replace(read(joinpath(_KWT_DIR, "$c.key.in"), String), "@OUT@" => out))
        for f in filter(endswith(".db"), readdir(_KWT_DIR))      # DSNin input databases (kt_stands.db)
            cp(joinpath(_KWT_DIR, f), joinpath(d, f); force = true)
        end
        rep = IOBuffer()
        sum_jl = cd(() -> FVSjl.run_keyfile(key; variant = v, report = rep), d)
        sv = joinpath(_KWT_DIR, "$c.sum.save")
        isfile(sv) && @test (c, _kwt_rows(sum_jl)) == (c, _kwt_rows(read(sv, String)))
        cvs = joinpath(_KWT_DIR, "$c.cover.save"); f47 = joinpath(d, "fort.47")
        cv = _kwt_cover(String(take!(rep)))
        isfile(f47) && (append!(cv, rstrip.(readlines(f47))); rm(f47))
        @test (c, cv) == (c, isfile(cvs) ? readlines(cvs) : String[])
        db = SQLite.DB(out)
        for (t, h) in _KWT_GOLD[c]
            @test (c, t, _kwt_table_hash(db, t)) == (c, t, h)
        end
        SQLite.close(db)
    end
    rm(d; recursive = true, force = true)
end
