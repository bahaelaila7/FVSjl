# =============================================================================
# ppe_spatial.jl — PPE's stand locations and areas (sp la*), neighbour borders (sp nb*) and distances to a road (sp rd*):
# ppbase/src splard.f splaex.f splaar.f splads.f splalo.f spextr.f spnbrd.f spnbex.f spnbbd.f spnbed.f sprdrd.f sprdis.f.
# =============================================================================
"""One SPLARD stand location/area record (splard.f): id, X/Y location and area (−99999 = blank)."""
struct PPELocRec
    id::String
    x::Float32
    y::Float32
    area::Float32
end
"PPSPLA.F77, PPSPNB.F77, PPSPRD.F77."
mutable struct PpeSpace
    las::Vector{PPELocRec}; laord::Vector{Int}                       # AREALOCS: the records; the one of each stand (0 = none)
    nb1::Vector{String}; nb2::Vector{String}; border::Vector{Float32}  # NEIGHBOR: CNBID1 <= CNBID2, BORDER
    nbid2::Vector{Int}; nbord::Vector{Int}; edge::Vector{Float32}; keylst::Matrix{Int}; nids::Int
    rdid::Vector{String}; rddist::Vector{Float32}; rdord::Vector{Int}  # RDACCESS
end
PpeSpace() = PpeSpace(PPELocRec[], Int[], String[], String[], Float32[], Int[], Int[], Float32[], zeros(Int, 0, 2), 0, String[], Float32[], Int[])
splait!(sp::PpeSpace) = (empty!(sp.las); nothing)
spnbit!(sp::PpeSpace) = (empty!(sp.nb1); empty!(sp.nb2); empty!(sp.border); sp.nids = 0; nothing)
sprdit!(sp::PpeSpace) = (empty!(sp.rdid); empty!(sp.rddist); nothing)

_c26sort(ids) = (ix = zeros(Int, length(ids)); isempty(ids) || ppe_index_qsort!(ix, ids; lseq = true); ix)
_spf(line, c, w) = Float32(_wwpb_fnum(_wwpb_col(line, c, w), 0))
_spblank(line, c, w) = isempty(strip(_wwpb_col(line, c, w)))

# SPLARD, SPNBRD, SPRDRD: `next!()` gives the next record, or `nothing` at the end of the file. Return (NRECS, IRC):
# 0 = ended by -999, 1 = by the end of the file, 2 = too many records.
function splard!(sp::PpeSpace, scaloc::Float32, scarea::Float32, next!)
    sl = scaloc <= 0f0 ? 1f0 : scaloc; sa = scarea <= 0f0 ? 1f0 : scarea
    splait!(sp)
    while (l = next!()) !== nothing
        id = _wwpb_col(l, 1, 26)
        occursin("-999", id) && return length(sp.las), 0
        isempty(strip(id)) && continue
        length(sp.las) >= PPE_MXSTND && return length(sp.las) + 1, 2
        xy = !_spblank(l, 29, 10) && !_spblank(l, 39, 10)
        push!(sp.las, PPELocRec(id, xy ? _spf(l, 29, 10) * sl : -99999f0, xy ? _spf(l, 39, 10) * sl : -99999f0,
                                _spblank(l, 49, 10) ? -99999f0 : _spf(l, 49, 10) * sa))
    end
    return length(sp.las), 1
end
function spnbrd!(sp::PpeSpace, scale::Float32, next!)
    sc = scale <= 0f0 ? 1f0 : scale
    empty!(sp.nb1); empty!(sp.nb2); empty!(sp.border)
    while (l = next!()) !== nothing
        a = _wwpb_col(l, 1, 26); b = _wwpb_col(l, 29, 26)
        occursin("-999", a) && return length(sp.nb1), 0
        (isempty(strip(a)) || isempty(strip(b))) && continue
        length(sp.nb1) >= PPE_MXNBS && return length(sp.nb1) + 1, 2
        a <= b ? (push!(sp.nb1, a); push!(sp.nb2, b)) : (push!(sp.nb1, b); push!(sp.nb2, a))
        push!(sp.border, _spf(l, 55, 10) * sc)
    end
    return length(sp.nb1), 1
end
function sprdrd!(sp::PpeSpace, scdist::Float32, next!, stdids::Vector{String})
    sc = scdist <= 0f0 ? 1f0 : scdist
    have = Set(stdids); empty!(sp.rdid); empty!(sp.rddist); irc = 1
    while (l = next!()) !== nothing
        id = _wwpb_col(l, 1, 26)
        occursin("-999", id) && (irc = 0; break)
        isempty(strip(id)) && continue
        (isempty(stdids) || id in have) || continue
        length(sp.rdid) >= PPE_MXSTND && return length(sp.rdid) + 1, 2
        push!(sp.rdid, id); push!(sp.rddist, _spblank(l, 30, 10) ? -99999f0 : _spf(l, 30, 10) * sc)
    end
    sp.rdord = _c26sort(sp.rdid)
    return length(sp.rdid), irc
end

"SPRDIS: the distance of a stand to a road, or `nothing`."
function sprdis(sp::PpeSpace, id::String)::Union{Nothing,Float32}
    isempty(sp.rdid) && return nothing
    ip = ppe_spbsrx(sp.rdid, sp.rdord, id)
    return ip > 0 ? sp.rddist[sp.rdord[ip]] : nothing
end

# SPLAEX / SPEXTR: LAORD, the location record of each stand (the last one read for an id). Returns IRC: 0 = every stand has one.
function ppe_splaex!(sp::PpeSpace, ids::Vector{String}, isrt::Vector{Int})::Int
    isempty(sp.las) && return 2
    isempty(ids) && return 3
    rec = Dict{String,Int}()
    for (i, l) in enumerate(sp.las); rec[l.id] = i; end
    sp.laord = Int[get(rec, id, 0) for id in ids]
    return any(==(0), sp.laord) ? 1 : 0
end
"SPLAAR: the area of stand `i`, or `nothing`."
function ppe_splaar(sp::PpeSpace, i::Int)::Union{Nothing,Float32}
    (i <= length(sp.laord) && sp.laord[i] != 0) || return nothing
    a = sp.las[sp.laord[i]].area
    return a == -99999f0 ? nothing : a
end
# SPLADS. `I.LE.NLAS` compares a stand number with the number of location records: stands past it have no distance.
function ppe_splads(sp::PpeSpace, i::Int, j::Int)::Union{Nothing,Float32}
    (i <= length(sp.las) && i <= length(sp.laord) && sp.laord[i] != 0 && j <= length(sp.laord) && sp.laord[j] != 0) || return nothing
    a = sp.las[sp.laord[i]]; b = sp.las[sp.laord[j]]
    (a.x == -99999f0 || b.x == -99999f0) && return nothing
    x = a.x - b.x; y = a.y - b.y
    return sqrt(x * x + y * y)
end

# SPNBEX: for the stands of the run, the neighbour records (NBID2, KEYLST) and the length of all borders (EDGE). Returns IRC.
function ppe_spnbex!(sp::PpeSpace, ids::Vector{String}, isrt::Vector{Int})::Int
    nn = length(sp.nb1); nc = length(ids)
    nn <= 0 && return 1
    nc <= 0 && return 3
    n2 = zeros(Int, nn); edge = zeros(Float32, nc); key = zeros(Int, nc, 2)
    ord = _c26sort(sp.nb2)
    j = 1
    for i in 1:nc                                                      # (records past the last stand keep NBID2 = 0)
        t = ids[isrt[i]]
        (i > 1 && t == ids[isrt[i-1]]) && continue
        while j <= nn && t >= sp.nb2[ord[j]]
            n2[ord[j]] = t == sp.nb2[ord[j]] ? isrt[i] : 0
            j += 1
        end
        j > nn && break
    end
    ppe_index_qsort!(ord, sp.nb1; lseq = false)
    for i in 1:nn; n2[i] > 0 && (edge[n2[i]] += sp.border[i]); end
    j = 1
    for i in 1:nc
        t = ids[isrt[i]]
        (i > 1 && t == ids[isrt[i-1]]) && (edge[isrt[i]] = edge[isrt[i-1]]; continue)
        while j <= nn && t >= sp.nb1[ord[j]]
            t == sp.nb1[ord[j]] && (edge[isrt[i]] += sp.border[ord[j]])
            j += 1
        end
        j > nn && break
    end
    k = 0
    for ii in 1:nc
        id = isrt[ii]
        if k > 0
            if ids[id] == ids[isrt[ii-k]]                              # a replication: points to the first of them
                key[id, 1] = PPE_MXNBS; key[id, 2] = -isrt[ii-k]; k += 1
                continue
            end
        else
            k = 1
        end
        ip = ppe_spbsrx(sp.nb1, ord, ids[id])
        if ip > 0
            while ip > 1 && sp.nb1[ord[ip-1]] == ids[id]; ip -= 1; end
            i = 0
            while ip + i <= nn && sp.nb1[ord[ip+i]] == ids[id]; i += 1; end
            key[id, 1] = ip; key[id, 2] = ip + i - 1
        else
            key[id, 1] = PPE_MXNBS; key[id, 2] = 0
        end
    end
    for id in 1:nc-1                                                   # several borders with one neighbour become one
        a, b = key[id, 1], key[id, 2]
        (a >= PPE_MXNBS || a == b) && continue
        for j in a:b-1
            ip = n2[ord[j]]; ip == 0 && continue
            for i in j+1:b
                n2[ord[i]] == ip || continue
                n2[ord[i]] = 0
                sp.border[ord[j]] += sp.border[ord[i]]; sp.border[ord[i]] = 0f0
            end
        end
    end
    sp.nbid2 = n2; sp.nbord = ord; sp.edge = edge; sp.keylst = key; sp.nids = nc
    return 0
end
"SPNBBD: the border two stands share, or `nothing` (0 for the same stand counts as none)."
function ppe_spnbbd(sp::PpeSpace, ii::Int, jj::Int)::Union{Nothing,Float32}
    sp.nids <= 0 && return nothing
    i = sp.keylst[ii, 2] < 0 ? -sp.keylst[ii, 2] : ii
    j = sp.keylst[jj, 2] < 0 ? -sp.keylst[jj, 2] : jj
    i == j && return nothing
    l, m = sp.keylst[i, 1] <= sp.keylst[j, 1] ? (i, j) : (j, i)
    for k in sp.keylst[l, 1]:sp.keylst[l, 2]
        m == sp.nbid2[sp.nbord[k]] && return sp.border[sp.nbord[k]]
    end
    return nothing
end
"SPNBED: the length of a stand's borders, or `nothing`."
ppe_spnbed(sp::PpeSpace, i::Int)::Union{Nothing,Float32} = i > sp.nids ? nothing : sp.edge[i]
