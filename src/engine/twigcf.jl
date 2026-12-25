# =============================================================================
# TWIGCF — the TWIGS cubic volumes behind fvsvol.f's OCFVOL entry for CS/LS/NE (vvolume/twigcf.f).
#
# Reachable ONLY from FFE: fire/base/fmsvol.f:137-139 sends METHC 5 (DVEE) and 8 to OCFVOL instead of NATCRS, with
# IT = 0. The base volumes never reach it: vols.f calls NATCRS for METHC 5 in CS/LS/NE, and VOLUME/BFVOLUME remap the
# deprecated method 8 to 6 at read time (vbase/initre.f:1800-1809 FVS48 / :1970-1980 FVS47), so OBFVOL/TWIGBF are dead.
#
# FVS BUG (docs/FVS_SOURCE_BUGS.md "OCFVOL IMC(0)"): OCFVOL and TWIGCF index IMC(IT) with the FFE's IT = 0. IMC(0)
# is one element before IMC(1) — in COMMON /ARRAYS/ that is IDTREE(MAXTRE), the id of the first inventory dead record
# read (or 0, or the id of a live record filed in slot MAXTRE). Emulated: `ocfvol_imc0`.
# =============================================================================

# Per-species coefficient rows (verbatim twigcf.f DATA, data/<variant>/twigcf.csv), columns in file order.
function _twig_load(dir::String)
    path = joinpath(@__DIR__, "..", "..", "data", dir, "twigcf.csv")
    rows = Vector{Vector{Float32}}()
    for line in eachline(path)
        (startswith(line, "#") || startswith(line, "isp")) && continue
        f = split(strip(line), ',')
        push!(rows, [parse(Float32, x) for x in f[2:end]])
    end
    return rows
end
const _TWIGCF_CS = _twig_load("centralstates")   # CSA1..4, CSB1..4, CSC1..4 (96)
const _TWIGCF_LS = _twig_load("lakestates")      # LSA1..4, LSB1..4, LSC1 (68)
const _TWIGCF_NE = _twig_load("northeast")       # BHB1..3, NECF1..6, SHB1..3 (108)

"""
    twigcf(v, sp, h, d, imc, si, bfmind, topd, bftopd) -> (vn, vm)

vvolume/twigcf.f for variant `v` (CS/LS/NE), species index `sp`, IMC value `imc` and SITEAR `si`. REAL*4 throughout;
`**` with an array-element exponent is powf, EXP is expf.
"""
function twigcf(v, sp::Int, h::Float32, d::Float32, imc::Integer, si::Float32,
                bfmind::Float32, topd::Float32, bftopd::Float32)
    vn = 0f0; vm = 0f0
    if v isa CentralStates
        c = _TWIGCF_CS[sp]
        d1, d2, d3, d4 = imc == 1 ? (c[1], c[2], c[3], c[4]) : (c[9], c[10], c[11], c[12])
        vn = d1 * powf(si, d2) * (1f0 - fexp(-1f0 * d3 * powf(d, d4)))
        if !(imc > 1 || d < bfmind)
            vm = c[5] * powf(si, c[6]) * (1f0 - fexp(-1f0 * c[7] * powf(d, c[8])))
        end
    elseif v isa LakeStates
        c = _TWIGCF_LS[sp]
        vn = c[1] * powf(si, c[2]) * powf(1f0 - fexp(-1f0 * c[3] * d), c[4])
        imc == 2 && (vn = c[9] * vn)
        if !(imc > 1 || d < bfmind)
            vm = c[5] * powf(si, c[6]) * powf(1f0 - fexp(-1f0 * c[7] * d), c[8])
        end
    elseif v isa Northeast
        c = _TWIGCF_NE[sp]
        bh = c[1] * powf(si, c[2]) * (1f0 - fexp(-1f0 * (c[3] * (d - topd))))
        if bh > 0f0                                                     # twigcf.f `IF(BH .LE. 0.0) GOTO 300`
            vn = c[4] + c[5] * powf(d, c[6]) + c[7] * powf(d, c[8]) * powf(bh, c[9])
            if !(d < bfmind || imc != 1)
                sh = c[10] * powf(si, c[11]) * (1f0 - fexp(-1f0 * (c[12] * (d - bftopd))))
                vm = c[4] + c[5] * powf(d, c[6]) + c[7] * powf(d, c[8]) * powf(sh, c[9])
            end
        end
    end
    return vn, vm
end

# IMC(0) = IDTREE(MAXTRE) (see header): the live record in slot MAXTRE when the list is full, else the stored id.
@inline function ocfvol_imc0(s::StandState)::Int32
    t = s.trees; mx = variant_maxtre(s.variant)
    return t.n >= mx ? t.tree_id[mx] : s.control.idtree_maxtre
end

"""
    ocfvol_r9(s, sp, d, h) -> (vn, vm)

fvsvol.f ENTRY OCFVOL, CASE ('CS','LS','NE') with IT = 0 (fmsvol.f): VN = VM = 0 when IMC(0) ≥ 3 or D < DBHMIN, else
TWIGCF; then VN, VM ≤ 0 ⇒ 0 (CTKFLG = VN > 0) and VMAX = VN.
"""
function ocfvol_r9(s::StandState, sp::Integer, d::Float32, h::Float32)
    md = s.control
    imc = ocfvol_imc0(s)
    vn = 0f0; vm = 0f0
    if !(imc >= 3 || d < md.sp_dbh_min[sp])
        vn, vm = twigcf(s.variant, Int(sp), h, d, imc, s.plot.sp_site_index[sp],
                        md.sp_bf_dbhmin[sp], md.sp_top_diam[sp], md.sp_bf_topd[sp])
    end
    vn <= 0f0 && (vn = 0f0)
    vm <= 0f0 && (vm = 0f0)
    return vn, vm
end
