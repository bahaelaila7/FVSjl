# The units of the keyword cards in BC and ON (metric builds), in one table: the fields of the cards, the values of PARMS( ), the list of
# activities in the main report and the cards written from a restart file all take them from here.

"A unit on the card: the model computes with x·mul/div + add; the activity list shows the model's value times `list` (metric/base/mcnvrt.f)."
struct CardUnit; mul::Float32; div::Float32; add::Float32; list::Float32; end
to_model(u::CardUnit, x::Float32) = (y = x * u.mul / u.div; u.add == 0f0 ? y : y + u.add)

const U_NONE = CardUnit(1f0, 1f0, 0f0, 1f0)
const U_CM   = CardUnit(CM_TO_IN, 1f0, 0f0, IN_TO_CM)
const U_CMFT = CardUnit(CM_TO_FT, 1f0, 0f0, FT_TO_CM)                              # cm on the card, feet in the model
const U_M    = CardUnit(M_TO_FT, 1f0, 0f0, FT_TO_M)
const U_KMH  = CardUnit(KM_TO_MI, 1f0, 0f0, MI_TO_KM)
const U_DEGC = CardUnit(1.8f0, 1f0, 32f0, 0.554f0)
const U_HA   = CardUnit(HA_TO_ACRE, 1f0, 0f0, ACRE_TO_HA)                          # an area
const U_PHA  = CardUnit(1f0, HA_TO_ACRE, 0f0, 1f0 / ACRE_TO_HA)                    # trees (stand density index) per hectare
const U_PHRD = CardUnit(1f0, HA_TO_ACRE, 0f0, HA_TO_ACRE)                          # the same in the list of the root disease model
const U_M2HA = CardUnit(M2PHA_TO_FT2PACRE, 1f0, 0f0, FT2PACRE_TO_M2PHA)
const U_M3HA = CardUnit(M3PHA_TO_FT3PACRE, 1f0, 0f0, FT3PACRE_TO_M3PHA)
const U_THA  = CardUnit(TONNE_TO_TON, HA_TO_ACRE, 0f0, TON_TO_TONNE / ACRE_TO_HA)
const U_KGM2 = CardUnit(FT2_TO_M2, LB_TO_KG, 0f0, M2_TO_FT2 / KG_TO_LB)
const U_KGM3 = CardUnit(KG_TO_LB, M3_TO_FT3, 0f0, LB_TO_KG / FT3_TO_M3)
const U_KJKG = CardUnit(KJ_TO_BTU, KG_TO_LB, 0f0, KG_TO_LB / KJ_TO_BTU)
const U_PM   = CardUnit(1f0, M_TO_FT, 0f0, M_TO_FT)                                # surface to volume, 1/m
const U_PCM  = CardUnit(1f0, CM_TO_IN, 0f0, CM_TO_IN)
const U_MPCM = CardUnit(M_TO_FT, CM_TO_IN, 0f0, FT_TO_M / IN_TO_CM)

const _NO_UNITS   = Pair{Int,CardUnit}[]
const _THIN_CLASS = [4 => U_CM, 5 => U_CM, 6 => U_M, 7 => U_M]
const _DBH_CLASS  = [4 => U_CM, 5 => U_CM]
const _BEETLE     = [3 => U_CM, 4 => U_PHRD]
const _REGEN      = [3 => U_PHA, 6 => U_M]
"Field => unit. The parameter of the activity is the field less one, that of a card without a date (`_CARD_NODATE`) the field itself."
const METRIC_CARDS = Dict{String,Vector{Pair{Int,CardUnit}}}(
    # canada/bc/initre.f, metric/vbase/initre.f; THINPT's target: cuts.jl; STDINFO, STRCLASS's percentages: their handlers
    "DESIGN"   => [1 => U_M2HA, 2 => U_PHA, 3 => U_CM],
    "TFIXAREA" => [1 => U_HA],
    "THINBTA"  => [2 => U_PHA; _THIN_CLASS], "THINATA" => [2 => U_PHA; _THIN_CLASS],
    "THINBBA"  => [2 => U_M2HA; _THIN_CLASS], "THINABA" => [2 => U_M2HA; _THIN_CLASS],
    "THINDBH"  => [2 => U_CM, 3 => U_CM, 6 => U_PHA, 7 => U_M2HA],
    "THINHT"   => [2 => U_M, 3 => U_M, 6 => U_PHA, 7 => U_M2HA],
    "THINSDI"  => [5 => U_CM, 6 => U_CM], "THINCC" => [5 => U_CM, 6 => U_CM], "THINPT" => [5 => U_CM, 6 => U_CM],
    "THINRDEN" => [2 => U_M2HA, 5 => U_CM, 6 => U_CM], "THINRDSL" => [2 => U_M2HA, 5 => U_CM, 6 => U_CM],
    "THINQFA"  => [2 => U_CM, 3 => U_CM, 6 => U_CM],                               # the target: `qfa_unit`
    "THINMIST" => [3 => U_CM, 4 => U_CM],
    "TOPKILL"  => [3 => U_M, 4 => U_M], "HTGSTOP" => [3 => U_M, 4 => U_M],
    "VOLUME"   => [3 => U_CM, 4 => U_CM, 5 => U_CMFT], "BFVOLUME" => [3 => U_CM, 4 => U_CM, 5 => U_CMFT],
    "MINHARV"  => [2 => U_M3HA, 4 => U_M2HA, 5 => U_M3HA],
    "MORTMULT" => _DBH_CLASS, "FIXMORT" => _DBH_CLASS, "CRNMULT" => _DBH_CLASS, "FIXDG" => _DBH_CLASS, "FIXHTG" => _DBH_CLASS, "FIXCW" => _DBH_CLASS,
    "PRUNE"    => [3 => U_M, 6 => U_CM, 7 => U_CM],
    "BAMAX"    => [1 => U_M2HA], "SDIMAX" => [2 => U_PHA], "SITECODE" => [2 => U_M],
    "SETSITE"  => [3 => U_M2HA, 5 => U_M, 7 => U_PHA],
    "SDICALC"  => [1 => U_CM, 2 => U_CM], "DATASCRN" => [1 => U_CM, 2 => U_CM], "TREEDATA" => [3 => U_CM, 4 => U_CM],
    "TREESZCP" => [2 => U_CM, 5 => U_M], "CWEQN" => [2 => U_CM],
    "STRCLASS" => [3 => U_CM, 4 => U_CM, 6 => U_PHA],                              # metric/base/ksstag.f
    "MORTMSB"  => [1 => U_CM, 4 => U_CM, 5 => U_CM],
    # metric/estb/esin.f, metric/strp/esin.f, metric/clim/clin.f
    "PLANT"    => _REGEN, "NATURAL" => _REGEN, "HTADJ" => [3 => U_M], "SPROUT" => [5 => U_CM, 6 => U_CM], "AUTOESTB" => [3 => U_PHA],
    # metric/fire/base/fmin.f
    "FUELINIT" => [i => U_THA for i in 1:12], "FUELSOFT" => [i => U_THA for i in 1:9], "FUELMOVE" => [4 => U_THA, 6 => U_THA, 7 => U_THA],
    "MORTCLAS" => [i => U_CM for i in 1:7], "SNAGCLAS" => [i => U_CM for i in 1:6],
    "SNAGINIT" => [2 => U_CM, 3 => U_M, 4 => U_M, 6 => U_PHA], "SNAGPBN" => [4 => U_CM, 5 => U_M],
    "SIMFIRE"  => [2 => U_KMH, 4 => U_DEGC], "POTFWIND" => [1 => U_KMH, 2 => U_KMH], "POTFTEMP" => [1 => U_DEGC, 2 => U_DEGC],
    "FLAMEADJ" => [3 => U_M, 5 => U_M], "SALVAGE" => [2 => U_CM, 3 => U_CM], "CARBCALC" => _DBH_CLASS, "CANCALC" => [2 => U_M], "FMORTMLT" => _DBH_CLASS,
    "FIRECALC" => [4 => U_PM, 5 => U_PM, 6 => U_PM, 7 => U_KGM3, 8 => U_KGM3, 9 => U_KJKG],
    "DEFULMOD" => [3 => U_PM, 4 => U_PM, 5 => U_PM, 6 => U_PM, 7 => U_KGM2, 8 => U_KGM2, 9 => U_KGM2, 10 => U_KGM2, 11 => U_M, 13 => U_PM, 14 => U_KGM2],
    # rd/rdin.f
    "SPREAD"   => [3 => U_M, 4 => U_M], "SPORE" => [3 => U_CM], "BORATE" => [3 => U_CM], "PSTUMP" => [3 => U_CM], "WINDTHR" => [3 => U_PHRD],
    "BBTYPE1"  => _BEETLE, "BBTYPE2" => _BEETLE, "BBTYPE3" => _BEETLE, "BBTYPE4" => _BEETLE,
    "RRINIT"   => [3 => U_PHA, 4 => U_PHA, 6 => U_HA], "SAREA" => [1 => U_HA], "SDIRMULT" => [1 => U_PHA, 2 => U_HA],
    "INOCLIFE" => [2 => U_M, 3 => U_MPCM, 4 => U_M, 5 => U_PCM, 6 => U_M],
)
const _CARD_NODATE = (2521, 2522, 2548, 2553)                                      # FUELINIT, SNAGINIT, FUELFOTO, FUELSOFT (IDT = 1); -1 on them: no value

"The target of THINQFA by its second record: basal area, trees, stand density index. FVS converts an SDI on the card in ON only (metric/vbase/initre.f)."
qfa_unit(iset::Real, oncard::Bool = false) = iset <= 0 ? U_M2HA : iset <= 1 ? U_PHA : oncard ? CardUnit(1f0, ACRE_TO_HA, 0f0, 1f0) : U_NONE

"The values of card `r`, in place, in the units of the model."
function metric_card!(r::KeywordRecord)
    kw = strip(r.name); v = r.values
    pct = kw == "SETSITE" && v[6] != 0f0                                           # the site index is a change in percent
    for (f, u) in get(METRIC_CARDS, kw, _NO_UNITS)
        (f <= length(v) && r.present[f]) || continue
        ((f == 5 && pct) || (v[f] < 0f0 && kw in ("FUELINIT", "FUELSOFT", "SNAGINIT"))) && continue
        v[f] = to_model(kw == "DESIGN" && f == 1 && v[f] < 0f0 ? U_PHA : u, v[f])   # DESIGN: a basal area factor, or plots per hectare
    end
    return r
end
"The same for a block that converts copies of the fields: KEYDMP shows the card as read."
metric_card!(s, kr, r::KeywordRecord) = _metric_variant(s.variant) && (_rpt_card!(s, kr, deepcopy(r)); metric_card!(r))

const _NAMESAKES = (1001, 2210, 2801)                                              # other cards of the names PRUNE (rust), WINDTHR (beetle), MORTMULT (climate)

"Parameter => unit of activity `code` with the parameters `p`."
function activity_units(code::Int, p::AbstractVector{Float32})::Vector{Pair{Int,CardUnit}}
    code in _NAMESAKES && return _NO_UNITS
    code == 237 && return [1 => U_CM, 2 => U_CM, 5 => U_CM, 6 => qfa_unit(length(p) >= 7 ? p[7] : 0f0)]
    o = code in _CARD_NODATE ? 0 : 1; pct = code == 120 && length(p) >= 5 && p[5] != 0f0
    return [f - o => u for (f, u) in get(METRIC_CARDS, strip(_act_key(true, code)[2]), _NO_UNITS) if f > o && !(pct && f == 5)]
end

"The values of PARMS( ) and of an `.es2` file, as FVS converts them (metric/base/opfind.f, oprdat.f): by the factors of the activity list, a temperature as on the card."
function parms_to_us!(p::Vector{Float32}, code::Int)
    for (j, u) in activity_units(code, p); j <= length(p) && (p[j] = u.add == 0f0 ? p[j] * (1f0 / u.list) : to_model(u, p[j])); end
    return p
end
parms_to_us!(p::Vector{Float32}, kw::AbstractString) = parms_to_us!(p, Int(_parms_code(kw)))
