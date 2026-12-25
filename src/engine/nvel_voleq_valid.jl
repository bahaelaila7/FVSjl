# =============================================================================
# nvel_voleq_valid.jl — the volume-equation numbers VOLEQNUM accepts, by region (volume/NVEL/voleqdef.f, the SPEC = 9999
# searches of R1_EQN … R10_EQN). Extracted from the DATA statements over the searched index ranges (R5's search stops at
# 107 of 108, so 632TRFW211 is not accepted; R7's stops at 44 of 45, so B00BEHW263 is not).
# =============================================================================
const _VOLEQ_R1 = Set{String}((
     "100FW2W202", "100JB2W017", "100JB2W019", "100JB2W073", "100JB2W108", "100JB2W122", "100JB2W202", "101DVEW017",
     "101DVEW019", "101DVEW060", "101DVEW073", "101DVEW090", "101DVEW108", "101DVEW119", "101DVEW122", "101DVEW202",
     "101DVEW240", "101DVEW260", "101DVEW375", "101DVEW740", "101DVEW999", "102DVEW017", "102DVEW019", "102DVEW060",
     "102DVEW070", "102DVEW073", "102DVEW090", "102DVEW101", "102DVEW106", "102DVEW108", "102DVEW119", "102DVEW122",
     "102DVEW202", "102DVEW240", "102DVEW260", "102DVEW740", "102DVEW746", "103DVEW108", "103DVEW122", "103DVEW202",
     "104DVEW108", "104DVEW122", "105DVEW122", "106DVEW122", "200DVEW746", "203FW2W122", "400DVEW475", "616BEHW231",
     "I00FW2W012", "I00FW2W017", "I00FW2W019", "I00FW2W073", "I00FW2W093", "I00FW2W108", "I00FW2W119", "I00FW2W122",
     "I00FW2W202", "I00FW2W242", "I00FW2W260", "I11FW2W012", "I12FW2W012", "I13FW2W012", "I14FW2W012", "I21FW2W012",
     "I22FW2W012"))
const _VOLEQ_R2 = Set{String}((
     "200CZ2W015", "200CZ2W019", "200CZ2W093", "200CZ2W108", "200CZ2W122", "200CZ2W202", "200CZ2W746", "200CZ3W015",
     "200CZ3W019", "200CZ3W093", "200CZ3W108", "200CZ3W122", "200CZ3W202", "200CZ3W746", "200DVEW015", "200DVEW065",
     "200DVEW066", "200DVEW069", "200DVEW093", "200DVEW106", "200DVEW108", "200DVEW122", "200DVEW475", "200DVEW746",
     "200DVEW814", "200DVEW823", "200DVEW998", "200FW2W015", "200FW2W108", "200FW2W122", "200FW2W202", "200FW2W746",
     "202FW2W108", "203CZ2W122", "203CZ3W122", "203DVEW122", "203FW2W122", "210DVEW093", "210DVEW108", "210DVEW122",
     "210DVEW746", "212DVEW122", "213DVEW122", "213FW2W122", "300DVEW060", "300DVEW106", "300DVEW800", "300DVEW999",
     "407FW2W093", "I00FW2W019"))
const _VOLEQ_R3 = Set{String}((
     "300DVEW060", "300DVEW093", "300DVEW106", "300DVEW113", "300DVEW122", "300DVEW310", "300DVEW314", "300DVEW800",
     "300DVEW999", "300FW2W122", "300FW2W202", "301DVEW015", "301DVEW202", "301FW2W015", "301FW2W108", "301FW2W122",
     "301FW2W202", "302DVEW015", "302DVEW202", "NVB0000015", "NVB0000746", "NVBM240119", "NVBM330093"))
const _VOLEQ_R4 = Set{String}((
     "300DVEW060", "300DVEW106", "300DVEW800", "400DVEW064", "400DVEW065", "400DVEW066", "400DVEW106", "400DVEW133",
     "400DVEW475", "400DVEW998", "400MATW015", "400MATW019", "400MATW020", "400MATW073", "400MATW081", "400MATW093",
     "400MATW108", "400MATW117", "400MATW122", "400MATW202", "400MATW746", "401DVEW065", "401MATW015", "401MATW108",
     "401MATW122", "401MATW202", "402MATW122", "403MATW122", "405MATW019", "405MATW202", "407FW2W093", "407MATW093",
     "I15FW2W017", "I15FW2W093", "I15FW2W122", "I15FW2W202"))
const _VOLEQ_R5 = Set{String}((
     "500DVEW060", "500DVEW212", "500DVEW312", "500DVEW351", "500DVEW361", "500DVEW431", "500DVEW631", "500DVEW801",
     "500DVEW805", "500DVEW807", "500DVEW811", "500DVEW815", "500DVEW818", "500DVEW821", "500DVEW839", "500DVEW981",
     "500WO2W015", "500WO2W020", "500WO2W081", "500WO2W108", "500WO2W116", "500WO2W117", "500WO2W122", "500WO2W202",
     "500WO2W211", "516TRFW015", "516TRFW021", "516TRFW060", "516TRFW081", "516TRFW108", "516TRFW117", "516TRFW122",
     "516TRFW202", "532TRFW015", "532TRFW021", "532TRFW060", "532TRFW081", "532TRFW108", "532TRFW117", "532TRFW122",
     "532WO2W015", "532WO2W020", "532WO2W081", "532WO2W108", "532WO2W116", "532WO2W117", "532WO2W122", "532WO2W202",
     "532WO2W211", "616BEHW000", "616TRFW211", "H00SN2W301", "H00SN2W510", "H00SN2W671", "H01SN2W510", "I15FW2W017"))
const _VOLEQ_R6 = Set{String}((
     "600DVEW122", "601DVEW015", "601DVEW205", "601DVEW263", "602DVEW015", "602DVEW108", "602DVEW122", "602DVEW204",
     "A16CURW351", "B00BEHW011", "B00BEHW015", "B00BEHW017", "B00BEHW021", "B00BEHW022", "B00BEHW041", "B00BEHW042",
     "B00BEHW073", "B00BEHW081", "B00BEHW093", "B00BEHW098", "B00BEHW108", "B00BEHW116", "B00BEHW117", "B00BEHW119",
     "B00BEHW122", "B00BEHW211", "B00BEHW231", "B00BEHW242", "B00BEHW260", "B00BEHW312", "B00BEHW351", "B00BEHW361",
     "B00BEHW431", "B00BEHW542", "B00BEHW631", "B00BEHW747", "B00BEHW800", "B00BEHW998", "B00BEHW999", "B01BEHW202",
     "B02BEHW202", "B03BEHW202", "F00FW2W202", "F00FW2W242", "F00FW2W260", "F00FW2W263", "F01FW2W202", "F01FW2W242",
     "F01FW2W260", "F01FW2W263", "F02FW2W202", "F02FW2W242", "F02FW2W260", "F02FW2W263", "F03FW2W202", "F03FW2W242",
     "F03FW2W260", "F03FW2W263", "F04FW2W202", "F04FW2W242", "F04FW2W260", "F04FW2W263", "F05FW2W202", "F05FW2W242",
     "F05FW2W260", "F05FW2W263", "F06FW2W202", "F06FW2W242", "F06FW2W260", "F06FW2W263", "F07FW2W202", "F07FW2W242",
     "F07FW2W260", "F07FW2W263", "F08FW2W202", "F08FW2W242", "F08FW2W260", "F08FW2W263", "I00FW2W012", "I00FW2W017",
     "I00FW2W019", "I00FW2W073", "I00FW2W093", "I00FW2W108", "I00FW2W119", "I00FW2W122", "I00FW2W202", "I00FW2W242",
     "I00FW2W260", "I00FW2W263", "I11FW2W012", "I11FW2W017", "I11FW2W019", "I11FW2W073", "I11FW2W093", "I11FW2W108",
     "I11FW2W119", "I11FW2W122", "I11FW2W202", "I11FW2W242", "I11FW2W260", "I11FW2W263", "I12FW2W012", "I12FW2W017",
     "I12FW2W019", "I12FW2W073", "I12FW2W093", "I12FW2W108", "I12FW2W119", "I12FW2W122", "I12FW2W202", "I12FW2W242",
     "I12FW2W260", "I12FW2W263", "I13FW2W012", "I13FW2W017", "I13FW2W019", "I13FW2W073", "I13FW2W093", "I13FW2W108",
     "I13FW2W119", "I13FW2W122", "I13FW2W202", "I13FW2W242", "I13FW2W260", "I13FW2W263", "I14FW2W012", "I14FW2W017",
     "I14FW2W019", "I14FW2W073", "I14FW2W093", "I14FW2W108", "I14FW2W119", "I14FW2W122", "I14FW2W202", "I14FW2W242",
     "I14FW2W260", "I14FW2W263", "I21FW2W012", "I21FW2W017", "I21FW2W019", "I21FW2W073", "I21FW2W093", "I21FW2W108",
     "I21FW2W119", "I21FW2W122", "I21FW2W202", "I21FW2W242", "I21FW2W260", "I22FW2W012", "I22FW2W017", "I22FW2W019",
     "I22FW2W073", "I22FW2W093", "I22FW2W108", "I22FW2W119", "I22FW2W122", "I22FW2W202", "I22FW2W242", "I22FW2W260",
     "I23FW2W012", "I23FW2W017", "I23FW2W019", "I23FW2W073", "I23FW2W093", "I23FW2W108", "I23FW2W119", "I23FW2W122",
     "I23FW2W202", "I23FW2W242", "I23FW2W260", "NVBM240351"))
const _VOLEQ_R7 = Set{String}((
     "601DVEW015", "601DVEW205", "601DVEW263", "602DVEW015", "602DVEW108", "602DVEW122", "602DVEW204", "B00BEHW011",
     "B00BEHW015", "B00BEHW017", "B00BEHW021", "B00BEHW022", "B00BEHW041", "B00BEHW042", "B00BEHW073", "B00BEHW081",
     "B00BEHW093", "B00BEHW098", "B00BEHW108", "B00BEHW116", "B00BEHW117", "B00BEHW119", "B00BEHW122", "B00BEHW211",
     "B00BEHW231", "B00BEHW242", "B00BEHW260", "B00BEHW312", "B00BEHW351", "B00BEHW361", "B00BEHW431", "B00BEHW542",
     "B00BEHW631", "B00BEHW747", "B00BEHW800", "B00BEHW998", "B00BEHW999", "B01BEHW202", "B02BEHW202", "B03BEHW202",
     "F00FW2W202", "F00FW2W242", "F00FW2W263", "F01FW2W202", "F01FW2W242", "F01FW2W263", "F02FW2W202", "F02FW2W242",
     "F02FW2W263", "F03FW2W202", "F03FW2W242", "F03FW2W263", "F04FW2W202", "F04FW2W242", "F04FW2W263", "F05FW2W202",
     "F05FW2W242", "F05FW2W263", "F06FW2W202", "F06FW2W242", "F06FW2W263", "F07FW2W202", "F07FW2W242", "F07FW2W263",
     "F08FW2W202", "F08FW2W242", "F08FW2W263", "I00FW2W012", "I00FW2W017", "I00FW2W019", "I00FW2W073", "I00FW2W093",
     "I00FW2W108", "I00FW2W119", "I00FW2W122", "I00FW2W202", "I00FW2W242", "I00FW2W260", "I00FW2W263", "I11FW2W012",
     "I11FW2W017", "I11FW2W019", "I11FW2W073", "I11FW2W093", "I11FW2W108", "I11FW2W119", "I11FW2W122", "I11FW2W202",
     "I11FW2W242", "I11FW2W260", "I11FW2W263", "I12FW2W012", "I12FW2W017", "I12FW2W019", "I12FW2W073", "I12FW2W093",
     "I12FW2W108", "I12FW2W119", "I12FW2W122", "I12FW2W202", "I12FW2W242", "I12FW2W260", "I12FW2W263", "I13FW2W012",
     "I13FW2W017", "I13FW2W019", "I13FW2W073", "I13FW2W093", "I13FW2W108", "I13FW2W119", "I13FW2W122", "I13FW2W202",
     "I13FW2W242", "I13FW2W260", "I13FW2W263", "I14FW2W012", "I14FW2W017", "I14FW2W019", "I14FW2W073", "I14FW2W093",
     "I14FW2W108", "I14FW2W119", "I14FW2W122", "I14FW2W202", "I14FW2W242", "I14FW2W260", "I14FW2W263", "I21FW2W012",
     "I21FW2W017", "I21FW2W019", "I21FW2W073", "I21FW2W093", "I21FW2W108", "I21FW2W119", "I21FW2W122", "I21FW2W202",
     "I21FW2W242", "I21FW2W260", "I22FW2W012", "I22FW2W017", "I22FW2W019", "I22FW2W073", "I22FW2W093", "I22FW2W108",
     "I22FW2W119", "I22FW2W122", "I22FW2W202", "I22FW2W242", "I22FW2W260", "I23FW2W012", "I23FW2W017", "I23FW2W019",
     "I23FW2W073", "I23FW2W093", "I23FW2W108", "I23FW2W119", "I23FW2W122", "I23FW2W202", "I23FW2W242", "I23FW2W260"))
const _VOLEQ_R10 = Set{String}((
     "A00DVEW094", "A00DVEW108", "A00DVEW310", "A00DVEW351", "A00DVEW375", "A00DVEW747", "A00F32W042", "A00F32W098",
     "A00F32W242", "A00F32W260", "A00FW2W042", "A00FW2W098", "A00FW2W242", "A00FW2W260", "A01DEMW000", "A01DVEW094",
     "A01DVEW375", "A01DVEW747", "A02DEMW000", "A02DVEW094", "A02F32W042", "A02F32W098", "A02F32W242", "A02F32W260",
     "A02F32W263", "A02FW2W098", "A02FW2W260", "A16CURW260", "A16DEMW042", "A16DEMW098", "A16DEMW242", "A32CURW000",
     "A32CURW351", "A32DEMW042", "A32DEMW098", "A32DEMW242", "A61DEMW042", "A61DEMW098", "A61DEMW242"))
# R8_CEQN: "8" // geographic area 1-7 // top code 1,4,7,8,9 // "CLKE" // species
const _VOLEQ_R8SP = Set{String}((
     "100", "107", "110", "111", "115", "121", "123", "126", "128", "129", "131", "132", "197", "221", "222", "261", "300", "313",
     "314", "316", "317", "318", "330", "370", "400", "404", "460", "500", "521", "531", "541", "544", "545", "546", "550", "580",
     "601", "602", "611", "621", "650", "651", "652", "653", "691", "693", "694", "711", "731", "742", "762", "800", "802", "804",
     "806", "812", "813", "817", "820", "822", "823", "825", "826", "827", "828", "830", "831", "832", "833", "834", "835", "837",
     "901", "920", "930", "950", "970"))
# R9_EQN: "900CLKE" or "???DVEE" // any LS, CS, NE or SN species code
const _VOLEQ_R9SP = Set{String}((
     "001", "004", "012", "068", "071", "091", "094", "095", "097", "100", "105", "110", "111", "115", "121", "125", "126", "128",
     "129", "130", "131", "132", "221", "222", "241", "261", "300", "313", "314", "315", "316", "317", "318", "319", "330", "331",
     "332", "341", "355", "370", "371", "373", "374", "375", "391", "400", "401", "402", "403", "404", "405", "407", "408", "409",
     "421", "450", "460", "462", "471", "490", "491", "500", "521", "531", "541", "543", "544", "552", "571", "591", "601", "602",
     "611", "621", "641", "650", "651", "652", "653", "660", "680", "690", "691", "693", "694", "701", "711", "712", "731", "741",
     "742", "743", "746", "760", "761", "762", "763", "766", "800", "802", "804", "806", "809", "812", "813", "816", "822", "823",
     "824", "826", "827", "830", "831", "832", "833", "835", "837", "901", "920", "922", "923", "931", "935", "951", "970", "972",
     "975", "977", "999"))

"""
    voleq_valid(region, eq) -> Bool

VOLEQDEF with SPEC = 9999 (voleqdef.f): is `eq` (CHARACTER*10, blank-padded) an equation number of `region`? The prefix
tests are R1 616/632/B00BEHW, R6 616/628/632BEHW and 616/632TRFW, R7 616/632BEHW with any species.
"""
function voleq_valid(region::Integer, eq::AbstractString)::Bool
    e = rpad(eq, 10); p = SubString(e, 1, 7)
    region == 1 && return p == "616BEHW" || p == "632BEHW" || p == "B00BEHW" || e in _VOLEQ_R1
    region == 2 && return e in _VOLEQ_R2
    region == 3 && return e in _VOLEQ_R3
    region == 4 && return e in _VOLEQ_R4
    region == 5 && return e in _VOLEQ_R5
    region == 6 && return p == "616BEHW" || p == "628BEHW" || p == "632BEHW" || p == "616TRFW" || p == "632TRFW" || e in _VOLEQ_R6
    region == 7 && return p == "616BEHW" || p == "632BEHW" || e in _VOLEQ_R7
    region == 8 && return e[1] == '8' && e[2] in '1':'7' && e[3] in ('1', '4', '7', '8', '9') &&
                          SubString(e, 4, 7) == "CLKE" && SubString(e, 8, 10) in _VOLEQ_R8SP
    region == 9 && return (p == "900CLKE" || SubString(e, 4, 7) == "DVEE") && SubString(e, 8, 10) in _VOLEQ_R9SP
    region == 10 && return e in _VOLEQ_R10
    return false
end

# IRDUM when the card is read before KODFOR is known (initre.f:4911-4934).
function _voleqnum_default_region(v::AbstractVariant)::Int
    (v isa EasternMontana || v isa Kootenai || v isa InlandEmpire) && return 1
    v isa CentralRockies && return 2
    (v isa CentralIdaho || v isa Teton || v isa Utah) && return 4
    (v isa CentralCalifornia || v isa Klamath || v isa SouthCentralOregon || v isa WestSierra) && return 5
    (v isa BlueMountains || v isa PacificNorthwest || v isa WestCascades || v isa EastCascades) && return 6
    (v isa OregonCoast || v isa Olympic) && return 7
    v isa Southern && return 8
    v isa SoutheastAlaska && return 10
    return 9
end

# IRDUM from KODFOR (initre.f:4935-5000), with the tribal / industry forests' stand-in regions.
function voleqnum_region(s::StandState)::Int
    v = s.variant; k = stand_kodfor(s)
    v isa Southern && k >= 1000 && return k ÷ 10000
    v isa SoutheastAlaska && return 10
    r = k ÷ 100
    (v isa PacificNorthwest || v isa Olympic) && r == 8 && return 6
    v isa Klamath && r == 8 && return 5
    if v isa SouthCentralOregon && r == 7
        k == 701 && return 5
        k == 799 && return 6
    end
    return r
end

"""
    voleqnum_check(variant, region, eq, known) -> (valid, region)

initre.f's check of one VOLEQNUM equation. Without a KODFOR a variant that crosses regions is tried on its other ones too
(IE 1→6; CR 2→3; CA/NC/SO 5→6; OC 7→6→5), and the region it stops at is where the card's next check starts.
"""
function voleqnum_check(v::AbstractVariant, region::Int, eq::AbstractString, known::Bool)
    voleq_valid(region, eq) && return true, region
    known && return false, region
    if region == 1 && v isa InlandEmpire
        return voleq_valid(6, eq), 6
    elseif region == 2 && v isa CentralRockies
        return voleq_valid(3, eq), 3
    elseif region == 5 && (v isa CentralCalifornia || v isa Klamath || v isa SouthCentralOregon || v isa OregonCoast)
        return voleq_valid(6, eq), 6
    elseif region == 7 && v isa OregonCoast
        voleq_valid(6, eq) && return true, 6
        return voleq_valid(5, eq), 5
    end
    return false, region
end

# A number NVEL knows but FVSjl has no kernel for must not fall back to another equation's volume.
function _voleq_require_ported(v::AbstractVariant, eq::AbstractString)
    mdl = SubString(eq, 4, 6)
    bad = mdl in ("JB2", "CZ2", "CZ3", "TRF", "SN2") || startswith(eq, "628BEH") || startswith(eq, "632BEH") ||
          startswith(eq, "532WO2") || (mdl == "CLK" && eq[1] == '8' && eq[3] != '1') ||
          (eq[1] == 'A' && (mdl == "FW2" || (mdl == "F32" && startswith(eq, "A02")) || eq in ("A16CURW260", "A32CURW000") ||
                            (mdl == "DEM" && !startswith(eq, "A01") && !startswith(eq, "A02")))) ||
          (SubString(eq, 4, 7) == "DVEE" && !(SubString(eq, 1, 3) in ("900", "901", "902", "903", "904", "905", "906")))
    bad && error("VOLEQNUM: NVEL volume equation $eq is not ported to FVSjl")
    return
end
