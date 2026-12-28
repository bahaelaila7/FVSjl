# =============================================================================
# io/errgro.jl — ERRGRO error/warning messages (errgro.f) and the FVS_Error DBS table (dbserror.f)
#
# errgro.f builds CMSG (CHARACTER*256) for each error number and CALLs DBSERROR(NPLT,CMSG), which writes one
# FVS_Error row (CaseID, StandID, Message) — the message stored as the full 256-char blank-padded CMSG. DBSERROR
# forces the case (DBSCASE(1)), so the row is written whether or not any other output table was requested.
# The messages are collected per stand (`s.control.error_msgs`) and written with the stand's other DBS tables.
# =============================================================================

# keywds.f BLOCK DATA TABLE (identical in every variant build): the base keywords FNDKEY accepts. Anything else read
# by the base keyword reader (initre.f:140-170) is ERRGRO(.TRUE.,1) "FVS01 INVALID KEYWORD".
const FVS_BASE_KEYWORDS = Set([
    "ADDFILE", "AGPLABEL", "ALSOTRY", "ANIN", "ATRTLIST", "BAIMULT", "BAMAX", "BFDEFECT", "BFFDLN", "BFVOLEQU",
    "BFVOLUME", "BMIN", "BRUST", "CALBSTAT", "CCADJ", "CFVOLEQU", "CHEAPO", "CLIMATE", "CLOSE", "COMPRESS",
    "COMPUTE", "COVER", "CRNMULT", "CUTEFF", "CUTLIST", "CWEQN", "CYCLEAT", "DATABASE", "DATASCRN", "DEBUG",
    "DEFECT", "DELOTAB", "DESIGN", "DFB", "DFTM", "DGSTDEV", "ECHO", "ECHOSUM", "ECON", "ENDFILE", "ENDIF",
    "ESTAB", "FERTILIZ", "FIAVBC", "FIXCW", "FIXDG", "FIXHTG", "FIXMORT", "FMIN", "FVSSTAND", "GROWTH",
    "HTGMULT", "HTGSTOP", "IF", "INVYEAR", "LOCATE", "MANAGED", "MCDEFECT", "MCFDLN", "MGMTID", "MINHARV",
    "MISTOE", "MODTYPE", "MORTMSB", "MORTMULT", "MPB", "NOAUTOES", "NOCALIB", "NODEBUG", "NOECHO", "NOHTDREG",
    "NOSCREEN", "NOSUM", "NOTREES", "NOTRIPLE", "NUMCYCLE", "NUMTRIP", "OPEN", "ORGANON", "POINTREF", "PRMFROST",
    "PROCESS", "PRUNE", "PTGROUP", "RANNSEED", "RDIN", "READCORD", "READCORH", "READCORR", "REGDMULT", "REGHMULT",
    "RESETAGE", "REUSCORD", "REUSCORH", "REUSCORR", "REWIND", "RRIN", "SCREEN", "SDICALC", "SDIMAX", "SERLCORR",
    "SETPTHIN", "SETSITE", "SITECODE", "SPCODES", "SPECPREF", "SPGROUP", "SPLABEL", "SPLEAVE", "STANDCN", "STATS",
    "STDIDENT", "STDINFO", "STRCLASS", "SVS", "TCONDMLT", "TFIXAREA", "THEN", "THINABA", "THINATA", "THINAUTO",
    "THINBBA", "THINBTA", "THINCC", "THINDBH", "THINHT", "THINMIST", "THINPRSC", "THINPT", "THINQFA", "THINRDEN",
    "THINRDSL", "THINSDI", "TIMEINT", "TOPKILL", "TREEDATA", "TREEFMT", "TREELIST", "TREESZCP", "VOLEQNUM",
    "VOLUME", "WSBW", "YARDLOSS"])   # and 'xSALVAGE' (keywds.f:27), which no upper-cased card matches

# Extension IN keywords whose variant build links the ex*.f stub that raises ERRGRO(.TRUE.,11) (exclim.f CLIN,
# excov.f CVIN, exmist.f MISIN, exrd.f RDIN — per bin/FVS<v>_buildDir). The stub reads nothing, so the block's
# sub-keywords and its END reach the base reader (FVS01 each). (exbm/exbrus/exdfb/exdftm/exmpb are stubs in these
# builds too; see `disabled_insect_keywords`.)
ext_stub_keywords(::Union{Southern,CentralStates,LakeStates,Northeast}) = ("CLIMATE", "COVER", "MISTOE", "RDIN", "DFTM")
# ON additionally links the exfert.f / execon.f stubs (FFIN, ECIN; bin/FVSon_buildDir): FERTILIZ and ECON raise the same FVS11. (BGCIN, exbgc.f, is not
# in the keyword table here — FVS01 at the opener, like every build.) MEASURED FVSon_tiered kwcov_ext on_{fertiliz,econ_*,mpb_*,dftm_*,brust_*,dfb_*}.
ext_stub_keywords(::Ontario) = ("CLIMATE", "COVER", "MISTOE", "RDIN", "DFTM", "FERTILIZ", "ECON")
# exbudl.f BWEIN (WSBW budworm) is a SILENT stub in every build: `IF (.TRUE.) RETURN` — no FVS11, nothing read, so the block's sub-keywords and
# END reach the base reader (FVS01 each).
ext_stub_keywords(::SoutheastAlaska) = ("CLIMATE", "RDIN")
# BC links excov.f, execon.f and exfert.f (bin/FVSbc_sourceList.txt) — CVIN/ECIN/FFIN raise FVS11. MEASURED FVSbc_dbfix on
# the SkyRanch-Control stand + an ECON / FERTILIZ block: FVS11 (+ FVS01 per ECON sub-keyword), .sum unchanged.
ext_stub_keywords(::BritishColumbia) = ("COVER", "ECON", "FERTILIZ")
ext_stub_keywords(::Union{CentralCalifornia,OregonCoast,Olympic}) = ("RDIN",)
ext_stub_keywords(::AbstractVariant) = ()

# Every current FVS build links the ex*.f stubs for the insect and rust models. FVSjl runs the models in the variants FVS last linked them in
# (`linked_insects`), DFTM, POPDYN (MPB), GENDEFOL and SETPRBIO (WSBW) with the repairs of docs/patches/insects_*.patch, and follows live's rejection (FVS11,
# block unread) elsewhere and for BMIN (Westwide Pine Beetle), which needs the landscape module and whose stub (exbm.f) stops live.
# docs/FVS_SOURCE_BUGS.md "Insect models".
# In a landscape run BMIN is read in a variant that had a program with the beetle, and DFTM is rejected: every program of 2014 linked its stub.
disabled_insect_keywords(s) = s.control.insects_all ? () : s.control.ev_x.ppe === nothing ? ("BMIN",) :
    wwpb_ppe_linked(s.variant) ? ("DFTM",) : ("DFTM", "BMIN")

# The insect and rust models by variant, from the last programs that had them: the 2018 bin/FVS<v>x_sourceList.txt (bebb2771), and for BC
# the 2012 FVSbcc list. Two more have their data in the source but were never linked: DFB in CR (dfblkdcr.f), and in KT all but MPB, from the files
# without a variant in their name (dfblkd.f, tminit.f, bwebk.f, bwebms.f, brblkd.f). Those are written for NI, whose 11 species KT has, and FVSkt
# was linked with NI's mpblkd.f. The other variants have no host-species map in FVS.
linked_insects(::Union{BlueMountains,EastCascades,Teton}) = ("DFB", "MPB", "WSBW", "DFTM")
linked_insects(::CentralIdaho)       = ("DFB", "MPB", "WSBW")
linked_insects(::InlandEmpire)       = ("DFB", "MPB", "BRUST", "DFTM")
linked_insects(::Utah)               = ("DFB", "MPB", "DFTM")
linked_insects(::PacificNorthwest)   = ("DFB",)
linked_insects(::CentralRockies)     = ("DFB", "MPB", "BRUST")
linked_insects(::EasternMontana)     = ("MPB", "WSBW", "DFTM")
linked_insects(::Kootenai)           = ("DFB", "MPB", "WSBW", "BRUST", "DFTM")
linked_insects(::SouthCentralOregon) = ("MPB", "WSBW", "BRUST", "DFTM")
linked_insects(::BritishColumbia)    = ("DFB", "WSBW")
linked_insects(::AbstractVariant)    = ()
unlinked_insect(s, kw) = kw in ("DFB", "MPB", "BRUST", "WSBW", "DFTM") && !s.control.insects_all && !(kw in linked_insects(s.variant))

"""
    with_disabled_insects(f)

Run `f()` with BMIN and every insect model in every variant switched on, for the landscape module and tests of the ported code. Applies to every stand the current task reads inside `f`.
"""
with_disabled_insects(f) = task_local_storage(f, :fvsjl_disabled_insects, true)

# Fortran Iw edit descriptor (right-justified; w asterisks on overflow).
_fI(n::Integer, w::Int) = (t = string(n); length(t) > w ? "*"^w : lpad(t, w))

const _ERRGRO_TEXT = Dict{Int,String}(
    3 => "FVS03 WARNING:  FOREST CODE INDICATES THE GEOGRAPHIC LOCATION IS OUTSIDE THE RANGE OF THE MODEL.  " *
         "DEFAULT CODE IS USED.",
    11 => "FVS11 ERROR:  REQUESTED EXTENSION IS NOT PART OF THIS PROGRAM.",
    10 => "FVS10 ERROR:  OPTION/ACTIVITY STORAGE AREA IS FULL;  REQUEST(S) IGNORED.",                 # errgro.f:2011
    38 => "FVS38 ERROR:  MORE PLOTS FOUND IN TREE DATA THAN SPECIFIED IN STAND DATA; PROJECTION TERMINATED.",   # :4811
    39 => "FVS39 ERROR:  USER DEFINED COMPUTE VARIABLE NAME CONTAINS INVALID SPECIAL CHARACTERS. PROJECTION " *
          "TERMINATED.",                                                                             # errgro.f:4911
    12 => "FVS12 ERROR:  ERROR COMPILING EXPRESSION RENDERS IT USELESS.  IT WILL BE IGNORED.",   # errgro.f:2211
    27 => "FVS27 WARNING:  CALCULATED CALIBRATION VALUE OUTSIDE REASONABLE RANGE. CALIBRATION OF THIS SPECIES " *
          "BEING TURNED OFF.",                                                                 # errgro.f:3711
    14 => "FVS14 WARNING: HABITAT/PLANT ASSOCIATION/ECOREGION CODE WAS NOT RECOGNIZED; HABITAT/PLANT " *
          "ASSOCIATION/ECOREGION SET TO DEFAULT CODE.",
    32 => "FVS32 WARNING:  PV REFERENCE CODE WAS NOT RECOGNIZED; HABITAT/PLANT ASSOCIATION/ECOREGION SET TO " *
          "DEFAULT CODE.",
    33 => "FVS33 WARNING:  PV CODE WAS NOT RECOGNIZED; HABITAT/PLANT ASSOCIATION/ECOREGION SET TO DEFAULT CODE.",
    34 => "FVS34 WARNING:  PV CODE/PV REFERENCE CODE COMBINATION WAS NOT RECOGNIZED; HABITAT/PLANT " *
          "ASSOCIATION/ECOREGION SET TO DEFAULT CODE.",
    5 => "FVS05 ERROR: EXPRESSION IS TOO LONG.",
    17 => "FVS17 ERROR:  EVENT MONITOR STORAGE AREA IS FULL.",
    18 => "FVS18 ERROR:  ATTEMPT TO SCHEDULE A GROUP OF ACTIVITIES FAILED.",
    19 => "FVS19 ERROR:  INCORRECT RECORD TYPE OR END OF DATA FOUND WHILE READING SAMPLE TREE SCRATCH FILE.",
    20 => "FVS20 WARNING:  SAMPLE TREE AND STAND ATTRIBUTE TABLE SCRATCH FILE IS EMPTY; TABLE NOT PRINTED.",
    23 => "FVS23 WARNING:  PLANT ASSOCIATION (FIELD 2) NOT RECOGNIZED.",
    24 => "FVS24 WARNING:  MODEL TYPE (FIELD 2) NOT RECOGNIZED.",
    26 => "FVS26 ERROR:  GENERAL REPORTS SCRATCH FILE CAN NOT BE OPENED.",
    28 => "FVS28 ERROR:  MAXIMUM NUMBER OF 30 SPECIES GROUPS HAS ALREADY BEEN DEFINED; KEYWORD IGNORED.",
    30 => "FVS30 ERROR:  KEYWORD WAS USED OUT OF REQUIRED SEQUENCE AND IS IGNORED.",
    36 => "FVS36 WARNING:  EXCESSIVE TREE HEIGHT: UNABLE TO CALCULATE VOLUME FOR TREE RECORD, VOLUME SET TO ZERO",
    53 => "FVS53 WARNING: INVALID ATTEMPT TO SET SCUFT IN MINHARV KEYWORD.  VALUE WILL BE IGNORED.",
    29 => "FVS29 ERROR:  A SPECIES CODE WAS NOT RECOGNIZED. THIS SPECIES WILL BE IGNORED.",   # errgro.f:3911
    30 => "FVS30 ERROR:  KEYWORD WAS USED OUT OF REQUIRED SEQUENCE AND IS IGNORED.",                # errgro.f:4011
    31 => "FVS31 ERROR:  .KCP OR .ADD FILE CAN NOT BE OPENED.",                                  # errgro.f:4111
    40 => "FVS40 WARNING:  TREE RECORD REPRESENTING GREATER THAN 1000 TPA ENCOUNTERED. MAY CAUSE MATHEMATICAL ERRORS.",
    41 => "FVS41 WARNING:  INITIAL STAND STOCKING IS MORE THAN 5% ABOVE LIMIT, SDI MAXIMUM RESET.",
    54 => "FVS54 WARNING: INVALID SITE INDEX / SITE SPECIES CODE USED.  DEFAULT VALUE HAS BEEN USED",   # errgro.f:6411
    # FVS 5d725206 errgro.f:6511 (new ERRGRO 55, raised by initre.f VOLUME/BFVOLUME/VOLEQNUM)
    55 => "FVS55 WARNING: VOLUME, BFVOLUME AND VOLEQNUM APPLY FROM THE START OF THE RUN. THE DATE/CYCLE " *
          "AND ANY IF CONDITIONS ARE IGNORED.",
    21 => "FVS21 ERROR:  AN EXPRESSION WAS INCORRECTLY COMPUTED; ANSWER IS IGNORED.",
    15 => "FVS15 ERROR:  ATTEMPT TO REDEFINE A RESERVED VARIABLE.  EXPRESSION IGNORED.",   # evusrv.f:75
    # errgro.f FORMATs 1411/1711/3211/3511/4711/5511/5611/6011 (the CMSG forms) — raised by the base keyword reader
    # (SPCODES/DEFECT/PTGROUP/ALSOTRY/BFVOLEQU/CFVOLEQU/ADDFILE; initre.f, evmon.f EVALSO).
    4 => "FVS04 ERROR:  A REQUIRED PARAMETER IS MISSING OR A PARAMETER IS INCORRECT; KEYWORD IGNORED.",
    7 => "FVS07 WARNING:  A TREEFMT OR SPCODES RECORD FOLLOWS A TREEDATA RECORD.",
    22 => "FVS22 ERROR:  OVER 9 ALTERNATIVE ACTIVITY GROUPS SPECIFIED, CURRENT GROUP MAY NOT BE SCHEDULED.",
    25 => "FVS25 ERROR:  INCORRECT USE/PLACEMENT OF PARMS; KEYWORD IGNORED.",
    37 => "FVS37 ERROR:  MAXIMUM NUMBER OF 30 POINT GROUPS HAS ALREADY BEEN DEFINED; KEYWORD IGNORED.",
    45 => "FVS45 WARNING: BFVOLEQU KEYWORD NO LONGER ACTIVE",
    47 => "FVS47 WARNING: A DEPRECATED BOARD-FOOT VOLUME COMPUTATION METHOD HAS BEEN REQUESTED.  METHOD CODE 6 " *
          "(NATIONAL VOLUME ESTIMATOR LIBRARY) WILL BE USED BY DEFAULT.",     # errgro.f FORMAT 5711 (BFVOLUME METHB)
    48 => "FVS48 WARNING: A DEPRECATED CUBIC FOOT VOLUME COMPUTATION METHOD HAS BEEN REQUESTED.  METHOD CODE 6 " *
          "(NATIONAL VOLUME ESTIMATOR LIBRARY) WILL BE USED BY DEFAULT.",     # errgro.f FORMAT 5811 (VOLUME METHC)
    46 => "FVS46 WARNING: CFVOLEQU KEYWORD NO LONGER ACTIVE",
    50 => "FVS50 WARNING: DEFECT / MCDEFECT / MCFDLN KEYWORD HAS BEEN RECOGNIZED BUT HAS BEEN DEACTIVATED BY A " *
          "PREVIOUS CALL TO USE FIAVBC FOR COMPUTATION OF CUBIC FOOT VOLUMES. SETTING BOARD FOOT VALUES WITH " *
          "DEFECT KEYWORD IS PERMITTED.",   # errgro.f ALGEVL/EVMON
    35 => "FVS35 WARNING:  THE NUMBER OF NONSTOCKABLE PLOTS EQUALS THE TOTAL NUMBER OF PLOTS. " *   # errgro.f:403
          "NUMBER OF NONSTOCKABLE PLOTS SET TO ZERO.",
    43 => "FVS43 WARNING: FIAVBC REQUESTED BUT ECODIVISION CODE NOT RECOGNIZED OR MISSING. USING \"0000\" BY DEFAULT",
    # errgro.f FORMATs 5211/5411/5911/6111/6211 — the FIAVBC (LFIANVB) family (initre.f FIAVBC/STDINFO/VOLUME/BFFDLN,
    # fiavbc/nvbeqdef.f, the dbs_fiavbc_* / dbscarbbiosumry.f writers)
    42 => "FVS42 WARNING: IMPROPER FIELD INPUT IDENTIFIED. DEFAULT VALUE FOR FIELD WILL BE USED",
    44 => "FVS44 WARNING: STATE CODE MISSING FROM INPUT.  DEFAULT WOODLAND VOLUME EQUATIONS WILL BE USED  FOR FIAVBC.",
    49 => "FVS49 WARNING: VOLUME KEYWORD HAS BEEN RECOGNIZED BUT HAS BEEN DEACTIVATED BY A PREVIOUS CALL TO USE " *
          "FIAVBC FOR COMPUTATION OF CUBIC FOOT VOLUMES",
    51 => "FVS51 WARNING: BFFDLN KEYWORD HAS BEEN RECOGNIZED. DUE A PREVIOUS CALL TO USE FIAVBC, BFFDLN WILL ONLY " *
          "APPLY TO COMPUTATION OF BOARD FOOT VOLUMES BUT WILL NOT AFFECT CUBIC SAWLOG VOLUMES",
    52 => "FVS52 WARNING: USE OF DATABASE KEYWORDS VBCSUMDB, VBCTRLDB, VBCCUTDB, VBCATRDBMUST INCLUDE USE OF BASE " *
          "KEYWORD FIAVBC.")

"""
    errgro!(s, ierrn; irecnt, irec1, irecrd)

ERRGRO(.TRUE.,IERRN): record the CMSG text (errgro.f FORMAT 1111/1811/2111/…) for the stand's FVS_Error table.
FVS01 carries the keyword record count IRECNT (I4); FVS08 the projectable/total tree-record counts (I2/I4) and the
stand id (A26); FVS09 the counted plots IPTKNT and nonstockable plots NSTKNT (both I4, passed as irec1/irecrd).
"""
# errgro.f: each error number's `IF (ICCODE .LT. k) ICCODE=k` (labels 1100-6500, FVS01..FVS55) — the severity the run's
# return code (main.f90:39-53 STOP 10·ICCODE) takes from it.
const ERRGRO_SEVERITY = Int32[2, 2, 1, 2, 2, 2, 1, 1, 1, 2, 3, 2, 2, 1, 2, 2, 2, 3, 4, 1,
                              2, 2, 1, 1, 2, 3, 2, 2, 2, 2, 2, 1, 1, 1, 1, 1, 2, 3, 3, 1,
                              1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]

"""
    rcdset!(s, ic)

base/rcdset.f `CALL RCDSET(IC,.TRUE.)`: `IF (IC.GT.ICCODE) ICCODE=IC` — raises the run's return code and nothing else
(the warning text is the caller's). ICCODE is never reset (blkdat DATA 0), so it carries across stands (run_keyfile).
"""
@inline rcdset!(s::StandState, ic::Integer) = (ic > s.control.error_code && (s.control.error_code = Int32(ic)); s)

"""
    fvs_exit_status(iccode) -> Int

main.f90:39-53: `CALL fvsGetICCode(I)`; I = 0 ⇒ STOP (status 0); `GO TO (11,12,13,14,15), I` ⇒ STOP 10/20/30/40/50; an
I outside 1..5 (RCDSET 10) falls through the computed GO TO to label 11 ⇒ STOP 10.
"""
fvs_exit_status(iccode::Integer) = iccode == 0 ? 0 : (1 <= iccode <= 5 ? 10 * Int(iccode) : 10)

# base/errgro.f FORMATs 1110, 1210, … (main report); the first item is PREF.
const _ERRGRO_FMT = String[
    "( /A11,'FVS01 ERROR:  INVALID KEYWORD WAS SPECIFIED.  RECORDS READ=',I4)",
    "( /A11,'FVS02 ERROR:  NO \"STOP\" RECORD IN KEYWORD FILE;  RECORDS READ=',I4,'; END-OF-FILE.')",
    "( /A11,'FVS03 WARNING:  FOREST CODE INDICATES THE GEOGRAPHIC LOCATION IS OUTSIDE THE RANGE OF THE MODEL.  DEFAULT CODE IS USED.')",
    "( /A11,'FVS04 ERROR:  A REQUIRED PARAMETER IS MISSING OR A PARAMETER IS INCORRECT; KEYWORD IGNORED.')",
    "( /A11,'FVS05 ERROR: EXPRESSION IS TOO LONG.')",
    "( /A11,'FVS06 ERROR:  KEYWORD RECORD WAS INCORRECTLY READ. RECORDS READ=',I4)",
    "( /A11,'FVS07 WARNING:  A TREEFMT OR SPCODES RECORD FOLLOWS A TREEDATA RECORD.')",
    "( /A11,'FVS08 WARNING:  TOO FEW PROJECTABLE TREE RECORDS.  PROJECTABLE RECORDS:',I2,';',/,28X,'TREE RECORDS:',I4,        ';  STAND ID: ',A26)",
    "( /A11,'FVS09 WARNING:  PLOT COUNTS DO NOT MATCH DATA ON THE DESIGN RECORD; DESIGN RECORD DATA USED.',/        T29,'PLOT COUNT=',I4,'; NONSTOCKABLE COUNT=',I4)",
    "( /A11,'FVS10 ERROR:  OPTION/ACTIVITY STORAGE AREA IS FULL;  REQUEST(S) IGNORED.')",
    "( /A11,'FVS11 ERROR:  REQUESTED EXTENSION IS NOT PART OF THIS PROGRAM.')",
    "( /A11,'FVS12 ERROR:  ERROR COMPILING EXPRESSION RENDERS IT USELESS.  IT WILL BE IGNORED.')",
    "( /A11,'FVS13 ERROR:  THE MAXIMUM NUMBER OF USEABLE TREE RECORDS HAVE BEEN PROCESSED.  NUMBER READ =',I6,        '; PLOT COUNT =',I3)",
    "( /A11,'FVS14 WARNING: HABITAT/PLANT ASSOCIATION/ECOREGION CODE WAS NOT RECOGNIZED; HABITAT/PLANT ASSOCIATION/ECOREGION SET TO DEFAULT CODE.')",
    "( /A11,'FVS15 ERROR:  ATTEMPT TO REDEFINE A RESERVED VARIABLE.  EXPRESSION IGNORED.')",
    "( /A11,'FVS16 ERROR:  KEYWORD ENTERED IS USED IN WRONG CONTEXT AND WAS IGNORED.  RECORDS READ=',I4)",
    "( /A11,'FVS17 ERROR:  EVENT MONITOR STORAGE AREA IS FULL.')",
    "( /A11,'FVS18 ERROR:  ATTEMPT TO SCHEDULE A GROUP OF ACTIVITIES FAILED.')",
    "( /A11,'FVS19 ERROR:  INCORRECT RECORD TYPE OR END OF DATA FOUND WHILE READING SAMPLE TREE SCRATCH FILE.')",
    "( /A11,'FVS20 WARNING:  SAMPLE TREE AND STAND ATTRIBUTE TABLE SCRATCH FILE IS EMPTY; TABLE NOT PRINTED.')",
    "( /A11,'FVS21 ERROR:  AN EXPRESSION WAS INCORRECTLY COMPUTED; ANSWER IS IGNORED.')",
    "( /A11,'FVS22 ERROR:  OVER 9 ALTERNATIVE ACTIVITY GROUPS SPECIFIED, CURRENT GROUP MAY NOT BE SCHEDULED.')",
    "( /A11,'FVS23 WARNING:  PLANT ASSOCIATION (FIELD 2) NOT RECOGNIZED.')",
    "( /A11,'FVS24 WARNING:  MODEL TYPE (FIELD 2) NOT RECOGNIZED.')",
    "( /A11,'FVS25 ERROR:  INCORRECT USE/PLACEMENT OF PARMS; KEYWORD IGNORED.')",
    "( /A11,'FVS26 ERROR:  GENERAL REPORTS SCRATCH FILE CAN NOT BE OPENED.')",
    "( /A11,'FVS27 WARNING:  CALCULATED CALIBRATION VALUE OUTSIDE REASONABLE RANGE. CALIBRATION OF THIS SPECIES BEING TURNED OFF.')",
    "( /A11,'FVS28 ERROR:  MAXIMUM NUMBER OF 30 SPECIES GROUPS HAS ALREADY BEEN DEFINED; KEYWORD IGNORED.')",
    "( /A11,'FVS29 ERROR:  A SPECIES CODE WAS NOT RECOGNIZED. THIS SPECIES WILL BE IGNORED.')",
    "( /A11,'FVS30 ERROR:  KEYWORD WAS USED OUT OF REQUIRED SEQUENCE AND IS IGNORED.')",
    "( /A11,'FVS31 ERROR:  .KCP OR .ADD FILE CAN NOT BE OPENED.')",
    "( /A11,'FVS32 WARNING:  PV REFERENCE CODE WAS NOT RECOGNIZED; HABITAT/PLANT ASSOCIATION/ECOREGION SET TO DEFAULT CODE.')",
    "( /A11,'FVS33 WARNING:  PV CODE WAS NOT RECOGNIZED; HABITAT/PLANT ASSOCIATION/ECOREGION SET TO DEFAULT CODE.')",
    "( /A11,'FVS34 WARNING:  PV CODE/PV REFERENCE CODE COMBINATION WAS NOT RECOGNIZED; HABITAT/PLANT ASSOCIATION/ECOREGION SET TO DEFAULT CODE.')",
    "( /A11,'FVS35 WARNING:  THE NUMBER OF NONSTOCKABLE PLOTS EQUALS THE TOTAL NUMBER OF PLOTS. ',            /T29,'NUMBER OF NONSTOCKABLE PLOTS SET TO ZERO.')",
    "( /A11,'FVS36 WARNING:  EXCESSIVE TREE HEIGHT: UNABLE TO CALCULATE VOLUME FOR TREE RECORD, VOLUME SET TO ZERO')",
    "( /A11,'FVS37 ERROR:  MAXIMUM NUMBER OF 30 POINT GROUPS HAS ALREADY BEEN DEFINED; KEYWORD IGNORED.')",
    "( /A11,'FVS38 ERROR:  MORE PLOTS FOUND IN TREE DATA THAN SPECIFIED IN STAND DATA; PROJECTION TERMINATED.')",
    "( /A11,'FVS39 ERROR:  USER DEFINED COMPUTE VARIABLE NAME CONTAINS INVALID SPECIAL CHARACTERS. PROJECTION TERMINATED.')",
    "( /A11,'FVS40 WARNING:  TREE RECORD REPRESENTING GREATER THAN 1000 TPA ENCOUNTERED. MAY CAUSE MATHEMATICAL ERRORS.')",
    "( /A11,'FVS41 WARNING:  INITIAL STAND STOCKING IS MORE THAN 5% ABOVE LIMIT, SDI MAXIMUM RESET.')",
    "( /A11,'FVS42 WARNING: IMPROPER FIELD INPUT IDENTIFIED. DEFAULT VALUE FOR FIELD WILL BE USED')",
    "( /A11,'FVS43 WARNING: FIAVBC REQUESTED BUT ECODIVISION CODE NOT RECOGNIZED OR MISSING. USING \"0000\" BY DEFAULT')",
    "( /A11,'FVS44 WARNING: STATE CODE MISSING FROM INPUT.  DEFAULT WOODLAND VOLUME EQUATIONS WILL BE USED FOR FIAVBC.')",
    "( /A11,'FVS45 WARNING: BFVOLEQU KEYWORD NO LONGER ACTIVE')",
    "( /A11,'FVS46 WARNING: CFVOLEQU KEYWORD NO LONGER ACTIVE')",
    "( /A11,'FVS47 WARNING: A DEPRECATED BOARD-FOOT VOLUME COMPUTATION METHOD HAS BEEN REQUESTED.  ',/T12, 'METHOD CODE 6 (NATIONAL VOLUME ESTIMATOR LIBRARY) WILL BE USED BY DEFAULT.' )",
    "( /A11,'FVS48 WARNING: A DEPRECATED CUBIC FOOT VOLUME COMPUTATION METHOD HAS BEEN REQUESTED.  ',/T12, 'METHOD CODE 6 (NATIONAL VOLUME ESTIMATOR LIBRARY) WILL BE USED BY DEFAULT.' )",
    "(/A11,'FVS49 WARNING: VOLUME KEYWORD HAS BEEN RECOGNIZED '/, T12,'BUT HAS BEEN DEACTIVATED BY A PREVIOUS CALL TO USE FIAVBC ', /T12,'FOR COMPUTATION OF CUBIC FOOT VOLUMES')",
    "( /A11,'FVS50 WARNING: DEFECT / MCDEFECT / MCFDLN KEYWORD HAS BEEN RECOGNIZED ',/T12, 'BUT HAS BEEN DEACTIVATED BY A PREVIOUS CALL TO USE FIAVBC FOR COMPUTATION OF CUBIC FOOT VOLUMES.',/T12, 'SETTING BOARD FOOT VALUES WITH DEFECT KEYWORD IS PERMITTED.')",
    "(/A11,'FVS51 WARNING: BFFDLN KEYWORD HAS BEEN RECOGNIZED.', /T12,'DUE A PREVIOUS CALL TO USE FIAVBC, BFFDLN WILL ONLY APPLY TO COMPUTATION OF BOARD FOOT VOLUMES', /T12,'BUT WILL NOT AFFECT CUBIC SAWLOG VOLUMES')",
    "(/A11,'FVS52 WARNING: USE OF DATABASE KEYWORDS VBCSUMDB, VBCTRLDB, VBCCUTDB, VBCATRDB',       /T12,'MUST INCLUDE USE OF BASE KEYWORD FIAVBC.')",
    "(/A11,'FVS53 WARNING: INVALID ATTEMPT TO SET SCUFT IN MINHARV KEYWORD.  VALUE WILL BE IGNORED.')",
    "( /A11,'FVS54 WARNING: INVALID SITE INDEX / SITE SPECIES CODE USED.  DEFAULT VALUE HAS BEEN USED')",
    "( /A11,'FVS55 WARNING: VOLUME, BFVOLUME AND VOLEQNUM APPLY FROM THE START OF THE RUN.'/T13,'THE DATE/CYCLE AND ANY IF CONDITIONS ARE IGNORED.')",
]

# The message on the main report (errgro.f WRITE (JOSTND,nn10) PREF, …).
function _errgro_report(s::StandState, n::Int, irecnt::Integer, irec1::Integer, irecrd::Integer)
    (rpt_on(s) && !s.control.fatal && 1 <= n <= length(_ERRGRO_FMT)) || return
    p = "********   "
    if n in (1, 2, 6, 16); rpt(s, _ERRGRO_FMT[n], p, irecnt)
    elseif n == 9; rpt(s, _ERRGRO_FMT[n], p, irec1, irecrd)
    elseif n == 13; rpt(s, _ERRGRO_FMT[n], p, irecrd, irec1)
    elseif n == 8; rpt(s, _ERRGRO_FMT[n], p, irec1, irecrd, rpad(first(s.plot.stand_id, 26), 26))
    else; rpt(s, _ERRGRO_FMT[n], p)
    end
    return
end

"`f()` without its lines in the main report (they are written elsewhere, where FVS has them)."
function rpt_quiet(f, s::StandState)
    x = s.control.ev_x; m = x.mrep; x.mrep = nothing
    try; f(); finally; x.mrep = m; end
    return
end

function errgro!(s::StandState, ierrn::Integer; irecnt::Integer = 0, irec1::Integer = 0, irecrd::Integer = 0)
    # the ICCODE update precedes errgro.f:9000 (DBSERROR / fvsSetRtnCode), so it happens even after a fatal
    1 <= ierrn <= length(ERRGRO_SEVERITY) && !(ierrn == 21 && s.control.error_code == 1) &&
        rcdset!(s, ERRGRO_SEVERITY[ierrn])                                  # (FVS21: errgro.f:258 `IF (ICCODE .LT. 1) ICCODE=2`)
    _errgro_report(s, Int(ierrn), irecnt, irec1, irecrd)
    # After a fatal ERRGRO, FILClose has closed the output database (filopn.f:253 DBSCLOSE): DBSERROR finds no connection
    # and the row is lost (MEASURED FVSsn_up: the FVS09 initre.f:333 raises right after FVS38 is absent from FVS_Error).
    s.control.fatal && return s
    s.control.dbs_inited || return s          # before the run's first DBSINIT: no FVS_Error row, no case (dbs_inited)
    msg = if ierrn == 1
        "FVS01 ERROR:  INVALID KEYWORD WAS SPECIFIED.  RECORDS READ=" * _fI(irecnt, 4)            # errgro.f:1111
    elseif ierrn == 2
        "FVS02 ERROR:  NO \"STOP\" RECORD IN KEYWORD FILE;  RECORDS READ=" * _fI(irecnt, 4) * "; END-OF-FILE."   # errgro.f:1211
    elseif ierrn == 6
        "FVS06 ERROR:  KEYWORD RECORD WAS INCORRECTLY READ. RECORDS READ=" * _fI(irecnt, 4)       # errgro.f:1611
    elseif ierrn == 16
        "FVS16 ERROR:  KEYWORD ENTERED IS USED IN WRONG CONTEXT AND WAS IGNORED.  RECORDS READ=" * _fI(irecnt, 4)   # errgro.f:2611
    elseif ierrn == 9
        "FVS09 WARNING:  PLOT COUNTS DO NOT MATCH DATA ON THE DESIGN RECORD; DESIGN RECORD DATA USED." *   # errgro.f:1911
            "PLOT COUNT=" * _fI(irec1, 4) * "; NONSTOCKABLE COUNT=" * _fI(irecrd, 4)
    elseif ierrn == 13
        "FVS13 ERROR:  THE MAXIMUM NUMBER OF USEABLE TREE RECORDS HAVE BEEN PROCESSED.  NUMBER READ =" *   # errgro.f:2311
            _fI(irecrd, 6) * "; PLOT COUNT =" * _fI(irec1, 3)
    elseif ierrn == 8
        "FVS08 WARNING:  TOO FEW PROJECTABLE TREE RECORDS.  PROJECTABLE RECORDS:" * _fI(irec1, 2) *   # errgro.f:1811
            "; TREE RECORDS:" * _fI(irecrd, 4) * "; STAND ID: " * rpad(first(s.plot.stand_id, 26), 26)
    else
        _ERRGRO_TEXT[Int(ierrn)]
    end
    push!(s.control.error_msgs, msg)
    push!(s.control.error_sids, String(strip(s.plot.stand_id)))   # dbserror.f:31 TRIM(NPLT), as it is now
    # errgro.f:9000 CALL DBSERROR → dbserror.f:13 DBSCASE(1): IFORSURE=1 forces the case (dbscase.f:135), opening the
    # current DSNOUT (the DBSINIT default 'FVSOut.db' if none was given yet) and assigning CASEID ⇒ a DSNOUT later in this
    # stand's keywords is refused (dbsin.f:116-122). MEASURED FVSop_up: an FVS03/FVS14 warning before DATABASE ⇒
    # "DSNOUT DATA BASE CAN NOT BE REDEFINED", every table in FVSOut.db. BC/ON link the same dbserror.f/dbscase.f, and the
    # metric dbsin.f DSNOUT tests CASEID too (metric/dbsqlite/dbsin.f:155-162); it only blanks CASEID after its own open,
    # so a second DSNOUT is accepted but one after an ERRGRO is not (MEASURED FVSon_up: ECON's FVS11/FVS01 before
    # DATABASE ⇒ FVS16 at DSNOUT, tables in FVSOut.db).
    dbs_force_case!(s)
    return s
end

"""
    errgro_fatal!(s, ierrn; irecnt, irec1, irecrd)

ERRGRO(.FALSE.,IERRN): the message and its FVS_Error row exactly as `errgro!`, then errgro.f:9000
`CALL fvsSetRtnCode(ICCODE)` — cmdline.f:369-382 stores the return code and, being non-zero, FILClose (filopn.f:253)
closes the output database, the .out/.sum and the keyword file. Every caller then tests fvsGetRtnCode and RETURNs
(INITRE / EVIF / ALGEXP / INTREE / FMMAIN → GRADD → TREGRO → FVS), main.f90 EXITs its stand loop and STOPs with the
ICCODE: the current stand ends where it is, nothing more is written for it, and no later stand runs. `s.control.fatal`
is that return code; the jl unwinding points test it where FVS's callers test fvsGetRtnCode.
"""
function errgro_fatal!(s::StandState, ierrn::Integer; irecnt::Integer = 0, irec1::Integer = 0, irecrd::Integer = 0)
    s.control.fatal && return s
    errgro!(s, ierrn; irecnt = irecnt, irec1 = irec1, irecrd = irecrd)
    s.control.fatal = true
    return s
end

# --- HABTYP error branches (ERRGRO 14/32/33/34) ---------------------------------------------------------------
# The (PVCODE, PVREF) crosswalk tables as the full row lists (PVREF1/PVREF6 set LPVCOD/LPVREF from ANY row, including
# rows whose HABPVR is blank — so BM reads data/bluemountains/pvref6_all.csv, all 3144 bm/pvref6.f DATA rows).
_pvtable_rows(raw::AbstractString) = [(String(f[1]), String(f[2])) for f in (split(l) for l in eachline(IOBuffer(raw)))
                                      if length(f) >= 2]
const _PVSETS = Dict{Symbol,Any}()
function _pv_sets(key::Symbol)
    get!(_PVSETS, key) do
        rows = key === :ie ? _pvtable_rows(_IE_PVREF1_RAW) :
               key === :em ? _pvtable_rows(_EM_PVREF1_RAW) :
               [(String(strip(f[1])), String(strip(f[2]))) for f in
                (split(l, ',') for l in readlines(joinpath(BM_DATADIR, "pvref6_all.csv"))[2:end]) if length(f) >= 2]
        (Set(first.(rows)), Set(last.(rows)))
    end
end

# PVREF1/PVREF6 flag scan for a NON-full-match (a full match returns LPVCOD=LPVREF=.TRUE. with a resolved code).
function _pvref_flags(key::Symbol, code::AbstractString, cpvref::AbstractString)
    codes, refs = _pv_sets(key)
    return (code in codes, cpvref in refs)
end

# habtyp.f KARD2 preprocessing (IE/EM): ADJUSTL; a ≤2-char all-digit code gets a leading '0' (habtyp.f:84-94).
function _habtyp_kard2(pv::AbstractString)
    k = String(strip(pv))
    (length(k) == 2 && all(isdigit, k)) && (k = "0" * k)
    return k
end
# PVREF1 drops everything from the last '.' (ie/em pvref1.f DO I=10,1,-1).
_pvref1_key(k::AbstractString) = (i = findlast('.', k); i === nothing ? k : k[1:i-1])

"""
    habtyp_errors!(s, kard2, cpvref, kodtyp)

The ERRGRO calls HABTYP makes for this habitat input (KARD2 = `kard2`, CPVREF = `cpvref` (blank = ""), and the
caller's KODTYP = IFIX(ARRAY2) — the numeric value of the code, 0 when it is not an integer), for the
variants whose habtyp.f branches are ported here (IE ie/habtyp.f:84-135, EM em/habtyp.f:84-121, BM bm/habtyp.f:
90-163). The habitat RESOLUTION itself is done by the FIA reader / site setup; this only mirrors the error branches.
"""
habtyp_errors!(::StandState, ::AbstractString, ::AbstractString, ::Integer) = nothing
# sn/habtyp.f + base/hbdecd.f: IFIX(ARRAY2) in 1..NPA indexes SNECU; with 0 the alpha code (from its first non-blank
# character, ≤8 characters, upcased) must match an SNECU entry — blank or a leading '0' is 'DEFAULT', no match. Anything
# else falls to label 30: ERRGRO(.TRUE.,14) and the default unit 122 (MEASURED FVSsn_up: every blank-habitat NOTREES stand
# carries FVS14; jl had no SN branch).
function habtyp_errors!(s::StandState{Southern}, kard2::AbstractString, ::AbstractString, ihb::Integer)
    1 <= ihb <= length(SNECU) && return nothing
    k = lstrip(kard2)
    if ihb == 0 && !isempty(k) && k[1] != '0'
        first(uppercase(k), 8) in SNECU && return nothing
    end
    errgro!(s, 14)
    return nothing
end
function habtyp_errors!(s::StandState{InlandEmpire}, pv::AbstractString, cpvref::AbstractString, kodtyp::Integer)
    k = _habtyp_kard2(pv); lpvxxx = false; kodtyp = Int(kodtyp)
    if !isempty(cpvref)
        key = _pvref1_key(k)
        if haskey(_IE_PVREF1, (key, cpvref))                  # full match ⇒ LPVCOD=LPVREF=.TRUE., KARD2=HABPVR
            h = _IE_PVREF1[(key, cpvref)]
            kodtyp = all(isdigit, h) ? parse(Int, h) : ie_pa_habitat_code(h)
        else
            lc, lr = _pvref_flags(:ie, key, cpvref)
            kodtyp = 0
            if lc && lr
                errgro!(s, 34); lpvxxx = true                  # KODTYP out of range and KARD2 blank
            elseif !lc && !lr
                errgro!(s, 33); errgro!(s, 32); lpvxxx = true
            elseif lc
                errgro!(s, 32); lpvxxx = true
            else
                errgro!(s, 33); lpvxxx = true
            end
        end
    elseif length(k) == 6
        kodtyp = ie_pa_habitat_code(k)                          # HBDECD on the plant-association code
    end
    (kodtyp < 10 || kodtyp > 999) && !lpvxxx && errgro!(s, 14)  # habtyp.f:133-135
    return nothing
end
function _em_jtype_ok(kodtyp::Int)
    (kodtyp == 0 || kodtyp < EM_JTYPE[1]) && return false
    return kodtyp < EM_JTYPE[end]                              # DO 20 J=1,118 … falls through ⇒ label 21
end
function habtyp_errors!(s::StandState{EasternMontana}, pv::AbstractString, cpvref::AbstractString, kodtyp::Integer)
    k = _habtyp_kard2(pv); kodtyp = Int(kodtyp)
    if !isempty(cpvref)
        key = _pvref1_key(k)
        kodtyp = get(_EM_PVREF1, (key, cpvref), 0)
        if kodtyp <= 0
            lc, lr = _pvref_flags(:em, key, cpvref)
            if lc && lr
                errgro!(s, 34); return nothing                  # em/habtyp.f:94-97 (GOTO 21 with LPVXXX)
            elseif !lc && !lr
                errgro!(s, 33); errgro!(s, 32); return nothing
            elseif lc
                errgro!(s, 32); return nothing
            else
                errgro!(s, 33); return nothing
            end
        end
    end
    _em_jtype_ok(kodtyp) || errgro!(s, 14)                   # em/habtyp.f:112-121
    return nothing
end
function habtyp_errors!(s::StandState{BlueMountains}, pv::AbstractString, cpvref::AbstractString, kodtyp::Integer)
    k = String(strip(pv))
    if !isempty(cpvref)
        h = bm_pvref6(k, cpvref)
        if isempty(h)
            lc, lr = _pvref_flags(:bm, k, cpvref)
            if lc && lr
                errgro!(s, 34)                                  # full match absent (or blank HABPVR) ⇒ KARD2 blank
            elseif !lc && !lr
                errgro!(s, 33); errgro!(s, 32)
            elseif lc
                errgro!(s, 32)
            else
                errgro!(s, 33)
            end
            return nothing
        end
        k = h
    end
    # HBDECD against PCOML, then the sequence-number fallback IHB=INT(ARRAY2) (bm/habtyp.f:136-158)
    findfirst(==(k), BM_PCOML) !== nothing && return nothing
    ihb = isempty(cpvref) ? Int(kodtyp) : 0                    # IHB = INT(ARRAY2); PVREF6 zeroes ARRAY2
    (1 <= ihb <= length(BM_PCOML)) && return nothing
    errgro!(s, 14)
    return nothing
end

function habtyp_errors!(s::StandState{CentralIdaho}, pv::AbstractString, cpvref::AbstractString, kodtyp::Integer)
    _, errs, _ = ci_habitat_kodtyp(pv, cpvref, kodtyp)                       # ci/habtyp.f:54-75
    foreach(e -> errgro!(s, e), errs)
    return nothing
end

function habtyp_errors!(s::StandState{Kootenai}, pv::AbstractString, cpvref::AbstractString, kodtyp::Integer)
    _, errs = kt_habitat_kodtyp(pv, cpvref, kodtyp)                     # kt/habtyp.f:58-95
    foreach(e -> errgro!(s, e), errs)
    return nothing
end

function habtyp_errors!(s::Union{StandState{Teton},StandState{Utah}}, pv::AbstractString, cpvref::AbstractString,
                        kodtyp::Integer)
    _, errs = r4_habitat_itype(pv, cpvref, kodtyp)                     # tt|ut/habtyp.f:152-228
    foreach(e -> errgro!(s, e), errs)
    return nothing
end

# WC/PN/EC habtyp.f (Region-6 plant associations, identical shape; defaults ITYPE 52 / 40 / 114): with a reference code
# PVREF6 crosswalks (PV_CODE, ref) → HABPVR (blank / no full match ⇒ FVS34 / FVS33+FVS32 / FVS32 / FVS33 and LPVXXX);
# then HBDECD matches the code against PCOML, else the IHB = IFIX(ARRAY2) sequence number in 1..NPA; unresolved and
# not LPVXXX ⇒ FVS14. The PVREF6 rows (incl. blank HABPVR) come from each build's pvref6.f (data/<v>/pvref6_all.csv).
const _R6PV = Dict{Symbol,Any}()
function _r6pv(key::Symbol, dir::DataDir)
    get!(_R6PV, key) do
        m = Dict{Tuple{String,String},String}(); codes = Set{String}(); refs = Set{String}()
        for l in readlines(joinpath(dir, "pvref6_all.csv"))[2:end]
            f = split(l, ','); length(f) >= 3 || continue
            c = String(strip(f[1])); r = String(strip(f[2])); h = String(strip(f[3]))
            push!(codes, c); push!(refs, r); haskey(m, (c, r)) || (m[(c, r)] = h)
        end
        (m, codes, refs)
    end
end
function _r6_habtyp_errs(pv::AbstractString, cpvref::AbstractString, kodtyp::Integer, pcoml, key::Symbol, dir)
    errs = Int[]; k = String(strip(pv)); r = String(strip(cpvref)); a2 = Int(kodtyp)
    if !isempty(r)
        m, codes, refs = _r6pv(key, dir)
        h = get(m, (k, r), nothing)
        if h === nothing
            lc = k in codes; lr = r in refs; k = ""
        else
            lc = true; lr = true; k = h; a2 = 0                             # full match: KARD2=HABPVR, ARRAY2=0
        end
        if lc && lr && isempty(k); push!(errs, 34); return errs
        elseif !lc && !lr;         push!(errs, 33, 32); return errs
        elseif !lr && lc;          push!(errs, 32); return errs
        elseif !lc && lr;          push!(errs, 33); return errs
        end
    end
    npa = length(pcoml)
    ihb = a2
    resolved = if 0 <= ihb <= npa                                          # HBDECD
        ihb > 0 ? true : (!isempty(k) && k[1] != '0' && findfirst(==(uppercase(first(k, 8))), pcoml) !== nothing)
    else
        false
    end
    resolved || (1 <= a2 <= npa) || push!(errs, 14)                        # label 20 sequence number, else 14
    return errs
end
for (V, pc, key, dir) in ((:WestCascades, :WC_PCOML, :wc, :WC_DATADIR), (:PacificNorthwest, :PN_PCOML, :pn, :PN_DATADIR),
                          (:EastCascades, :EC_PCOML, :ec, :EC_DATADIR),
                          (:Olympic, :PN_PCOML, :pn, :PN_DATADIR))   # op/habtyp.f == pn/habtyp.f (pn/pvref6.f linked)
    @eval function habtyp_errors!(s::StandState{$V}, pv::AbstractString, cpvref::AbstractString, kodtyp::Integer)
        foreach(e -> errgro!(s, e), _r6_habtyp_errs(pv, cpvref, kodtyp, $pc, $(QuoteNode(key)), $dir))
        return nothing
    end
end

# Region-5 / Region-5+6 habtyp.f (WS; NC/SO/CA). PVREF5 zeroes ARRAY2 on every call, PVREF6 only on a full match;
# both blank KARD2 unless a full (PV_CODE, ref) row matches. Tables: data/<v>/pvref5_all.csv, pvref6_all.csv,
# r5habt.csv (generated from each build's pvref5.f / pvref6.f / habtyp.f R5HABT).
const _PVALL = Dict{String,Any}()
function _pvall(path::AbstractString)
    get!(_PVALL, path) do
        m = Dict{Tuple{String,String},String}(); codes = Set{String}(); refs = Set{String}()
        for l in readlines(path)[2:end]
            f = split(l, ','); length(f) >= 3 || continue
            c = String(strip(f[1])); r = String(strip(f[2])); h = String(strip(f[3]))
            push!(codes, c); push!(refs, r); haskey(m, (c, r)) || (m[(c, r)] = h)
        end
        (m, codes, refs)
    end
end
const _R5HABT = Dict{Union{DataDir,String},Vector{String}}()
_r5habt(dir::DataDir) = get!(() -> [String(strip(l)) for l in readlines(joinpath(dir, "r5habt.csv"))[2:end]],
                                    _R5HABT, dir)
_crdecd(k::AbstractString, tab) = isempty(k) ? 0 : something(findfirst(==(uppercase(first(k, 8))), tab), 0)

# ws/habtyp.f (R5HABT only; the TT/UT shape with PVREF5): a ≥2-char code with a reference code → PVREF5 (FVS34/33/32),
# CRDECD vs R5HABT, then IHB = IFIX(ARRAY2) ≤ NR5; unresolved and not LPVXXX ⇒ FVS14.
function _ws_habtyp_errs(pv::AbstractString, cpvref::AbstractString, kodtyp::Integer)
    errs = Int[]; lpvxxx = false; k0 = String(strip(pv)); k = k0; r = String(strip(cpvref)); a2 = Int(kodtyp); kod = 0
    r5 = _r5habt(WS_DATADIR)
    if length(k) >= 2
        if !isempty(r)
            m, codes, refs = _pvall(joinpath(WS_DATADIR, "pvref5_all.csv"))
            h = get(m, (k, r), nothing); a2 = 0
            if h === nothing
                lc = k0 in codes; lr = r in refs; k = ""
            else
                lc = true; lr = true; k = String(strip(h))
            end
            if lc && lr && isempty(k);  push!(errs, 34); lpvxxx = true
            elseif !lc && !lr;          push!(errs, 33, 32); lpvxxx = true
            elseif !lr && lc;           push!(errs, 32); lpvxxx = true
            elseif !lc && lr;           push!(errs, 33); lpvxxx = true
            end
        end
        kod = _crdecd(k, r5)
    end
    kod == 0 && a2 <= length(r5) && (kod = a2)
    kod <= 0 && !lpvxxx && push!(errs, 14)
    return (max(kod, 0), max(kod, 0), errs)                             # ws: KODTYP = ITYPE (R5HABT index)
end

# nc/so/ca habtyp.f (R5HABT on the Region-5 forests, PCOML on the Region-6 ones — IR5/IR6 by the FORKOD-mapped
# KODFOR). The PVREF branches only fire while KODTYP ≤ 0; an unresolved code (the R5HABT/PCOML text loop and the
# IHB sequence number both fail) is FVS14 unless LPVXXX.
function _r56_habtyp_errs(pv::AbstractString, cpvref::AbstractString, kodtyp::Integer, kodfor::Int, ir5::Bool,
                          ir6::Bool, dir::DataDir, pcoml, dflt::NTuple{2,Int})
    errs = Int[]; lpvxxx = false; k0 = String(strip(pv)); k = k0; r = String(strip(cpvref))
    a2 = Int(kodtyp); kod = Int(kodtyp)
    # the R5HABT/PCOML text loop (habtyp.f:268-283) compares KARD2(1:8) AS PASSED — STDINFO hands it the raw keyword field
    # (a right-justified code never matches there; CRDECD/HBDECD skip the leading blanks), the DB path an ADJUSTL'd one
    kloop = String(pv)
    r5 = _r5habt(dir); nr5 = length(r5); npa = length(pcoml)
    if !isempty(r)
        lc = false; lr = false
        if ir5 || ir6
            m, codes, refs = _pvall(joinpath(dir, ir5 ? "pvref5_all.csv" : "pvref6_all.csv"))
            kod = 0; ir5 && (a2 = 0)
            h = get(m, (k0, r), nothing)
            if h === nothing
                lc = k0 in codes; lr = r in refs; k = ""
            else
                lc = true; lr = true; k = String(strip(h)); a2 = 0
            end
            kloop = k                                                   # PVREF5/PVREF6 rewrote KARD2
        end
        if kod <= 0
            if lc && lr && isempty(k);  push!(errs, 34); lpvxxx = true
            elseif !lc && !lr;          push!(errs, 33, 32); lpvxxx = true
            elseif !lr && lc;           push!(errs, 32); lpvxxx = true
            elseif !lc && lr;           push!(errs, 33); lpvxxx = true
            end
        end
        lpvxxx && return _r56_tail(0, 0, kodfor, ir5, dflt, errs)       # GO TO 300 with KODTYP 0, LPVXXX
    end
    if ir5
        kod = _crdecd(k, r5)
    elseif ir6                                                          # HBDECD vs PCOML
        ihb = a2
        kod = (0 <= ihb <= npa) ? (ihb > 0 ? ihb + nr5 :
              ((isempty(k) || k[1] == '0') ? 0 : (i = findfirst(==(uppercase(first(k, 8))), pcoml); i === nothing ? 0 : i + nr5))) : 0
    end
    if kodfor == 0 || kod == 0
        kk = rstrip(first(kloop, 8)); found = false
        if kodfor == 0 || ir5
            i = findfirst(==(kk), r5); i !== nothing && (kod = i; found = true)
        end
        if !found
            i = findfirst(==(kk), pcoml); i !== nothing && (kod = i + nr5; found = true)
        end
        if !found
            kod = (a2 <= nr5 && ir5) ? a2 : (nr5 < a2 <= nr5 + npa && ir6) ? a2 : 0
        end
    end
    kod == 0 && !lpvxxx && push!(errs, 14)
    itype = kod <= 0 ? 0 : kod <= nr5 ? kod : kod - nr5
    return _r56_tail(max(kod, 0), itype, kodfor, ir5, dflt, errs)
end
# habtyp.f label 300 tail: KODTYP 0 on a Region-5 forest (or no forest) ⇒ ITYPE 0; otherwise the R6 default plant
# association (NC/CA 452 ⇒ ITYPE 46 CWC221, SO 455 ⇒ ITYPE 49 CPS111).
_r56_tail(kod, itype, kodfor, ir5, dflt, errs) =
    kod != 0 ? (kod, itype, errs) : (kodfor == 0 || ir5) ? (0, 0, errs) : (dflt[1], dflt[2], errs)
_mapped_kodfor(s::StandState, forkod!) = (q = deepcopy(s.plot); forkod!(q); Int(q.user_forest_code))
# HABTYP's KODFOR: the FORKOD-mapped code once a FORKOD ran (STDINFO field 1, the DB LOCATION / dbsstandin.f:556 call),
# else 0 — an STDINFO with a BLANK forest field leaves KODFOR at 0 (initre.f STDINFO `IF(LNOTBK(1))`), so IR5=IR6=0 and
# only an exact R5HABT/PCOML text match resolves the code (MEASURED FVSca/nc/so/oc_up: STDINFO blank forest + CWC221 or
# 46 ⇒ FVS14 then PROCESS's FORKOD FVS03).
_habtyp_kodfor(s::StandState, forkod!) = s.control.forkod_ran ? _mapped_kodfor(s, forkod!) : 0

function habtyp_errors!(s::StandState{WestSierra}, pv::AbstractString, cpvref::AbstractString, kodtyp::Integer)
    kod, itype, errs = _ws_habtyp_errs(pv, cpvref, kodtyp)
    foreach(e -> errgro!(s, e), errs)
    s.plot.habitat_input = Int32(itype)                                # ITYPE (ws/fmcba.f COVINI)
    return nothing
end
function habtyp_errors!(s::StandState{Klamath}, pv::AbstractString, cpvref::AbstractString, kodtyp::Integer; pass2::Bool = false)
    kf = _habtyp_kodfor(s, nc_forkod!)
    ir5 = kf > 0 && (kf < 600 || kf == 705 || kf == 800); ir6 = !ir5 && kf > 0 && (kf == 611 || kf == 712)
    kod, itype, errs = _r56_habtyp_errs(pv, cpvref, kodtyp, kf, ir5, ir6, NC_DATADIR, NC_PCOML, (452, 46))
    pass2 || foreach(e -> errgro!(s, e), errs)
    s.plot.habitat_input = Int32(itype)                                # ITYPE (nc/fmcba.f COVINI5/COVINI6)
    return nothing
end
function habtyp_errors!(s::StandState{SouthCentralOregon}, pv::AbstractString, cpvref::AbstractString, kodtyp::Integer; pass2::Bool = false)
    kf = _habtyp_kodfor(s, so_forkod!)
    ir5 = kf in (505, 506, 509, 511, 701, 514); ir6 = kf in (601, 602, 620, 799)
    kod, itype, errs = _r56_habtyp_errs(pv, cpvref, kodtyp, kf, ir5, ir6, SO_DATADIR, SO_PCOML, (455, 49))
    pass2 || foreach(e -> errgro!(s, e), errs)
    s.plot.habitat_input = Int32(itype)                                # ITYPE (so/fmcba.f COVINI, so/fmcfmd.f IPASO)
    return nothing
end
function habtyp_errors!(s::Union{StandState{CentralCalifornia},StandState{OregonCoast}}, pv::AbstractString,
                        cpvref::AbstractString, kodtyp::Integer; pass2::Bool = false)
    kf = _habtyp_kodfor(s, ca_forkod!)   # oc/forkod.f, oc/habtyp.f, ca/pvref5.f + pvref6.f == the CA build's
    ir5 = 0 < kf < 600; ir6 = kf >= 600
    kod, itype, errs = _r56_habtyp_errs(pv, cpvref, kodtyp, kf, ir5, ir6, CA_DATADIR, CA_PCOML, (452, 46))
    pass2 || foreach(e -> errgro!(s, e), errs)
    s.plot.habitat_input = Int32(itype)                                # ITYPE (ca/fmcba.f COVINI5/COVINI6)
    return nothing
end

# cr/habtyp.f: Region 2 (KODFOR < 300) / Region 3. KARD2 is ADJUSTL'd, then an R2 code starting '2' outside the two
# recognised '2…' lists, and an R3 code starting '3' other than '335', drop that leading digit; PVREF2/PVREF3 (both zero
# ARRAY2) raise FVS34 / FVS33+FVS32 / FVS32 / FVS33; CRDECD vs R2HABT/R3HABT, the text loop and the IHB sequence
# number resolve the rest; unresolved and not LPVXXX ⇒ FVS14. Tables: data/centralrockies/{pvref2,pvref3}_all.csv,
# r2habt.csv, r3habt.csv (from cr/pvref2.f, pvref3.f, habtyp.f).
const _CR_R2_KEEP1 = Set(["201", "2010", "20101", "20102", "202", "2020", "20202", "20203", "20204", "202040", "20210",
    "203", "2030", "20301", "20303", "20304", "20306", "20307", "204010", "204011", "204030", "204031", "20405",
    "20406", "20409", "204090", "2110", "20103"])
const _CR_R2_KEEP2 = Set(["20201", "20304", "202030", "204", "20205", "20402", "203", "20404", "20302", "20407",
    "204091", "20306", "202", "20401", "202010", "20403", "202031", "204040", "20206", "20408", "20410"])
const _CR_HABT = Dict{String,Vector{String}}()                    # by the path of the file, which set_root! can change
_cr_habt(name::AbstractString) = (f = joinpath(CR_DATADIR, name); get!(() -> [String(strip(l)) for l in readlines(f)[2:end]], _CR_HABT, f))
"""
    cr_habtyp(pv, cpvref, kodtyp, kodfor) -> (kodtyp, itype, errs)

cr/habtyp.f resolution: KODTYP (= ICL5; R3 codes offset by NR2) and ITYPE (the index within R2HABT/R3HABT, COVINI2/3's
subscript), plus the ERRGRO numbers raised (in order). Unresolved ⇒ (0, 0, …).
"""
function cr_habtyp(pv::AbstractString, cpvref::AbstractString, kodtyp::Integer, kodfor::Int)
    errs = Int[]; lpvxxx = false; k = String(strip(pv)); r = String(strip(cpvref)); a2 = Int(kodtyp)
    ir2 = kodfor < 300; ir3 = !ir2
    r2 = _cr_habt("r2habt.csv"); r3 = _cr_habt("r3habt.csv"); nr2 = length(r2)
    if ir2 && startswith(k, "2") && !(k in _CR_R2_KEEP1) && !(k in _CR_R2_KEEP2)
        k = k[2:end]
    elseif ir3 && startswith(k, "3") && k != "335"
        k = k[2:end]
    end
    if !isempty(r)
        m, codes, refs = _pvall(joinpath(CR_DATADIR, ir2 ? "pvref2_all.csv" : "pvref3_all.csv"))
        k0 = k; a2 = 0
        h = get(m, (k0, r), nothing)
        if h === nothing
            lc = k0 in codes; lr = r in refs; k = ""
        else
            lc = true; lr = true; k = String(strip(h))
        end
        if lc && lr && isempty(k);  push!(errs, 34); lpvxxx = true
        elseif !lc && !lr;          push!(errs, 33, 32); lpvxxx = true
        elseif !lr && lc;           push!(errs, 32); lpvxxx = true
        elseif !lc && lr;           push!(errs, 33); lpvxxx = true
        end
    end
    kod = ir2 ? _crdecd(k, r2) : (i = _crdecd(k, r3); i > 0 ? i + nr2 : 0)
    itype = ir2 ? kod : (kod > 0 ? kod - nr2 : 0)
    if kodfor == 0 || kod == 0
        i = (kodfor == 0 || ir2) ? findfirst(==(k), r2) : nothing
        if i !== nothing
            kod = i; itype = i
        else
            j = findfirst(==(k), r3)
            if j !== nothing
                kod = j + nr2; itype = j
            elseif a2 <= nr2 && ir2
                kod = a2; itype = a2
            elseif nr2 < a2 <= nr2 + length(r3) && ir3
                kod = a2; itype = a2 - nr2
            else
                kod = 0; itype = 0
            end
        end
    end
    kod == 0 && !lpvxxx && push!(errs, 14)
    return (max(kod, 0), max(itype, 0), errs)
end
function habtyp_errors!(s::StandState{CentralRockies}, pv::AbstractString, cpvref::AbstractString, kodtyp::Integer)
    kf = _mapped_kodfor(s, _cr_forkod!)
    kod, itype, errs = cr_habtyp(pv, cpvref, kodtyp, kf)
    foreach(e -> errgro!(s, e), errs)
    # KODTYP/ICL5 and ITYPE (cr/fmcba.f COVINI2/COVINI3; esplt2/cvbrow habitat). MEASURED FVScr_clean STDINFO
    # "(CODE 306)" 3026069010690 PV 10507/201, 470 5278473010690 011330/301, 526 742164474290487 201020/301.
    s.plot.habitat_code = Int32(kod); s.plot.habitat_input = Int32(itype); s.control.icl5 = Int32(kod)
    return nothing
end

# --- FVS_Error DBS table (dbserror.f) ------------------------------------------------------------------------------
const _FVS_ERROR_CREATE = """
CREATE TABLE IF NOT EXISTS FVS_Error(
  CaseID text not null, StandID text not null, Message text)"""

"""
    write_dbs_error!(dbpath, caseid, standid, msgs) -> dbpath

One FVS_Error row per ERRGRO message (dbserror.f), Message = the 256-char blank-padded CMSG.
"""
function write_dbs_error!(dbpath, caseid::AbstractString, standid::AbstractString, msgs::AbstractVector{<:AbstractString};
                          sids::Union{Nothing,AbstractVector{<:AbstractString}} = nothing)
    isempty(msgs) && return dbpath
    db = _dbs_out_db(dbpath)
    try
        _ensure_table!(db, _FVS_ERROR_CREATE)
        stmt = DBInterface.prepare(db, "INSERT INTO FVS_Error VALUES (?,?,?)")
        for (k, m) in enumerate(msgs)
            # each row's StandID is NPLT when ERRGRO raised it (dbserror.f:31), `sids[k]` when given
            DBInterface.execute(stmt, (caseid, sids === nothing ? standid : sids[k], rpad(first(m, 256), 256)))
        end
    finally
        SQLite.close(db)
    end
    return dbpath
end
