# fire/fmshrub.jl — the California-variant "poor man's shrub model" (ws/fmshrub.f, built into FVSnc/ws/ca/oc).
#
# FMCFMD calls FMSHRUB(IYR,FMD) right after FMDYN (nc/fmcfmd.f:369, ws/fmcfmd.f:413, ca/oc fmcfmd.f:392). When a cycle's
# FMCBA canopy-cover drop CCCHNG (ca/fmcba.f:515-520) reaches CCCRIT (10, {ca,nc,ws,oc}/fmvinit.f) and the selection moves
# from FM8/9 (previous call, no 5/26) to one containing FM5 or FM26, the switch to the brush model is delayed: FM5 weight
# returns to 8/9 (by the stored PRV8:PRV9 ratio) over 5 years, FM26 goes 8/9 → 5 over 5 years and 5 → 26 over 15. FVS calls
# FMCFMD once per FMMAIN (FMBURN's FMCFMD3, fmburn.f:246) plus once more after a burn (fmmain.f:189-190), so jl drives it
# with an explicit (year, phase): phase 1 = the FMBURN-time selection, phase 2 = the post-burn one. A repeated jl selection
# for the same (year, phase) returns the cached result without advancing the state.

@inline fmshrub_variant(v) = v isa Klamath || v isa WestSierra || v isa CentralCalifornia || v isa OregonCoast

const _SHR_XV1 = Float32[0f0, 5f0]
const _SHR_XV2 = Float32[5f0, 15f0]
const _SHR_YV  = Float32[1f0, 0f0]
const _SHR_CCCRIT = 10f0                    # CCCRIT ({ca,nc,ws,oc}/fmvinit.f)

"""
    fmshrub!(s, year, phase, models; ldynfm) -> models

Apply FMSHRUB to FMDYN's (model, weight) list (heaviest first, ≤ 4 entries). Phase 1 first computes CCCHNG from the PERCOV
the previous FMCBA left (OPERCOV) and the current one, `X > 1 ? -100·(PERCOV − X)/X : 0` (ca/fmcba.f:515-520).
"""
function fmshrub!(s::StandState, year::Integer, phase::Integer, models::Vector{Tuple{Int,Float32}}; ldynfm::Bool = true)
    fs = s.fire; st = fs.shrub
    key = (Int32(year), Int8(phase))
    st.key == key && return copy(st.cache)
    if phase == 1
        x = st.prev_percov
        st.ccchng = x > 1f0 ? -100f0 * (fs.percov - x) / x : 0f0
        st.prev_percov = fs.percov
    end
    mx = 5
    fmod = zeros(Int, mx); fwt = zeros(Float32, mx)
    for (k, (m, w)) in enumerate(models)
        k > mx && break
        fmod[k] = m; fwt[k] = w
    end
    l89 = false; l5 = false; l26 = false; l526 = false
    i5 = 0; i8 = 0; i9 = 0; i26 = 0
    for i in 1:mx
        fmod[i] == 5  && (l5 = true; l526 = true; i5 = i)
        fmod[i] == 8  && (l89 = true; i8 = i)
        fmod[i] == 9  && (l89 = true; i9 = i)
        fmod[i] == 26 && (l26 = true; l526 = true; i26 = i)
    end
    if st.ccchng >= _SHR_CCCRIT && st.lprv89 && l526           # fmshrub.f:102-105
        st.fm89yr = Int32(year); st.latshrb = true
    end
    st.lprv89 = l89 && !l526                                   # fmshrub.f:109-113
    if st.lprv89
        i8 > 0 && (st.prv8 = fwt[i8])
        i9 > 0 && (st.prv9 = fwt[i9])
    end
    out = models
    if st.latshrb                                              # fmshrub.f:117-282
        fwt5 = 0f0; fwt8 = 0f0; fwt9 = 0f0
        r8 = st.prv8 / (st.prv8 + st.prv9); r9 = 1f0 - r8
        jyr = Int(year) - Int(st.fm89yr)
        if l5
            x = algslp(Float32(max(min(jyr, 5), 0)), _SHR_XV1, _SHR_YV)
            fwt8 = fwt8 + (fwt[i5] * x * r8)
            fwt9 = fwt9 + (fwt[i5] * x * r9)
            fwt[i5] = fwt[i5] - (fwt[i5] * x)
        end
        if l26
            if jyr <= 5
                x = algslp(Float32(max(min(jyr, 5), 0)), _SHR_XV1, _SHR_YV)
                fwt8 = fwt8 + (fwt[i26] * x * r8)
                fwt9 = fwt9 + (fwt[i26] * x * r9)
                fwt5 = fwt5 + (fwt[i26] * (1f0 - x))
                fwt[i26] = 0f0
            else
                x = algslp(Float32(max(min(jyr, 15), 0)), _SHR_XV2, _SHR_YV)
                fwt5 = fwt5 + (fwt[i26] * x)
                fwt[i26] = fwt[i26] - (fwt[i26] * x)
            end
        end
        i5 != 0 && (fwt[i5] += fwt5; fwt5 = 0f0)
        i8 != 0 && (fwt[i8] += fwt8; fwt8 = 0f0)
        i9 != 0 && (fwt[i9] += fwt9; fwt9 = 0f0)
        k = 0                                                  # compact (FMCHKFWT(K) is always true: K ≤ MXFMOD)
        for i in 1:mx
            (fmod[i] == 0 || fwt[i] == 0f0) && continue
            k += 1
            if i != k
                fmod[k] = fmod[i]; fwt[k] = fwt[i]; fmod[i] = 0; fwt[i] = 0f0
            end
        end
        fmod2 = zeros(Int, mx + 3); fwt2 = zeros(Float32, mx + 3)
        fmod2[1:mx] .= fmod; fwt2[1:mx] .= fwt
        fwt5 > 0f0 && (fmod2[mx + 1] = 5; fwt2[mx + 1] = fwt5)
        fwt8 > 0f0 && (fmod2[mx + 2] = 8; fwt2[mx + 2] = fwt8)
        fwt9 > 0f0 && (fmod2[mx + 3] = 9; fwt2[mx + 3] = fwt9)
        indx = zeros(Int32, mx + 3)
        rdpsrt!(mx + 3, fwt2, indx, true)                      # sort by weight; the last 3 are dropped
        for i in 1:mx
            fmod[i] = fmod2[indx[i]]; fwt[i] = fwt2[indx[i]]
        end
        xs = 0f0                                               # the FMDYN tail copy (fmshrub.f:221-271)
        for i in 1:4; xs = xs + fwt[i]; end
        if xs > 1f-6
            for i in 1:4; fwt[i] = fwt[i] / xs; end
            fmod[5] = 0; fwt[5] = 0f0
        end
        out = Tuple{Int,Float32}[]
        if !(fwt[1] > 1f-6)
            push!(out, (8, 1f0)); rcdset!(s, 2)
        else
            for i in 1:min(mx, 4)
                fwt[i] <= 1f-6 && break
                push!(out, (fmod[i], fwt[i]))
            end
        end
        ldynfm || (out = [(out[1][1], 1f0)])
        (st.latshrb && (fwt5 + fwt8 + fwt9) <= 0f0) && (st.latshrb = false)
    end
    st.key = key; st.cache = copy(out)
    return out
end
