# =============================================================================
# restart_svs.jl — the objects of the Stand Visualization System in the restart file: the commons SVDATA, SVDEAD, SVRCOM (pg/putstd.f:362-364,774-820)
# and, with the fire model, FMSVCM (fmppput.f).
# Not in the file: NIMAGE, which FVS counts in <key>_index.svs when it opens that file again (svout.f:134-138), and SVMSAVE, which is empty after a
# restart.
# =============================================================================

const _SVS_DEAD = (ISNSP = :isnsp, IYRCOD = :iyrcod, ISTATUS = :istatus, OIDTRE = :oidtre, CRNDIA = :crndia, CRNRTO = :crnrto, OLEN = :olen, ODIA = :odia,
                   FALLDIR = :falldir, PBFALL = :pbfall, SNGDIA = :sngdia, SNGLEN = :snglen)
const _SVS_OBJ = (IOBJTP = :iobjtp, IS2F = :is2f, XSLOC = :xsloc, YSLOC = :ysloc)
const _SVS_CWD = (CWDDIA = :cwddia, CWDLEN = :cwdlen, CWDPIL = :cwdpil, CWDDIR = :cwddir, CWDWT = :cwdwt)
const _SVS_PLOT = (X1R1S = :x1r1s, X2R2S = :x2r2s, Y1A1S = :y1a1s, Y2A2S = :y2a2s)
const _SVS_FIRE = (IOBJTPTMP = :iobjtptmp, IS2FTMP = :is2ftmp, FMY1 = :fmy1, FMY2 = :fmy2, OFFSET = :offset, TCWD2 = :tcwd2)
const _SVS_ONE = (NDEAD = :ndead, NSVOBJ = :nsvobj, NCWD = :ncwd, ISVINV = :isvinv, IMORTCNT = :imortcnt, ILYEAR = :ilyear)
const _SVS_FIRE1 = (IFMTYP = :ifmtyp, FIRTYPE = :firtype, FLAMEHT = :flameht, FWIND = :fwind)

function _w_svs!(c::FvsCommon, s::StandState, code::Int)
    s.control.svs_on || return
    setval!(c, :JSVOUT, 90); setval!(c, :JSVPIC, 91)                                              # svkey.f, svinit.f
    sv = s.svs; sv isa SVSState || return
    for (f, g) in pairs(_SVS_ONE); setval!(c, f, getfield(sv, g)); end
    for (m, n) in ((_SVS_DEAD, sv.ndead), (_SVS_OBJ, sv.nsvobj), (_SVS_CWD, sv.ncwd), (_SVS_PLOT, min(sv.isvinv, c.layout.par[:MAXPLT]))), (f, g) in pairs(m)
        x = getfield(sv, g); for i in 1:n; c[f][i] = x[i]; end
    end
    for j in 1:3, i in 1:sv.ndead; c[:SPROBS][i, j] = sv.sprobs[i, j]; end
    for j in 1:4, i in 1:sv.ndead; c[:SNGCNWT][i, j] = sv.sngcnwt[i, j]; end
    copyto!(c[:SVSED0], 1, reinterpret(Float32, [s.rng.svs0]), 1, 2); copyto!(c[:SVSED1], 1, reinterpret(Float32, [s.rng.svs1]), 1, 2)
    if s.fire isa FireState && s.fire.active
        for (f, g) in pairs(_SVS_FIRE); x = getfield(sv, g); haskey(c, f) && copyto!(c[f], 1, x, 1, length(x)); end
        for (f, g) in pairs(_SVS_FIRE1); setval!(c, f, getfield(sv, g)); end
        # before stop point 3 FMSDIT has set it (`_w_fire!`). The whole array: new trees come into places with the values of earlier ones, and SVCWD takes them.
        for i in (code >= 3 ? 1 : Int(s.trees.n) + 1):min(length(sv.fmprob), length(c[:FMPROB])); c[:FMPROB][i] = sv.fmprob[i]; end
    end
    return
end

"The stand's SVS state. `nimage` pictures are there; at stop point 7 SVSTART is still to come."
function _r_svs!(c::FvsCommon, s::StandState, code::Int, stem::AbstractString, nimage::Int)
    s.control.svs_on = val(c, :JSVOUT) > 0; s.svs = nothing
    s.control.svs_on || return
    s.control.svs_keystem = stem
    code == 7 && return
    sv = s.svs = SVSState(stem, s); sv.nimage = nimage; np = max(Int(val(c, :ISVINV)), 1) + 1
    for g in _SVS_PLOT; setfield!(sv, g, zeros(Float32, np)); end
    for (f, g) in pairs(_SVS_ONE); setfield!(sv, g, Int(val(c, f))); end
    for (m, n) in ((_SVS_DEAD, sv.ndead), (_SVS_OBJ, sv.nsvobj), (_SVS_CWD, sv.ncwd), (_SVS_PLOT, sv.isvinv)), (f, g) in pairs(m)
        x = getfield(sv, g); for i in 1:n; x[i] = c[f][i]; end
    end
    for j in 1:3, i in 1:sv.ndead; sv.sprobs[i, j] = c[:SPROBS][i, j]; end
    for j in 1:4, i in 1:sv.ndead; sv.sngcnwt[i, j] = c[:SNGCNWT][i, j]; end
    s.rng.svs0 = reinterpret(Float64, c[:SVSED0][1:2])[1]; s.rng.svs1 = reinterpret(Float64, c[:SVSED1][1:2])[1]
    n = Int(s.trees.n); length(sv.fmprob) < n && resize!(sv.fmprob, n); copyto!(sv.fmprob, 1, s.trees.tpa, 1, n)
    if s.fire isa FireState && s.fire.active
        for (f, g) in pairs(_SVS_FIRE); x = getfield(sv, g); haskey(c, f) && copyto!(x, 1, c[f], 1, length(x)); end
        for (f, g) in pairs(_SVS_FIRE1); v = val(c, f); setfield!(sv, g, fieldtype(SVSState, g)(v)); end
        sv.nyrs = Int(val(c, :NYRS)); k = length(c[:FMPROB]); length(sv.fmprob) < k && append!(sv.fmprob, zeros(Float32, k - length(sv.fmprob))); copyto!(sv.fmprob, 1, c[:FMPROB], 1, k)
    end
    code >= 3 && (sv.grincr_cycle = Int(s.control.cycle))                                         # grincr.f:287: this cycle's picture is there
    return
end

"The pictures <key>_index.svs lists (svout.f:134), or `nothing` without the file."
function _svs_listed(stem::AbstractString)::Union{Nothing,Int}
    f = stem * "_index.svs"; return isfile(f) ? count(startswith("\"Stand="), eachline(f)) : nothing
end
"The pictures go on in the files that are there. Without the index FVS makes none and ends with status 2 (svout.f:145-150)."
function restart_svs!(K::KeyRun, c::FvsCommon, code::Int, stem::AbstractString)
    s = K.s::StandState; val(c, :JSVOUT) > 0 || return
    n = _svs_listed(stem)
    if n === nothing
        s.control.svs_on = false; s.svs = nothing; rpt(s, "(/'**** FILE OPEN ERROR FOR FILE: ',A)", stem * "_index.svs"); s.control.error_code = max(s.control.error_code, Int32(2)); return
    end
    K.svs_index_open = true; K.svs_nimage = n
    _r_svs!(c, s, code, stem, n)
    return
end
