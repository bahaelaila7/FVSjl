# =============================================================================
# echo_extensions.jl — what the extension keyword blocks write under "OPTIONS SELECTED BY INPUT" of the main report.
#
# The handlers (kw_fmin!, kw_rdin!, kw_estab!, kw_coverin!, …) write each line where the Fortran reader does; here are the FORMATs of those
# readers, as they stand in the source (block => label => FORMAT), and what the readers share. `_m` = the metric copy BC and ON link, only
# the FORMATs that differ; :strp = strp/esin.f where it differs from estb/esin.f.
# =============================================================================

function _xfmt(s, b::Symbol, n::Int)::String
    if _metric_variant(s.variant)
        d = get(_XF, Symbol(b, :_m), nothing)
        (d !== nothing && haskey(d, n)) && return d[n]
    end
    haskey(_XF[b], n) && return _XF[b][n]
    b === :strp && return _XF[:esin][n]
    error("no FORMAT $n in reader $b")
end

@inline _xon(s) = rpt_on(s) && !s.control.fatal                 # nothing is read or written after ERRGRO(.FALSE.,·)
"`WRITE(JOSTND,n) list` with FORMAT `n` of reader `b`."
xw(s, b::Symbol, n::Int, list...) = (_xon(s) && rpt(s, _xfmt(s, b, n), list...); nothing)
"`IF(LKECHO)WRITE(JOSTND,n) list`."
xe(s, b::Symbol, n::Int, list...) = ((_xon(s) && rpt_echo(s)) && rpt(s, _xfmt(s, b, n), list...); nothing)

"`IF(LKECHO)WRITE(JOSTND,'fmt') list` (a format in the WRITE)."
xe_fmt(s, fmt::String, list...) = ((_xon(s) && rpt_echo(s)) && rpt(s, fmt, list...); nothing)

# IFIX / INT of a REAL field; ARRAY(i) as read (before the metric conversion some handlers get their fields with).
_ifix(x)::Int = _ev_ifix(x)
_raw_field(r::KeywordRecord, i::Int)::Float32 =
    (i <= length(r.fields) && r.present[i] && _looks_numeric(r.fields[i])) ? something(_g10_read(r.fields[i]), 0f0) : 0f0

# FNDKEY miss (fndkey.f FORMAT 85), then the readers' ERRGRO(.TRUE.,1).
function xnokey!(s, r::KeywordRecord, kr)
    rpt(s, "(/1X,'''',A8,''' :KEYWORD SPECIFIED')", r.name)
    errgro!(s, 1; irecnt = kr.record_count)
    return
end

# KEYDMP (base/keydmp.f) of card `r`. SPDECD dumps the card it was given: the last one KEYRDR read (`_rpt_card!`).
function _rpt_card!(s, kr, r)
    rpt_on(s) || return
    e = _mrep(s).e; e[:card] = (r, kr.record_count); e[:kw] = (kr, r); e[:raw] = copy(r.values)
    return
end
function rpt_keydmp(s, n::Integer, r::KeywordRecord)
    rpt(s, "(/,' CARD NUM =',I5,'; KEYWORD FIELD = ''',A8,''''/'      PARAMETERS ARE:',12F14.12,/'      COL 11 TO 130 =''',12A10,'''')",
        n, r.name, r.values, r.fields)
end
rpt_keydmp(s, kr::KeywordReader, r::KeywordRecord) = rpt_keydmp(s, kr.record_count, r)
rpt_keydmp(s) = ((rpt_on(s) && haskey(_mrep(s).e, :card)) && ((r, n) = _mrep(s).e[:card]; rpt_keydmp(s, n, r)); nothing)

# FMKEYDMP (fmin.f): FMIN's own copy of KEYDMP.
function _fmkeydmp(s, r::KeywordRecord, kr)
    rpt_on(s) || return
    xw(s, :fmin, 70, kr.record_count, r.name, [_raw_field(r, i) for i in 1:12])
    xw(s, :fmin, 71, r.fields)
    return
end

"JSP(ISP): blank for a species slot the variant does not use (`__` here; pn, wc blkdat.f)."
_jsp4(s, isp::Integer) = (a = rpad(first(s.coef.code_alpha[isp], 4), 4); startswith(a, "__") ? "    " : a)

"NAMGRP(g): the name of species group `g`; one that no SPGROUP defined has the name of grinit.f DO I=1,30."
_namgrp(s, g::Int) = get(s.control.sp_group_names, g, 1 <= g <= 30 ? "GROUP$g" : "")

"""
    spkard(s, field, isp, n = 3) -> String

KARD(IPOS)(1:n) as SPDECD / SGDECD leave it for a field that decoded to `isp`: "ALL", the code as typed (upper-cased, at most 3
characters), the species' 2-letter code for a number, the group's name.
"""
function spkard(s, field::AbstractString, isp::Integer, n::Int = 3)::String
    k = if isp < 0
        _namgrp(s, -Int(isp))                                                 # KARD=NAMGRP(-ISPC)
    elseif isp > 0 && unsafe_trunc(Int, _looks_numeric(field) ? something(_g10_read(String(field)), 0f0) : 0f0) != 0
        _nsp2(s, Int(isp))                                                    # CNSP(ISP)(1:2)
    else
        t = uppercase(first(lstrip(field), 3)); i = findfirst('0', t)         # spdecd.f:43-59
        (isempty(t) || i !== nothing) ? "ALL" : (length(rstrip(t)) == 1 ? " " * t[1:1] : t)
    end
    return rpad(first(k, n), n)
end
# The card as SPDECD leaves it (ARRAY and KARD of field `i` replaced), for a KEYDMP that comes after it.
function _spdecd_card(s, r::KeywordRecord, i::Int, isp::Integer)::KeywordRecord
    c = deepcopy(r)
    if isp == -999                                                        # spdecd.f:31-95: a number out of range stays as typed, a code is cut to TEMP
        f = r.fields[i]
        (_looks_numeric(f) && unsafe_trunc(Int, something(_g10_read(String(f)), 0f0)) != 0) && return c
        k = uppercase(first(lstrip(f), 3)); length(rstrip(k)) == 1 && (k = " " * k[1:1])
        c.fields[i] = rpad(k, 10); return c
    end
    c.fields[i] = spkard(s, r.fields[i], isp, 10); c.values[i] = Float32(isp)
    return c
end
# ISPGRP(g,92): the length of the group's name.
_spgrp_len(s, isp::Integer) = isp < 0 ? length(rstrip(get(s.control.sp_group_names, -Int(isp), ""))) : 3

const _XF = Dict{Symbol,Dict{Int,String}}(
    :fmin => Dict{Int,String}(                                   # fire/base/fmin.f
        70 => "(/'CARD NUM =',I8,'; KEYWORD FIELD = ''',A8,''''/'     NUMBERS=',12F13.7)",
        71 => "('     CHARS  =',12('''',A10,'''':','))",
        110 => "(/A8,'   DATE/CYCLE ',I4,' SPECIES=',A,' (CODE=',I3,') IS MARKED FOR CUTTING IN SUBSEQUENT SALVAGE OPERATIONS. ')",
        111 => "(/A8,'   DATE/CYCLE ',I4,' SPECIES=',A,' (CODE=',I3,') IS MARKED TO BE LEFT IN SUBSEQUENT SALVAGE OPERATIONS. ')",
        210 => "(/A8,'   END OF FIRE MODEL OPTIONS.')",
        310 => "(/A8,'   VISUALIZATION IMAGES PER FIRE= ',I4)",
        415 => "(/A8,'   THE BURN CONDITIONS REPORT WILL BE WRITTEN WHEN A FIRE OCCURS.')",
        510 => "(/A8,'   IN DATE/CYCLE ',I4,' FUEL MOISTURE VALUES (%) WILL BE:',/T12,'1HR: ',F5.1,' 10HR: ',F5.1,' 100HR: ',F5.1,' " *
            "3+: ',F5.1,' DUFF: ',F5.1,' LIVE WOODY: ',F5.0,' LIVE HERB: ',F5.0)",
        610 => "(/A8,T12,'FIRE CONDITIONS IN DATE/CYCLE ',I4,' WILL BE: WIND: ',F5.1,' MPH.'/T12,'FUEL MOISTURE VALUES WILL USE THE " *
            "PRESET MOISTURE CONDITION ',F3.0/T12,'TEMPERATURE: ',F5.0,' DEGREES F.'/T12,'MORTALITY CODE: ',F2.0,' (0 = TURN OFF " *
            "FFE MORTALITY, 1 = FFE ESTIMATES MORTALITY)'/T12,'PERCENTAGE OF THE STAND BURNED: ',F6.1/T12,'SEASON OF THE BURN: " *
            "',F2.0,' (1 = EARLY SPRING (COMPACT LEAVES), 2 = BEFORE GREENUP, 3 = AFTER GREENUP, 4 = FALL)')",
        717 => "(/A8,T12,'IN DATE/CYCLE ',I4,' FLAME LENGTH WILL BE: ',F6.1,' FT.')",
        719 => "(/A8,T12,'IN DATE/CYCLE ',I4,' FLAME LENGTH WILL BE CALCULATED BASED ON APPLICABLE CONDITIONS,',/T12,'AND THEN " *
            "MULTIPLIED BY ',F7.3)",
        721 => "(T12,'THE MODEL PREDICTS THE % CROWNING.')",
        722 => "(T12,F5.1,' % OF THE CROWN WILL UNDERGO CROWNING.')",
        723 => "(T12,'SCORCH HEIGHT =',F10.2)",
        810 => "(/A8,'   THE POTENTIAL FIRE REPORT WILL BE PRINTED.')",
        915 => "(/A8,'   FOR SPECIES ',A,', THE RATE-OF-FALL CORRECTION MULTIPLIER IS: ',F6.3,/T12,'THE SNAG AGE BY WHICH THE LAST 5% " *
            "FALL: ',F6.1)",
        1005 => "(/A8,'   FOR SPECIES ',A,', THE YEARS TO 50% HT LOSS FOR INITIALLY HARD SNAGS IS: ',I4,/T12,' AND FOR INITIALLY SOFT " *
            "SNAGS IS: ',I4,/T12,'YEARS TO THE NEXT 30% HT LOSS FOR INITIALLY HARD SNAGS: ',I4,/T12,' AND FOR INITIALLY SOFT SNAGS " *
            "IS: ',I4)",
        1115 => "(/A8,'   FOR SPECIES ',A,', THE RATE-OF-DECAY CORRECTION MULTIPLIER IS:',F5.3)",
        1215 => "(/A8,'   THE SNAG LIST WILL BE OUTPUT STARTING IN DATE/CYCLE ',I4,','/T12,'FOR ',I4,' YEARS.'/T12,'OUTPUT WILL BE " *
            "PRINTED TO UNIT ',I3)",
        1216 => "(T12,'HEADINGS WILL',A,'BE PRINTED.')",
        1350 => "(/A8,'   THE LOWER BOUNDARY FOR EACH DBH CLASS FOR PRINTING THE SNAG OUTPUT (IN INCHES): " *
            "',/T12,6('CLASS',I2,'=',F4.1:'; '))",
        1404 => "(/A8,'   ***KEYWORD IS A LANDSCAPE-LEVEL KEYWORD ONLY')",
        1410 => "(/A8,'   THE FOLLOWING LANDSCAPE-LEVEL REPORTS WILL BE PRINTED EACH YEAR: ')",
        1420 => "(T17,'LOADING CATEGORIES FOR FUEL AND SNAGS, UNIT: ',I3)",
        1430 => "(T17,'PERCENT OF LANDSCAPE USING EACH FUEL MODEL, UNIT: ',I3)",
        1440 => "(T17,'FIRE EFFECTS & POTENTIAL FLAME LENGTH INFO, UNIT: ',I3,/T17,'THE AREA WILL BE GROUPED INTO FLAME LENGTHS THAT " *
            "ARE ABOVE OR BELOW ',I3,' FEET AND ABOVE ',I3,' FEET.')",
        1450 => "(T12,'TABLE HEADINGS WILL NOT BE PRINTED.')",
        1490 => "(/A8,'     NO LANDSCAPE-LEVEL REPORTS WILL BE PRINTED')",
        1515 => "(/A8,'   THE ALL FUELS REPORT WILL BE PRINTED.')",
        1650 => "(/A8,'   THE TOTAL DECAY RATES FOR DECAY CLASS',I2,' WILL BE',/T12,'LITTER: ',F5.3,' DUFF: ',F5.3,' 0-.25: ',F5.3,' " *
            ".25-1: ',F5.3,' 1-3: ',F5.3,' >3: ',F5.3)",
        1655 => "(/A8,'   THE TOTAL DECAY RATES FOR ALL DECAY CLASSES WILL BE',/T12,'LITTER: ',F5.3,' DUFF: ',F5.3,' 0-.25: ',F5.3,' " *
            ".25-1: ',F5.3,' 1-3: ',F5.3,' >3: ',F5.3)",
        1660 => "(/A8,'    **** NO DECAY CLASS WAS SPECIFIED. KEYWORD WILL BE IGNORED!')",
        1750 => "(/A8,'   THE PROPORTION OF THE DECOMPOSING  MATERIAL WHICH GOES TO DUFF IN DECAY POOL ',I2,' IS:',/T12,'LITTER: " *
            "',F4.2,' 0-.25: ',F4.2,' .25-1: ',F4.2,' 1-3: ',F4.2,' >3: ',F4.2)",
        1755 => "(/A8,'   THE PROPORTION OF THE DECOMPOSING  MATERIAL WHICH GOES TO DUFF IS',/T12,'LITTER: ',F4.2,' 0-.25: ',F4.2,' " *
            ".25-1: ',F4.2,' 1-3: ',F4.2,' >3: ',F4.2)",
        1760 => "(/A8,'    ****NO DECAY POOL WAS SPECIFIED. KEYWORD WILL BE IGNORED!')",
        1860 => "(/A8)",
        1905 => "(/A8,'   FOR SPECIES ',A,', THE FUEL DECAY CLASS  HAS BEEN CHANGED TO:',I1)",
        2010 => "(/A8,'   IN DATE/CYCLE ',I4,' THE PROPORTION OF SNAGS THAT ARE BETWEEN ',F4.0,' AND ',F4.0,/T12,'INCHES DBH AND HAVE " *
            "BEEN DEAD LESS THAN ',F4.0,' YEARS AND ARE ')",
        2011 => "(T12,A,' THAT WILL BE REMOVED AS A SALVAGE CUT IS ',F5.3)",
        2012 => "(T12,'THE PROPORTION OF TREATED SNAGS THAT WILL REMAIN IN THE STAND IS ',F5.3)",
        2110 => "(/A8,'   INITIAL HARD FUEL VALUES (TONS/ACRE) ARE (-1.0=NO VALUE SPECIFIED): FUELS <1\"=',F5.1,'; FUELS " *
            "1-3\"=',F5.1/T12,'FUELS 3-6\"=',F5.1,'; FUELS 6-12\"=',F5.1,'; FUELS 12-20\"=',F5.1,'; LITTER=',F5.1,'; " *
            "DUFF=',F5.1/T12,'FUELS <.25\"=',F5.1,'; FUELS .25-1\"=',F5.1/T12,'FUELS 20-35\"=',F5.1,'; FUELS 35-50\"=',F5.1,'; " *
            "FUELS >50\"=',F5.1)",
        2210 => "(/A8,'   INITIAL SNAG CHARACTERISTICS (-1.0=NO VALUE SPECIFIED): SPECIES: ',A,'; DBH AT DEATH (IN): " *
            "',F5.1,/T12,'HEIGHT AT DEATH (FT): ',F5.1,'; CURRENT HEIGHT: ',F5.1,'; AGE: ',F4.0,'; DENSITY (STEMS/ACRE): ',F6.1)",
        2310 => "(/A8,'   IN DATE/CYCLE ',I4,' A ',A,' BURN WILL OCCUR.')",
        2312 => "(T12,'PERCENT OF THE STAND AREA FROM WHICH FUEL IS COLLECTED (AFFECTED AREA):',T85,F4.0/T12,'PERCENT OF THE AFFECTED " *
            "AREA WHERE THE FUEL IS CONCENTRATED:',T85,F4.0/T12,'PERCENT OF THE FUEL FROM THE AFFECTED AREA THAT IS " *
            "COLLECTED:',T85,F4.0/T12,'PERCENT OF THE TREES IN THE STAND WILL DIE AS A RESULT OF THE FIRE:',T85,F4.0)",
        2420 => "(/A8,'   THE PROPORTIONS OF SOFT OR SMALL SNAGS TO FALL AFTER A BURN ARE (RESPECTIVELY): ',F4.2,F5.2,/T12,'THE NUMBER " *
            "OF YEARS IN WHICH THEY FALL IS: ',F4.0,' SMALL SNAGS ARE THOSE LESS THAN: ',F4.0,' INCHES DBH.',/T12,'THE THRESHOLD " *
            "SCORCH HEIGHT FOR THE POST-BURN FALLING IS: ',F5.1)",
        2510 => "(/A8,'   IN DATE/CYCLE ',I4,' FUEL TREATMENT TYPE IS ',I2,' AND HARVEST TYPE ',I2,' WAS USED FOR THE STAND ENTRY.')",
        2511 => "(T12,'MULTIPLIER FOR FUEL DEPTH WILL BE ',F5.1)",
        2610 => "(/A8,'   THE DYNAMIC FUEL MODEL IS DISABLED. ')",
        2705 => "(/A8,'   THE FUEL CONSUMPTION AND PHYSICAL EFFECTS REPORT WILL BE WRITTEN WHEN A FIRE OCCURS.')",
        2805 => "(/A8,'   THE TREE MORTALITY REPORT WILL BE WRITTEN WHEN A FIRE OCCURS.')",
        2950 => "(/A8,'   THE MULTIPLIERS APPLIED TO THE TOTAL DECAY RATES FOR DECAY RATE CLASS 1-4 ARE ',3(F5.3,\",\",2X),F5.3)",
        3050 => "(/A8,'   FIRE MOISTURE CONDITIONS FOR CALCULATING ',A,' POTENTIAL FLAME LENGTHS ARE: '/T12,'% MOISTURE FOR 0-.25\"= " *
            "',F4.0,'; 0.25-1\"= ',F4.0,'; 1-3\"= ',F4.0,'; 3+\"= ',F4.0,'; DUFF=',F4.0,'; LIVE WOODY =',F4.0,'; LIVE HERB =',F4.0)",
        3110 => "(/A8,'   SNAG SUMMARY REPORT ',A)",
        3250 => "(/A8,'   THE LOWER BOUND OF EACH SIZE CLASS USED IN THE MORTALITY REPORT IS:',/T12,7('CLASS',I2,'=',F4.1:'; '))",
        3305 => "(/A8,'   IN DATE/CYCLE ',I4,' DROUGHT/DORMANCY IS SIMULATED FOR ',I3,' YEARS.')",
        3405 => "(/A8,'   IN DATE/CYCLE ',I4,' FUEL IN SIZE CATEGORY',I3,' WILL BE MOVED TO',/T12,'SIZE CATEGORY ',I2,'. WHICHEVER OF " *
            "THE FOLLOWING 4 CRITERIA',/T12,'MOVES THE MOST FUEL, WILL BE USED:')",
        3406 => "(T12,'TONS/ACRE MOVED FROM SOURCE CATEGORY:    ',F12.3)",
        3407 => "(T12,'PROPORTION MOVED FROM SOURCE CATEGORY:   ',F12.3)",
        3408 => "(T12,'TONS/ACRE REMAINING IN SOURCE CATEGORY:  ',F12.3)",
        3409 => "(T12,'FINAL TONS/ACRE IN TARGET CATEGORY:      ',F12.3)",
        3550 => "(/A8,'   FIRE WIND SPEEDS USED FOR CALCULATING POTENTIAL FLAME LENGTHS ARE',/T11,' FOR SEVERE FIRE: ',F5.0,' AND FOR " *
            "MODERATE FIRE: ',F5.0,' MPH')",
        3650 => "(/A8,'   FIRE TEMPERATURES USED FOR CALCULATING POTENTIAL FLAME LENGTHS ARE',/T11,' FOR SEVERE FIRE: ',F5.0,' AND FOR " *
            "MODERATE FIRE: ',F5.0,' DEGREES F')",
        3705 => "(/A8,'   FOR SPECIES ',A,', THE PROPORTION OF SNAGS THAT ARE SOFT AT THE TIME THEY ARE CREATED:',F4.2)",
        3814 => "(/A8,'   IN DATE/CYCLE ',I4,' AUTOMATIC FUEL MODEL SELECTION WILL BE USED.',/1X)",
        3815 => "(/A8,'   IN DATE/CYCLE ',I4,' THE FUEL MODELS AND WEIGHTS THAT WILL BE USED ARE:')",
        3816 => "(T12,'MODEL ',I3,': ',F6.1,'%')",
        3910 => "(/A8,'   IN DATE/CYCLE ',I4,' THE VALUES FOR FUEL MODEL',I3,' WILL BE: ',/T12,'SURFACE TO VOL RATIO:',/T14,'    " *
            "(<0.25\") = ',F6.0,/T14,'   (0.25-1\") = ',F6.0,/T14,'      (1-3\") = ',F6.0,/T14,'(LIVE WOODY) = ',F6.0,/T14,' (LIVE " *
            "HERB) = ',F6.0,/T12,'FUEL LOADING:',/T14,'    (<0.25\") = ',F7.4,/T14,'   (0.25-1\") = ',F7.4,/T14,'      (1-3\") = " *
            "',F7.4,/T14,'(LIVE WOODY) = ',F7.4,/T14,' (LIVE HERB) = ',F7.4,/T12,'DEPTH = ',F6.3,/T12,'MOISTURE OF EXTINCTION " *
            "=',F7.4)",
        3911 => "(/A8,'   ERROR AT CARD ',I4,' OR CARD ',I4,' MAKES IT INVALID. ')",
        4010 => "(/A8,T12,'CALCULATION OF CANOPY BASE HEIGHT AND CANOPY BULK DENSITY WILL USE METHOD ',I1,',',/T12,'TREES ATLEAST " *
            "',F5.1,' FT TALL, SPECIES CATEGORY ',I1,', A CUTOFF VALUE OF ',F5.1,',',/T12,'AND A FMC OF ',F5.1)",
        4150 => "(/A8,'   SEASONS USED FOR CALCULATING POTENTIAL FIRE BEHAVIOR ARE ',/T11,' FOR SEVERE FIRE: ',I2,' AND FOR MODERATE " *
            "FIRE: ',I2)",
        4250 => "(/A8,'   % AREA BURNED VALUES USED FOR CALCULATING POTENTIAL FIRE EFFECTS ARE',/T11,' FOR SEVERE FIRE: ',F5.1,' AND " *
            "FOR MODERATE FIRE: ',F5.1)",
        4315 => "(/A8,'   SOIL HEATING WILL BE ESTIMATED AND REPORTED WHEN A FIRE OCCURS.'/T12,'SOIL TYPE IS SET TO ',I4)",
        4410 => "(/A8,'   THE MAIN CARBON REPORT WILL BE PRINTED.')",
        4510 => "(/A8,T12,'THE HARVESTED PRODUCTS REPORT WILL BE PRINTED.')",
        4610 => "(/A8,T12,'CARBON REPORTS WILL BE BASED ON METHOD',I2,' (0=FFE, 1=JENKINS)',/T12,'REPORT UNITS WILL BE',I2,' " *
            "(0=US(TONS/ACRE), 1=METRIC(METRIC TONS/HA) 2=COMBINED(METRIC TONS/ACRE))',/T12,'PROPORTION OF DEAD ROOTS DECAYING " *
            "ANNUALLY WILL BE: ',F7.4,' (<0 = NO DEAD ROOTS)',/T12,'SOFTWOOD DIAMETER BREAKPOINT: ',F5.1,/T12,'HARDWOOD DIAMETER " *
            "BREAKPOINT: ',F5.1)",
        4710 => "(/A8,'   CANOPY FUELS PROFILE TABLE SENT TO SPECIFIED DATABASE.')",
        4810 => "(/A8,'   PHOTO SERIES REFERENCE IS ',I4,' = ',A/T12,'PHOTO CODE IS ',I4,' = ',A)",
        4910 => "(/A8,T12,'FIRE CALCULATIONS IN DATE/CYCLE ',I4,' WILL BE:'/T12,'BASED ON METHOD',I2,' (0=OLD FM LOGIC, 1=NEW FM " *
            "LOGIC, 2=USE MODELLED LOADS DIRECTLY)',/T12,'FUEL MODEL SET (IF USING NEW FM LOGIC) WILL BE',I2,' (0=13, 1=40, " *
            "2=53)',/T12,'ONE-HOUR SAV (1/FT) WILL BE: ',F6.0,/T12,'HERB SAV (1/FT) WILL BE: ',F6.0,/T12,'LIVE WOODY SAV (1/FT) " *
            "WILL BE: ',F6.0,/T12,'LIVE FUEL BULK DENSITY (LBS/FT3) WILL BE: ',F4.2,/T12,'DEAD FUEL BULK DENSITY (LBS/FT3) WILL " *
            "BE: ',F4.2,/T12,'HEAT CONTENT (BTU/LB) WILL BE: ',F6.0)",
        5010 => "(/A8,T12,'IN DATE/CYCLE ',I4,' FUEL MODEL ',I3,' WILL BE:',I2,' (-1=DEFAULT, 0=ON, 1=OFF)')",
        5115 => "(/A8,'   THE DOWN WOOD VOLUME REPORT WILL BE PRINTED.')",
        5215 => "(/A8,'   THE DOWN WOOD COVER REPORT WILL BE PRINTED.')",
        5310 => "(/A8,'   INITIAL SOFT FUEL VALUES (TONS/ACRE) ARE (-1.0=NO VALUE SPECIFIED): FUELS <.25\"=',F5.1/T12,'FUELS " *
            ".25-1\"=',F5.1,'; FUELS 1-3\"=',F5.1,'; FUELS 3-6\"=',F5.1,'; FUELS 6-12\"=',F5.1,'; FUELS 12-20\"=',F5.1/T12,'FUELS " *
            "20-35\"=',F5.1,'; FUELS 35-50\"=',F5.1,'; FUELS >50\"=',F5.1)",
        5410 => "(/A8,'   DATE/CYCLE=',I5,'; FIRE-CAUSED MORTALITY MULTIPLIER=',F10.2,'; SPECIES= ',A,' (CODE= ',I3,')',/T12,'ONLY " *
            "TREES GREATER THAN OR EQUAL TO',F7.2,' AND LESS THAN ',F7.2,' DBH ARE AFFECTED.')",
    ),
    :fmin_m => Dict{Int,String}(                                   # metric/fire/base/fmin.f
        70 => "(/' CARD NUM =',I8,'; KEYWORD FIELD = ''',A8,''''/'      NUMBERS=',12F13.7)",
        71 => "('      CHARS  =',12('''',A10,'''':','))",
        610 => "(/A8,T12,'FIRE CONDITIONS IN DATE/CYCLE ',I4,' WILL BE: WIND: ',F5.1,' KM/HR'/T12,'FUEL MOISTURE VALUES WILL USE THE " *
            "PRESET MOISTURE CONDITION ',F3.0/T12,'TEMPERATURE: ',F5.0,' DEGREES C.'/T12,'MORTALITY CODE: ',F2.0,' (0 = TURN OFF " *
            "FFE MORTALITY, 1 = FFE ESTIMATES MORTALITY)'/T12,'PERCENTAGE OF THE STAND BURNED: ',F6.1/T12,'SEASON OF THE BURN: " *
            "',F2.0,' (1 = EARLY SPRING (COMPACT LEAVES), 2 = BEFORE GREENUP, 3 = AFTER GREENUP, 4 = FALL)')",
        717 => "(/A8,T12,'IN DATE/CYCLE ',I4,' FLAME LENGTH WILL BE: ',F6.1,' M.')",
        723 => "(T12,'SCORCH HEIGHT =',F10.2,' M.')",
        1350 => "(/A8,'   THE LOWER BOUNDARY FOR EACH DBH CLASS FOR PRINTING THE SNAG OUTPUT (IN CM): ',/T12,6('CLASS',I2,'=',F7.1:'; " *
            "'))",
        1440 => "(T17,'FIRE EFFECTS & POTENTIAL FLAME LENGTH INFO, UNIT: ',I3,/T17,'THE AREA WILL BE GROUPED INTO FLAME LENGTHS THAT " *
            "ARE ABOVE OR BELOW ',I3,' M AND ABOVE ',I3,' M.')",
        1650 => "(/A8,'   THE TOTAL DECAY RATES FOR DECAY CLASS',I2,' WILL BE',/T12,'LITTER: ',F5.3,' DUFF: ',F5.3,' 0-0.6: ',F5.3,' " *
            "0.6-2.5: ',F5.3,' 2.5-7.6: ',F5.3,' >7.6: ',F5.3)",
        1655 => "(/A8,'   THE TOTAL DECAY RATES FOR ALL DECAY CLASSES WILL BE',/T12,'LITTER: ',F5.3,' DUFF: ',F5.3,' 0-0.6: ',F5.3,' " *
            "0.6-2.5: ',F5.3,' 2.5-7.6: ',F5.3,' >7.6: ',F5.3)",
        1750 => "(/A8,'   THE PROPORTION OF THE DECOMPOSING  MATERIAL WHICH GOES TO DUFF IN DECAY POOL ',I2,' IS:',/T12,'LITTER: " *
            "',F4.2,' 0-0.6: ',F4.2,' 0.6-2.5: ',F4.2,' 2.5-7.6: ',F4.2,' >7.6: ',F4.2)",
        1755 => "(/A8,'   THE PROPORTION OF THE DECOMPOSING  MATERIAL WHICH GOES TO DUFF IS',/T12,'LITTER: ',F4.2,' 0-0.6: ',F4.2,' " *
            "0.6-2.5: ',F4.2,' 2.5-7.6: ',F4.2,' >7.6: ',F4.2)",
        2010 => "(/A8,'   IN DATE/CYCLE ',I4,' THE PROPORTION OF SNAGS THAT ARE BETWEEN ',F4.0,' AND ',F4.0,/T12,'CM DBH AND HAVE BEEN " *
            "DEAD LESS THAN ',F4.0,' YEARS AND ARE ')",
        2110 => "(/A8,'   INITIAL HARD FUEL VALUES (TONNES/HA) ARE (-1.0=NO VALUE SPECIFIED): FUELS <2.5cm=',F5.1,'; FUELS " *
            "2.5-7.6cm=',F5.1/T12,'FUELS 7.6-15.2cm=',F5.1,'; FUELS 15.2-30.5cm=',F5.1,'; FUELS 30.5-50.8cm=',F5.1,'; " *
            "LITT=',F5.1,'; DUFF=',F5.1/T12,'FUELS <0.6cm=',F5.1,'; FUELS 0.6-2.5cm=',F5.1/T12,'FUELS 50.8-89.0cm=',F5.1,'; FUELS " *
            "89.0-127.1cm=',F5.1,'; FUELS >127.1cm=',F5.1)",
        2210 => "(/A8,'   INITIAL SNAG CHARACTERISTICS (-1.0=NO VALUE SPECIFIED): SPECIES: ',A,'; DBH AT DEATH (CM): " *
            "',F5.1,/T12,'HEIGHT AT DEATH (M): ',F5.1,'; CURRENT HEIGHT: ',F5.1,'; AGE: ',F4.0,'; DENSITY (STEMS/HA): ',F6.1)",
        2420 => "(/A8,'   THE PROPORTIONS OF SOFT OR SMALL SNAGS TO FALL AFTER A BURN ARE (RESPECTIVELY): ',F4.2,F5.2,/T12,'THE NUMBER " *
            "OF YEARS IN WHICH THEY FALL IS: ',F4.0,' SMALL SNAGS ARE THOSE LESS THAN: ',F4.0,' CM DBH.',/T12,'THE THRESHOLD " *
            "SCORCH HEIGHT FOR THE POST-BURN FALLING IS: ',F5.1)",
        3050 => "(/A8,'   FIRE MOISTURE CONDITIONS FOR CALCULATING ',A,' POTENTIAL FLAME LENGTHS ARE: '/T12,'% MOISTURE FOR 0-0.6cm= " *
            "',F4.0,'; 0.6-2.5cm= ',F4.0,'; 2.5-7.6cm= ',F4.0,'; 7.6+cm= ',F4.0,'; DUFF=',F4.0,'; LIVE WOODY =',F4.0,'; LIVE HERB " *
            "=',F4.0)",
        3406 => "(T12,'TONNES/HA MOVED FROM SOURCE CATEGORY:    ',F12.3)",
        3408 => "(T12,'TONNES/HA REMAINING IN SOURCE CATEGORY:  ',F12.3)",
        3409 => "(T12,'FINAL TONNES/HA IN TARGET CATEGORY:      ',F12.3)",
        3550 => "(/A8,'   FIRE WIND SPEEDS USED FOR CALCULATING POTENTIAL FLAME LENGTHS ARE',/T11,' FOR SEVERE FIRE: ',F5.0,' AND FOR " *
            "MODERATE FIRE: ',F5.0,' KM/H')",
        3650 => "(/A8,'   FIRE TEMPERATURES USED FOR CALCULATING POTENTIAL FLAME LENGTHS ARE',/T11,' FOR SEVERE FIRE: ',F5.0,' AND FOR " *
            "MODERATE FIRE: ',F5.0,' DEGREES C')",
        3910 => "(/A8,'   IN DATE/CYCLE ',I4,' THE VALUES FOR FUEL MODEL',I3,' WILL BE: ',/T12,'SURFACE TO VOL RATIO (/M):',/T14,'    " *
            "(<0.6cm) = ',F6.0,/T14,' (0.6-2.5cm) = ',F6.0,/T14,' (2.5-7.6cm) = ',F6.0,/T14,'(LIVE WOODY) = ',F6.0,/T14,' (LIVE " *
            "HERB) = ',F6.0,/T12,'FUEL LOADING (KG/SQ M):',/T14,'    (<0.6cm) = ',F7.4,/T14,' (0.6-2.5cm) = ',F7.4,/T14,' " *
            "(2.5-7.6cm) = ',F7.4,/T14,'(LIVE WOODY) = ',F7.4,/T14,' (LIVE HERB) = ',F7.4,/T12,'DEPTH = ',F6.3,/T12,'MOISTURE OF " *
            "EXTINCTION =',F7.4)",
        4010 => "(/A8,T12,'CALCULATION OF CANOPY BASE HEIGHT AND CANOPY BULK DENSITY WILL USE METHOD ',I1,',',/T12,'TREES AT LEAST " *
            "',F5.1,' M TALL, SPECIES CATEGORY ',I1,', A CUTOFF VALUE OF ',F5.1,',',/T12,'AND A FMC OF ',F5.1)",
        4610 => "(/A8,T12,'CARBON REPORTS WILL BE BASED ON METHOD',I2,' (0=FFE, 1=JENKINS)',/T12,'REPORT UNITS WILL BE',I2,' " *
            "(0=US(TONS/ACRE), 1=METRIC(METRIC TONS/HA) 2= METRIC TONS/ACRE))',/T12,'PROPORTION OF DEAD ROOTS DECAYING ANNUALLY " *
            "WILL BE: ',F7.4,' (<0 = NO DEAD ROOTS)',/T12,'SOFTWOOD DIAMETER BREAKPOINT: ',F5.1,/T12,'HARDWOOD DIAMETER " *
            "BREAKPOINT: ',F5.1)",
        4910 => "(/A8,T12,'FIRE CALCULATIONS IN DATE/CYCLE ',I4,' WILL BE:'/T12,'BASED ON METHOD',I2,' (0=OLD FM LOGIC, 1=NEW FM " *
            "LOGIC, 2=USE MODELLED LOADS DIRECTLY)',/T12,'FUEL MODEL SET (IF USING NEW FM LOGIC) WILL BE',I2,' (0=13, 1=40, " *
            "2=53)',/T12,'ONE-HOUR SAV (1/M) WILL BE: ',F6.0,/T12,'HERB SAV (1/M) WILL BE: ',F6.0,/T12,'LIVE WOODY SAV (1/M) WILL " *
            "BE: ',F6.0,/T12,'LIVE FUEL BULK DENSITY (KG/M3) WILL BE: ',F6.3,/T12,'DEAD FUEL BULK DENSITY (KG/M3) WILL BE: " *
            "',F6.3,/T12,'HEAT CONTENT (KJ/KG) WILL BE: ',F6.0)",
        5310 => "(/A8,'   INITIAL SOFT FUEL VALUES (TONNES/HA) ARE (-1.0=NO VALUE SPECIFIED): FUELS <0.6cm=',F5.1/T12,'FUELS " *
            "0.6-2.5cm=',F5.1,'; FUELS 2.5-7.6cm=',F5.1,'; FUELS 7.6-15.2cm=',F5.1,'; FUELS 15.2-30.5cm=',F5.1,'; FUELS " *
            "30.5-50.8cm=',F5.1/T12,'FUELS 50.8-89.0cm=',F5.1,'; FUELS 89.0-127.1cm=',F5.1,'; FUELS >127.1cm=',F5.1)",
        5410 => "(/A8,'   DATE/CYCLE=',I5,'; FIRE-CAUSED MORTALITY MULTIPLIER=',F10.2'; SPECIES= ',A,' (CODE= ',I3,')'/T12,'ONLY TREES " *
            "GREATER THAN OR EQUAL TO',F7.2,' AND LESS THAN ',F7.2,' DBH ARE AFFECTED.')",
        5510 => "(/A8,'   THE CFIM MODEL WILL BE USED FOR FIRE CALCULATIONS.',/T12,'BULK DENSITY=',F4.0,'; DROUGHT CODE=',I3/T12,'FUEL " *
            "DENS(KG/M3)=',F5.1,'; SAV SURF=',F5.0,'; SAV CANOPY=',F5.0/T12,'CAN. PARTICLE DIAM (M)=',F7.5,'; CAN. PARTICLE " *
            "LENGTH(M)=',F7.3)",
        5610 => "(/A8,'   THE INTERNAL CFIM FIRE CALCULATION WILL USE THE FOLLOWING PARAMETERS:',/T13,'TIME STEP=',F3.0,' " *
            "ITERATIONS=',F5.0,' START POS=',F5.0)",
    ),
    :rdin => Dict{Int,String}(                                   # rd/rdin.f
        100 => "(/A8,'   STARTING IN YEAR: ',I5,'   USE THE STATIC SPREAD MODEL')",
        101 => "(/A8,'   STARTING IN YEAR: ',I5,'  USE THE DYNAMIC SPREAD MODEL (VARIABLE RATES).',/T12,'DO ',I4,'  SPREAD " *
            "SIMULATIONS')",
        102 => "(/A8,'   STARTING IN YEAR: ',I5,'  USE THE DYNAMIC SPREAD MODEL (AVERAGE RATES).',/T12,'DO ',I4,'  SPREAD " *
            "SIMULATIONS')",
        103 => "(/T12,'SPREAD FOR ',A12,F4.2,' FEET/YEAR')",
        104 => "(/T12,'SPREAD FOR ',A12,F4.2,' FEET/YEAR'/T12,'SPREAD FOR ',A12,F4.2,' FEET/YEAR')",
        113 => "(/T12,'SPREAD FOR ',A12,F4.2,' M/YEAR')",
        114 => "(/T12,'SPREAD FOR ',A12,F4.2,' M/YEAR'/T12,'SPREAD FOR ',A12,F4.2,' M/YEAR')",
        302 => "(/A8,'   ***** ',F4.2,' STUMP-PUSHING EFFICIENCY OUT OF BOUNDS',/,T12,'***** SET TO ',F4.2)",
        303 => "(/A8,'   DATE/CYCLE=',I5,';  EFFICIENCY = ',F4.2,';   MIN SIZE = ',F6.2,' INCHES DBH')",
        304 => "(/A8,'   DATE/CYCLE=',I5,';  EFFICIENCY = ',F4.2,';   MIN SIZE = ',F6.2,' CMS DBH')",
        503 => "(T12,'**** TOO MANY CENTERS TO READ IN, SET TO 100')",
        507 => "(/T12,'***** ERROR IN PATCH ',I4,' X-COORD SET TO ',F7.0)",
        508 => "(/T12,'***** ERROR IN PATCH ',I4,' Y-COORD SET TO ',F7.0)",
        521 => "(T12,'**** TOO MANY CENTERS TO ASSIGN, SET TO 100')",
        541 => "(/A8,'   ROOT DISEASE IS ',A12/T12,'ROOT DISEASE INITIALIZATION KEYWORD; ROOT DISEASE CENTERS ASSIGNED RANDOMLY " *
            "'/T12,'INITIALIZATION WILL BE WITH USER-SUPPLIED DATA UNLESS THE RRTREIN KEYWORD IS USED IN THE RUNSTREAM')",
        542 => "(T12,'NUMBER OF CENTERS=',I4/T12,'INFECTED TREES/ACRE IN DISEASED AREAS   = ',F7.2/T12,'UNINFECTED TREES/ACRE IN " *
            "DISEASED AREAS = ',F7.2)",
        543 => "(T12,'NUMBER OF CENTERS=',I4)",
        544 => "(T9,'** EITHER FIELD 3 OR FIELD 4 WAS NOT SPECIFIED. DEFAULTS WERE USED IN BOTH FIELDS')",
        545 => "(T12,'PROPORTION ROOTS INFECTED=',F4.2,' ;DISEASE AREA = ',F6.2,' ACRES')",
        547 => "(T12,'THE STAND WILL BE MODELLED AS ONE DISEASE CENTER')",
        551 => "(/A8,'   ROOT DISEASE IS ',A12/T12,'ROOT DISEASE INITIALIZATION KEYWORD;  ROOT DISEASE CENTERS READ IN " *
            "'/T12,'INITIALIZATION WILL BE WITH USER-SUPPLIED DATA UNLESS THE RRTREIN KEYWORD IS USED IN THE RUNSTREAM')",
        552 => "(T12,'PROPORTION ROOTS INFECTED=',F4.2)",
        553 => "(//,T12,'X-COORD    Y-COORD   RADIUS')",
        554 => "(T12,'------------------------------')",
        555 => "(T12,F7.1,4X,F7.1,2X,F7.1)",
        571 => "(T12,'PROPORTION ROOTS INFECTED=',F4.2,/T12,'ROOT DISEASE AREA WILL BE CALCULATED FROM THE PROPORTION OF INFECTED " *
            "PLOTS IN THE STAND.')",
        572 => "(T12,'NUMBER OF CENTERS=',I4/T12,'INFECTED TREES/HA IN DISEASED AREAS   = ',F7.2/T12,'UNINFECTED TREES/HA IN DISEASED " *
            "AREAS = ',F7.2)",
        575 => "(T12,'50% OF TREES/HA IN THE DISEASED AREAS ARE INFECTED'/T12,'50% OF TREES/HA IN THE DISEASED AREAS ARE UNINFECTED')",
        576 => "(T12,'50% OF TREES/ACRE IN THE DISEASED AREAS ARE INFECTED'/T12,'50% OF TREES/ACRE IN THE DISEASED AREAS ARE " *
            "UNINFECTED')",
        585 => "(T12,'PROPORTION ROOTS INFECTED=',F4.2,' ;DISEASE AREA = ',F6.2,' HA')",
        602 => "(/,'********   ERROR IN DISEASE TYPE, TTDMULT KEYWORD')",
        603 => "('********   KEYWORD WILL AFFECT ALL SPECIFIED DISEASE TYPES')",
        610 => "('********   ERROR IN KEYWORD ',A8,', SPECIES CODE NOT VALID.  KEYWORD IGNORED.')",
        620 => "(/A8,'   TIME TO DEATH MULTIPLIERS ')",
        621 => "(//T12,'MULTIPLIERS ARE RELATIVE TO INTERIOR DOUGLAS-FIR')",
        622 => "(T12,'ON DOUGLAS-FIR HABITAT')",
        623 => "(/T12,5X,'SPECIES',14X,'MULTIPLIER')",
        624 => "(T12,41('-'))",
        631 => "(T12,A16,13X,F5.2)",
        641 => "(/T12,'TIME TO DEATH MULTIPLIERS AFTER ',I4)",
        680 => "(T12,A16)",
        681 => "(T12,16('-'))",
        702 => "(/,'********   ERROR IN DISEASE TYPE, INFMULT KEYWORD')",
        703 => "('********   CHANGE WILL AFFECT ALL ACTIVE DISEASE TYPES')",
        721 => "(/A8,'   PROBABILITY OF INFECTION FOR ROOT DISEASE')",
        722 => "(/T12,5X,'SPECIES',14X,'PROBABILITY')",
        723 => "(T12,41('-'))",
        725 => "(T12,A16,13X,F5.2)",
        726 => "(/T12,'PROBABILITY OF INFECTION AFTER ',I4)",
        780 => "(T12,A16)",
        781 => "(T12,16('-'))",
        801 => "(/A8,'   NUMBER OF TIMES TO SIMULATE THE INSIDE INFECTION DYNAMICS IS: ',I4)",
        802 => "(/T12,'   INSIDE CENTER INFECTION OUTPUT ON LOGICAL UNIT ',I4)",
        901 => "(/A8,'   END OF ROOT DISEASE KEYWORDS')",
        905 => "(/'***** FVSRD ERROR: NEITHER TREELIST OR MANUAL INITIALIZATION SPECIFIED. ROOT DISEASE NOT ACTIVATED.*****')",
        907 => "(/'****** WARNING: THE \"RRTYPE\" KEYWORD WAS NOT USED,>> ANNOSUS ROOT DISEASE <<, WILL BE SIMULATED.')",
        911 => "(/'******* WARNING: NO BARK BEETLES WERE SPECIFIED AND THE BBCLEAR KEYWORD WAS NOT USED.',/T18,'BARK BEETLES ARE ON " *
            "USING THEIR DEFAULT VALUES AS FOLLOWS')",
        912 => "(/'BBTYPE1    TYPE 1 BARK BEETLE IS ON EVERY YEAR. SPECIES =',F3.0,';  MINIMUM DBH=',F5.2,' INCHES',/T12,'MINIMUM " *
            "ELIGIBLE STEMS FOR EVENT =',F7.0,' STEMS/ACRE;   MORTALITY RATE = ',F5.3)",
        914 => "(/'BBTYPE3    TYPE 3 BARK BEETLE IS ON EVERY YEAR SPECIES =',F3.0,';  MINIMUM DBH=',F5.2,'  INCHES',/T12,'MINIMUM " *
            "ELIGIBLE STEMS FOR EVENT= ',F7.0,' STEMS/ACRE   ;  MORTALITY RATE = ',F4.2,/T12,'MINIMUM ROOT DISEASE INFECTION= " *
            "',F4.2)",
        916 => "(/'BBTYPE4    TYPE 4 BARK BEETLE IS ON EVERY YEAR SPECIES =',F3.0,';  MINIMUM DBH=',F5.2,'  INCHES',/T12,'MINIMUM " *
            "ELIGIBLE STEMS FOR EVENT= ',F7.0,' STEMS/ACRE ; INFECTED MORTALITY= ',F5.3,/T12,'MINIMUM ROOT DISEASE INFECTION= " *
            "',F5.2,' UNINFECTED-WITHIN-PATCH MORTALITY= ',F5.2,/T12,'UNINFECTED-FRINGE MORTALITY=',F5.2,' UNINFECTED-NON-PATCH " *
            "MORTALITY= ',F5.2)",
        919 => "(/T12,'***** WARNING, TOO MANY BARK BEETLE EVENTS HAVE BEEN SCHEDULED.'/T12,'IF ALL OF THEM ARE ACTIVE IN THE SAME " *
            "YEAR NOT ALL EVENTS WILL HAPPEN *****')",
        920 => "(/T12,'***** WARNING, TYPE II BARK BEETLE EVENT CALLED FOR BUT WINDTHROW EVENT NOT CALLED'/,T12,'TYPE II BARK BEETLE " *
            "OUTBREAK CANNOT HAPPEN *****')",
        921 => "(/T12,'***** WARNING, REINEKE METHOD CALLED WITHOUT BBTYPE 1 EVENT:'/,T12,'REINEKE WILL HAVE NO EFFECT *****')",
        952 => "(/'BBTYPE1    TYPE 1 BARK BEETLE IS ON EVERY YEAR. SPECIES =',F3.0,';  MINIMUM DBH=',F5.2,' CMS',/T12,'MINIMUM " *
            "ELIGIBLE STEMS FOR EVENT =',F7.0,' STEMS/HA;   MORTALITY RATE = ',F5.3)",
        954 => "(/'BBTYPE3    TYPE 3 BARK BEETLE IS ON EVERY YEAR SPECIES =',F3.0,';  MINIMUM DBH=',F5.2,'  CMS',/T12,'MINIMUM " *
            "ELIGIBLE STEMS FOR EVENT= ',F7.0,' STEMS/HA   ;  MORTALITY RATE = ',F4.2,/T12,'MINIMUM ROOT DISEASE INFECTION= ',F4.2)",
        956 => "(/'BBTYPE4    TYPE 4 BARK BEETLE IS ON EVERY YEAR SPECIES =',F3.0,';  MINIMUM DBH=',F5.2,'  CMS',/T12,'MINIMUM " *
            "ELIGIBLE STEMS FOR EVENT= ',F7.0,' STEMS/HA ; INFECTED MORTALITY= ',F5.3,/T12,'MINIMUM ROOT DISEASE INFECTION= " *
            "',F5.2,' UNINFECTED-WITHIN-PATCH MORTALITY= ',F5.2,/T12,'UNINFECTED-FRINGE MORTALITY=',F5.2,' UNINFECTED-NON-PATCH " *
            "MORTALITY= ',F5.2)",
        1001 => "(/T12,'***** ERROR IN STAND AREA INPUT ',F5.2,' ACRES ASSUMED')",
        1002 => "(/A8,'   STAND AREA =',F8.2,' ACRES')",
        1011 => "(/T12,'***** ERROR IN STAND AREA INPUT ',F5.2,' HECTARES ASSUMED')",
        1012 => "(/A8,'   STAND AREA =',F8.2,' HA')",
        1101 => "(/A8)",
        1105 => "(/A4)",
        1106 => "(T12,A80)",
        1201 => "(/A8,'   DETAILED ROOT DISEASE OUTPUT WILL BE WRITTEN')",
        1302 => "(/,'********   ERROR IN DISEASE TYPE, INFKILL KEYWORD. VALUE MUST BE LESS THAN ',I2,' VALUE ON KEYWORD=',F4.0)",
        1303 => "('********   CHANGE WILL AFFECT ALL ACTIVE DISEASE TYPES')",
        1331 => "(/A8,'   PROPORTION ROOT INFECTION AT DEATH')",
        1332 => "(/T12,5X,'SPECIES',8X,'PROPORTION INFECTED')",
        1333 => "(T12,41('-'))",
        1335 => "(T12,A16,13X,F5.2)",
        1365 => "(T12,A16)",
        1366 => "(T12,16('-'))",
        1401 => "(/A8,'   WINDTHROW EVENT TO BE ATTEMPTED IN DATE/CYCLE=',I4,';   PROPORTION TO WINDTHROW =',F4.2,/T12,'MINIMUM " *
            "ELIGIBLE STEMS FOR EVENT =',F7.0)",
        1510 => "('********   SPECIES = ',A3,' (',I2,') NOT VALID. DEFAULT WILL BE USED.')",
        1520 => "(/A8,'   TYPE 1 BARK BEETLE TO BE ATTEMPTED IN DATE/CYCLE=',I5,';   SPECIES =',A3,'(',I2,'); MINIMUM DBH=',F5.2,' " *
            "INCHES',/T12,'MINIMUM ELIGIBLE STEMS FOR EVENT =',F7.2,' STEMS/ACRE;   MORTALITY RATE = ',F5.3)",
        1530 => "(/A8,'   TYPE 1 BARK BEETLE TO BE ATTEMPTED IN DATE/CYCLE=',I5,';   SPECIES =',A3,'(',I2,'); MINIMUM DBH=',F5.2,' " *
            "CMS',/T12,'MINIMUM ELIGIBLE STEMS FOR EVENT =',F7.2,' STEMS/HA;   MORTALITY RATE = ',F5.3)",
        1540 => "(/A8,'   TYPE 1 BARK BEETLE TO BE ATTEMPTED IN DATE/CYCLE=',I5,';   SPECIES =',A3,'(',I2,'); MINIMUM DBH=',F5.2,' " *
            "INCHES',/T12,'MINIMUM REINEKE SDI=',F5.3,'  MORTALITY RATE = ',F5.3)",
        1550 => "(/A8,'   TYPE 1 BARK BEETLE TO BE ATTEMPTED IN DATE/CYCLE=',I5,';   SPECIES =',A3,'(',I2,'); MINIMUM DBH=',F5.2,' " *
            "CMS',/T12,'MINIMUM REINEKE SDI=',F5.3,'  MORTALITY RATE = ',F5.3)",
        1560 => "(8X,'   ONLY ONE OUTBREAK WILL BE SCHEDULED FOR THIS BARK BEETLE.')",
        1570 => "(8X,'   MULTIPLE OUTBREAKS WILL BE SCHEDULED FOR THIS BARK BEETLE.')",
        1601 => "(/A8,'   TYPE 2 BARK BEETLE TO BE ATTEMPTED IN DATE/CYCLE=',I5,';   SPECIES =',A3,'(',I2,'); MINIMUM DBH=',F5.2,'  " *
            "INCHES',/T12,'MINIMUM ELIGIBLE STEMS FOR EVENT =',F7.2,' STEMS/ACRE ;   MORTALITY RATE = ',F4.2)",
        1611 => "(/A8,'   TYPE 2 BARK BEETLE TO BE ATTEMPTED IN DATE/CYCLE=',I5,';   SPECIES =',A3,'(',I2,'); MINIMUM DBH=',F5.2,'  " *
            "CMS',/T12,'MINIMUM ELIGIBLE STEMS FOR EVENT =',F7.2,' STEMS/HA ;   MORTALITY RATE = ',F4.2)",
        1701 => "(/A8,'   TYPE 3 BARK BEETLE TO BE ATTEMPTED IN DATE/CYCLE=',I5,';   SPECIES =',A3,'(',I2,'); MINIMUM DBH=',F5.2,'  " *
            "INCHES',/T12,'MINIMUM ELIGIBLE STEMS FOR EVENT= ',F7.2,' STEMS/ACRE   ;  MORTALITY RATE = ',F4.2,/T12,'MINIMUM ROOT " *
            "DISEASE INFECTION= ',F4.2)",
        1711 => "(/A8,'   TYPE 3 BARK BEETLE TO BE ATTEMPTED IN DATE/CYCLE=',I5,';   SPECIES =',A3,'(',I2,'); MINIMUM DBH=',F5.2,'  " *
            "CMS',/T12,'MINIMUM ELIGIBLE STEMS FOR EVENT= ',F7.2,' STEMS/HA   ;  MORTALITY RATE = ',F4.2,/T12,'MINIMUM ROOT " *
            "DISEASE INFECTION= ',F4.2)",
        1830 => "(/A8,'   MINIMUM LIFE SPAN FOR ',A12,' INOCULUM IS',F4.0,' YEARS')",
        1911 => "(/A8,'   *** ERROR, COMPRESSION TARGET READ AS ',F5.0,'.',/,T12,'VALUE IS OUT OF BOUNDS. SET TO 400.')",
        1921 => "(/A8,'   COMPRESSION TARGET=',I5,' RECORDS')",
        2001 => "(/A8,'   MACHINE READABLE OUTPUT ON LOGICAL UNIT ',I4)",
        2101 => "(/,'**** BLANK FIELD IN STREAD.  KEYWORD IGNORED.')",
        2102 => "(/,'**** STREAD: INVALID SPECIES. SPECIES = ',A3,' (',I2,').  KEYWORD IGNORED.')",
        2103 => "(/,'**** STREAD: STUMP CLASS=',I3,' OUT OF RANGE. KEYWORD IGNORED.')",
        2104 => "(/,'**** STREAD: NEGATIVE NUMBER OF STUMPS=',F6.1,' KEYWORD IGNORED.')",
        2105 => "(/,'**** STREAD: DISEASE TYPE=',I2,' OUT OF RANGE. KEYWORD IGNORED.')",
        2106 => "(/,'**** STREAD: NEGATIVE YEARS SINCE DEATH=',I4,' KEYWORD IGNORED.')",
        2131 => "(/,A8,'   STUMPS ENTERED WITH FOLLOWING ATTRIBUTES:',/,T12,'SPECIES = ',A3,'(',I2,')   STUMP CLASS = ',I2,'   NUMBER " *
            "OF STUMPS = ',F6.1,'   DISEASE TYPE = ',A12,'   YEARS SINCE DEATH = ',I3)",
        2200 => "(/,A8,'   TREE DISTRIBUTION IS RANDOM')",
        2201 => "(/,A8,'   TREE DISTRIBUTION IS LATTICE')",
        2202 => "(T12,'SPATIAL DISTRIBUTION WILL CHANGE TO OTHER FORM IN ',I4)",
        2231 => "(T12,'STANDARD DEVIATION OF LATTICE DISTRIBUTION IS ',F7.3)",
        2301 => "(/A8,'   NUMBER OF RADII THE AREA IN SPECIFIED ROOT DISEASE WILL JUMP OUT')",
        2312 => "(T12,1X,A12,5X,F5.2)",
        2401 => "(/A8,'   NO HABITAT INFLUENCE BELOW ',F4.0,' YEARS, ',A12)",
        2501 => "(/A8,'   SEED TO REINITIALIZE RANDOM NUMBER GENERATOR=',F10.2)",
        2611 => "(/A8,'   ROOT DISEASE IS ',A12/T12,'DISEASE SUBPLOTS READ IN'/T12,'DISEASED PLOTS=',25(I4))",
        2612 => "(/)",
        2613 => "(T26,25I4)",
        2710 => "(/A8,'   THIS RD KEYWORD ARRAY POSITION IS NOT USED.')",
        2856 => "(/A8,'   ROOT DISEASE INITIALIZATION IS FROM TREELIST')",
        2931 => "(/A8,'   PROPORTION ROOT COLONIZED AT DEATH')",
        2932 => "(/T12,5X,'SPECIES',8X,'PROPORTION COLONIZED')",
        2933 => "(T12,41('-'))",
        2935 => "(T12,A16,13X,F5.2)",
        2960 => "(/T12,A8,'**** INVALID DISEASE TYPE. VALUE ENTERED: ',F3.0,' VALUE MUST BE LESS THAN ',I2,/T12,8X,'CHANGE WILL AFFECT " *
            "ALL DISEASE TYPES')",
        2971 => "(T12,A16)",
        2972 => "(T12,16('-'))",
        3002 => "(/,'**** BORATE: INVALID DISEASE TYPE ACTIVE. BORATE APPLIES ONLY TO ANNOSUS.',/T12,'KEYWORD WILL BE IGNORED.')",
        3010 => "(/A8,'   BORATE WILL BE APPLIED IN DATE/CYCLE=',I5,'     PROP TREAT:',F4.2,'   MIN DBH:',F6.2)",
        3100 => "(/A8,'   IN DATE/CYCLE : ',I4,' VALUES WILL BE CHANGED TO :',/T12,'PROPORTION OF STUMPS TO INFECT " *
            ":',F4.2,/T12,'MINIMUM STUMP DIAMETER TO FORM NEW CENTERS :',F6.2,/T12,'MULTIPLIER FOR TIME-TO-DEATH " *
            ":',F7.2,/T12,'MULTIPLIER FOR PROBABILITY OF INFECTION :',F6.2,/T12,'DISEASE TYPE :',F3.0)",
        3203 => "(/A8,'   TYPE 4 BARK BEETLE TO BE ATTEMPTED IN DATE/CYCLE=',I5,';   SPECIES =',A3,'(',I2,');  MINIMUM DBH=',F5.2,'  " *
            "INCHES',/T12,'MINIMUM ELIGIBLE STEMS FOR EVENT= ',F7.2,' STEMS/ACRE ; MINIMUM ROOT DISEASE INFECTION= " *
            "',F5.2,/T12,'INFECTED MORTALITY= ',F5.3,' UNINFECTED-WITHIN-PATCH MORTALITY= ',F5.2,/T12,'UNINFECTED-FRINGE " *
            "MORTALITY=',F5.2,' UNINFECTED-NON-PATCH MORTALITY= ',F5.2)",
        3213 => "(/A8,'   TYPE 4 BARK BEETLE TO BE ATTEMPTED IN DATE/CYCLE=',I5,';   SPECIES =',A3,'(',I2,');  MINIMUM DBH=',F5.2,'  " *
            "CMS',/T12,'MINIMUM ELIGIBLE STEMS FOR EVENT= ',F7.2,' STEMS/HA ; MINIMUM ROOT DISEASE INFECTION= " *
            "',F5.2,/T12,'INFECTED MORTALITY= ',F5.3,' UNINFECTED-WITHIN-PATCH MORTALITY= ',F5.2,/T12,'UNINFECTED-FRINGE " *
            "MORTALITY=',F5.2,' UNINFECTED-NON-PATCH MORTALITY= ',F5.2)",
        3302 => "(/A8,'  DNSCALC (REINEKE) OPTIONS:')",
        3303 => "(A40,' USED TO CALCULATE OUTBREAK DENSITY THRESHOLD')",
        3306 => "(' SLOPE OF SDI FUNCTION = ',F5.3)",
        3401 => "(/A8,'   SPREAD RATE MONTE CARLO OUTPUT ON LOGICAL UNIT ',I4)",
        3501 => "(/A8,'   DETAILED BARK BEETLE MORTALITY OUTPUT WILL BE WRITTEN')",
        3611 => "(/A8,'   ROOT DISEASE IS ',A12/T12,'DISEASE SUBPLOTS READ IN'/T12,'DISEASED PLOTS=',25(I5))",
        3612 => "(/)",
        3613 => "(T26,25(I5))",
        3621 => "(T12,'DISEASE PROPS =',25(F5.2))",
        3622 => "(/)",
        3633 => "(T26,25(F5.2))",
        3701 => "(/A8,'   ROOT RADIUS MULTIPLER IS ONE AT SDI= ',F6.1,' WITH SLOPE = ',F8.4)",
        3801 => "(/A8,'   TIME SINCE DEATH OF TREES IN INVENTORY IS:',/T12,' 0- 12\":',I4,'  12-24\":',I4,'  " *
            "24-48\":',I4,/T12,'48-100\":',I4,'   >100\":',I4)",
        3811 => "(/A8,'   TIME SINCE DEATH OF TREES IN INVENTORY IS:',/T12,'  0- 30CM:',I4,'  30-61CM:',I4,'  " *
            "61-122CM:',I4,/T12,'122-254CM:',I4,'   >254CM:',I4)",
        3961 => "(A8,'   ERROR!!!!    INVALID SPECIES : ',A3,' (',I2,');  KEYWORD IGNORED!!! ')",
        3965 => "(/'********   ERROR IN RRHOSTS, DISEASE TYPE OUT OF RANGE (0-2)',/,T12,'SPECIES: ',A16,',        DISEASE TYPE: ',I5)",
        3966 => "(T12,'DEFAULT TYPE USED:  ',I5,'    -    ',A12)",
        3971 => "(/A8,'   HOST TREE SPECIES')",
        3972 => "(/T12,5X,'SPECIES',14X,'DISEASE TYPE')",
        3973 => "(T12,41('-'))",
        3975 => "(T12,A16,9X,A12)",
        4010 => "(/,'********   ERROR IN DISEASE TYPE, INOCLIFE KEYWORD')",
        4020 => "('********   CHANGE WILL AFFECT ALL ACTIVE DISEASE TYPES')",
        4050 => "(/A8,'   FOR ',A12,'   DECAY FUNCTION SLOPE IS ',F7.5,' AND INTERCEPT IS ',F7.5,/T12,'FUNCTION DESCRIBING THE ROOT " *
            "RADIUS AT WHICH TO  STOP DECAYING HAS SLOPE ',F7.5,' AND INTERCEPT ',F7.5,/T12,'FUNCTION DESCRIBING THE NUMBER OF " *
            "YEARS TO NOT  DECAY HAS SLOPE ',F7.4,' AND INTERCEPT ',F7.4)",
        4101 => "(/A8,'   NO BARK BEETLES WILL BE ACTIVE')",
        4209 => "(/T12,'***ERROR IN RRTYPE KEYWORD. ONLY ONE DISEASE CAN BE SIMULATED IN THE STAND.')",
        4210 => "(/A8,3X,A15,' WILL BE SIMULATED.')",
        4215 => "(/A8,3X,A15,' AND ',A15,' WILL BE SIMULATED.')",
    ),
    :esin => Dict{Int,String}(                                   # estb/esin.f
        1 => "(/'********   WARNING:  DATE OF DISTURBANCE IS IGNORED.')",
        5 => "(T12,'DATE OF DISTURBANCE=',I5)",
        1020 => "(/A8,'   REGENERATION TALLY SEQUENCE SCHEDULED TO START',A,I4,A)",
        1021 => "(T12,'END OF ESTABLISHMENT KEYWORDS')",
        1085 => "(/A8,'   MORE ESTABLISHMENT KEYWORDS':'; DATE OF DISTURBANCE=',I5)",
        1090 => "(/A8,'   END OF ESTABLISHMENT KEYWORDS')",
        1220 => "(/A8,'   DATE/CYCLE=',I5,'; SPECIES= ',A,' (CODE= ',I3,'); TREES/ACRE=',F6.0,'; % " *
            "SURVIVAL=',F6.2,/,T12,'AGE=',F5.1,'; AVE. HEIGHT=',F5.1,'; SHADE CODE=',F5.1)",
        1230 => "(11X,'NATURAL IMPLIES: STOCKADJ = 0.0, NOAUTALY, AND NOINGROW.')",
        1610 => "(/A8,'   OUTPUT OPTION=',I2,' (0=NO OUTPUT, 1=NORMAL OUTPUT).')",
        1730 => "(/A8,'   DATE/CYCLE=',I5,'; SPECIES= ',A,' (CODE= ',I3,'); MULTIPLIER=',F10.4)",
        1810 => "(/T12,'EXCEEDED MAX. #BUDWORM RECS=',I3)",
        1820 => "(/A8,'   BUDWORM ACTIVE FROM ',I4,' TO ',I4)",
        1930 => "(/A8,'   MODEL PREDICTS REGENERATION AT TIME OF DISTURBANCE OR INVENTORY.')",
        2050 => "(/A8,3X,I3,' INDIVIDUAL PLOT RECORDS WERE READ.')",
        2140 => "(/A8,'   DATE/CYCLE=',I5,:,'; DATE OF DISTURBANCE=',F5.0)",
        2310 => "(/A8,'   DATE/CYCLE=',I5,'; MULTIPLIER=',F6.2)",
        2320 => "(T12,'PREDICTION OF NATURAL REGENERATION IS CANCELLED.')",
        2410 => "(/A8,'   HABITAT TYPE GROUPS WILL BE PRINTED')",
        2530 => "(/A8,'   DATE/CYCLE=',I5,'; SPECIES= ',A,' (CODE= ',I3,'); ADJUSTMENT VALUE=',F10.4)",
        2710 => "(/A8,'   RANDOM SEED=',F14.1)",
        2810 => "(/A8,'   MAXIMUM NUMBER OF EXCESS TREES PASSED PER PLOT PER SPECIES=',F10.2)",
        2910 => "(/A8,'   DATE/CYCLE=',I5,'; NEW AGE=',F6.0)",
        3010 => "(/A8,'   MINIMUM NUMBER OF PLOTS TO PROJECT=',I5)",
        3110 => "(/A8,3X,A,' WILL',A,'BE ADDED AUTOMATICALLY.')",
        3510 => "(/A8,'   THRESHOLD VALUES FOR AUTOMATIC TALLIES FOLLOWING THINNINGS:',/,T12,'LOWER PERCENT=',F6.1,'   UPPER " *
            "PERCENT=',F6.1)",
        3606 => "(/A8,'   DATE/CYCLE=',I5,'; SPROUTING WILL BE SIMULATED.ADJUSTMENTS FOR SPECIES= ',A,' (CODE= ',I3,') " *
            "ARE;',/T12,'SPROUT NUMBER MULTIPLIER VALUE= ',F10.4,';  HEIGHT MULTIPLIER VALUE= ',F10.4,';',/T12,'LOWER DBH LIMIT= " *
            "',F10.2,';  UPPER DBH LIMIT= ',F10.2)",
        3710 => "(/A8,'   SPROUTING WILL NOT BE SIMULATED.')",
        3830 => "(/A8,'   DATE/CYCLE=',I5,' SCHEDULE PLANTING=',I5,' YRS LATER; METHOD=',I2)",
        9010 => "(T12,'STOCKADJ IS SET TO ZERO, AND NO SPROUTING WILL BE SIMULATED.')",
    ),
    :strp => Dict{Int,String}(                                   # strp/esin.f
        1730 => "(/A8,'   DATE/CYCLE=',I5,'; SPECIES= ',A,' (CODE= ',I3,'); MULTIPLIER=',F10.4,/,T12,'SPECMULT KEYWORD IS DISABLED IN " *
            "THIS VARIANT.')",
        2320 => "(/A8,'  PREDICTION OF NATURAL REGENERATION DISABLED.')",
        3510 => "(/A8,'   THRESHOLD VALUES FOR AUTOMATIC TALLIES DISABLED.')",
        3606 => "(/A8,'   DATE/CYCLE=',I5,'; SPROUTING WILL BE SIMULATED.ADJUSTMENTS FOR SPECIES= ',A,' (CODE= ',I3,') " *
            "ARE;',/T13,'SPROUT NUMBER MULTIPLIER VALUE= ',F10.4,';  HEIGHT MULTIPLIER VALUE= ',F10.4,';',/T12,'LOWER DBH LIMIT= " *
            "',F10.2,';  UPPER DBH LIMIT= ',F10.2)",
        9010 => "(T12,'NO SPROUTING WILL BE SIMULATED.')",
    ),
    :strp_m => Dict{Int,String}(                                   # metric/strp/esin.f
        1 => "(/' ********   WARNING:  DATE OF DISTURBANCE IS IGNORED.')",
        1220 => "(/A8,'   DATE/CYCLE=',I5,'; SPECIES= ',A,' (CODE= ',I3,'); TREES/HA=',F6.0,'; % SURVIVAL=',F6.2,/,T12,'AGE=',F5.1,'; " *
            "AVE. HEIGHT=',F5.1,'; SHADE CODE=',F5.1)",
        2320 => "(/A8,'   PREDICTION OF NATURAL REGENERATION DISABLED.')",
    ),
    :cvin => Dict{Int,String}(                                   # covr/cvin.f
        2310 => "(/,A8,'   WRITE COVER DATA WITHOUT A HEADING TO DATA SET REFERENCE NUMBER ',I2)",
        4000 => "('**CALLING CVIN')",
        4001 => "(T12,'PHYSIOGRAPHY TYPE = ',I3,' (BOTTOM)')",
        4002 => "(T12,'PHYSIOGRAPHY TYPE = ',I3,' (LOWER SLOPE)')",
        4003 => "(T12,'PHYSIOGRAPHY TYPE = ',I3,' (MIDSLOPE)')",
        4004 => "(T12,'PHYSIOGRAPHY TYPE = ',I3,' (UPPER SLOPE)')",
        4005 => "(T12,'PHYSIOGRAPHY TYPE = ',I3,' (RIDGE)')",
        4011 => "(T12,'DISTURBANCE TYPE = ',I3,' (NONE)')",
        4012 => "(T12,'DISTURBANCE TYPE = ',I3,' (MECHANICAL)')",
        4013 => "(T12,'DISTURBANCE TYPE = ',I3,' (BURN)')",
        4014 => "(T12,'DISTURBANCE TYPE = ',I3,' (ROAD)')",
        8090 => "(/,A8,'   END COVER OPTIONS')",
        8091 => "(T12,6(6X,A4))",
        8099 => "(T12,8(A4,F6.1))",
        9000 => "(/,A8,'   CANOPY MODEL CALCULATIONS: TREE CROWN WIDTH, CROWN SHAPE, AND FOLIAGE BIOMASS')",
        9002 => "(T12,'FOLIAGE BIOMASS EQUATION REQUIRES TREE AGES')",
        9003 => "(T12,'HABITAT TYPE = ',I3,' SELECTED FOR PROCESSING SHRUBS OPTIONS')",
        9004 => "(/,A8,'   SHRUB MODEL OPTIONS:  ')",
        9005 => "(T12,'WARNING: SHRUB MODELS REQUIRE TIME SINCE DISTURBANCE ON THE SHRUBS CARD OR'/T12,'STAND AGE ON THE STDINFO CARD. " *
            " INITIAL TIME SINCE DISTURBANCE WILL BE SET TO 3 YEARS')",
        9011 => "(/,A8,'   SHRUB MODEL CALIBRATION BY LAYER')",
        9012 => "(T12,'LAYER  HEIGHT  COVER'/T12,'-----  ------  -----')",
        9013 => "(T12,I3,F9.1,F8.1)",
        9014 => "(/,A8,'   SHRUB MODEL CALIBRATION BY SPECIES HEIGHT')",
        9022 => "(/,A8,'   SHRUB MODEL CALIBRATION BY SPECIES PERCENT COVER')",
        9027 => "(/,'DEBUG',6X,'IS NO LONGER PROCESSED AS A COVER OPTION;'/11X,'USE STANDARD PROGNOSIS DEBUG PROCEDURES.')",
        9028 => "(/,A8,'   CANOPY COVER STATISTICS DISPLAY WILL NOT BE WRITTEN')",
        9030 => "(/,A8,'   SHRUB STATISTICS DISPLAY WILL NOT BE WRITTEN')",
        9032 => "(/,A8,'   CANOPY AND SHRUBS SUMMARY DISPLAY WILL NOT BE WRITTEN')",
        9035 => "(/,A8,'   COVER OPTIONS:  ',/T12,'DATE/CYCLE=',I5)",
        9036 => "(T12,'DATA SET REFERENCE NUMBER =',I3)",
        9037 => "(/,A8,'   SELECT SHRUB SPECIES FOR OUTPUT')",
        9104 => "(T12,'TIME SINCE DISTURBANCE = ',F5.1,' YEARS')",
        9205 => "(T12,'TIME SINCE DISTURBANCE WILL BE SET TO STAND AGE=',I5,' YEARS')",
    ),
    :misin => Dict{Int,String}(                                   # mistoe/misin.f
        10 => "(' Begin MISIN: Cycle, ITYPE = ',I5,I5)",
        120 => "(/A8,'   Date/Cycle=',I5,'; Species= ',A3,' (',I3,'); DMR Increase Multiplier=',F6.2,'; DMR Decrease " *
            "Multiplier=',F6.2)",
        250 => "(/A8,'   Date/Cycle=',I5,'; Species= ',A3,' (',I3,'):')",
        280 => "(10X,' DMR=',I1,';  height growth modification proportion=',F10.2)",
        310 => "(/A8,'   End of mistletoe keywords.')",
        450 => "(/A8,'   Date/Cycle=',I5,'; Species= ',A3,' (',I3,'):')",
        480 => "(' DMR=',I1,';  cutting preference=',F10.2)",
        520 => "(/A8,'   Date/Cycle=',I5,'; Species= ',A3,' (',I3,'); Mortality Multiplier=',F6.2)",
        620 => "(/A8,'   Print mistletoe summary output; DMRs and DMIs calculated for trees with DBH >=',F4.1)",
        750 => "(/A8,'   Date/Cycle=',I5,'; Species= ',A3,' (',I3,'):')",
        780 => "(' DMR=',I1,';  diameter growth modification proportion=',F10.2)",
        820 => "(/A8,'   Mistletoe stand infection ignored.')",
        1020 => "(/A8,'   Date/Cycle=',I5,'; Species= ',A3,' (',I3,'); Proportion to Infect=',F10.2,';')",
        1021 => "(8X,'   Infection Level=',F10.2,'; Infection Method=',F10.2)",
        1120 => "(/A8,'   Date/Cycle=',I5,'; Species= ',A3,' (',I3,')')",
        8000 => "(/' *** Species specified,',I3,', outside range of valid species ( 0 -',I3,' )')",
        8100 => "(/' *** Value specified,',F10.4,', negative; set to 1.0.')",
        8300 => "(/' *** Proportion to be infected, ',F10.4,', outside range of valid values ( 0.0 - 1.0 )')",
        8400 => "(/' *** DMR infection specified,',I3,', outside range of valid values ( 1 - 6 )')",
        8500 => "(/' *** Method of infection specified,',I3,', outside range of valid values ( 0 - 2 )')",
        9010 => "('End MISIN: Cycle = ',I5)",
    ),
    :misin_m => Dict{Int,String}(                                   # metric/newmist/misin.f
        1220 => "(/A8,'   New Spread & Intensification Model in use')",
        1301 => "(/A8,' Default initial crownthird distribution changed')",
        1307 => "(T11,'  DMR    Upper    Mid   Lower')",
        1309 => "(T7,4I8)",
        1311 => "(/'** ERROR: DMR class:',I2,', Sum of thirds .NE. DMR,Change not made.')",
        1401 => "(/A8,'   RANDOM SEED IS:',F14.1)",
        1501 => "(/A8,'Relative opacity (LP=1, PP=1) for foliage of species: ',A3,' (',I2,') changed to: ',F4.2)",
        1601 => "(/A8,'Critical DMR for spreading DM from a tree of species: ',A3,' (',I2,') changed to ',I1)",
        1701 => "(/A8,'Spread scaling factor for DM on species: ',A3,' (',I2,') changed to ',F6.2)",
        1801 => "(/A8,'Intensification scaling factor for DM on species: ',A3,' (',I2,') changed to ',F6.2)",
        1901 => "(/A8,'Total establishment scaling factor for DM on species: ',A3,' (',I2,') changed to ',F6.2)",
        2020 => "(/A8,A8,' reaction function default values for species ',I2,' WILL be changed.')",
        2021 => "(/A8,'Error reading ',A8,' reaction function for species: ',I2,'. Error is of',/,' type ',I1,'; where 1 means not " *
            "enough points (<2), 2 means the x-values',/,' are not sorted in ascending order and 3 means the x or y values " *
            "are',/,' not within the 0-1 range. Default values WILL NOT be changed.')",
        2025 => "(/A8,' reaction points = ',I1,/)",
        2026 => "('            X         Y')",
        2041 => "(I2,':',2(3X,F7.3))",
        2101 => "(/A8,'Annual mortality for DM onspecies: ',A3,' (',I2,') changed to ',F5.3)",
        2201 => "(/A8,'Capping factor for DM on species: ',A3,' (',I2,') changed to ',F6.2)",
        2301 => "(/A8,'   Date/Cycle=',I5,': Stems/ha variance/mean ratio will be changed to',F7.3)",
        2401 => "(/A8,'   Date/Cycle=',I5,': Autocorrelation alpha is: ',F7.3)",
        2402 => "(/A8,'   Date/Cycle=',I5,': Autocorrelation alpha value is missing or greater than zero. Current value not changed.')",
        2403 => "(/A8,'   Date/Cycle=',I5,': Autocorrelation beta is: ',F7.3)",
        2404 => "(/A8,'   Date/Cycle=',I5,': Autocorrelation beta value is missing or greater than zero. Current value not changed.')",
        2501 => "(/A8,'  DM-Treelist table printing is on')",
        2701 => "(/A8,' Relative P(stopping DM seed) IN 1 M**3 of avg. PP/LP foliage will be multiplied by: ',F4.2)",
        2801 => "(/A8,' Years to flowering for species: ',A3,' (',I2,') changed to ',I3,' years.')",
        2902 => "(/A8,/T8,'Definition of Biocontrol Agent: ',I2,/T8,'Host species: ',A,' (CODE= ',I2,')',/T8,'Immediate Mortality " *
            "(%)',4F10.1,/T8,'Suppression (%)        ',4F10.1,/T8,'Suppr''n half-life (yr) ',4F10.1)",
        3010 => "(/A8,'   DATE/CYCLE=',I5,'; Application of Biocontrol Agent:',I2,/T13,'Strength: ',F7.2,'; Height (m): ',F7.2)",
        8150 => "(/' *** Value specified,',F10.4,', negative; set to 0.0.')",
        8600 => "(/' *** Death rate specified,',F6.2,', outside range of valid values ( 0 - 1 ).  Default 0.08 used.')",
        8700 => "(/' *** Years delay specified,',F6.2,', less than 1.  Default 4.0 used.')",
        8800 => "(/' *** Backwards coefficients for species: ',A3,' (',I2,') - not used.')",
        9010 => "(' End MISIN: Cycle = ',I5)",
    ),
    :ecin => Dict{Int,String}(                                   # econ/ecin.f (formats without labels: the line of the WRITE)
        90 => "(/a8,'   ANNUAL COST OF \$',F7.2,' WILL BE APPLIED FOR: ',a,'.')",
        94 => "(T12,'APPRECIATION RATE: ',F6.1,'% FOR',i4,' YEARS.')",
        117 => "(/a8,'   ANNUAL REVENUE OF \$',F7.2,' WILL BE APPLIED FOR: ',a,'.')",
        139 => "(/a8,'   COST: \$',f5.0,' PER ACRE.')",
        142 => "(T12,'APPRECIATION RATE: ',F6.1,'% FOR ',i4,' YEARS.')",
        150 => "(/a8,3x,'END ECONOMIC EXTENSION KEYWORDS.')",
        172 => "(/a8,'   COST: \$',f5.0,' PER ACRE, FOR: ',a,'.')",
        208 => "(/a8,'   HARVEST COST: \$',f5.0,' PER ',a,', FOR TREES >= ',f5.1,' AND < ',f5.1,' INCHES DBH.')",
        303 => "(/a8,'   HARVEST PRICE: \$',f5.0,' PER ',a,' >=',f5.1,' INCHES DIB/DBH FOR SPECIES ',a,'.')",
        359 => "(/a8,'   BIOMASS CONVERSION FOR SPECIES: ',a,', BASED ON: ',F5.0,' POUNDS PER FT3.')",
        392 => "(/a8,'   ALL ECON OUTPUT TABLES ARE SUPPRESSED.')",
        397 => "(/a8,'   ECON LOG STOCK VOLUME/VALUE TABLE IS SUPPRESSED.')",
        419 => "(/a8,'   COST: \$',f5.0,' PER ACRE FOR:',a,'.')",
        445 => "(/a8,'   PRE-COMMERCIAL THINNING  DEFINED AS REMOVALS <',F6.0,1x,a,' VOLUME PER ACRE AND  QMD < ',F4.1,' INCHES.')",
        476 => "(/a8,'   PCT COST: \$',f5.0,' PER ',a,', FOR TREES >= ',f5.1,' AND < ',f5.1,' INCHES DBH.')",
        497 => "(a8,'   PLANTING COSTS UNITS ',i2,' PREVIOUSLY SET, RECORD # IGNORED: ',i4)",
        520 => "(/a8,'   COST: \$',f5.0,' PER ',a)",
        551 => "(/a8,'   PRETEND MODE DELAYED',i4,' YEARS, CONTINUING FOR',i4,' YEARS')",
        555 => "(/a8,'   PRETEND MODE STARTS YEAR/CYCLE: ',i4,', CONTINUING FOR',i4,' YEARS ')",
        581 => "(/a8,3X,'\$',f5.0,' SPECIAL COST INCURRED FOR: ',a,', IN YEAR/CYCLE: ',i4)",
        608 => "(/a8,3X,'\$',f5.0,' SPECIAL REVENUE ACCRUED FOR: ',a,', IN YEAR/CYCLE: ',i4)",
        632 => "(/a8,'   ECON START YEAR DELAYED',i4,' YEARS, DISCOUNT RATE:',f5.1,'%, Known SEV: \$ ',a,', SEV will be computed: ',a)",
        639 => "(/a8,'   ECON START YEAR/CYCLE: ',i4,', DISCOUNT RATE:',f5.1,'%, Known SEV: \$ ',a,', SEV will be computed: ',a)",
        727 => "(/8x,'   ERROR READING SUPPLEMENTAL RATES & DURATIONS RECORD')",
        741 => "(/8x,'   ILLEGAL ENTRY IN VALUE RATE CHANGE, RECORD:',i4,', ALL RATE CHANGES ARE IGNORED.')",
        744 => "(8x,'PARAMETERS ARE: ',a80)",
        797 => "(/a12,1x,a8,'   KEYWORD FAILED TO REGISTER ON EVENT MONITOR, RECORD: ',i4)",
        811 => "(/a12,1x,a8,'   KEYWORD IGNORED, CYCLE/YEAR NEGATIVE OR MISSING, RECORD: ',I4)",
        815 => "(/a12,1x,a8,'   KEYWORD IGNORED, UNIT-OF-MEASURE INCORRECTLY SPECIFIED, RECORD: ',i4)",
        819 => "(/a12,1x,a8,'   KEYWORD IGNORED, NO OR NEGATIVE COST/PRICE/VALUE ENTERED, RECORD:',i4)",
        823 => "(/a12,'# ',a8,' KEYWORDS ENTERED EXCEEDS MAXIMUM, RECORD',i4,' IGNORED.')",
        827 => "(/a12,1x,1x,a8,'   KEYWORD IGNORED, MAX # KEYWORDS EXCEEDED FOR THIS SPECIES: ',a,', UNITS-OF-MEASURE: ',a,', & DIAMETER CLASS:',f5.1,', RECORD:',i4)",
        833 => "(/a12,1x,1x,a8,'   KEYWORD IGNORED, VALUES PREVIOUSLY SET FOR THIS SPECIES: ',a,', UNITS-OF-MEASURE: ',a,', & DIAMETER CLASS:',f5.1,', RECORD:',i4)",
        839 => "(/a12,1x,a8,'   KEYWORD IGNORED, VALUES PREVIOUSLY SET FOR THIS SPECIES: ',a,', RECORD:',I4)",
    ),
    :clin => Dict{Int,String}(                                   # clim/base/clin.f
        105 => "(/A8,'   CLIMATE EXTENSION ACTIVE, END OF OPTIONS.')",
        106 => "(/A8,'   CLIMATE EXTENSION MISSING REQUIRED DATA AND IS NOT ACTIVE. END OF OPTIONS.')",
        210 => "(/A8,T12,'READING ATTRS SCORES FOR CLIMATE=',A,' AT STAND=',A,' FROM FILE=',A)",
        212 => "(T12,'ATTRS FILE CREATION TAG=',A)",
        220 => "(/,'********   CLIMATE ERROR: TOO MANY YEARS IN CLIMATE DATA.',/T27,'RECORDS READ = ',I4)",
        291 => "(T12,'RECORDS READ=',I4,'; NUMBER OF ATTRIBUTES=',I4,'; NUMBER OF YEARS=',I4)",
        292 => "(/T12,'CODES: ',A)",
        293 => "(T12,'YEAR ',14A8)",
        294 => "(T12,'FVS INDEX=',I3,', ALPHA CODE=',A3,', PLANT CODE=',A)",
        297 => "(/,'********   CLIMATE ERROR: FILE READ ERROR, DATA NOT STORED.')",
        299 => "(/,'********   CLIMATE ERROR: FILE OPEN ERROR, FILE NOT READ.')",
        310 => "(/A8,'   CLIMATE-CAUSED MORTALITY MULTIPLIERS FOR SPECIES ',I3,'=',A,' ARE ',2F12.4)",
        315 => "(/A8,'   CLIMATE-CAUSED MORTALITY MULTIPLIERS FOR ALL SPECIES ARE',2F12.4)",
        325 => "(/A8,'   DATE/CYCLE=',I5,' CLIMATE-CAUSED MORTALITY  MULTIPLIERS FOR SPECIES ',I4,'=',A,'    ARE ',2F12.4)",
        410 => "(/A8,'   TURN ON AUTOMATIC ESTABLISHMENT IN THE CLIMATE MODEL. STOCKING THRESHOLD= ',F6.2,' PERCENT; BASE NUMBER OF " *
            "TREES/ACRE TO ADD ',F6.2/T12,'MAXIMUM NUMBER OF SPECIES TO ADD =',I3)",
        425 => "(/A8,'   DATE/CYCLE=',I5,' TURN ON AUTOMATIC ESTABLISHMENT IN THE CLIMATE MODEL. STOCKING THRESHOLD= ',F6.2,' " *
            "PERCENT'/T12,'BASE NUMBER OF TREES/ACRE TO ADD ',F6.2,'MAXIMUM NUMBER OF SPECIES TO ADD =',I3)",
        510 => "(/A8,'   CLIMATE-CAUSED GROWTH MULTIPLIER FOR SPECIES ',I3,'=',A,' IS ',F12.4)",
        515 => "(/A8,'   CLIMATE-CAUSED GROWTH MULTIPLIER FOR ALL SPECIES IS',F12.4)",
        525 => "(/A8,'   DATE/CYCLE=',I5,' CLIMATE-CAUSED GROWTH  MULTIPLIER FOR SPECIES ',I4,'=',A,'    IS ',F10.4)",
        610 => "(/A8,'   CLIMATE-CAUSED MAXIMUM DENSITY ADJUSTMENT MULTIPLIER IS ',F10.4)",
        620 => "(/A8,'   DATE/CYCLE=',I5,' CLIMATE-CAUSED MAXIMUM DENSITY ADJUSTMENT MULTIPLIER IS ',F10.4)",
        710 => "(/A8,'   GENERATE FVS-CLIMATE REPORT.')",
        810 => "(T12,'SETATTR KEYWORD MUST FOLLOW CLIMDATA KEYWORD.')",
        820 => "(/A8,'   ATTRIBUTE \"',A,'\" VALUES CHANGED FROM: ',4F10.4,' TO: ',4F10.4)",
        830 => "(T12,'SETATTR ATTRIBUTE STRING WAS NOT MATCHED.')",
        2915 => "(/,'********   CLIMATE ERROR: NO CLIMATE DATA FOR THIS STAND.')",
        2935 => "(/,'********   CLIMATE WARNING: SPECIES WITHOUT ATTRIBUTES:')",
    ),
    :clin_m => Dict{Int,String}(                                   # metric/clim/clin.f
        106 => "(/A8,'   CLIMATE EXTENSION MISSING REQUIRED DATA AND IS NOT ACTIVE. END OF OPTIONS.')",
        410 => "(/A8,'   TURN ON AUTOMATIC ESTABLISHMENT IN THE CLIMATE MODEL. STOCKING THRESHOLD= ',F6.2,' PERCENT; BASE NUMBER OF " *
            "TREES/HA TO ADD ',F8.2/T12,'MAXIMUM NUMBER OF SPECIES TO ADD =',I3)",
        425 => "(/A8,'   DATE/CYCLE=',I5,' TURN ON AUTOMATIC ESTABLISHMENT IN THE CLIMATE MODEL. STOCKING THRESHOLD= ',F6.2,' " *
            "PERCENT'/T12,'BASE NUMBER OF TREES/HA TO ADD ',F8.2,'MAXIMUM NUMBER OF SPECIES TO ADD =',I3)",
    ),
    :orin => Dict{Int,String}(                                   # vorganon/orin.f
        105 => "(/A8,'   END OF ORGANON KEYWORDS')",
        202 => "(/1X,A8,'   INVALID VERSION. USING VERSION 1 = SWO')",
        204 => "(/1X,A8,'   INVALID VERSION. USING VERSION 2 = NWO')",
        206 => "(/1X,A8,'   INVALID EVEN-AGED/UNEVEN-AGED FLAG. USING 1 = EVEN-AGED')",
        208 => "(/1X,A8,'   INVALID MORTALITY FLAG. USING 1 = YES')",
        210 => "(/1X,A8,'   INVALID HEIGHT CALIBRATION FLAG. USING 1 = YES')",
        212 => "(/1X,A8,'   INVALID HEIGHT-TO-CROWN BASE CALIBRATION  FLAG. USING 1 = YES')",
        214 => "(/1X,A8,'   INVALID DIAMETER GROWTH CALIBRATION FLAG. USING 1 = YES')",
        216 => "(/A8,'   ORGANON VARIANT (1=SWO,2=NWO,3=SMC) = ',I2,'; EVEN-AGED (0=NO,1=YES) = ',I2,'; MAX-SDI MORTALITY " *
            "(0=NO,1=YES) = ',I2,';',/,11X,'HEIGHT CALIBRATION (0=NO,1=YES)=',I2,'; HEIGHT-TO-CROWN BASE CALIBRATION " *
            "(0=NO,1=YES)=',I2,';',/,11X,'DIAMETER GROWTH CALIBRATION (0=NO,1=YES)=',I2)",
        310 => "(/A8,'   ORGANON OSU VOLUME EQUATIONS WILL BE USED WHEN COMPUTING VOLUMES.')",
        404 => "(/A8,'   FILE NAME = ',A80)",
        422 => "(/1X,A8,'   FILE DID NOT OPEN: FILE NAME = ',A80)",
        511 => "(/A8,'   SOFTWOODS TOP DIB IS ',F4.1,' INCHES; SOFTWOODS STUMP HEIGHT IS ',F4.1,' FEET; HARDWOODS TOP DIB IS ',F4.1,' " *
            "INCHES')",
        611 => "(/A8,'   MINIMUM LOG TOP DIAMETER IS ',F4.1,' INCHES; TRIM ALLOWANCE IS ',F4.1,' INCHES; STUMP HEIGHT IS ',F4.1,' " *
            "FEET; ',/11X,'LOG LENGTH IS ',F4.1,' FEET; MINIMUM LOG LENGTH IS ',F4.1,' FEET')",
        701 => "(/A8,'   ORGANON GROWTH AND MORTALITY EQUATIONS TURNED OFF')",
    ),
    :brin => Dict{Int,String}(                                   # wpbr/brin.f; 250 brsor.f
        250 => "(/,'**** WARNING ****', I5,' Canker IDs have been found',' that have no match in the tree ID list.  These cankers' " *
            "' will be ignored.')",
        10 => "('Begin BRIN: Cycle= ',I5,/,' PASKEY=',A8,/,' ARRAY=',7F7.3,/,' TABLE=',20A8)",
        101 => "(/,'**** WARNING **** PRUNE ACTIVITY HAS BEEN SPECIFIED BUT NEITHER PRUNABLE TREES NOR CLEAN TREES '/,'**** WARNING " *
            "**** HAVE BEEN TARGETED FOR TREATMENT. PRUNING WILL NOT OCCUR.')",
        110 => "(/,A8,'   PRUNING SCHEDULED IN CYCLE/YEAR ',I4,';  SUCCESS RATE = ',F6.2,';')",
        111 => "(T12,'BOTH PRUNABLE INFECTED AND CLEAN TREES HAVE BEEN TARGETED FOR PRUNING')",
        112 => "(T12,'PRUNABLE INFECTED TREES HAVE BEEN TARGETED FOR PRUNING')",
        113 => "(T12,'CLEAN TREES HAVE BEEN TARGETED FOR PRUNING')",
        114 => "(T12,'PATHOLOGICAL PRUNING IS SPECIFIED; THEREFOR,',/,T12,'CROWN BASE HEIGHTS WILL NOT BE CHANGED WHEN PRUNED.')",
        115 => "(T12,'CROWN BASE HEIGHTS WILL BE INCREASED ON PRUNED TREES.')",
        210 => "(/,A8,'   PRUNE PARAMETERS CHANGED IN DATE/CYCLE ',I4,';  MAXIMUM PRUNABLE HEIGHT AS A PROPORTION OF TOTAL TREE " *
            "HEIGHT = ',F4.2,';',/T12,'MAXIMUM ABSOLUTE PRUNE HEIGHT = ',F5.1,' FEET;  MINIMUM DISTANCE OUT FOR PRUNABLE CANKER = " *
            "',F4.1,' INCHES;',/T12,'MINIMUM DISTANCE OUT FOR NON-LETHAL CANKER = ',F4.1,' INCHES')",
        310 => "(/,A8,'   EXCISING SCHEDULED IN DATE/CYCLE ',I4,';  SUCCESS RATE = ',F4.2)",
        410 => "(/,A8,'   EXCISE PARAMETERS CHANGED IN DATE/CYCLE ',I4,';  MINIMUM TREE DBH NECESSARY FOR EXCISING = ',F5.1,' " *
            "INCHES;',/T12,'MAXIMUM ABSOLUTE EXCISE HEIGHT = ',F5.1,' FEET;  MAXIMUM PERCENT GIRDLE = ',F5.1,'%;',/T12,'PERCENT " *
            "GIRDLING WHICH CAUSES MORTALITY OR TOP KILL = ',F5.1,'%;'/T12,'MINIMUM BOLE CANKER HEIGHT NECESSARY FOR EXCISING = " *
            "',F5.1,' INCHES')",
        510 => "(/,A8,'   STAND RUST INDEX INITIALLY SET TO ',F7.5,';',/T12,'CALCULATED FROM NEW BUSHES PER ACRE VALUES SHOWN " *
            "BELOW:',/T12,'RIBES H.   NEW BUSHES/ACRE = ',F6.1,';',/T12,'RIBES L.   NEW BUSHES/ACRE = ',F6.1,';',/T12,'RIBES V.  " *
            " NEW BUSHES/ACRE = ',F6.1)",
        530 => "(/,A8,'   RUST INDEX TO BE MODIFIED IN DATE/CYCLE ',I4,' BASED ON CHANGE IN NUMBER OF RIBES BUSHES;',/T12,'RIBES H.   " *
            "OLD BUSHES/ACRE = ',F6.1,';  NEW BUSHES/ACRE = ',F6.1,';',/T12,'RIBES L.   OLD BUSHES/ACRE = ',F6.1,';  NEW " *
            "BUSHES/ACRE = ',F6.1,';',/T12,'RIBES V.   OLD BUSHES/ACRE = ',F6.1,';  NEW BUSHES/ACRE = ',F6.1)",
        610 => "(/,A8,'   CANKER INACTIVATION RATES TO BE CHANGED IN DATE/CYCLE ',I4,';',/T12,'NEW VALUE FOR BRANCH CANKERS = " *
            "',F5.3,';  NEW VALUE FOR BOLE CANKERS = ',F5.3)",
        710 => "(/,A8,'   END OF BLISTER RUST KEYWORDS')",
        810 => "(/,A8)",
        815 => "(/,A4)",
        830 => "(T12,A80)",
        910 => "(/,A8,'   CHANGE ANNUAL GROWTH RATES FOR CANKERS.')",
        914 => "(/,A8,'   ***** INVALID SPECIES CODE ',I3,'. *****')",
        915 => "(/,A8,'   ***** NON-HOST SPECIES CODE ',I3,' - ',A,'. *****')",
        917 => "(/,A8,'   ***** INVALID STOCK TYPE ',I1,'. *****')",
        918 => "(T12,'*** INVALID BOLE CANKER GROWTH RATE. VALID RANGE IS 0.1 TO 10.0 -- DEFAULT VALUE(S) RETAINED. ***')",
        919 => "(T12,'*** INVALID BRANCH CANKER GROWTH RATE. VALID RANGE IS 0.1 TO 10.0 -- DEFAULT VALUE(S) RETAINED. ***')",
        925 => "(T12,'ALL BLISTER RUST HOST SPECIES AND STOCK TYPES CANKER GROWTH RATES SET AS FOLLOWS:')",
        926 => "(T12,'ALL BLISTER RUST HOST SPECIES STOCK TYPE ',I1,' CANKER GROWTH RATES SET AS FOLLOWS:')",
        927 => "(T12,'ALL STOCK TYPES OF BLISTER RUST HOST SPECIES ',A3,' CANKER GROWTH RATES SET AS FOLLOWS:')",
        928 => "(T12,'BLISTER RUST HOST SPECIES ',A3,' STOCK TYPE ',I1,' CANKER GROWTH RATES SET AS FOLLOWS:')",
        930 => "(T12,'BOLE CANKER WIDEST HORIZONTAL WIDTH GROWTH RATE (CM) = ',F6.3,/,T12,'BRANCH CANKER RADIAL GROWTH RATE (CM) = " *
            "',F6.3)",
        1020 => "(/,A8,'   BLISTER RUST TREE LIST WILL BE WRITTEN TO UNIT NUMBER ',I2,' FOR ALL CYCLES;',/T12,'TREELIST FILENAME = " *
            "',A50)",
        1021 => "(/,A8,'   BLISTER RUST TREE LIST WILL BE WRITTEN TO UNIT NUMBER ',I2,' FOR DATE/CYCLE ',I4,';',/T12,'TREELIST " *
            "FILENAME = ',A50)",
        1120 => "(/,A8,'   BLISTER RUST CANKER LIST WILL BE WRITTEN TO UNIT NUMBER ',I2,' FOR ALL CYCLES;',/T12,'CANKER LIST FILENAME " *
            "= ',A50)",
        1121 => "(/,A8,'   BLISTER RUST CANKER LIST WILL BE WRITTEN TO UNIT NUMBER ',I2,' FOR DATE/CYCLE ',I4,';',/T12,'CANKER LIST " *
            "FILENAME = ',A50)",
        1210 => "(/,A8,'   THE FORMAT BELOW WILL BE USED FOR READING CANKER DATA. THE ORDER OF THE VARIABLES IS:',/,T12,'TREE ID, " *
            "STOCK TYPE, TREE AGE, DIST UP, DIST OUT, % GIRDLE, TOTAL CANKER COUNT')",
        1230 => "(T13,A80)",
        1305 => "(/,A8,'   ***** INVALID SPECIES CODE ',I3,'. *****')",
        1306 => "(/,A8,'   ***** NON-HOST SPECIES CODE ',I3,' - ',A,'. *****')",
        1313 => "(/,A8,'   ***** Activity Scheduling Error *****')",
        1316 => "(/,A8,'   STAND DEVIATION FACTORS INITIALIZED FOR')",
        1317 => "(/,A8,'   STAND DEVIATION FACTORS WILL BE RESET AT CYCLE/YEAR ',I4,' FOR')",
        1320 => "(T12,'TREE SPECIES = ',A,/,T12,'STOCK TYPE 1 = ',F5.3,/,T12,'STOCK TYPE 2 = ',F5.3,/,T12,'STOCK TYPE 3 = " *
            "',F5.3,/,T12,'STOCK TYPE 4 = ',F5.3)",
        1321 => "(T12,'*** INVALID DEVIATION FACTOR ENTERED: ',F5.3,' DEFAULT VALUE: ',F5.3,' RETAINED. ***')",
        1410 => "(/,A8,'   STAND RUST INDEX INITIALLY SET TO ',F7.5,';')",
        1412 => "(T12,'RUST INDEX WILL BE CALCULATED FROM BASAL AREA AT INITIALIZATION AND USED THROUGHOUT THE SIMULATION')",
        1413 => "(T12,'RUST INDEX WILL BE CALCULATED FROM BASAL AREA EACH CYCLE AND APPLIED TO ALL TREES.')",
        1414 => "(T12,'RUST INDEX BASED ON STAND AGE GAUSSIAN FUNCTION EACH CYCLE AND APPLIED TO ALL TREES')",
        1415 => "(T12,'RUST INDEX SHOWN ABOVE WILL BE USED THROUGHOUT THE SIMULATION')",
        1416 => "(T12,'RIBES SPECIES PROPORTIONS OF POPULATION WHICH WILL BE USED FOR RUST INDEX CALCULATION ARE:',/T15,'RIBES H. = " *
            "',F4.2,';  RIBES L. = ',F4.2,';  RIBES V. = ',F4.2)",
        1417 => "(T12,'THE PARAMETERS USED IN EQUATION OF RI ASSIGNMENT METHOD SELECTED ARE AS FOLLOWS.',/,T15,'MINIMUM RUST INDEX " *
            "VALUE: ',F11.9,/,T15,'MAXIMUM RUST INDEX VALUE: ',F11.9,/,T15,'STAND AGE WHERE RI PEAKS: ',F10.5,/,T15,'CURVE SHAPE " *
            "DEFINED BY:   ',F10.7)",
        1418 => "(T12,'RUST INDEX BASED ON STAND AGE LOG FUNCTIONEACH CYCLE AND APPLIED TO ALL TREES.')",
        1510 => "(/,A8,'   RANDOM SEED FOR BLISTER RUST MODEL = ',F10.0)",
        1620 => "(/,A8,'   MIX OF STOCK TYPES TO BE CHANGED IN DATE/CYCLE ',I4,';',/T12,'TREE SPECIES=',I3,'; STOCK TYPE = ',I2,';  " *
            "PROPORTION OF STOCK IN POPULATION = ',F4.2,';  RI ADJUSTMENT = ',F4.2)",
        1705 => "(T12,'CANKER DATA WILL BE READ FROM SUPPLEMENTAL RECORDS FOLLOWING THIS KEYWORD')",
        1715 => "(T12,'CANKER DATA WILL BE READ FROM UNIT NUMBER ',I2,';',/T12,'CANKER DATA FILENAME = ',A80)",
        1720 => "(/,A8,'   CANKER DATA PROVIDED IN CENTIMETERS (DISTANCE UP AND DISTANCE OUT);')",
        1725 => "(/,A8,'   CANKER DATA PROVIDED IN FEET (DISTANCE UP) AND INCHES (DISTANCE OUT);')",
        1730 => "(T12,'CANKER DATA WILL BE RANDOMLY GENERATED AT INITIALIZATION ACCORDING TO CANKER COUNTS READ IN;')",
        1820 => "(/,A8,'   BLISTER RUST SUMMARY AND DBH CLASS STATISTICS TABLES CONTROL.')",
        1821 => "(T12,'STAND SUMMARY STATISTICS WILL BE PRINTED.')",
        1822 => "(T12,'STAND DBH CLASS STATISTICS WILL BE PRINTED.')",
        1823 => "(T12,'BOTH STAND DBH CLASS AND SUMMARY STATISTICS IS SUPPRESSED.')",
        9010 => "('End BRIN: Cycle = ',I5)",
    ),
    :dfbin => Dict{Int,String}(                                   # dfb/dfbin.f
        1010 => "(/A8,'   END OF DOUGLAS-FIR BEETLE OPTIONS.')",
        1210 => "(/A8,'   YEAR IN OUTBREAK IS ',I2,'.',2X,I3,' TREES/ACRE HAVE BEEN KILLED.')",
        1220 => "(/A8,'   YEAR IN OUTBREAK IS ',I2,'.  NUMBER OF TREES/ACRE KILLED IS READ FROM TREE LIST.')",
        1310 => "(/A8,'   DOUGLAS-FIR BEETLE DEBUG ACTIVATED.')",
        1420 => "(/A8,'   POST PROCESSOR OUTPUT FILE ',A80,/,11X,'WAS NOT OPENED DUE TO AN ERROR!!!!')",
        1430 => "(/A8,'   POST PROCESSOR OUTPUT FILE ',A80,/,11X,'WAS OPENED.')",
        1510 => "(/A8,'   STAND IS INCLUDED IN ALL REGIONAL OUTBREAKS.')",
        1610 => "(/A8,'   STAND INCLUSION IN REGIONAL OUTBREAKS IS STOCHASTICALLY DETERMINED.')",
        1710 => "(/A8,'   RANDOM SEED IS:',F10.0)",
        1810 => "(/A8,'   REGIONAL OUTBREAKS AUTOMATICALLY SCHEDULED.',/T12,'MINIMUM WAITING PERIOD IS ',I5,' YEARS; EVENT PROBABILITY " *
            "IS ',F6.3,/T12,'LAST RECORDED DOUGLAS-FIR BEETLE OUTBREAK WAS IN YEAR: ',I5)",
        1910 => "(/A8,'   DATE/CYCLE= ',I5,'; REGIONAL OUTBREAKS SCHEDULED BY USER.')",
        2010 => "(/A8,'   WINDTHROW EVENT TO BE ATTEMPTED IN DATE/CYCLE=',I4,';   PROPORTION TO WINDTHROW =',F4.2,/T12,'MINIMUM " *
            "ELIGIBLE STEMS FOR EVENT =',F7.0)",
        2110 => "(/A8,'   SPECIFIED OUTBREAK PROBABILITY = ',F11.3)",
        2120 => "(/A8,'   KEYWORD IGNORED!!!  PROBABILITY WILL BE CALCULATED.')",
        2210 => "(/A8,'   TURN OFF DEBUG OUTPUT.')",
        2310 => "(/A8,'   THE BASAL AREA METHOD IS USED FOR THE MORTALITY DISTRIBUTION.')",
        2510 => "(/A8,'   LENGTH OF DFB OUTBREAK  = ',I4)",
        2610 => "(/A8,'   AVERAGE NUMBER OF DOUGLAS-FIR TREES EXPECTED TO BE KILLED BY THE DFB EACH YEAR OF AN OUTBREAK = " *
            "',F5.1,/,8X,'   STANDARD DEVIATION USED IN RANDOM CALCULATION OF NUMBER THAT WILL BE KILLED = ',F5.1)",
    ),
    :dfbin_m => Dict{Int,String}(                                   # metric/dfb/dfbin.f
        1010 => "(/1X,A8,'   END OF DOUGLAS-FIR BEETLE OPTIONS.')",
        1210 => "(/1X,A8,'   YEAR IN OUTBREAK IS ',I2,'.',2X,I3,' TREES/HA HAVE BEEN KILLED.')",
        1220 => "(/1X,A8,'   YEAR IN OUTBREAK IS ',I2,'.  NUMBER OF TREES/HA KILLED IS READ FROM TREE LIST.')",
        1310 => "(/1X,A8,'   DOUGLAS-FIR BEETLE DEBUG ACTIVATED.')",
        1420 => "(/1X,A8,'   POST PROCESSOR OUTPUT FILE ',A80,/,12X,'WAS NOT OPENED DUE TO AN ERROR!!!!')",
        1430 => "(/1X,A8,'   POST PROCESSOR OUTPUT FILE ',A80,/,12X,'WAS OPENED.')",
        1510 => "(/1X,A8,'   STAND IS INCLUDED IN ALL REGIONAL OUTBREAKS.')",
        1610 => "(/1X,A8,'   STAND INCLUSION IN REGIONAL OUTBREAKS IS STOCHASTICALLY DETERMINED.')",
        1710 => "(/1X,A8,'   RANDOM SEED IS:',F10.0)",
        1810 => "(/1X,A8,'   REGIONAL OUTBREAKS AUTOMATICALLY SCHEDULED.',/T13,'MINIMUM WAITING PERIOD IS ',I5,' YEARS; EVENT " *
            "PROBABILITY IS ',F6.3,/T13,'LAST RECORDED DOUGLAS-FIR BEETLE OUTBREAK WAS IN YEAR: ',I5)",
        1910 => "(/1X,A8,'   DATE/CYCLE= ',I5,'; REGIONAL OUTBREAKS SCHEDULED BY USER.')",
        2010 => "(/1X,A8,'   WINDTHROW EVENT TO BE ATTEMPTED IN DATE/CYCLE=',I4,';   PROPORTION TO WINDTHROW =',F4.2,/T13,'MINIMUM " *
            "ELIGIBLE STEMS FOR EVENT =',F7.0)",
        2110 => "(/1X,A8,'   SPECIFIED OUTBREAK PROBABILITY = ',F11.3)",
        2120 => "(/1X,A8,'   KEYWORD IGNORED!!!  PROBABILITY WILL BE CALCULATED.')",
        2210 => "(/1X,A8,'   TURN OFF DEBUG OUTPUT.')",
        2310 => "(/1X,A8,'   THE BASAL AREA METHOD IS USED FOR THE MORTALITY DISTRIBUTION.')",
        2510 => "(/1X,A8,'   LENGTH OF DFB OUTBREAK  = ',I4)",
        2610 => "(/1X,A8,'   AVERAGE NUMBER OF DOUGLAS-FIR TREES EXPECTED TO BE KILLED BY THE DFB EACH YEAR OF AN OUTBREAK = " *
            "',F5.1,/,9X,'   STANDARD DEVIATION USED IN RANDOM CALCULATION OF NUMBER THAT WILL BE KILLED = ',F5.1)",
    ),
    :dftmin => Dict{Int,String}(                                  # dftm/dftmin.f; 1300 = the four of tmdtls.f; up to 250 the option table of TMOPS
        1 => "(/46('-'),'  DFTM OPTIONS AND INPUT TABLE  ',53('-')//'KEYWORD    KEYWORD DISCRIPTION AND PARAMETER VALUES USED'/'--------   ',1" *
            "20('-')/)",
        4 => "(/131('-'))",
        131 => "(/A8,'   DATA SET REFERENCE NUMBER= ',I2)",
        118 => "(/A8,'   REGIONAL OUTBREAKS SCHEDULED BY USER.')",
        117 => "(/A8,'   REGIONAL OUTBREAKS AUTOMATICALLY SCHEDULED.'/T13,'MINIMUM WAITING PERIOD IS',I5,' YEARS; EVENT PROBABILITY IS ',F6.3/T1" *
            "2,'LAST RECORDED TUSSOCK MOTH OUTBREAK WAS IN YEAR: ',I5)",
        224 => "(/A8,'   STAND IS INCLUDED IN ALL REGIONAL OUTBREAKS.')",
        226 => "(/A8,'   STAND INCLUSION IN REGIONAL OUTBREAKS IS STOCHASTICALLY DETERMINED (SEE PROBMETH).')",
        230 => "(/A8,'   CONDITIONAL PROBABILITY OF STAND BEING INCLUDED IN A REGIONAL OUBREAK IS A FUNCTION OF:')",
        241 => "(T12,'PROBABILITY SCALING FACTOR =',F6.3)",
        147 => "(/'********   WARNING:  TOPO POSITION CODE WAS SET TO 2; CODES GREATER THAN 2 ARE INVALID WHEN PROBMETH IS NOT EQUAL TO 1.')",
        150 => "(/A8,'   TOPOGRAPHIC POSITION CODE = ',F6.2,';  1=RIDGETOP,2=SIDEHILL,3=BOTTOM.')",
        155 => "(/A8,'   SOIL ASH DEPTH IN INCHES = ',F9.3)",
        215 => "(/A8,'   RANDOM BIOMASS ASSIGNMENT (METHOD 1)')",
        216 => "(/A8,'   DETERMINISTIC ASSIGNMENT USING TREE, SITE AND STAND VARIABLES (METHOD 2)')",
        217 => "(/A8,'   DETERMINSTIC ASSIGNMENT USING BASAL AREA PERCENTILE AND SPECIES (METHOD 3)')",
        218 => "(/A8,'   ASSIGNMENT USING BASAL AREA PERCENTILE AND SPECIES, WITH ADDITIVE RANDOM VARIATION (METHOD 4)')",
        220 => "(/A8,10X,A3,T12,'MEAN BIOMASS =',F8.2,'; STD DEV =',F7.2,'; MEAN %NEW FOLIAGE =',F7.2,'; STD DEV =',F7.2)",
        134 => "(/A8,'   NUMBER OF REQUESTED CLASSES OF DOUGLAS-FIR= ',I3,'; GRAND FIR=',I3/T12,'PROPORTION OF CLASSES DEFINED BY FINDING DIFFER" *
            "ENCES BETWEEN TREES = ',F5.2/T12,'THE REMAINING CLASSES ARE FOUND BY HALVING THE CLASSES WITH THE MOST TREE RECORDS.')",
        135 => "(/A8,'   THE CLASSIFICATION WEIGHTING FACTORS ARE: ',F6.2,' FOR % NEW FOLIAGE, AND ',F6.2,' FOR FOLIAGE BIOMASS.')",
        144 => "(/A8,'   ANNUAL TUSSOCK MOTH REDISTRIBUTION RATE =',F6.2)",
        170 => "(/A8,'   OUTBREAK MODEL PARAMETER VALUES: ',6F10.4)",
        180 => "(/A8,'   SALVAGE SURVIVORS AFTER EVERY OUTBREAK.  CRITICAL TREE DEFOLITION LEVEL = ',F5.1,'%')",
        190 => "(/A8,'   AT LEAST 1 DFTM SUB-MODEL PARAMETER WAS REDEFINED.  SEE: OPTIONS SELECTED BY INPUT.')",
        250 => "(/A8,'   DFTM RANDOM NUMBER GENERATOR WAS RESEEDED: ',F10.0)",
        2 => "(/A8)",
        900 => "(/A8)",
        1010 => "(/A8,'   END OF DFTM OPTIONS.')",
        1220 => "(/A8,'   REPORT LEVEL=',I3,' (0=NONE,1=SUMMARY ONLY,2=NORMAL)')",
        1410 => "(/A8,'   EXCLUDE DOUGLAS-FIR')",
        1510 => "(/A8,'   EXCLUDE GRAND FIR')",
        1610 => "(/A8,'   DATE/CYCLE=',I5,'; REGIONAL OUTBREAKS SCHEDULED BY USER.')",
        1810 => "(/A8,'   DFTM RANDOM NUMBER SEED IS: ',F10.0)",
        1920 => "(/A8,'   THE CLASSIFICATION WEIGHTING FACTORS ARE: ',F6.2,' FOR % NEW FOLIAGE, AND ',F6.2,' FOR FOLIAGE BIOMASS.')",
        2020 => "(/A8,'   NUMBER OF REQUESTED CLASSES OF DOUGLAS-FIR= ',I3,'; GRAND FIR=',I3/T12,'PROPORTION OF CLASSES DEFINED BY FINDING DIFFER" *
            "ENCES BETWEEN TREES = ',F5.2/T12,'THE REMAINING CLASSES ARE FOUND BY HALVING THE CLASSES WITH THE MOST TREE RECORDS.')",
        2130 => "(/A8,'   RANDOM FIRST INSTAR LARVAE ASSIGNMENT FOR SPECIES',I3,A4,')'/T12,'AVERAGE =',F7.2,'; WITHIN-OUTBREAK STANDARD DEVIATION" *
            " =',F6.2,'; BETWEEN-OUTBREAK STANDARD DEVIATION =',F6.2)",
        2230 => "(/A8,'   FIRST INSTAR LARVAE ALLOCATION BY THIRDS OF AVERAGE DBH DISTRIBUTION.'/T12,'THREE LEVELS ON SPECIES',I3,A4,') ARE:',3F7" *
            ".1)",
        2330 => "(/A8,'   POST PROCESSOR OUTPUT FILE ',A80,/,11X,'WAS OPENED.')",
        2410 => "(/A8,'   ANNUAL TUSSOCK MOTH REDISTRIBUTION RATE = ',F6.2)",
        3010 => "(/A8,'   OUTBREAK MODEL PARAMETER VALUE(S):  ',4(A4,I2,')= ',F10.4))",
        3060 => "(/A8,'   RECORD NUMBER= ',I2,' COLUMN= ',I2,' MODEL PARAMETER',A4,I2,')= ',F10.4)",
        3605 => "(/T12,'I=',I2,' J=',I2,' VALUE=',F5.2)",
        3750 => "(/A8,'   PHASE=',I2,'; INSTAR=',I2,' EFFICACY=',F6.2,/T12,'MODEL PARAMETER B0(',I2,') IS NOW=',F10.4)",
        4010 => "(/A8,'   DATA SET REFERENCE NUMBER=',I3)",
        4215 => "(/A8,T12,'RANDOM BIOMASS ASSIGNMENT (METHOD 1)')",
        4216 => "(/A8,T12,'DETERMINISTIC ASSIGNMENT USING TREE, SITE AND STAND VARIABLES (METHOD 2)')",
        4217 => "(/A8,T12,'DETERMINSTIC ASSIGNMENT USING BASAL AREA PERCENTILE AND SPECIES (METHOD 3)')",
        4218 => "(/A8,T12,'ASSIGNMENT USING BASAL AREA PERCENTILE AND SPECIES, WITH ADDITIVE RANDOM VARIATION (METHOD 4)')",
        4310 => "(/A8,T12,'MEAN BIOMASS =',F8.2,'; STD DEV =',F7.2,'; MEAN %NEW FOLIAGE =',F7.2,'; STD DEV =',F7.2)",
        4610 => "(/A8,'   REGIONAL OUTBREAKS AUTOMATICALLY SCHEDULED.'/T12,'MINIMUM WAITING PERIOD IS',I5,' YEARS; EVENT PROBABILITY IS ',F6.3/T1" *
            "2,'LAST RECORDED TUSSOCK MOTH OUTBREAK WAS IN YEAR: ',I5)",
        4710 => "(/A8,'   STAND IS INCLUDED IN ALL REGIONAL OUTBREAKS.')",
        4910 => "(/A8,'   SOIL ASH DEPTH IN INCHES =',F9.3)",
        5110 => "(/A8,'   STAND INCLUSION IN REGIONAL OUTBREAKS IS STOCHASTICALLY DETERMINED (SEE PROBMETH).')",
        5230 => "(/A8,T12,'CONDITIONAL PROBABILITY OF STAND BEING INCLUDED IN A REGIONAL OUBREAK IS A FUNCTION OF:')",
        5234 => "(T12,'ELEV, SLOPE, ASPECT, TOPO, CROWN CLOSURE, CROWN WIDTH, AND %HOST (METHOD 1)')",
        5235 => "(T12,'TOPO, BASAL AREA, %GRAND FIR, ASHDEPTH (METHOD 2)')",
        5236 => "(T12,'TOPO, BASAL AREA, %GRAND FIR (METHOD 3)')",
        5260 => "(T12,'PROBABILITY SCALING FACTOR =',F6.3)",
        5310 => "(/A8,'   TOPOGRAPHIC POSITION CODE = ',F6.2,';  1=RIDGETOP,2=SIDEHILL,3=BOTTOM.')",
        5510 => "(/A8,'   SALVAGE SURVIVORS AFTER EVERY OUTBREAK.  CRITICAL TREE DEFOLITION LEVEL = ',F5.1,'%')",
        1300 => "(/' DATE OF LAST REVISION: TUSSOCK MOTH MODEL SUB-PROGRAMS AND COMMON AREAS'//1X,' COM: BIOMAS      00:00:00 12/29/88  '/1X,' CO" *
            "M: DFOL        00:00:00 12/29/88  '/1X,' COM: GPASS       00:00:00 12/29/88  '/1X,' COM: ICOND       00:00:00 12/29/88  '/1X,' C" *
            "OM: LIMITS      00:00:00 12/29/88  '/1X,' COM: LOWER       00:00:00 12/29/88  '/1X,' COM: TMCOM1      00:00:00 12/29/88  '/1X,' " *
            "COM: TMEGGS      00:00:00 12/29/88  '/1X,' COM: UPPER       00:00:00 12/29/88  ',/,1X,' SUB: DFOLE8      00:00:00 12/29/88  '/1X" *
            ",' SUB: DFTMGO      00:00:00 12/29/88  '/1X,' SUB: DFTMIN      00:00:00 12/29/88  '/1X,' SUB: DFTMOD      00:00:00 12/29/88  '/1" *
            "X,' SUB: GARBEL      14:04:00 11/13/81  '/1X,' SUB: GFCOMP      00:00:00 12/29/88  '/1X,' SUB: GRCLAS      14:04:00 11/13/81  '/" *
            "1X,' SUB: GRPSUM      14:04:00 11/13/81  '/1X,' SUB: G0COMP      00:00:00 12/29/88  '/1X,' SUB: INSCYC      00:00:00 12/29/88  '" *
            ",/,1X,' SUB: IQRSRT      14:04:00 11/13/81  '/1X,' SUB: REDIST      00:00:00 12/29/88  '/1X,' SUB: TMBCHL      14:04:00 11/13/81" *
            "  '/1X,' SUB: TMBMAS      00:00:00 12/29/88  '/1X,' SUB: TMCOUP      00:00:00 12/29/88  '/1X,' SUB: TMDTLS      00:00:00 12/29/8" *
            "8  '/1X,' SUB: TMHED       14:04:00 11/13/81  '/1X,' SUB: TMINIT      00:00:00 12/29/88  '/1X,' SUB: TMOTPR      00:00:00 12/29/" *
            "88  '/1X,' SUB: TMOUT       00:00:00 12/29/88  '/1X,' SUB: TMRANN      14:04:00 11/13/81  ',/,1X,' SUB: TMSCHD      00:00:00 12/" *
            "29/88  '/1X,' SUB: UV1         14:04:00 11/13/81  '/1X,' SUB: UV2         14:04:00 11/13/81  '/1X,' SUB: Y0COMP      00:00:00 12" *
            "/29/88  '/1X,' SUB: Y1COMP      00:00:00 12/29/88  '/1X,' SUB: Z1COMP      00:00:00 12/29/88  ')",
    ),
    :mpbin => Dict{Int,String}(                                   # lpmpb/mpbin.f
        1020 => "(/,A8,'   END OF MOUNTAIN PINE BEETLE OPTIONS.')",
        1220 => "(/,A8,'   PROPORTION OF SURFACE TARGETED FOR SPRAYING THAT WAS ACTUALLY FOUND AND SPRAYED (BY YEAR):',/)",
        1320 => "(/,A8,'   PROPORTION OF ATTACKED TREES SPRAYED (BY YEAR):',/)",
        1410 => "(/,A8,'   USE INVENTORIED CURRENT MPB ATTACK DATA (FVS TREE DATA DAMAGE/SEVERITY CODES).')",
        1411 => "(11X,'MPB DAMAGE CODE TABLE WILL BE WRITTEN.')",
        1412 => "(11X,'MPB DAMAGE CODE TABLE WILL NOT BE WRITTEN.')",
        1540 => "(/,A8,'   OUTBREAK MANUALLY SCHEDULED FOR CYCLE/YEAR ',I4)",
        1720 => "(/,A8,'   POPULATION MULTIPLIERS USED TO SIMULATE THE ARTIFICIAL APPLICATION OF AGGREGATION PHEREMONES (BY YEAR):',/)",
        1727 => "(T12,8F10.2)",
        1820 => "(/,A8,'   POPULATION MULTIPLIERS USED TO SIMULATE THE ARTIFICIAL APPLICATION OF REPELLING PHEREMONES (BY YEAR):',/)",
        1920 => "(/,A8,'   MOUNTAIN PINE BEETLE DEBUG ACTIVATED.')",
        2040 => "(/,A8,'   OUTBREAK PROBABILITY SCALING FACTOR = ',F11.3)",
        2110 => "(/,A8,'   RANDOM SEED IS:',F10.0)",
        2260 => "(/,A8,'   CLASSIFICATION IMPORTANCE VALUES (ONE PER ATTRIBUTE) =',8F6.1)",
        2310 => "(/,A8,'   MOUNTAIN PINE BEETLE OUTBREAKS WILL BE SCHEDULED RANDOMLY STARTING AT CYCLE/YEAR ',I4,'.')",
        2440 => "(/,A8,'   NUMBER OF TREE CLASSES REPRESENTED = ',I5)",
        2540 => "(/,A8,'   AGGREGATING TREES HAVE ',F8.1,' TIMES MORE SURFACE.  PARM TWO =',F8.1)",
        2620 => "(/,A8,'   ACTUAL SURFACE KILLED PER YEAR : ',/)",
        2760 => "(/,A8,'   BEETLES PER UNIT SURFACE NEEDED TO CAUSE TREE DEATH = ',F11.3)",
        2820 => "(/,A8,'   POST PROCESSOR OUTPUT FILE ',A80,/,11X,'WAS NOT OPENED DUE TO AN ERROR!!!!')",
        2830 => "(/,A8,'   POST PROCESSOR OUTPUT FILE ',A80,/,11X,'WAS OPENED.')",
        2940 => "(/,A8,'   STARTING BEETLE POPULATION PER ACRE = ',F11.3)",
        3040 => "(/,A8,'   HABITAT SUITABILITY = ',F11.3)",
        3140 => "(/,A8,'   MAXIMUM YEARS IN MPB PROJECTION = ',I4)",
        3240 => "(/,A8,'   STAND SIZE (ACRES) = ',F11.3)",
        3340 => "(/,A8,'   NUMBER OF GENOTYPES = ',I1,'.  DISTANCE EACH ONE CAN FLY (FEET) IS ',3F8.1)",
        3440 => "(/,A8,'   PROPORTION BEETLES IN GENOTYPE ONE (STRONG) =',F8.7)",
        3540 => "(/,A8,'   NUMBER OF EMERGENCE INCREMENTS = ',I4)",
        3640 => "(/,A8,'   THE MOUNTAIN PINE BEETLE POPULATION DYNAMICS MODEL WILL BE USED.')",
        3740 => "(/,A8,'   THE MOUNTAIN PINE BEETLE RATE OF LOSS MODEL WILL BE USED.')",
        3741 => "(T12,'BOUSFIELD''S ADJUSTMENTS ARE BEING USED.')",
        3742 => "(T12,'BOUSFIELD''S ADJUSTMENTS ARE NOT BEING USED.')",
        3840 => "(/,A8,'   THRESHOLD OF AGGREGATION = ',F11.3,/,T12,'THRESHOLD MAXIMUM = ',F11.3,/,T12,'THRESHOLD MINIMUM = " *
            "',F11.3,/,T12,'CALIBRATION TOLERANCE = ',F11.3)",
        3920 => "(/,A8,'   CURRENT MORTALITY BY DBH CLASS=',10F8.3)",
        4040 => "(/,A8,'   SPECIFIED OUTBREAK PROBABILITY = ',F11.3)",
        4140 => "(/,A8,'   MOUNTAIN PINE BEETLE GRAPHICS OUTPUT MODEL WILL BE PRINTED.')",
        4240 => "(/,A8,'   TURN OFF DEBUG OUTPUT.')",
        4320 => "(/,A8,'   Q VALUES BY DBH CLASS=',10F8.3)",
        4420 => "(/,A8,'   INITIAL MORTALITY BY DBH CLASS=',10F8.3)",
        4540 => "(/,A8,'   MOUNTAIN PINE BEETLE GRAPHICS OUTPUT MODEL WILL NOT BE PRINTED.')",
        4620 => "(/,A8,'   SMALLEST SIZE TREE (DBH) TREATED WITH PREVENTIVE SPRAY (BY YEAR):',/)",
        4720 => "(/,A8,'   PROPORTION OF BEETLES KILLED LANDING ON TREES TREATED WITH PREVENTIVE SPRAY (BY YEAR):',/)",
        4820 => "(/,A8,'   PROPORTION OF BEETLES KILLED WITH DIRECT CONTROL (BY YEAR):',/)",
        4940 => "(/,A8,'   FOREST LATITUDE = ',F4.1,' DEGREES.')",
        5040 => "(/,A8,'   CURRENT EPIDEMIC IS IN YEAR ',I4,', ')",
        5060 => "(T12,'SURFACE AREA OF DEAD LODGEPOLE =',F11.3)",
        5080 => "(T12,'SURFACE AREA OF DEAD LODGEPOLE WILL BE COMPUTED BY MODEL.')",
    ),
    :bwein => Dict{Int,String}(                                   # wsbwe/bwein.f
        98 => "(/,130('-'),//,T49,'OPTIONS SELECTED BY INPUT',//,130('-'),/,'KEYWORD    PARAMETERS:',/,' --------   ',119('-'))",
        220 => "(/,A8,'   END OF BUDWORM OPTIONS.')",
        340 => "(/,A8,'   DATA SET REFERENCE NUMBER = ',I5,'; BLANK=',A4,'; STATUS=',A7,/,T12,'MAXIMUM RECORD LENGTH (IGNORED ON SOME " *
            "MACHINES) = ',I4,/,T12,'DATA SET NAME = ',A)",
        350 => "(/,T12,'********   OPEN FAILED   ********')",
        420 => "(/,A8,'   DATA SET REFERENCE NUMBER = ',I5)",
        520 => "(/,A8,'   MANAGEMENT ID= ',A4)",
        610 => "(/,A8,'   DAMAGE MODEL RANDOM NUMBER SEED IS:',F10.0)",
        612 => "(/,A8,'   ********   ERROR ********',/,11X,'RANDOM SEED VALUE MUST BE A 5-DIGIT ODD NUMBER. VALUE PROVIDED " *
            "WAS:',F10.0,/,11X,'RESEEDING OF RANDOM NUMBER GENERATOR DID NOT OCCUR.')",
        614 => "(/,A8,'   DAMAGE MODEL RANDOM NUMBER SEED RESET TO:',F10.0)",
        710 => "(/,A8,'   FIRST YEAR OF PROJECTION IS',I5,'.')",
        905 => "(/,A8,'   DATE/CYCLE=',I5,'; SPECIES= ',A4,'; NON-HOST - NOT SCHEDULED.')",
        920 => "(/,A8,'   DATE/CYCLE=',I5,'; SPECIES= ',A4,'; CROWN CODE=',F3.0,'; NEW=',F7.2,'; 1-YR=',F7.2,'; 2-YR=',F7.2,'; " *
            "REMAINING=',F7.2)",
        1005 => "(/,A8,'   DATE/CYCLE=',I5,'; SPECIES= ',A4,'; NON-HOST - NOT SCHEDULED.')",
        1020 => "(/,A8,'   DATE/CYCLE=',I5,'; SPECIES= ',A4,'; CROWN CODE=',F3.0,'; 1-YR=',F7.2,'; 2-YR=',F7.2,'; REMAINING=',F7.2)",
        1110 => "(/,A8,'   PRINT BUDWORM-CAUSED DAMAGE OUTPUT.')",
        1210 => "(/,A8,'   DO NOT PRINT BUDWORM-CAUSED DAMAGE OUTPUT.')",
        1310 => "(/,A8,'   PRINT BUDWORM-CAUSED PERIODIC DAMAGE OUTPUT.')",
        1410 => "(/,A8,'   DO NOT PRINT BUDWORM-CAUSED PERIODIC DAMAGE OUTPUT.')",
        1550 => "(/,A8,'   CURRENT OUTBREAK (1=Y)=',I2,'; LAST OUTBREAK STARTED IN ',I5,'.')",
        1620 => "(/,A8,3X,'GEOGRAPHIC LOCATION FOR OUTBREAK.',/,11X,'LOCATION OPTIONS ARE: 1=SOUTHWEST, 2=NORTHWEST, " *
            "3=MONTANA',/,11X,'OUTBREAK LOCATION SPECIFIED=',I3,' (',A20,')',/,11X,'RANDOM NUMBER SEED FOR OUTBREAKS=',F8.1)",
        1720 => "(/,A8,3X,'THIS OPTION IS CURRENTLY UNDER DEVELOPMENT AND HAS NO AFFECT.')",
        1819 => "(/,A8,'   WEATHER ',A,';  WEATHER STATION = (',I3,') ',A,' IN ',A,/,11X,'WEATHER DATA FILE IS ',A,/,11X,'RANDOM " *
            "NUMBER SEED FOR WEATHER= ',F8.1)",
        1820 => "(/,A8,'   WEATHER ',A,';  WEATHER DATA FILE (NO.) NAME= (',I3') ',A,/,11X,'RANDOM NUMBER SEED FOR WEATHER= ',F8.1)",
        1822 => "(/,A8,'   WEATHER IS ACTUAL RAWS DATA;  WEATHER DATA FILE (NO.), NAME= (',I3') ',A)",
        1823 => "(/,11X,'RANGE OF WEATHER YEARS SPECIFIED: ',I4,' TO ',I4)",
        1824 => "(/,11X,'ALL WEATHER YEARS WILL BE USED.')",
        1910 => "(/,A8,'   NATURAL ENEMY KEYWORD CALLED -- ERROR! NEN = ',I3)",
        1920 => "(/,A8,'   NATURAL ENEMY KEYWORD; NEN = ',I3,'  MULTIPLIERS= ',3F7.2)",
        2005 => "(/,A8,3X,'BUDWORM OUTPUT OPTIONS:',7F4.0,/,36X,'(1) (2) (3) (4) (5) (6) (7)',/,11X,'REPORTS, SUMMARIES AND TABLES TO " *
            "BE PRODUCED ARE:')",
        2011 => "(11X,'(1) ',A30,'-- WITHIN-YEAR POPULATION DYNAMICS SUMMARY')",
        2012 => "(11X,'(2) ',A30,'-- ANNUAL DEFOLIATION BY SPECIES TABLE')",
        2013 => "(11X,'(3) ',A30,'-- DEFOLIATION SUMMARY')",
        2014 => "(11X,'(4) ',A30,'-- PARAMETERS AND KEY EVENTS SUMMARY')",
        2015 => "(11X,'(5) ',A30,'-- BRIEF ANNUAL SUMMARY')",
        2016 => "(11X,'(6) ',A30,'-- ANNUAL DEFOLIATION SUMMARY')",
        2017 => "(11X,'(7) ',A30,'-- BUDWORM DYNAMICS SUMMARY')",
        2035 => "(I4,4X,I4,/,8X,5A8)",
        2040 => "(I4,4X,I4,/,8X,5(A8,2X))",
        2120 => "(/,A8,'   PARASITISM RATES DO NOT CHANGE DURING THE OUTBREAK')",
        2140 => "(/,A8,'   PARASITISM RATES INCREASE DURING THE OUTBREAK')",
        2220 => "(/,A8,'   LARVAL DEVELOPMENT TIMES DO NOT CHANGE DURING THE OUTBREAK')",
        2240 => "(/,A8,'   LARVAL DEVELOPMENT TIMES INCREASE DURING THE OUTBREAK')",
        2320 => "(/,A8,'   PUPAL WEIGHTS DO NOT CHANGE DURING THE OUTBREAK')",
        2340 => "(/,A8,'   PUPAL WEIGHTS DECREASE DURING THE OUTBREAK')",
        2420 => "(/,A8,'   BUDWORM TITLE= ',A72)",
        2520 => "(/,A8,'   INSECTICIDE TO BE APPLIED IN YEAR ',I4,/,11X,'AT PEAK ',A6,' INSTAR, RESULTING IN ',F5.1,' PERCENT " *
            "MORTALITY')",
        2540 => "(/,A8,'   INSECTICIDE TO BE APPLIED WHEN % DEFOLIATION FIRST RISES ABOVE ',I4,/,11X,'AT PEAK ',A6,' INSTAR, RESULTING " *
            "IN ',F5.1,' PERCENT MORTALITY')",
        2550 => "(11X,'ONLY ONE SPRAY APPLICATION ALLOWED PER OUTBREAK')",
        2671 => "(/,A8,'   STARTING DATES GENERATED FROM FREQUENCY STATISTICS;',/,11X,'OUTBREAKS END WHEN % NEW DEFOLIATION IS < 10% " *
            "FOR'/,11X,'3 CONSECUTIVE YEARS (5 YEAR MIN.)')",
        2672 => "(/,A8,'   BOTH STARTING AND ENDING DATES GENERATED FROM STATISTICS')",
        2673 => "(/,A8,'   USER HAS SELECTED OUTBREAK STARTING AND ENDING YEARS:')",
        2675 => "(14X,'OUTBREAK NO. ',I1,':  START= ',I4,', END= ',I4)",
        2676 => "(/,A8,'   FIRST OUTBREAK SCHEDULED, THEN GENERAL DEFOLIATOR RUNS ',/,11X,'UNTIL THE END OF THE SIMULATION.')",
        2678 => "(/,A8,'   INVALID OUTBREAK SCHEDULING OPTION. FIELD 1 VALUE MUST BE 1, 2, 3 OR 4.')",
    ),
)

# The activities fvs.f:143-151 adds between the keywords and OPEXPN: DFBSCH (dfb/dfbsch.f) the Douglas-fir beetle outbreaks it draws for
# RANSCHED, ECSETP (ecsetp.f:32-35) the start of ECON in the first year when no STRTECON card did. (MPBOPS and TMOPS file none.)
function op_setup_acts!(s, iy)
    d = s.dfb
    d !== nothing && d.debug && rptl(s, "** ENTERING SUBROUTINE DFBSCH")
    if d !== nothing && d.active && d.idbsch == 2
        cyc, low = dfb_sch_cycles(d, s.control)
        for i in cyc; op_new!(s, iy[i], 2208); end
        low && rpt(s, "(//,'***** WARNING:  DOUGLAS-FIR BEETLE EVENT PROBABILITY EQUALS:',E13.7,'.  NO OUTBREAKS SCHEDULED.')", d.dbevnt)
    end
    d !== nothing && d.debug && rptl(s, "** LEAVING SUBROUTINE DFBSCH")
    ec = s.econ
    ec !== nothing && ec.active && (ec.calc === nothing || ec.calc.econ_start_year == -9999) && op_new!(s, iy[1], 2609, (0f0, 0f0, 0f0))
    return
end

"""
    blk_stop!(s, kr, r)

STOP and the end of the file inside an extension's block. Every reader but ECIN answers any KODE of KEYRDR it cannot use alike
(fmin.f:109-115, rdin.f:266-269, esin.f:103-108, …): a STOP is FVS06 and the reader goes on (true); the end of the file is FVS02,
which ends the run.
"""
function blk_stop!(s, kr, r)
    r.status == KW_STOP && (errgro!(s, 6; irecnt = kr.record_count); return true)
    r.status == KW_EOF && errgro_fatal!(s, 2; irecnt = kr.record_count)
    return false
end

"A reader that takes any KODE but 0 of KEYRDR for an error (IF (KODE .NE. 0) …): a card with PARMS is FVS06 there."
blk_bad!(s, kr, r) = blk_stop!(s, kr, r) || (r.parms_field > 0 && (errgro!(s, 6; irecnt = kr.record_count); true))

# ── western spruce budworm (wsbwe/) ──────────────────────────────────────────

# WSLOOK(100,10) of bwebk<v>.f (the same in all): the weather stations by state number, and the fill of the
# places without one.
const _BWE_STATIONS = Dict(
    4 => "Aberdeen,American Falls,Anderson Dam,Arbon,Arco,Arrowrock Dam,Ashton,Bayview Model,Blackfoot 4NNE,Boise Air Term,Bonners F" *
    "erry,Brownlee Dam,Cabinet Gorge,Caldwell,Cambridge,Cascade,Challis,Chilly Barton,Cobalt,Coeur dAlene,Conda,Council,Craters" *
    " of Moon,Deadwood,Dixie,Driggs,Dubois Exp Stn,Dworshak Fish,Elk City RS,Elk River,Emmett 2E,Fairfield RS,Fenn RS,Fort Hall" *
    ",Garden Valley,Gibbonsville,Grace,Grangeville,Grouse,Hamer,Hazelton,Headquarters,Hill City,Howe,Idaho City,Idaho Falls16SE" *
    ",Idaho Falls 46W,Island Park,Jerome,Kellogg,Ketchum RS,Kooskia,Kuna,Lewiston NezP,Lifton Pumping,Lowman,Mackay RS,Malad,Ma" *
    "lad City AP,May,McCall,Minidoka Dam,Montpelier RS,Moscow UI,New Meadows RS,Nez Perce,Ola,Orofino,Palisade,Parma Exp Stn,Pa" *
    "ul,Payette,Picabo,Pierce RS,Pocatello,Porthill,Potlatch,Powell,Priest River ES,Richfield,Riggins,Ruppert,Saint Anthony,Sai" *
    "nt Maries,Salmon,Salmon KSRA,Sandpoint,Shoshone,Strevell,Sugar,Swan Valley,Tetonia Exp Stn,Three Creek,Twin Falls 2NNE,Twi" *
    "n Falls 3SE,Wallace,Wallace Woodl.,Warren,Weiser,Winchester",
    5 => "Alder,Augusta,Babb,Barber,Big Timber,Blackleaf,Boulder,Bozeman,Browning,Butte BM AP,Canyon Ferry D,Cascade,Cnoteau AP,Colu" *
    "mbus,Creston,Cut Bank AP,Deer Lodge,Del Bonita,Denton,Dillon,Divide,Drummond,Dunkirk,East Anaconda,Elliston,Eureka MS,Fair" *
    "field,Fortine,Geraldine,Gibson Dam,Glen,Great Falls,Hamilton,Harlowton,Haugen,Hebgen Dam,Helena AP,Heron,Holter Dam,Hungry" *
    " Horse D,Judith Gap,Lakeview,Lewiston AP,Libby,Lima,Lincoln RS,Lindberg Lake,Livingston,Loma,Lone Pine,Malta,Martindale,Me" *
    "lville,Missoula,Mystic,Neihart,Norris,Ovando,Philipsburg,Pleasant Valley,Plevna,Polebridge,Polson,Pony,Potomac,Rapelje,Red" *
    " Lodge,Ryegate,Saint Regis,Seeley Lake RS,Shonkin,Stanford,Stevensville,St. Ignatius,Sula,Summit,Superior,Swan Lake,Townse" *
    "nd,Trident,Trout Creek,Troy,Twin Bridges,Utica,Valier,Virginia City,West Glacier,West Yellowst.,White Sulphur S,Wilsall,Wi" *
    "sdom",
    7 => "Adel,Alkali Lake,Antelope 1 NW,Arlington,Austin 3S,Baker FCWOS,Barnes Station,Belknap Spr. 8N,Bend,Beulah,Brothers,Chemult" *
    ",Condon,Cove,Crater Lake,Detroit Dam,Dufur,Echo,Elgin,Enterprise RS,Fossil,Governmt Camp,Grizzly,Halfway,Heppner,Hermiston" *
    ",Hood River Exp,Huntington,Ironside 2W,John Day,Klamath Falls,LaGrande,Lakeview,Long Creek,McKenzie Br.,Milton Freew.,Mitc" *
    "hell,Monument,Moro,Ochoco RS,Owyhee Dam,Pauline,Pendleton AP,Pilot Rock,Prineville,Seneca,Sisters,Ukiah,Union,Unity,Wickiu" *
    "p Dam",
    9 => "Anatone,Appleton,Bickleton,Bounding Dam,Buckley,Bumping Lake,Chelan,Chesaw 4NNW,Chewelah,Cle Elum,Colville,Colville AP,Con" *
    "conully,Dayton,Ellensburg,Goldendale,Lake Cle Elum,Lake Kachess,Lake Keechelus,Laurier,Leavenworth,Methow,Mount Adams RS,M" *
    "oxee City,Newhalem,Northport,Omak 4N,Plain,Rimrock Tiet.,Stehekin,Sunnyside,Tieton Intake,Waterville,Wenatchee,Wen.Pangbor" *
    "n,Yakima AirT.",
)
const _BWE_STATES = (("Arizona", "ARIZONA.DAT"), ("California", "CALIFORN.DAT"), ("Colorado", "COLORADO.DAT"), ("Idaho", "IDAHO.DAT"),
                     ("Montana", "MONTANA.DAT"), ("New Mexico", "NEW MEXI.DAT"), ("Oregon", "OREGON.DAT"), ("Utah", "UTAH.DAT"),
                     ("Washington", "WASHINGT.DAT"), ("Wyoming", "WYOMING.DAT"))   # STATES(10,2)
function _bwe_station(i::Int, st::Int)
    l = split(get(_BWE_STATIONS, st, ""), ','; keepempty = false)
    1 <= i <= length(l) && return rpad(l[i], 16)
    k = st == 9 && i > 50 ? mod(i - 51, 10) + 41 : mod(i - 1, 50) + 1
    return rpad(string("station", st == 7 ? 6 : st % 10, k), 16)
end

const _BWEERR = Dict(1 => "(/,'********   ','BWM01 ERROR:  INVALID KEYWORD WAS SPECIFIED. ','DATA SET REFERENCE NUMBER = ',I3,' RECORDS READ=',I4)",
    2 => "(/,'********   ','BWM02 ERROR:  END-OF-FILE REACHED WHEN IT WAS NOT EXPECTED, ','DATA SET REFERENCE NUMBER = ',I3," *
         "' RECORDS READ =',I5)",
    4 => "(/,'********   ','BWM04 ERROR:  A REQUIRED PARAMETER IS MISSING OR INCORRECT; KEYWORD IGNORED. ',/T13," *
         "'DATA SET REFERENCE NUMBER = ',I3,' RECORDS READ=',I4)",
    6 => "(/,'********   ','BWM06 ERROR:  COLUMN 1 OF KEYWORD RECORD BLANK.  ','DATA SET REFERENCE NUMBER = ',I3,' RECORDS READ =',I5)")

"`CALL BWEERR` (bweerr.f): the budworm reader's own messages, which are not in FVS_Error. A last one (`stop`) ends the run, STOP 20."
function bweerr!(s, kr, n::Int; stop::Bool = false)
    _xon(s) && rpt(s, _BWEERR[n], kr.iread, kr.record_count)
    rcdset!(s, 2)
    stop && (s.control.fatal = true)
    return
end

"""
    bwe_read_keyword!(s, kr)

BWEKRD (wsbwe/bwekrd.f), the budworm block's own reader: `*` and every blank record are comments, STOP and COMMENT are ordinary names,
and a card whose PARMS starts before field 8 is BWM06. `nothing` at the end of the file (BWM02, the run ends).
"""
function bwe_read_keyword!(s, kr::KeywordReader)
    lcom = false
    while true
        eof(kr.io) && (bweerr!(s, kr, 2; stop = true); return nothing)
        rec = rpad(read_raw_line!(kr), 80)[1:80]
        rec[1] == '!' && continue
        if rec[1] == '*' || isempty(strip(rec))
            _xon(s) && (lcom || rpt(s, "(/)"); rpt(s, "(T13,A)", rstrip(rec)))
            lcom = true; continue
        end
        r = _decode_keyword(rec)
        _rpt_card!(s, kr, r)
        1 < r.parms_field < 8 && (bweerr!(s, kr, 6); lcom = false; continue)
        return r
    end
end
