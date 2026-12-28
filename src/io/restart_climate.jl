# =============================================================================
# restart_climate.jl — Climate-FVS in the restart file (CLPUT, clim/base/clputget.f) ⇄ ClimateState.
# The file has the values of the attributes and the column of each one FVS uses, not the names: a column no one uses has none after a restart.
# =============================================================================
const _RST_CLIX = (:dd5 => :IXDD5, :mtcm => :IXMTCM, :mat => :IXMAT, :map => :IXMAP, :mtwm => :IXMTWM, :gsp => :IXGSP, :gsdd5 => :IXGSDD5, :d100 => :IXD100,
                   :mmin => :IXMMIN, :dd0 => :IXDD0, :pSite => :IXPSITE, :DEmtwm => :IDEMTWM, :DEmtcm => :IDEMTCM, :DEdd5 => :IDEDD5, :DEsdi => :IDESDI,
                   :DEdd0 => :IDEDD0, :DEpdd5 => :IDEMAPDD5)
const _RST_CLSP = (:CLGROWMULT => :growmult, :CLMRTMLT1 => :mortmult, :CLMRTMLT2 => :mortmult2, :SPMORT1 => :spmort1, :SPMORT2 => :spmort2, :SPGMULT => :spgmult)

function _w_climate!(c::FvsCommon, K::KeyRun, code::Int)
    s = K.s::StandState; q = s.climate; (q isa ClimateState && q.active && haskey(c, :LCLM)) || return
    d = q.data; ix = q.indices; ny = length(d.years); na = length(d.labels); setval!(c, :LCLM, true)
    setval!(c, :NATTRS, na); setval!(c, :NYEARS, ny); copyto!(c[:YEARS], d.years); for j in 1:na, i in 1:ny; c[:ATTRS][i, j] = d.attrs[i, j]; end
    for (k, f) in _RST_CLIX; setval!(c, f, get(ix, k, 0)); end
    for (i, y) in enumerate(q.plant_symbols); c[:INDXSPECIES][i] = something(findfirst(==(y), d.labels), 0); end
    setval!(c, :NESPECIES, q.nespecies); setval!(c, :LAESTB, q.laestb); setval!(c, :AESNTREES, q.aesntrees); setval!(c, :AESTOCK, q.aestock)
    setval!(c, :CLMXDENMULT, q.mxdenmult); setval!(c, :MXDENMLT, 1f0)                    # clmaxden.f works it out anew at every call
    for (f, g) in _RST_CLSP; copyto!(c[f], getfield(q, g)); end
    # CLMORTS sets the calibration in cycle 1; FVSjl has it when the cycle begins.
    Int(s.control.cycle) == 0 && code != 6 && code != 5 ? fill!(c[:SPCALIB], 0f0) : for i in eachindex(q.spcalib); c[:SPCALIB][i] = c[:INDXSPECIES][i] == 0 ? 0f0 : q.spcalib[i]; end
    mr_climrept(s) && val(c, :JCLREF) < 0 && setval!(c, :JCLREF, 0); q.dbs_stop && setval!(c, :ICLIM, 0)
    if code >= 5                                                                          # clgmult.f: for the report
        iy = c[:IY]; ic = Int(val(c, :ICYC)); ty = Float32(iy[ic]) + Float32(iy[ic+1] - iy[ic]) / 2f0; at(k, y) = algslp(y, d.years, view(d.attrs, :, ix[k]))
        x = get(ix, :pSite, 0) > 0 ? clim_xgsite(at(:pSite, ty), at(:pSite, Float32(iy[1]))) : 1f0
        for (i, y) in enumerate(q.plant_symbols); c[:SPSITGM][i] = fpow(x, q.growmult[i]); c[:SPVIAB][i] = species_vscore(d, y, ty)[1]; end
    end
    return
end

function _r_climate!(c::FvsCommon, s::StandState, code::Int)
    haskey(c, :LCLM) && val(c, :LCLM) != 0 || return
    q = s.climate; q isa ClimateState || (q = s.climate = ClimateState(s.variant, Int(c[:IY][1])))
    na = Int(val(c, :NATTRS)); ny = Int(val(c, :NYEARS)); names = ["?$i" for i in 1:na]
    for (i, y) in enumerate(q.plant_symbols); j = Int(c[:INDXSPECIES][i]); j > 0 && (names[j] = y); end
    q.indices = resolve_climate_indices(String[])
    for (k, f) in _RST_CLIX; j = Int(val(c, f)); q.indices[k] = j; j > 0 && (names[j] = String(k)); end
    q.data = ClimateData(names, Int.(c[:YEARS][1:ny]), c[:ATTRS][1:ny, 1:na]); q.active = true; q.inv_year = Int(c[:IY][1])
    q.nespecies = val(c, :NESPECIES); q.laestb = val(c, :LAESTB) != 0; q.aesntrees = val(c, :AESNTREES); q.aestock = val(c, :AESTOCK); q.mxdenmult = val(c, :CLMXDENMULT)
    for (f, g) in _RST_CLSP; a = getfield(q, g); copyto!(a, 1, c[f], 1, length(a)); end
    q.spcalib = Int(s.control.cycle) == 0 && code < 5 ? Float32[] : c[:SPCALIB][1:length(q.plant_symbols)]
    q.pending_report = nothing; q.dbs_stop = false; val(c, :JCLREF) >= 0 && (_mrep(s).e[:climrept] = true)
    return
end
