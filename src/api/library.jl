# =============================================================================
# library.jl — the API as a C or Fortran caller sees it: every argument an address, character arguments of fixed length or ending in a NUL.
# build/library makes from `LIB_CALLS` a small C library per variant that exports these names; each exported routine hands its number in the
# table and the addresses of its arguments to `library_call`. Nothing here is used by a Julia caller.
# =============================================================================

# (exported name, number of arguments). gfortran's names have a trailing underscore; the hidden lengths that follow the arguments of a
# Fortran call are not looked at, since every character argument has its length in the interface. fvs…C: base/apisubs.f's bind(C) routines;
# Cfvs…: base/apisubsc.c, the same with char** for char* (R's .C).
const LIB_CALLS = Tuple{Symbol,Int}[
    (:fvs_, 1), (:fvssetcmdline_, 3), (:fvsSetCmdLineC, 3), (:CfvsSetCmdLine, 3), (:fvsgetstoppointcodes_, 2), (:fvssetstoppointcodes_, 2),
    (:fvsgetrestartcode_, 1), (:fvsrestart_, 1), (:fvsrestartlaststand_, 1), (:fvsgetkeywordfilename_, 3), (:fvssetrtncode_, 1),
    (:fvsgetrtncode_, 1), (:fvsstoppoint_, 2), (:fvsgeticcode_, 1), (:fvsgetversion_, 3), (:fvsgetbuildinfo_, 3),
    (:fvsdimsizes_, 7), (:fvssummary_, 6), (:fvstreeattr_, 6), (:fvsTreeAttrC, 6), (:CfvsTreeAttr, 6), (:fvsspeciesattr_, 5),
    (:fvsSpeciesAttrC, 5), (:CfvsSpeciesAttr, 5), (:fvsevmonattr_, 5), (:fvsEvmonAttrC, 5), (:CfvsEvmonAttr, 5), (:fvsaddtrees_, 8),
    (:fvsspeciescode_, 8), (:fvsSpeciesCodeC, 4), (:CfvsSpeciesCode, 4), (:fvscuttrees_, 3), (:fvsstandid_, 6), (:fvsStandIDC, 4),
    (:CfvsStandID, 4), (:fvsclosefile_, 2), (:fvsCloseFileC, 2), (:CfvsCloseFile, 2), (:fvsaddactivity_, 5), (:fvssvsdimsizes_, 6),
    (:fvssvsobjdata_, 6), (:fvsSVSObjDataC, 6), (:CfvsSVSObjData, 6), (:fvsffeattrs_, 6), (:fvsFFEAttrsC, 6), (:CfvsFFEAttrs, 6),
    (:fvsunitconversion_, 4), (:fvsUnitConversionC, 4), (:CfvsUnitConversion, 4), (:fvssetmemorytables_, 2), (:fvstablelist_, 4),
    (:fvstabledims_, 6), (:fvstablecolumns_, 9), (:fvstablenum_, 7), (:fvstabletxt_, 8), (:fvscleartable_, 3)]

"The session of each variant's library: every Fortran library has its own COMMON."
const _LIB_SESSIONS = Dict{String,FvsSession}()
_lib_session(v::String) = get!(() -> (load_variant(v); FvsSession(; variant = variant_from_code(uppercase(v)))), _LIB_SESSIONS, v)

const _PA = Ptr{Ptr{Cvoid}}
_lp(a::_PA, i::Int) = unsafe_load(a, i)
_li(a::_PA, i::Int)::Int = Int(unsafe_load(Ptr{Int32}(_lp(a, i))))
_lset(a::_PA, i::Int, x::Integer) = unsafe_store!(Ptr{Int32}(_lp(a, i)), Int32(x))
_ldbl(a::_PA, i::Int, n::Int) = unsafe_wrap(Array, Ptr{Float64}(_lp(a, i)), max(n, 0))
_lstr(p::Ptr{Cvoid}, n::Int) = String(UInt8[unsafe_load(Ptr{UInt8}(p), k) for k in 1:max(n, 0)])
"The characters of argument `i`: `n` of them, or up to a NUL. `cc`: the argument is a char**."
function _lname(a::_PA, i::Int, n::Int, cc::Bool)
    p = _lp(a, i); cc && (p = unsafe_load(Ptr{Ptr{Cvoid}}(p)))
    s = _lstr(p, n); z = findfirst('\0', s)
    return z === nothing ? s : s[1:prevind(s, z)]
end
"`x` into a character argument of `n` characters: blank padded (Fortran), or with a NUL at its end."
function _lput(p::Ptr{Cvoid}, x::AbstractString, n::Int, nul::Bool)
    b = codeunits(x); k = min(length(b), n)
    for j in 1:k; unsafe_store!(Ptr{UInt8}(p), b[j], j); end
    nul ? unsafe_store!(Ptr{UInt8}(p), 0x00, k + 1) : for j in k+1:n; unsafe_store!(Ptr{UInt8}(p), UInt8(' '), j); end
    return k
end
"TBL_PUT: the strings one after the other, each with a NUL behind it, those that no longer fit left out. Returns the characters needed."
function _lput_list(p::Ptr{Cvoid}, xs, mxch::Int)
    n = 0
    for x in xs
        b = codeunits(rstrip(x, ' ')); L = length(b)
        n + L + 1 <= mxch && _lput(p + n, String(b), L, true)
        n += L + 1
    end
    return n
end

"""
    library_call(variant, k, args)

Routine `k` of `LIB_CALLS`, called through the library of `variant` ("ie"), with the addresses of its arguments. An error in FVSjl itself is
printed, and FVS ends with return code 1.
"""
function library_call(v::String, k::Int, a::Ptr{Ptr{Cvoid}})::Nothing
    ses = _lib_session(v); name = LIB_CALLS[k][1]; _CASE_UUID[] = true
    try
        Base.invokelatest(_lib_call, ses, name, a)                          # the code that load_variant has just loaded
    catch e
        Base.display_error(stderr, e, catch_backtrace())
        ses.fvsRtnCode = 1; ses.restartcode = 0; ses.icc = max(ses.icc, 4)
        i = findfirst(==(name), (:fvs_, :fvssetcmdline_, :fvsSetCmdLineC, :CfvsSetCmdLine))
        i === nothing || _lset(a, i == 1 ? 1 : 3, 1)
    end
    flush(stdout)
    return
end

library_entry(v::Cstring, k::Cint, a::_PA)::Cvoid = library_call(unsafe_string(v), Int(k), a)
"The address of `library_entry`, for build/library/fvsjl_call.c."
library_pointer() = @cfunction(library_entry, Cvoid, (Cstring, Cint, _PA))

function _lib_call(ses::FvsSession, name::Symbol, a::_PA)::Nothing
    str = String(name); cc = startswith(str, "Cfvs"); c = cc || endswith(str, "C")        # C calling forms
    base = lowercase(cc ? str[2:end] : endswith(str, "C") ? str[1:end-1] : str[1:end-1])
    if base == "fvs"
        _lset(a, 1, fvs_step!(ses))
    elseif base == "fvssetcmdline"
        _lset(a, 3, fvsSetCmdLine(ses, _lname(a, 1, _li(a, 2), cc)))
    elseif base == "fvsgetstoppointcodes"
        (x, y) = fvsGetStoppointCodes(ses); _lset(a, 1, x); _lset(a, 2, y)
    elseif base == "fvssetstoppointcodes"
        fvsSetStoppointCodes(ses, _li(a, 1), _li(a, 2))
    elseif base == "fvsgetrestartcode"
        _lset(a, 1, fvsGetRestartCode(ses))
    elseif base == "fvsrestart"
        x = fvsRestart(ses); ses.fvsRtnCode == 0 && _lset(a, 1, x)
    elseif base == "fvsrestartlaststand"
        _lset(a, 1, fvsRestartLastStand(ses))
    elseif base == "fvsgetkeywordfilename"
        mx = _li(a, 2); x = fvsGetKeywordFileName(ses, mx)
        _lset(a, 3, _lput(_lp(a, 1), x, mx, false))
    elseif base == "fvssetrtncode"
        fvsSetRtnCode(ses, _li(a, 1))
    elseif base == "fvsgetrtncode"
        _lset(a, 1, fvsGetRtnCode(ses))
    elseif base == "fvsstoppoint"
        _lset(a, 2, ses.run === nothing || ses.run.run === nothing ? 0 : fvsStopPoint(ses, _li(a, 1)) ? 1 : 0)
    elseif base == "fvsgeticcode"
        _lset(a, 1, fvsGetICCode(ses))
    elseif base == "fvsgetversion" || base == "fvsgetbuildinfo"
        x = base == "fvsgetversion" ? fvsGetVersion() : fvsGetBuildInfo(); mx = _li(a, 2); n = min(ncodeunits(x), mx)
        _lput(_lp(a, 1), x, n, n < mx); _lset(a, 3, n)
    elseif base == "fvsdimsizes"
        foreach((i, x) -> _lset(a, i, x), 1:7, fvsDimSizes(ses))
    elseif base == "fvssummary"
        r, row, nc, mr, mc = fvsSummary(ses, _li(a, 2))
        for (i, x) in enumerate(row); unsafe_store!(Ptr{Int32}(_lp(a, 1)), x, i); end
        _lset(a, 3, nc); _lset(a, 4, mr); _lset(a, 5, mc); _lset(a, 6, r)
    elseif base in ("fvstreeattr", "fvssvsobjdata", "fvsffeattrs")
        nch = _li(a, 2); n = _li(a, 4); nm = _lname(a, 1, min(nch, 10), cc); act = _lname(a, 3, c ? 1 : 3, cc)
        f = base == "fvstreeattr" ? (c ? fvsTreeAttrC : fvsTreeAttr) : base == "fvssvsobjdata" ? (c ? fvsSVSObjDataC : fvsSVSObjData) :
            (c ? fvsFFEAttrsC : fvsFFEAttrs)
        _lset(a, 6, f(ses, nm, act, _ldbl(a, 5, n); nch = nch))
    elseif base == "fvsspeciesattr"
        nch = _li(a, 2); nm = _lname(a, 1, min(nch, 10), cc); act = _lname(a, 3, c ? 1 : 3, cc)
        _lset(a, 5, (c ? fvsSpeciesAttrC : fvsSpeciesAttr)(ses, nm, act, _ldbl(a, 4, nspecies(ses.variant)); nch = nch))
    elseif base == "fvsevmonattr"
        nch = _li(a, 2); nm = _lname(a, 1, min(nch, 9), cc); act = _lname(a, 3, c ? 1 : 3, cc); p = Ptr{Float64}(_lp(a, 4))
        r, x = (c ? fvsEvmonAttrC : fvsEvmonAttr)(ses, nm, act, unsafe_load(p); nch = nch)
        r == 4 || unsafe_store!(p, x)
        _lset(a, 5, r)
    elseif base == "fvsaddtrees"
        n = _li(a, 7)
        _lset(a, 8, fvsAddTrees(ses, (_ldbl(a, i, n) for i in 1:6)...))
    elseif base == "fvsspeciescode"
        r, x, y, z = fvsSpeciesCode(ses, _li(a, 4))
        if c                                                            # four arguments: no lengths and no return code
            foreach((i, t, m) -> _lput(cc ? unsafe_load(Ptr{Ptr{Cvoid}}(_lp(a, i))) : _lp(a, i), t, m, true), 1:3, (x, y, z), (4, 4, 6))
        else
            if r == 0; _lput(_lp(a, 1), x, 4, false); _lput(_lp(a, 2), y, 4, false); _lput(_lp(a, 3), z, 6, false); end
            _lset(a, 5, ncodeunits(x)); _lset(a, 6, ncodeunits(y)); _lset(a, 7, ncodeunits(z)); _lset(a, 8, r)
        end
    elseif base == "fvscuttrees"
        _lset(a, 3, fvsCutTrees(ses, _ldbl(a, 1, _li(a, 2))))
    elseif base == "fvsstandid"
        x = fvsStandID(ses)
        if c
            foreach((i, t, m) -> _lput(cc ? unsafe_load(Ptr{Ptr{Cvoid}}(_lp(a, i))) : _lp(a, i), t, m, true), 1:4,
                    (x.stand_id, x.stand_cn, x.mgmt_id, x.case_id), (26, 40, 4, 36))
        else
            foreach((i, t, m) -> _lset(a, i + 3, _lput(_lp(a, i), t, m, false)), 1:3, (x.stand_id, x.stand_cn, x.mgmt_id), (26, 40, 4))
        end
    elseif base == "fvsclosefile"
        fvsCloseFile(ses, _lname(a, 1, _li(a, 2), cc))
    elseif base == "fvsaddactivity"
        _lset(a, 5, fvsAddActivity(ses, _li(a, 1), _li(a, 2), _ldbl(a, 3, _li(a, 4))))
    elseif base == "fvssvsdimsizes"
        foreach((i, x) -> _lset(a, i, x), 1:6, fvsSVSDimSizes(ses))
    elseif base == "fvsunitconversion"
        nch = _li(a, 2)
        r, x = fvsUnitConversion(nch > 15 ? "" : _lname(a, 1, nch, cc); nch = nch)
        x === nothing || unsafe_store!(Ptr{Float64}(_lp(a, 3)), x)
        _lset(a, 4, r)
    elseif base == "fvssetmemorytables"
        _lset(a, 2, fvsSetMemoryTables(_li(a, 1) != 0))
    else
        _lib_table(base, a)
    end
    return
end

function _lib_table(base::String, a::_PA)::Nothing
    if base == "fvstablelist"
        r, names = fvsTableList(); mx = _li(a, 2); n = _lput_list(_lp(a, 1), names, mx)
        _lset(a, 2, n); _lset(a, 3, length(names)); _lset(a, 4, r == 0 && n > mx ? 2 : r)
        return
    end
    nch = _li(a, 2); name = _lstr(_lp(a, 1), clamp(nch, 0, _TBL_NAMELEN + 1))
    if base == "fvscleartable"
        _lset(a, 3, fvsClearTable(name))
        return
    end
    d = fvsTableDims(name); r = d.rtn
    if base == "fvstabledims"
        _lset(a, 3, d.nrow); _lset(a, 4, d.nnum); _lset(a, 5, d.ntxt); _lset(a, 6, r)
    elseif base == "fvstablecolumns"
        mc = _li(a, 5); mt = _li(a, 7); _lset(a, 5, 0); _lset(a, 7, 0)
        if r == 0 && _li(a, 3) != d.nnum + d.ntxt
            _lset(a, 3, d.nnum + d.ntxt); r = 2
        elseif r == 0
            q = fvsTableColumns(name)
            n = _lput_list(_lp(a, 4), q.cols, mc); m = _lput_list(_lp(a, 6), q.types, mt); _lset(a, 5, n); _lset(a, 7, m)
            for (i, x) in enumerate(q.istxt); unsafe_store!(Ptr{Int32}(_lp(a, 8)), Int32(x), i); end
            (n > mc || m > mt) && (r = 2)
        end
        _lset(a, 9, r)
    elseif base == "fvstablenum"
        mx = _li(a, 4); _lset(a, 4, 0)
        if r == 0 && _li(a, 5) != d.nnum
            _lset(a, 5, d.nnum); r = 2
        elseif r == 0
            x = fvsTableNum(name; row0 = _li(a, 3), nrows = mx)[2]
            isempty(x) || copyto!(_ldbl(a, 6, length(x)), x)
            _lset(a, 4, d.nnum == 0 ? clamp(d.nrow - max(0, _li(a, 3) - 1), 0, max(mx, 0)) : size(x, 2))
        end
        _lset(a, 7, r)
    elseif base == "fvstabletxt"
        mx = _li(a, 4); mt = _li(a, 7); _lset(a, 4, 0); _lset(a, 7, 0)
        if r == 0 && _li(a, 5) != d.ntxt
            _lset(a, 5, d.ntxt); r = 2
        elseif r == 0
            x = fvsTableTxt(name; row0 = _li(a, 3), nrows = mx)[2]; n = 0
            for t in x                                                      # tbl_text keeps trailing blanks, tbl_put copies them
                L = ncodeunits(t); n + L + 1 <= mt && _lput(_lp(a, 6) + n, t, L, true)
                n += L + 1
            end
            _lset(a, 4, d.ntxt == 0 ? clamp(d.nrow - max(0, _li(a, 3) - 1), 0, max(mx, 0)) : size(x, 2)); _lset(a, 7, n)
            n > mt && (r = 2)
        end
        _lset(a, 8, r)
    end
    return
end
