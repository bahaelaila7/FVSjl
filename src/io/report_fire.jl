# The FFE tables of the main report (FMFOUT, FMPOFL, FMDOUT, FMSSUM, FMCRBOUT, FMCHRVOUT): the rows of the FVS_* database
# tables in the text layout. The keyword in FMIN gives a report its number (GETID); a report without one is not printed.
# Formats without the `1X,I5,1X` of the scratch file, T positions 7 less.

const _FM_TITLE = Dict(:burn => 36, :cons => 29, :mort => 32, :pot => 32, :fuels => 42, :dwv => 42, :dwc => 42)
function _fm_head(io, s, key::Symbol, rule::Int, title::String; blank::Int = 2)
    for _ in 1:blank; println(io); end
    println(io, "-"^rule)
    println(io, " "^_FM_TITLE[key], "******  FIRE MODEL VERSION 1.0 ******")
    println(io, title)
    _fm_id(io, s); println(io, "-"^rule)
end
_fm_id(io, s) = ffmt(io, "('STAND ID: ',A26,4X,'MGMT ID: ',A4)", rpad(first(strip(s.plot.stand_id), 26), 26), rpad(first(s.plot.mgmt_id, 4), 4))
_ffix(x) = unsafe_trunc(Int, Float32(x))
_met(s) = s.variant isa BritishColumbia || s.variant isa Ontario

function _fm_burn!(io, s, burns)
    met = _met(s); mik = met ? 1.609f0 : 1f0; ftm = met ? 0.3048f0 : 1f0
    _fm_head(io, s, :burn, 113, " "^25 * "BURN CONDITIONS REPORT -- CONDITIONS AT THE TIME OF THE FIRE")
    ffmt(io, "(42X,'MIDFLAME       FLAME  SCORCH',21X,'FUEL MODELS')")
    ffmt(io, "(6X,'------------ % MOISTURE ------------- WIND  SLOPE  LENGTH HEIGHT',12X,31('-'))")
    ffmt(io, "('YEAR  1HR 10HR 100HR  3+ DUFF LIVE W LIVE H " * (met ? "(KMH)  (%)    (M)    (M)  " : "(MPH)  (%)    (FT)  (FT)  ") * "FIRE TYPE   ',4('MOD %WT '))")
    println(io, "-"^113)
    for b in burns
        m = b.mois
        fm = isempty(b.models) || length(b.models) == 1 && Int(b.models[1][1]) == 0 ? [(0, 100)] : [(Int(x[1]), _ffix(Float32(x[2]) * 100f0 + 0.5f0)) for x in b.models[1:_nfmods(b.models)]]
        ffmt(io, "(I4,5F5.0,F6.0,1X,F6.0,1X,F5.1,I6,2F7.1,2X,A,T82,8(1X,I3))", b.year, (m[1, k] * 100f0 for k in 1:5)..., m[2, 1] * 100f0, m[2, 2] * 100f0,
             b.wind * mik, _ffix(Float32(b.slope) * 100f0), b.flame * ftm, b.scorch * ftm, String(b.fire_type), ((x...,) for x in fm)...)
    end
end

function _fm_cons!(io, s, burns)
    met = _met(s); cv(x) = met ? Float32(x) * _CONV_TONS : Float32(x)
    _fm_head(io, s, :cons, 104, " "^27 * "FUEL CONSUMPTION & PHYSICAL EFFECTS REPORT" * (met ? "" : " (BASED ON STOCKABLE AREA)"))
    ffmt(io, "(5X,'PERCENT',11X,'FUEL CONSUMED $(met ? "(TONNES/HA)" : "(TONS/ACRE)")',12X,12X,9X,6X,'%',2X,'     SMOKE')")
    ffmt(io, "(5X,'MINERAL',61('-'),9X,3X,'TREES',1X,'  PRODUCTION')")
    ffmt(io, "(6X,'SOIL',1X,45X,'HERB&',6X,' TOTAL',2X,'%CONSUME',1X,' WITH ',2X,' $(met ? "(TONNES/HA)" : "(TONS/ACRE)")')")
    println(io, met ? "YEAR EXPOSR  LITR  DUFF  0-7.6   7.6+ -15.2 -30.5 30.5+ SHRUB CRWNS CONS.  DUFF 7.6+ CRWNG   <2.5   < 10" :
                      "YEAR EXPOSR  LITR  DUFF   0-3\"    3\"+  3-6\" 6-12\"  12\"+ SHRUB CRWNS CONS.  DUFF 3\"+  CRWNG   <2.5   < 10")
    println(io, "-"^104)
    for b in burns
        c = b.consumption
        ffmt(io, "(I4,1X,I4,3X,2(F5.1,1X),2(F6.1,1X),5(F5.1,1X),F6.1,2X,I3,1X,I3,2X,I4,2X,F6.2,1X,F6.2)", b.year, _ffix(c.min_soil_exp),
             cv(c.litter), cv(c.duff), cv(c.lt3), cv(c.ge3), cv(c.s3to6), cv(c.s6to12), cv(c.ge12), cv(c.herb_shrub), cv(c.crowns), cv(c.total),
             _ffix(c.pct_duff), _ffix(c.pct_ge3), Int(c.pct_crowning), cv(c.smoke25), cv(c.smoke10))
    end
end

function _fm_mort!(io, s, burns)
    met = _met(s); v = s.variant; low = s.fire.user.lowdbh
    east = v isa Southern || v isa CentralStates || v isa LakeStates || v isa Northeast || v isa Ontario
    _fm_head(io, s, :mort, 117, " "^42 * "MORTALITY REPORT (BASED ON STOCKABLE AREA)")
    ffmt(io, "(20X,'" * (met && !east ? "   " : "") * "NUMBER KILLED / NUMBER BEFORE (BY DIAMETER CLASS IN $(met ? "CM" : "INCHES"))',T104,'BASAL    $(east ? "MERCH" : "TOTAL")')")
    lo = met ? low .* 2.54f0 : low
    ffmt(io, met ? "('YEAR  SP  ',6(1X,F5.1,'-',F5.1,1X),4X,'>=',F5.1,T103,'  AREA     CU M')" :
                   "('YEAR  SP  ',6(2X,F4.1,'-',F4.1,2X),4X,'>=',F4.1,T104,'AREA     CU FT')", ((lo[k], lo[k+1]) for k in 1:6)..., lo[7])
    println(io, "-"^117)
    tph(x) = met ? Float32(x) / 0.4046945f0 : Float32(x)
    for b in burns
        first_row = true
        rows = Any[(rpad(sm.fvs, 3), sm.clskil, sm.totcls, sm.bakill, sm.volkill) for sm in b.species_mort]
        push!(rows, ("ALL", b.clskil, b.totcls, b.killed_ba, b.killed_vol))
        for (name, kil, tot, ba, vol) in rows
            sum(tot) > 0f0 || continue
            line = join(tot[k] > 0f0 ? sprint(io -> ffmt(io, "(1X,I5,'/',I5,1X)", _ffix(tph(kil[k])), _ffix(tph(tot[k])))) |> x -> rpad(chomp(x), 13) : " "^13 for k in 1:7)
            ffmt(io, "(A4,2X,A3,1X,A90,T101,F8.2,I9)", first_row ? lpad(b.year, 4) : "    ", name, rpad(line, 90),
                 met ? Float32(ba) * 0.2295643f0 : ba, _ffix(met ? Float32(vol) * 0.0699713f0 : vol))
            first_row = false
        end
    end
end

_fm_models(m, w) = (r = [(Int(m[k]), Int(w[k])) for k in eachindex(m) if m[k] != 0]; isempty(r) ? [(0, 0)] : r)
_fm_models(m, w, nf::Int) = any(!=(0), m) ? [(Int(m[k]), Int(w[k])) for k in 1:min(nf, length(m))] : fill((0, 0), nf)
function _fm_pot!(io, s, rows)
    met = _met(s); cfim = met && s.control.cfim.on; two = s.variant isa Southern || s.variant isa CentralStates; r32 = "-"^132
    _fm_head(io, s, :pot, 132, " "^40 * "POTENTIAL FIRE REPORT (BASED ON STOCKABLE AREA)")
    if met
        println(io, "FIRE        WIND  TEMP ----- FUEL MOISTURE CONDITIONS (PERCENT) ------")
        println(io, "CONDITION (KM/H)   (C)   <0.6    .6-2.5 2.5-7.6    >7.6    DUFF  LIVE WOODY   LIVE HERB    BUI   DMC    DC")
    else
        println(io, "FIRE        WIND   TEMP ------------- FUEL MOISTURE CONDITIONS (PERCENT) ---------------")
        println(io, "CONDITION   (MPH)   (F) 0-0.25\"  0.25-1\"   1-3\"     3\"+   DUFF    LIVE WOODY   LIVE HERB")
    end
    cond = rows[1][2].cond; tm = rows[1][2].tmois
    for (k, lab) in enumerate(("SEVERE  ", "MODERATE"))
        c = cond[k]
        if met
            m = 100f0 .* (tm[k][1, 1], tm[k][1, 2], tm[k][1, 3], tm[k][1, 4], tm[k][1, 5], tm[k][2, 1], tm[k][2, 2])
            t = unsafe_trunc(Int, Float32(c.potemp) * 0.554f0 + (-17.7f0))
            ffmt(io, "('$lab',3X,F5.1,3X,I3,2X,F5.0,5X,4(F5.0,3X),2(4X,F5.0,3X),3(F4.0,2X))", Float32(c.wind) * 1.609f0, t, m..., _fm_bui(s, m[5])...)
        else
            ffmt(io, "('$lab',3X,F5.1,3X,I3,2X,F5.0,5X,4(F5.0,3X),2(4X,F5.0,3X))", c.wind, c.temp, c.mois...)
        end
    end
    println(io, r32)
    if two
        println(io, "      FLAME LENGTH CNPY CANPY    POTENTIAL MORTALITY  POTEN. SMOKE")
        ffmt(io, "(6X,12('-'),' BASE BULK   ',1X,35('-'),7X,'FUEL MODELS (SEV.)',17X,'FUEL MODELS (MOD.)')")
        ffmt(io, "(6X,'SEVERE MODER HT  DENSTY ',2X,'SEV. MOD. SEV.  ','MOD.   SEV.  MOD.   ',31('-'),3X,31('-'))")
        ffmt(io, "('YEAR   FT     FT   FT   KG/M3   %BA  %BA (MER CU VOL)  (T/A <2.5) ',1X,4(' MOD %WT'),2X,4(' MOD %WT'))")
    elseif cfim
        println(io, "     FL(M) FIRE SURFACE  TOTAL    BYRAM    INTSY CNPY CNPY  POTENTIAL MORTALITY POTEN. SMOKE", " "^16, "%CROWN    POT. CONS (SEV)")
        println(io, "     TOTAL TYPE   ROS (M/MIN)    INTENSTY  CLASS BASE BULK  ", "-"^19, " ", "-"^12, "   FUEL MODELS    BURN        PROP.")
        ffmt(io, "(5X,5('-'),1X,4('-'),2(1X,7('-')),2X,8('-'),2X,5('-'),'  HT DNSTY  SEV  MOD   SEV  MOD   SEV  MOD   ',15('-'),1X,7('-'),1X,15('-'))")
        ffmt(io, "('YEAR  S  M S  M  S   M   S   M ',4X,'S   M   S  M   M  KG/M3  %BA  %BA  TOT CU VL  (T/H <2.5) ',2(' MOD %WT'),2X,'S   M   SML  LRG  DUF+LIT')")
    elseif met
        println(io, "       FLAME LENGTH  (M)  FIRE  PROB OF  TORCH  CROWN CNPY CANPY    POTENTIAL MORTALITY  POTEN. SMOKE")
        ffmt(io, "(6X,' SURFACE     TOTAL  TYPE TORCHING',2('  INDEX'),' BASE BULK   ',22('-'),1X,12('-'),11X,'FUEL MODELS')")
        ffmt(io, "(6X,10('-'),1X,7('-'),1X,4('-'),1X,9('-'),' SEVERE SEVERE   HT DENSTY SEV. MOD.  SEV.  MOD.  SEV. MOD.   ',31('-'))")
        ffmt(io, "('YEAR   SEV   MOD SEV MOD S  M  SEV  MOD ',1X,'KM/HR',2X,'KM/HR    M KG/M3  %BA  %BA (TOT CU VOL) (T/H <2.5)  ',4(' MOD %WT'))")
    else
        println(io, "      FLAME LENGTH (FT)  FIRE PROB OF   TORCH  CROWN CNPY CANPY    POTENTIAL MORTALITY  POTEN. SMOKE")
        ffmt(io, "(6X,' SURFACE    TOTAL  TYPE TORCHING',2('  INDEX'),' BASE BULK   ',22('-'),1X,12('-'),11X,'FUEL MODELS')")
        ffmt(io, "(6X,10('-'),1X,7('-'),1X,4('-'),1X,9('-'),' SEVERE SEVERE HT  DENSTY SEV. MOD. SEV.  MOD.   SEV.  MOD.   ',31('-'))")
        ffmt(io, "('YEAR  SEV   MOD  SEV MOD S  M SEV   MOD',1X,'MI/HR',2X,'MI/HR  FT  KG/M3   %BA  %BA (TOT CU VOL)  (T/A <2.5) ',4(' MOD %WT'))")
    end
    println(io, r32)
    for (yr, r) in rows
        if two
            list(m, w, nf) = sprint(b -> ffmt(b, "(8I4)", _fm_models(m, w, nf)...))[1:end-1]
            ffmt(io, "(I4,2(1X,F5.1),2X,I3,1X,F6.3,1X,2(2X,I3),1X,I5,1X,I6,2X,F4.2,1X,F5.2,2X,A,2X,A)", yr, r.surf_sev, r.surf_mod, Int(r.canopy_ht), r.cbd,
                 Int(r.mort_ba_sev), Int(r.mort_ba_mod), Int(r.mort_vol_sev), Int(r.mort_vol_mod), r.smoke_sev, r.smoke_mod, rpad(list(r.smod, r.swt, r.snfmods), 32), list(r.fmod, r.fwt, r.nfmods))
        elseif met
            ftm(x) = Float32(x) * 0.3048f0; vo(x) = _ffix(Float32(x) * 0.0699713f0); smk(x) = Float32(x) * _CONV_TONS
            if cfim            # FORMAT 69; the last three heading groups have no columns in the row
                a = r.cfim_sev; b = r.cfim_mod
                ffmt(io, "(I4,2(1X,F5.1),2(1X,I3),1X,A1,2X,A1,2(1X,F3.1),2(1X,I4),2(1X,I1),1X,I3,2X,F5.3,2(2X,I3),2X,I4,1X,I4,2X,F4.2,1X,F4.2,2X,8(1X,I3))", yr, ftm(r.surf_sev),
                     ftm(r.surf_mod), _ffix(ftm(r.tot_sev) + 0.5f0), _ffix(ftm(r.tot_mod) + 0.5f0), first(r.type_sev, 1), first(r.type_mod, 1), a.ros, b.ros, _ffix(a.byram),
                     _ffix(b.byram), a.fcls, b.fcls, _ffix(Float32(r.canopy_ht) * 0.3048f0), r.cbd, Int(r.mort_ba_sev), Int(r.mort_ba_mod), vo(r.povolk_sev), vo(r.povolk_mod),
                     smk(r.smoke_sev), smk(r.smoke_mod), _fm_models(r.fmod, r.fwt, r.nfmods)...)
                continue
            end
            ffmt(io, "(I4,2(1X,F5.1),2(1X,I3),1X,A1,2X,A1,2(1X,F4.2),2(1X,F6.1),1X,I4,1X,F5.3,2(2X,I3),1X,I5,1X,I6,2X,F4.2,1X,F4.2,2X,8(1X,I3))", yr, ftm(r.surf_sev), ftm(r.surf_mod),
                 _ffix(ftm(r.tot_sev) + 0.5f0), _ffix(ftm(r.tot_mod) + 0.5f0), first(r.type_sev, 1), first(r.type_mod, 1), r.ptorch_sev, r.ptorch_mod, Float32(r.torch_index) * 1.609f0,
                 Float32(r.crown_index) * 1.609f0, _ffix(Float32(r.canopy_ht) * 0.3048f0), r.cbd, Int(r.mort_ba_sev), Int(r.mort_ba_mod), vo(r.povolk_sev), vo(r.povolk_mod),
                 smk(r.smoke_sev), smk(r.smoke_mod), _fm_models(r.fmod, r.fwt, r.nfmods)...)
        else
            ffmt(io, "(I4,2(1X,F5.1),2(1X,I3),1X,A1,2X,A1,2(1X,F4.2),2(1X,F6.1),1X,I3,1X,F6.3,2(2X,I3),1X,I5,1X,I6,1X,F4.2,1X,F5.2,2X,8(1X,I3))", yr, r.surf_sev, r.surf_mod,
                 _ffix(Float32(r.tot_sev) + 0.5f0), _ffix(Float32(r.tot_mod) + 0.5f0), first(r.type_sev, 1), first(r.type_mod, 1), r.ptorch_sev, r.ptorch_mod, r.torch_index, r.crown_index,
                 Int(r.canopy_ht), r.cbd, Int(r.mort_ba_sev), Int(r.mort_ba_mod), Int(r.mort_vol_sev), Int(r.mort_vol_mod), r.smoke_sev, r.smoke_mod, _fm_models(r.fmod, r.fwt, r.nfmods)...)
        end
    end
end
# metric/fire/vbase/fmpofl.f:365-383: BUI, DMC and DC of the scenario's duff moisture (percent)
function _fm_bui(s, m5::Float32)
    dc = s.control.cfim.dc
    dmc = m5 > 20f0 ? 244.7f0 - 43.4f0 * flog(m5 - 20f0) : 244.7f0 - 43.4f0 * flog(0.5f0)
    return (_cfim_bui(m5 / 100f0, dc), max(dmc, 0f0), dc)
end

function _fm_fuels!(io, s, rows)
    met = _met(s); cv(x) = met ? Float32(x) * _CONV_TONS : Float32(x); ni(x) = round(Int, cv(x), RoundNearestTiesAway)
    _fm_head(io, s, :fuels, 122, " "^52 * "ALL FUELS REPORT (BASED ON STOCKABLE AREA)")
    u = met ? "(TONNES/HA)" : "(TONS/ACRE)"
    println(io, " "^52, "ESTIMATED FUEL LOADINGS")
    ffmt(io, "(21X,'SURFACE FUEL $u ',26X,'STANDING WOOD $u')")
    ffmt(io, "(5X,59('-'),2X,35('-'))")
    ffmt(io, "(20X,'DEAD FUEL ',21X,'LIVE',15X,'DEAD',12X,'LIVE')")
    ffmt(io, met ? "(5X,39('-'),'--  ----------  SURF  -----------   ---------------        TOTAL TOTAL BIOMASS')" :
                   "(5X,39('-'),'--  ---------- SURF   -----------   ---------------        TOTAL TOTAL BIOMASS')")
    println(io, met ? "YEAR LITT.  DUFF  <7.6  >7.6 -15.2 -30.5   >30  HERB SHRUB TOTAL   <7.6  >7.6   FOL  <7.6  >7.6 TOTAL BIOMASS CONS REMOVED" :
                      "YEAR LITT.  DUFF  0-3\"   >3\"  3-6\" 6-12\"  >12\"  HERB SHRUB TOTAL   0-3\"   >3\"   FOL  0-3\"   >3\" TOTAL BIOMASS CONS REMOVED")
    println(io, "-"^122)
    for row in rows
        f = row[3]
        ffmt(io, "(I4,1X,F5.2,1X,6(F5.1,1X),2(F5.2,1X),F5.1,1X,F6.2,1X,3(F5.1,1X),I5,1X,I5,1X,I5,I6,1X,I6)", row[1], cv(f.litter), cv(f.duff), cv(f.lt3), cv(f.ge3),
             cv(f.s3to6), cv(f.s6to12), cv(f.ge12), cv(f.herb), cv(f.shrub), cv(f.surf_total), cv(f.snag_lt3), cv(f.snag_ge3), cv(f.foliage), cv(f.live_lt3),
             ni(f.live_ge3), ni(f.stand_total), ni(f.total_biomass), ni(f.consumed), ni(f.removed))
    end
end

function _fm_dwv!(io, s, rows)
    met = _met(s); cv(x) = round(Int, met ? Float32(x) * 0.0699713f0 : Float32(x), RoundNearestTiesAway)
    _fm_head(io, s, :dwv, 134, " "^46 * "DOWN DEAD WOOD VOLUME REPORT (BASED ON STOCKABLE AREA)")
    println(io, " "^30, "ESTIMATED DOWN WOOD VOLUME ", met ? "(M3/HA) BY SIZE CLASS (CM)" : "(CUFT/ACRE) BY SIZE CLASS (INCHES)")
    ffmt(io, "(33X,'HARD ',61X,'SOFT')"); ffmt(io, "(6X,62('-'),4X,62('-'))")
    println(io, met ? "YEAR    0-8   8-15  15-30   30-51   51-89  89-127    >=127      TOT       0-8   8-15  15-30   30-51   51-89  89-127    >=127      TOT " :
                      "YEAR    0-3    3-6   6-12   12-20   20-35   35-50     >=50      TOT       0-3    3-6   6-12   12-20   20-35   35-50     >=50      TOT ")
    println(io, "-"^134)
    for row in rows
        ffmt(io, "(I4,1X,3(I6,1X),3(I7,1X),2(I8,1X),3X,3(I6,1X),3(I7,1X),2(I8,1X))", row[1], map(cv, row[5].vol_hard)..., map(cv, row[5].vol_soft)...)
    end
end
function _fm_dwc!(io, s, rows)
    met = _met(s)
    _fm_head(io, s, :dwc, 122, " "^46 * "DOWN DEAD WOOD COVER REPORT (BASED ON STOCKABLE AREA)")
    println(io, " "^30, "ESTIMATED DOWN WOOD PERCENT COVER (%) BY SIZE CLASS ", met ? "(CM)" : "(INCHES)")
    ffmt(io, "(30X,'HARD ',53X,'SOFT')"); ffmt(io, "(6X,56('-'),2X,58('-'))")
    println(io, met ? "YEAR   8-15   15-30   30-51   51-89  89-127   >=127     TOT      8-15   15-30   30-51   51-89  89-127   >=127     TOT " :
                      "YEAR    3-6    6-12   12-20   20-35   35-50    >=50     TOT       3-6    6-12   12-20   20-35   35-50    >=50     TOT ")
    println(io, "-"^122)
    for row in rows; ffmt(io, "(I4,1X,7(F6.1,2X),2X,7(F6.1,2X))", row[1], row[5].cov_hard..., row[5].cov_soft...); end
end

function _fm_snagsum!(io, s, rows)
    met = _met(s); cv(x) = met ? Float32(x) / 0.4046945f0 : Float32(x)
    cl = [unsafe_trunc(Int, met ? x * 2.54f0 : x) for x in s.fire.params.snprcl]; ha = met ? "/HA   " : "/ACRE "; q = met ? "CM" : "\" "
    println(io); println(io, "-"^114); println(io, " "^42, "******  FIRE MODEL VERSION 1.0 ******")
    println(io, "-"^46, " SNAG SUMMARY REPORT (BASED ON STOCKABLE AREA) ", "-"^21)
    ffmt(io, "(' STAND ID: ',A26,4X,'MGMT ID: ',A4)", rpad(first(strip(s.plot.stand_id), 26), 26), rpad(first(s.plot.mgmt_id, 4), 4))
    ffmt(io, "(7X,15('-'),' HARD SNAGS$ha',16('-'),2X,15('-'),' SOFT SNAGS$ha',16('-'),'   GRAND')")
    ffmt(io, met ? "('YEAR ',2(1X,6(' >=',I2.2,'CM'),'  TOTAL'),'   TOTAL')" : "('YEAR  ',2(1X,6(' >=',I2.2,'\" '),' TOTAL '),'  TOTAL')", cl..., cl...)
    ffmt(io, "('---- ',2(1X,7(' ------')),'  ------')")
    for row in rows
        h = map(cv, row[4].hard); f = map(cv, row[4].soft)
        ffmt(io, "(I4,1X,2(1X,7(1X,F6.1)),2X,F6.1)", row[1], h..., f..., h[7] + f[7])
    end
end

function _fm_carbon_head(io, s, rule::Int, title::String)
    u = Int(s.control.carbon_units)
    println(io); println(io)
    println(io, "-"^rule); println(io, " "^30, "******  CARBON REPORT VERSION 1.0 ******"); println(io, title)
    println(io, u == 1 ? " "^25 * "ALL VARIABLES ARE REPORTED IN METRIC TONS/HECTARE" : u == 2 ? " "^27 * "ALL VARIABLES ARE REPORTED IN METRIC TONS/ACRE" :
                " "^30 * "ALL VARIABLES ARE REPORTED IN TONS/ACRE")
    println(io); _fm_id(io, s); println(io, "-"^rule)
end
function _fm_carb!(io, s, rows)
    _fm_carbon_head(io, s, 110, " "^41 * "STAND CARBON REPORT (BASED ON STOCKABLE AREA)")
    foreach(h -> println(io, h), _CARBON_COLHDR); println(io, "-"^110)
    for row in rows
        r = row[2]
        ffmt(io, "(I4,10(2X,F7.1),4X,F7.1)", row[1], r.aboveground, r.merch, r.belowground, r.belowground_dead, r.standing_dead, r.down_wood, r.forest_floor, r.shrub_herb,
             r.total, hasproperty(r, :removed) ? r.removed : 0f0, length(row) >= 6 ? row[6] : 0f0)
    end
end
function _fm_hrv!(io, s, rows)
    _fm_carbon_head(io, s, 122, " "^38 * "HARVESTED PRODUCTS REPORT (BASED ON STOCKABLE AREA)")
    println(io, " "^44, "Merch Carbon"); println(io, " "^43, "-"^15); println(io, "YEAR  Prducts  Lndfill   Energy  Emissns   Stored  Removed"); println(io, "-"^122)
    for (yr, r) in rows; ffmt(io, "(I4,6(2X,F7.1))", yr, r.products, r.landfill, r.energy, r.emissions, r.stored, r.removed); end
end

# report => (its writer, the DATABASE keyword whose field 1 = 2 drops the text)
const _FM_REPORTS = (burn = (_fm_burn!, "BURNREDB"), cons = (_fm_cons!, "FUELREDB"), mort = (_fm_mort!, "MORTREDB"), pot = (_fm_pot!, "POTFIRDB"),
                     fuels = (_fm_fuels!, "FUELSOUT"), dwv = (_fm_dwv!, "DWDVLDB"), dwc = (_fm_dwc!, "DWDCVDB"), snag = (_fm_snagsum!, "SNAGSUDB"),
                     carb = (_fm_carb!, "CARBREDB"), hrv = (_fm_hrv!, "CARBREDB"))
"FMSSUM's GETID: the snag summary gets its number when its first row is written, not from the keyword."
mr_snag_id!(s) = (rpt_on(s) && s.control.ffe_snagsum && !mr_dbonly(s, "SNAGSUDB") && gen_id_fmmain!(s, :snag); nothing)
"GETID in FMMAIN: the number comes before those that RDTREG gave to its reports in this cycle (gradd.f:118, :131)."
function gen_id_fmmain!(s, key::Symbol)
    (rpt_on(s) && !gen_has(s, key)) || return
    gen_id!(s, key); c, n = get(_mrep(s).e, :gen_rdtreg, (-1, 0)); c == s.control.cycle || return
    g = _mrep(s).e[:gen]; insert!(g, n + 1, pop!(g)); _mrep(s).e[:gen_rdtreg] = (c, n + 1)
    return
end
"Is any of the reports `keys` requested (it has a number)?"
mr_wants(s, keys::Symbol...) = rpt_on(s) && any(k -> gen_has(s, k), keys)

"Does nobody ask for a report so far? Then the tables FFE writes in every cycle, with 0 for their number, stay in the scratch file (`mr_genprt!`)."
mr_unasked(s) = rpt_on(s) && !haskey(_mrep(s).e, :gen) && ppe_link(s) === nothing && s.fire !== nothing && s.fire.active

# The scratch file's text of these tables, cycle by cycle (fmpofl.f, fmdout.f, fmcrbout.f, fmchrvout.f). A record is `1X,I5,1X` and the line; the rules
# of fmdout.f's FORMATs 705, 805 and 905 begin `I5` instead, FORMATs 130 and 699 (`/1X,I5`) have no blank after the number. A fire always takes
# numbers (IDSHEAT), so BURNREPT, MORTREPT and FUELREPT never come here.
function _fm_unasked(s, o)::String
    recs = Tuple{Int,Int,String}[]
    for (i, key) in enumerate((:pot, :fuels, :dwv, :dwc, :carb, :hrv))
        f!, kw = _FM_REPORTS[key]
        rows = key === :pot ? o.pf : key === :hrv ? o.hc : o.carb
        (rows === nothing || mr_dbonly(s, kw)) && continue
        for (n, row) in enumerate(rows)
            l = split(chomp(sprint(f!, s, [row])), '\n')
            h = findlast(x -> length(x) >= 110 && all(==('-'), x), l)::Int; io = IOBuffer()
            n == 1 && for k in 1:h
                if isempty(l[k])
                    (k == 1 || key in (:carb, :hrv)) && println(io)
                    println(io, "     0")
                else
                    println(io, key in (:fuels, :dwv, :dwc) && l[k][1] == ' ' && all(in(" -"), l[k]) ? "    0  " : "     0 ", l[k])
                end
            end
            foreach(x -> println(io, "     0 ", x), l[h+1:end])
            push!(recs, (Int(row[1]), i, String(take!(io))))
        end
    end
    return join(r[3] for r in sort!(recs; by = r -> (r[1], r[2])))
end

"`stopped`: a fire has ended the run in this year, after the snag summary and before the other tables of the year (fmmain.f)."
function mr_fire_tables!(s; stopped::Int = 0)
    (s.fire === nothing || !s.fire.active) && return
    o = pop!(_mrep(s).e, :ffe, nothing); o === nothing && return
    haskey(_mrep(s).e, :gen) || (_mrep(s).e[:gen0] = _fm_unasked(s, o); return)
    for (key, (f!, kw)) in pairs(_FM_REPORTS)
        (gen_has(s, key) && !mr_dbonly(s, kw)) || continue
        rows = key in (:burn, :cons, :mort) ? s.fire.burn_reports : key === :pot ? o.pf : key === :hrv ? o.hc : o.carb
        rows === nothing || stopped == 0 || key === :snag || (rows = filter(r -> Int(r[1]) < stopped, rows))
        (rows === nothing || isempty(rows)) || f!(gen_open!(s, key), s, rows)
    end
    return
end

# fofem_input of FMSOILHEAT (fmsoilheat.f:85-234)
function _fm_soil_input(s, mois::Matrix{Float32}, crburn::Float32)
    fs = s.fire; c = zeros(Float32, 11, 2)
    @inbounds for j in 1:11, k in 1:2, l in 1:4; c[j, k] = c[j, k] + fs.cwd[j, k, l]; end
    big(k) = (c[4, k], 0.5f0 * c[5, k], 0.5f0 * c[5, k] + c[6, k], c[7, k] + c[8, k] + c[9, k])
    dc = ntuple(i -> fuel_moisture(i, s.variant)[1, 5], 4); m = mois[1, 5]; duff = c[11, 1] + c[11, 2]
    v = s.variant
    return FofemInput(c[1, 1] + c[1, 2], c[2, 1] + c[2, 2], c[3, 1] + c[3, 2], big(2), big(1), max(0.45f0, duff), duff / 12f0, c[10, 1] + c[10, 2],
                      fs.flive[1], fs.flive[2], 0f0, 0f0, crburn * 100f0, mois[1, 2] * 100f0, mois[1, 4] * 100f0, m * 100f0,
                      algslp(m, collect(dc), Float32[5, 10, 15, 25]),
                      m <= (dc[1] + dc[2]) / 2f0 ? 1 : m <= (dc[2] + dc[3]) / 2f0 ? 2 : m <= (dc[3] + dc[4]) / 2f0 ? 3 : 4, Int(fs.user.soiltp),
                      v isa Union{CentralStates,LakeStates,Northeast,Ontario} ? 4 : v isa Southern ? 3 :
                      v isa Union{Klamath,Olympic,PacificNorthwest,WestCascades} ? 2 : 1,
                      v isa Northeast ? 8 : v isa LakeStates ? 7 : 5)
end

"""
    fm_soilheat!(s, year, mois, burnseas, crburn)

FMSOILHEAT (fire/vbase/fmsoilheat.f): every fire that carries reports its soil heating, asked for or not (IDSHEAT = 0 takes a number).
FOFEM's message goes to the main output instead. The crown loads (TCLOAD) only enter FOFEM's 0-999 tons/acre checks and are passed as 0.
"""
function fm_soilheat!(s, year::Int, mois::Matrix{Float32}, burnseas::Int, crburn::Float32)
    p = _fm_soil_input(s, mois, crburn)
    rpt_on(s) || (first(fm_fofem(p)) == "" || rcdset!(s, 2); return)          # without the report FOFEM's message still sets the exit status
    _tr_fmsoilheat(s, year, burnseas, p)
    msg, tmp, d60, d275 = fm_fofem(p)
    gen_id_fmmain!(s, :soil)
    if msg != ""
        rcdset!(s, 2)                                      # fmsoilheat.f:245
        # fofem_msg is an array of single characters: FORMAT (/' ******** ERROR: …:', A) starts over for each of them
        for ch in msg; print(_mrep(s).out, "\n ******** ERROR: FMSOILHEAT MESSAGE TEXT:", ch, "\n"); end
        return
    end
    io = gen_open!(s, :soil); println(io); println(io, "-"^75)
    ffmt(io, "(T14,'FOFEM SOIL HEATING ESTIMATES FOR SIMULATED FIRES'/'STAND ID: ',A26,' MGMT ID: ',A4,T64,'DEPTH WHERE'/" *
             "'      --TEMP IN CELCIUS AT THESE DEPTHS BELOW SURFACE (CM)---  TEMP EXCEEDS')", rpad(first(strip(s.plot.stand_id), 26), 26), rpad(first(s.plot.mgmt_id, 4), 4))
    println(io, "YEAR ", join(lpad(i, 4) for i in 0:13), "   60  275 C"); println(io, "-"^75)
    println(io, lpad(year, 4), " ", join(lpad(x, 4) for x in tmp), lpad(d60, 5), lpad(d275, 5))
    return
end
