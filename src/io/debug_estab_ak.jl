# The FORMATs and the longer blocks of the DEBUG trace of ak/estab.f. ak_estab! follows that routine plot by plot, so its trace stands in
# the engine code (southeastalaska/establishment.jl); every call here is behind `tr` = DBCHK of ESTAB. Line numbers are those of ak/estab.f.

const _AE_7000 = "(/'IN ESTAB; BEGIN DEBUG.  KDT=',I5,' IDSDAT=',I5,' NTALLY=',I2)"
const _AE_7011 = "('AFTER ESETPR: METH=',I2,' IDSDAT=',I5,' KDT=',I5,' ZMECH=',F7.1,' ZBURN=',F7.1,/,4X,'PNONE=',F7.4,' PMECH=',F7.4,' PBURN=',F7.4,3X,'IALN(I)=',3I5)"
const _AE_7014 = "(' RANDOM NUMBER SEED=',F9.2)"
const _AE_7051 = "(' PNONE=',F8.4,'  PMECH=',F8.4,'  PBURN=',F8.4)"
const _AE_6033 = "(/,72('='),/,'PLOT=',I4,'  NOFSPE=',I4,'  IPREP=',I3,'  NTALLY=',I3,'  ISER=',I3,/,'IFT=',I3,'  SLO=',F5.2,'  BAA=',F7.2,'  ELEV=',F6.1,'  ASPECT=',F7.3)"
const _AE_7010 = "('TIME=',F7.1,'; IEVTYR=',I5)"
const _AE_7002 = "('PADV=',23F6.3)"
const _AE_7003 = "('PSUB=',23F6.3)"
const _AE_7005 = "('PXCS=',23F6.3)"
const _AE_7015 = "('RANDOM NUMBER DRAW, EMSQR=',F10.3)"
const _AE_7009 = "(' NEW TREES/PLOT=',I5,' TOTAL TREES/PLOT=',I5,' PLOT LEVEL TPA (PLPROB(NNID))=',F8.3)"
const _AE_7004 = "(' ARRAY IBEST ',23I5)"
const _AE_7008 = "('TALLEST TREE',T15,23F5.2,/,'ARRAY HTADJ',T15,23F5.2,/,'ICHOI (ADV)',T15,23I5,/,'       (SUB)',T15,23I5,/,'ARRAY STOMLT',T15,23F5.2)"
const _AE_7048 = "(' PLOT PTREE=',F6.1,'  SHADE=',F4.1,'  FTEMP=',F6.1,'  BA=',F6.1,'  DELAY=',F4.1,'  TRAGE=',F4.1)"
const _AE_7050 = "(' IPNSPE=',I3,'  HHT=',F6.2,'  PTREE=',F7.2,'  ITODO=',I4,'  ITPP=',I4,'  IACTK=',I4,'  TRAGE=',F4.1)"
const _AE_6007 = "(T4,'PREDICTED NATURALS ABOVE; PLANT/NATURAL BELOW.')"
const _AE_6018 = replace(_ET_6018, "11(A2,2X)" => "23(A2,2X)")
const _AE_6020 = replace(_EB_6020, "25F4.0" => "11F4.0")
const _AK_MYHABG = (1, 1, 1, 1, 2, 2, 2, 2, 3, 4, 5, 5, 5, 5, 5, 5)             # :156
_ae_step(s, n, t) = rpt(s, "(/,'STEP " * string(n) * ": " * t * "')")
_ae_7020(s, time) = rpt(s, _EB_7020, 0f0, 0f0, time, sqrt(time), 0f0)          # ak/estime.f: no budworm in AK
_ae_isct(s) = (n = zeros(Int, 23, 2); k = 0; t = s.trees;                      # ISCT of the last SPESRT
    for j in 1:23, i in 1:t.n; t.species[i] == j || continue; k += 1; n[j, 1] == 0 && (n[j, 1] = k); n[j, 2] = k; end; n)

function akes_open!(s, kdt::Int, itrnin::Int, flokdt, zharv, time, flonpt, elevsq, icyc::Int)                                    # :196-269
    e = s.estab; ids = Int(e.idsdat); y1 = Int(s.control.cycle_year[1]); elev = s.plot.elevation
    rpt(s, _AE_7000, kdt, ids, e.ntally); _ae_step(s, 1, "INITIALIZE ARRAYS AND VARIABLES, AND REPLICATE PLOTS.")
    rptl(s, "ITRNIN:", itrnin, "ITRN:", s.trees.n)
    rptl(s, "INGRO:", 0)
    rptl(s, "ZHARV IS SET TO DATE OF DISTURBANCE", " ZHARV:", zharv, "IDSDAT:", ids)
    rptl(s, "FLOKDT IS YEAR OF TALLY. FLOKDT:", flokdt)
    rptl(s, "TIME IS YEARS SINCE DISTURBANCE AND ", "SET TO FLOKDT-ZHARV+1. ")
    rptl(s, " TIME:", time, "FLOKDT:", flokdt, "ZHARV:", zharv)
    rptl(s, "FLONPT IS # OF INV. POINTS IN BASE. ", "FLONPT:", flonpt)
    rptl(s, "ELEVATION SET TO STAND ELEVATION. ", "ELEV:", elev, "ELEVSQ:", elevsq)
    rptl(s, "ITMP IS SET TO CURRENT CYCLE*10000.", " ITMP:", icyc * 10000, "ICYC:", icyc)
    rptl(s, "IF MODE=0, TURN ON FULL ESTAB. IF ", "MODE=1, PLANT AND NATURAL ONLY. MODE:", 0)
    rptl(s, "IF (KDT+1-IY(1).GT.20) THEN INADV=1 ", "AND LOAD=0.")
    rptl(s, " KDT:", kdt, "IY(1):", y1, " INADV:", Int(e.inadv), "LOAD:", Int(e.load))
    rptl(s, "PASMAX SET TO # OF EXCESS TREES TO ", "PASS TO MAIN MODEL.")
    rptl(s, " PASMAX:", e.pasmax, "CONFID:", e.pasmax)
    rptl(s, "FIRST IS A 2x23 ARRAY. ALL VALUES SET", " TO 0.1.")
    return
end

function akes_plots!(s, iesft::Int, ifortp::Int, iifortp::Int, ift1::Int, ift0::Int, ift::Int, minrep::Int, dupnpt, flonpt, dup, expand)  # :304-405
    nt = Int(s.estab.ntally)
    rptl(s, "SET FOREST TYPE. IF CURRENTLY ", "UNDEFINED, SET TO INVENTORY FOREST TYPE.")
    rptl(s, " IESFT:", iesft, "CURRENT FT IFORTP:", ifortp, "INVENTORY FT IIFORTP:", iifortp)
    rptl(s, "IFT DETERMINED FROM FOREST TYPE: ", ift1)
    nt == 1 && rptl(s, "IF FIRST TALLY, STORE FOREST ", "TYPE. IFT0: ", ift0, "IFT", ift1)
    if nt < 99
        rptl(s, "IF IN TALLY SEQUENCE, SET FOREST ", " TYPE TO FIRST TALLY FOREST TYPE.")
        rptl(s, " IFT: ", ift, "IFT0:", ift0)
    end
    rptl(s, "CREATE REGENERATION PLOTS BY ", "DETERMINING NUMBER OF REPLICATES OF BASE MODEL PLOTS.")
    rptl(s, "TARGET NUMBER OF REPLICATES. MINREP:", minrep)
    rptl(s, "MAXPLT IS: ", AK_ES_MAXPLT)
    rptl(s, "TOTAL NUMBER OF REGENERATION PLOTS:", dupnpt, "FROM", flonpt, "BASE PLOTS AND", dup, "DUPLICATES.")
    rptl(s, "EXPAND IS USED TO DETERMINE TPA OF", " RECORDS BASED ON PLOT SIZE OF FITTING DATASET.")
    rptl(s, "COASTAL FOREST TYPES SET TO 300 AND ", "BOREAL SET TO 250. EXPAND:", expand)
    _ae_step(s, 2, "INITIALIZE REGENERATION VECTORS AND CALIBRATION TASKS.")
    rptl(s, "NTALLY=", nt)
    return
end

"The time since the site preparation or harvest: `w` = 1 at the inventory (:858-883), 2 in step 3 (:931-961), 3 ahead of the draws (:1063-1081)."
function akes_time!(s, w::Int, iprep::Int, time, ftemp, zharv, zmech, zburn)
    ids = Int(s.estab.idsdat); n, z, y = iprep == 2 ? ("MECH", zmech, unsafe_trunc(Int, zmech)) : iprep == 3 ? ("BURN", zburn, unsafe_trunc(Int, zburn)) : ("HARV", zharv, ids)
    zn = iprep == 2 ? "ZMECH" : iprep == 3 ? "ZBURN" : "ZHARV"
    if w == 2
        _ae_step(s, 3, "COMPUTE YEARS SINCE LAST DISTURBANCE BASED ON TIME SINCE LAST SITE PREP.")
        rptl(s, "DISTURBANCE TYPE, IPREP:", iprep)
        rptl(s, "TIME SET TO TALLY YEAR(+1) - ", iprep == 2 ? "MECHPREP YEAR." : iprep == 3 ? "BURNPREP YEAR." : "HARVEST YEAR.")
        rptl(s, "IPREP:", iprep, "TIME: ", time, "FLOKDT:", ftemp, zn * ":", z, "IEVTYR:", y)
        rptl(s, "SET REGT AND SQREGT TO BE ", "BASED ON TIME WITHOUT BUDWORM ADJUSTMENT.")
        rptl(s, " REGT:", time, "SQREGT:", sqrt(time))
        _ae_step(s, 4, "CALCULATE INCREMENT IN STOCKING AND SPECIES PROBABILITIES.")
        return
    end
    a = " IN TIME SET FOR " * n * " SITE PREP."
    w == 1 ? rptl(s, a, " TIME=", time, " FTEMP=", ftemp, " " * zn * "=", z, " IEVTYR=", y) : rptl(s, a, " TIME=", time, " " * zn * "=", z, " IEVTYR=", y)
    time = max(time, 0f0)
    rpt(s, _AE_7010, time, y); _ae_7020(s, time)
    return
end

function akes_records!(s, a::Int, b::Int, icode, height, note, iasep, esprob, htimlt)                                            # FORMAT 6006
    rpt(s, _EB_6006, ((i, icode[i], height[i], note[i], iasep[i], esprob[i], htimlt[i]) for i in a:b)...)
    return
end

"ESTAB's plot summary (:2456-2477), DEBUG name ESPSUM, on unit JOREGT."
function akes_espsum!(s, idup::Int, ipprep, prob1, baaa, over)
    x = s.estab.eshap; io = _rgt(s); ffmt(io, _AE_6018, (_nsp2(s, i) for i in 1:23)...)
    for (i, id) in enumerate(estab_iptids(s))
        ffmt(io, _AE_6020, id, x.pslo[id], unsafe_trunc(Int, x.pasp[id] * 57.2958f0 + 0.5f0), x.iphab[id], ("BOTM", "LOWR", " MID", "UPPR", "RIDG")[x.iphys[id]],
             ("NONE", "MECH", "BURN", "ROAD")[ipprep[i * idup]], prob1[i * idup], baaa[id], view(over, 1:23, id)...)
    end
    return
end
