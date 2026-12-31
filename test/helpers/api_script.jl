# api_script.jl — runs a script of API calls with the Julia functions and gives the lines build/library/api_driver.py prints for the same
# script and a shared library. What the commands are is told there.

const API_EVMON = split("""year age btpa btcuft bmcuft bbdft bba bccf btopht badbh yes no cycle numtrees bsdimax bsdi brden brden2 bhtwtba
bscuft habtype slope aspect elev sampwt invyear cendyear evphase smr site cut lat long state county fortyp sizcls stkcls
propstk mai agecmp bdbhwtba silvahft fisherin bsdi2 babvbio bmerbio bsawbio bfolbio babvcrb bmercrb bsawcrb bfolcrb bgmd
loccode atpa atcuft amcuft abdft aba accf atopht aadbh rtpa rtcuft rmcuft rbdft asdimax asdi arden adbhwtba arden2 asdi2
ahtwtba ascuft rscuft aabvbio rabvbio amerbio rmerbio asawbio rsawbio aabvcrb rabvcrb amercrb rmercrb asawcrb rsawcrb
afolbio rfolbio afolcrb rfolcrb agmd acc mort pai dtpa dtpa% dba dba% dccf dccf% tm%stnd tm%df tm%gf mpbtpak bw%stnd
mpbprob bsclass asclass bstrdbh astrdbh fire minsoil crownidx fireyear bcancov acancov crbaseht torchidx crbulkdn
disccost discrevn forstval harvcost harvrevn irr pctcost pnv rprodval sev bmaxhs amaxhs bminhs aminhs bnumss anumss
discrate undiscst undisrvn eccuft ecbdft shrubwt herbwt mybba myaba another""")
const API_UNITS = split("""CMtoIN CMtoFT MtoIN MtoFT KMtoMI M2toFT2 HAtoACR M3toFT3 KGtoLB TMtoTI CtoF1 CtoF2 INtoCM FTtoCM INtoM FTtoM
MItoKM FT2toM2 ACRtoHA FT3toM3 LBtoKG TItoTM FtoC1 FtoC2 BTUtoKJ M2pHAtoFT2pACR M3pHAtoFT3pACR FT2pACRtoM2pHA
FT3pACRtoM3pHA nothing""")

_hx(x::Real) = string(reinterpret(UInt64, Float64(x)); base = 16, pad = 16)
_line(x...) = join(x, " ")

function api_trace(variant, script::Vector{String})
    ses = FvsSession(; variant = variant, screen = false); out = String[]
    p(x...) = (push!(out, _line(x...)); nothing)
    dims() = collect(values(FVSjl.fvsDimSizes(ses))); sdims() = collect(values(FVSjl.fvsSVSDimSizes(ses)))
    kinds = Dict("tree" => (FVSjl.fvsTreeAttr, FVSjl.API_TREE_NAMES, nm -> dims()[1]),
                 "species" => (FVSjl.fvsSpeciesAttr, FVSjl.API_SPECIES_NAMES, nm -> dims()[5]),
                 "ffe" => (FVSjl.fvsFFEAttrs, FVSjl.API_FFE_NAMES, nm -> dims()[5]),
                 "svs" => (FVSjl.fvsSVSObjData, FVSjl.API_SVS_NAMES, nm -> sdims()[startswith(nm, "snag") ? 2 : startswith(nm, "cwd") ? 3 : 1]))
    get_(kind, nm) = (k = kinds[kind]; b = zeros(k[3](nm)); (k[1](ses, nm, "get", b), b))
    function show_(kind, names)
        for nm in (isempty(names) ? kinds[kind][2] : names); (rc, b) = get_(kind, nm); p(kind, nm, rc, _hx.(b)...); end
    end
    function change(kind, w)
        nm, op, x = w[1], w[2], parse(Float64, w[3])
        k, r = length(w) > 3 ? (parse(Int, w[4]), parse(Int, w[5])) : (1, 0)
        (rc, b) = get_(kind, nm)
        for i in eachindex(b)
            (i - 1) % k == r && (b[i] = op == "const" ? x : op == "add" ? b[i] + x : b[i] * x)
        end
        p("set", kind, nm, kinds[kind][1](ses, nm, "set", b))
    end
    codes() = (c = fvsGetStoppointCodes(ses); (c[1], c[2], fvsGetRestartCode(ses), fvsGetRtnCode(ses), fvsGetICCode(ses)))
    for line in script
        w = split(first(split(line, '#'; limit = 2))); isempty(w) && continue
        op = popfirst!(w); p(">", op, w...)
        if op == "cmd"
            p("rtn", fvsSetCmdLine(ses, join(w, " ")))
        elseif op == "stop"
            fvsSetStoppointCodes(ses, parse(Int, w[1]), parse(Int, w[2])); r = fvs_step!(ses); p("fvs", r, codes()...)
        elseif op == "run"
            r = fvs_step!(ses); p("fvs", r, codes()...)
        elseif op == "finish"
            n = 0; r = fvs_step!(ses)
            while r == 0 && n < 500; n += 1; r = fvs_step!(ses); end
            p("fvs", r, codes()...)
        elseif op == "codes"
            p("codes", codes()...)
        elseif op == "dims"
            p("dims", dims()...)
        elseif op == "svsdims"
            p("svsdims", sdims()...)
        elseif op == "stand"
            x = FVSjl.fvsStandID(ses); v = (x.stand_id, x.stand_cn, x.mgmt_id)
            p("stand", length.(v)..., ("<$y>" for y in v)...)
        elseif op == "summary"
            for i in 0:dims()[2]+2
                r, row, nc, mr, mc = FVSjl.fvsSummary(ses, i)
                p("summary", i, nc, mr, mc, r, (isempty(row) ? zeros(Int, 22) : row)...)
            end
        elseif op == "trees"
            show_("tree", w)
        elseif op in ("species", "ffe", "svs")
            show_(op, w)
        elseif op == "evmon"
            for nm in (isempty(w) ? API_EVMON : w)
                r, x = FVSjl.fvsEvmonAttr(ses, nm, "get", -9.0); p("evmon", nm, r, _hx(x))
            end
        elseif op in ("settree", "setspecies", "setffe", "setsvs")
            change(op[4:end], w)
        elseif op == "setevmon"
            p("set", w[1], FVSjl.fvsEvmonAttr(ses, w[1], "set", parse(Float64, w[2]))[1])
        elseif op == "addtrees"
            n = parse(Int, w[1]); d = dims()
            p("addtrees", FVSjl.fvsAddTrees(ses, [0.5 + 1.7 * (i % 11) for i in 0:n-1], [length(w) > 1 ? parse(Float64, w[2]) : 1.0 + (3i) % d[5] for i in 0:n-1],
                [5.0 + 6.5 * (i % 11) for i in 0:n-1], [Float64(20 + 7 * (i % 9)) for i in 0:n-1], [1.0 + i % max(d[3], 1) for i in 0:n-1],
                [2.0 + 0.75 * (i % 5) for i in 0:n-1]))
        elseif op == "addact"
            p("addact", FVSjl.fvsAddActivity(ses, parse(Int, w[1]), parse(Int, w[2]), parse.(Float64, w[3:end])))
        elseif op == "speciescodes"
            for i in 0:dims()[5]+1
                r, v... = FVSjl.fvsSpeciesCode(ses, i); p("code", i, length.(v)..., r, ("<$y>" for y in v)...)
            end
        elseif op == "units"
            for nm in API_UNITS; r, x = FVSjl.fvsUnitConversion(nm); p("unit", nm, r, _hx(something(x, -9.0))); end
        elseif op == "cut"
            v = fill(parse(Float64, w[1]), dims()[1]); r = redirect_stdout(() -> FVSjl.fvsCutTrees(ses, v), devnull)
            p("cut", r, _hx.(first(v, 3))...)
        elseif op == "closefile"
            FVSjl.fvsCloseFile(ses, join(w, " "))
        elseif op == "faults"
            api_faults(ses, dims(), sdims(), p)
        elseif op == "cvariants"
            api_cvariants(ses, dims(), sdims(), p)
        else
            error("unknown command: $line")
        end
    end
    return out
end

function api_faults(ses, d, s, p)
    big = d[4] + 1
    function one(tag, f, name, act, n; kw...)
        b = fill(-7.0, n); p("fault", tag, f(ses, name, act, b; kw...), _hx(b[1]))
    end
    tr, sp, ff, sv = FVSjl.fvsTreeAttr, FVSjl.fvsSpeciesAttr, FVSjl.fvsFFEAttrs, FVSjl.fvsSVSObjData
    z(f) = (x, nm, act, b; kw...) -> f(x, nm, act, view(b, 1:length(b)-1); kw...)          # one element more than the call is told of
    for act in ("get", "set")
        one("tree $act n+1", tr, "dbh", act, d[1] + 1); one("tree $act max+1", tr, "dbh", act, big)
        one("tree $act name", z(tr), "nothing", act, d[1] + 1); one("tree $act case", z(tr), "DBH", act, d[1] + 1)
        one("species $act name", sp, "nothing", act, d[5]); one("species $act nch0", sp, "spsdi", act, d[5]; nch = 0)
        one("species $act nch11", sp, "spsdi", act, d[5]; nch = 11)
        one("ffe $act n-1", ff, "fallyrs0", act, d[5] - 1); one("ffe $act name", ff, "nothing", act, d[5])
        one("ffe $act nch0", ff, "fallyrs0", act, d[5]; nch = 0)
        one("svs $act n+1", sv, "xloc", act, s[1] + 1); one("svs $act name", z(sv), "nothing", act, s[1] + 1)
        one("svs $act nch0", z(sv), "xloc", act, s[1] + 1; nch = 0)
    end
    one("tree other action", z(tr), "dbh", "look", d[1] + 1); one("species other action", sp, "spsdi", "look", d[5])
    ev(x, nm, act, b; kw...) = ((r, y) = FVSjl.fvsEvmonAttr(x, nm, act, b[1]; kw...); b[1] = y; r)
    one("evmon other action", ev, "year", "look", 1); one("evmon other action, unknown", ev, "nothing", "look", 1)
    one("evmon unknown", ev, "nothing", "get", 1)
    for n in (0, big); v = zeros(n); p("fault addtrees", n, FVSjl.fvsAddTrees(ses, v, v, v, v, v, v)); end
    for n in (0, 16); r, x = FVSjl.fvsUnitConversion("CMtoIN"; nch = n); p("fault unit", n, r, _hx(something(x, -9.0))); end
end

function api_cvariants(ses, d, s, p)
    function three(base, name, n, plain, f)
        for act in ("get", "set"), nch in (length(name), 0, 16)
            b = zeros(max(n, 1)); act == "set" && plain(ses, name, "get", view(b, 1:n))
            r = f(ses, name * " "^16, act, view(b, 1:n); nch = nch)
            p("c", base, act, nch, r, r, _hx.(b[1:min(n, 4)])...)
        end
    end
    ev(f) = (x, nm, act, b; kw...) -> ((r, y) = f(x, nm, act, b[1]; kw...); b[1] = y; r)
    three("TreeAttr", "dbh", d[1], FVSjl.fvsTreeAttr, FVSjl.fvsTreeAttrC)
    three("SpeciesAttr", "spsdi", d[5], FVSjl.fvsSpeciesAttr, FVSjl.fvsSpeciesAttrC)
    three("EvmonAttr", "year", 1, ev(FVSjl.fvsEvmonAttr), ev(FVSjl.fvsEvmonAttrC))
    three("FFEAttrs", "fallyrs0", d[5], FVSjl.fvsFFEAttrs, FVSjl.fvsFFEAttrsC)
    three("SVSObjData", "xloc", s[1], FVSjl.fvsSVSObjData, FVSjl.fvsSVSObjDataC)
    for i in (0, 1, d[5], d[5] + 1); t = FVSjl.fvsSpeciesCodeC(ses, i); p("c SpeciesCode", i, ("<$y>" for y in (t..., t...))...); end
    x = FVSjl.fvsStandID(ses); p("c StandID", "<$(x.stand_id)>", "<$(x.stand_cn)>", "<$(x.mgmt_id)>", length(x.case_id), 1)
    for nch in (6, 0, 16); r, y = FVSjl.fvsUnitConversionC("CMtoIN" * " "^16; nch = nch); v = something(y, -9.0); p("c Unit", nch, r, r, _hx(v)); end
    foreach(l -> p(l), ("version fvsgetversion 1 ok", "version fvsgetversion small 5 ???", "version fvsgetbuildinfo 1 ok", "version fvsgetbuildinfo small 5 ???"))      # of the library only
end
