# =============================================================================
# species_translation.jl — unknown-species translation (SPCTRN)
#
# Ported from: base/spctrn.f  (the 562-row ASPT crosswalk table).
#
# When a tree's species code isn't one of the variant's own codes, FVS maps it to
# the nearest variant species via this crosswalk: columns are
#   (alpha, FIA, PLANTS, CS-target, LS-target, NE-target, SN-target).
# The 562-row table now lives in data/southern/species_translation.csv and is loaded
# into `coef.translation::Vector{NTuple{7,String}}`. The variant picks its own target
# column (spctrn_column) and "other" catch-all species (other_species), so the table
# is shared and the engine stays variant-agnostic (requirement #10).
# =============================================================================

"Column of the translation table holding this variant's target code (1=alpha…7=SN)."
function spctrn_column end

"This variant's catch-all 'other' species index."
function other_species end

spctrn_column(::Southern) = 7
other_species(::Southern) = Int32(90)        # OT (other)

"""
    translate_species(code, variant, sp, coef) -> (index::Int32, format::Int32)

Map an unrecognized species `code` to a variant species index via the SPCTRN
crosswalk in `coef.translation`. `format` is 1=alpha, 2=FIA, 3=PLANTS (the column
the code matched). Pure. Ported from spctrn.f.
"""
function translate_species(code::AbstractString, variant::AbstractVariant,
                           sp::SpeciesData, coef::SpeciesCoefficients)
    idx, fmt = _spctrn(code, variant, sp, coef)
    return (idx == 0 ? other_species(variant) : idx, fmt)       # vie/spctrn.f:1359 IF(ISPC1.EQ.0)ISPC1=MAXSP
end

# SPCTRN up to label 300: the index is 0 when the crosswalk's target is not one of the variant's species. Only OP has such targets: its
# column 21 says WA (FIA 352, 360, PLANTS M) and PB (FIA 370, 375, 378), which are PN codes. The code format belongs to the species taken
# instead, MAXSP; vie/spctrn.f:1354 stores it as JSPIN(0), which is ITYPE in COMMON /PLOT/ (docs/patches/unapplied_spctrn_jspin_zero.patch;
# fvs-modern PR 20 raised the missing guard).
function _spctrn(code::AbstractString, variant::AbstractVariant, sp::SpeciesData, coef::SpeciesCoefficients)
    c   = rstrip(code)
    col = spctrn_column(variant)
    target = "XX"
    fmt = Int32(3)
    for row in coef.translation
        a = rstrip(row[1]); f = rstrip(row[2]); p = rstrip(row[3])
        if !isempty(a) && c == a
            fmt = Int32(1); target = row[col]; break
        elseif !isempty(f) && c == f
            fmt = Int32(2); target = row[col]; break
        elseif !isempty(p) && c == p
            fmt = Int32(3); target = row[col]; break
        end
    end
    rstrip(target) == "XX" && return (other_species(variant), fmt)
    # find target (first 2 chars) in the variant species class codes (spctrn.f:48)
    t2 = rstrip(target)
    for j in 1:MAXSP
        cc = sp.class_codes[j, 1]
        if length(cc) >= 2 && t2 == cc[1:2]
            return (Int32(j), fmt)
        end
    end
    return (Int32(0), fmt)
end

"""
    same_fia(code, fia) -> Bool

Whether `code` is the FIA code `fia` of a species. The tables here hold it without the leading zeros of FIAJSP (blkdat.f), and a tree file may
do so too: "19" and "019" are the same species. (FVS compares the text and reads "19" in a tree file as other species.)
"""
same_fia(code::AbstractString, fia::AbstractString) = code == fia ||
    (!isempty(code) && !isempty(fia) && all(isdigit, code) && all(isdigit, fia) && lstrip(code, '0') == lstrip(fia, '0'))

"""
    resolve_species(code, variant, sp, coef) -> (index::Int32, format::Int32)

Resolve a raw tree-record species code to a species index: first try a direct
match against the variant's own alpha/FIA/PLANTS codes, then fall back to the
SPCTRN crosswalk. Ported from intree.f:240-263.
"""
function resolve_species(code::AbstractString, variant::AbstractVariant,
                         sp::SpeciesData, coef::SpeciesCoefficients)
    c = uppercase(strip(code))
    # base/intree.f reads a blank as OT; metric/base/intree.f:237-252 does not. In ON it is then species 44 (CH), the first one without a
    # FIA code; BC has a code of each kind for every species, and SPCTRN gives what it gives for OT.
    isempty(c) && !(variant isa Ontario) && (c = "OT")
    @inbounds for j in 1:MAXSP
        strip(sp.alpha[j]) == "__" && continue       # an unused slot: JSP, FIAJSP and PLNJSP are blank (pn,wc/blkdat.f)
        strip(coef.code_alpha[j]) == c && return (Int32(j), Int32(1))         # JSP, which SPCODES changes
        same_fia(c, strip(sp.fia[j])) && return (Int32(j), Int32(2))
        strip(sp.plants[j]) == c && return (Int32(j), Int32(3))
    end
    return translate_species(c, variant, sp, coef)
end
