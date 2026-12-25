# IE MISTOE (dwarf mistletoe) effect coefficients — transcribed from mistoe/misintie.f DATA
# (the "Interior Empire" NI/KT/EM init). These are the EFFECT tables only; the infection (misinf.f) +
# spread (mistoe.f) subsystem is a separate port. IE has NO height-growth reduction from DM (AHGP all 1.0),
# so IE MISTOE affects only diameter growth (IE_MIS_DGP) and mortality (IE_MIS_PMC).
#
# DMR = dwarf-mistletoe rating 0..6 per tree (IMIST). Affected species (MISFIT): sp2 WL(larch), 3 DF,
# 7 LP, 10 PP, 12 WB, 13 LM. WB/LM reuse LP's curves; WL reuses DF's.

# MISFIT — 1 if species is DM-affected (mistoe/misintie.f AFIT)
const IE_MIS_FIT = Int32[0, 1, 1, 0, 0, 0, 1, 0, 0, 1, 0, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]

# DGPDMR — diameter-growth MULTIPLIER by species (col) × DMR 0..6 (row). Access IE_MIS_DGP[DMR+1, sp].
# (misintie.f ADGP(MAXSP,7); flat is per-species DMR-fastest ⇒ reshape 7×23 column-major.)
const IE_MIS_DGP = reshape(Float32[
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,          # sp1
    1.0,0.94,0.92,0.88,0.84,0.58,0.54,    # sp2 WL/larch
    1.0,0.98,0.97,0.85,0.80,0.52,0.44,    # sp3 DF
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,          # sp4
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,          # sp5
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,          # sp6
    1.0,1.0,1.0,1.0,0.94,0.80,0.59,       # sp7 LP
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,          # sp8
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,          # sp9
    1.0,1.0,1.0,0.98,0.86,0.73,0.50,      # sp10 PP
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,          # sp11
    1.0,1.0,1.0,1.0,0.94,0.80,0.59,       # sp12 WB (=LP)
    1.0,1.0,1.0,1.0,0.94,0.80,0.59,       # sp13 LM (=LP)
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,          # sp14
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,          # sp15
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,          # sp16
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,          # sp17
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,          # sp18
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,          # sp19
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,          # sp20
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,          # sp21
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,          # sp22
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,          # sp23
], 7, 23)

# PMCSP — DM-mortality coefficients, 3 per species (misintie.f APMC). Access IE_MIS_PMC[1:3, sp].
const IE_MIS_PMC = reshape(Float32[
    0.0,0.0,0.0,                          # sp1
    0.01319,-0.01627,0.00822,             # sp2 WL (=DF)
    0.01319,-0.01627,0.00822,             # sp3 DF
    0.0,0.0,0.0,                          # sp4
    0.0,0.0,0.0,                          # sp5
    0.0,0.0,0.0,                          # sp6
    0.00112,0.02170,-0.00171,             # sp7 LP
    0.0,0.0,0.0,                          # sp8
    0.0,0.0,0.0,                          # sp9
    0.00681,-0.00580,0.00935,             # sp10 PP
    0.0,0.0,0.0,                          # sp11
    0.00112,0.02170,-0.00171,             # sp12 WB (=LP)
    0.00112,0.02170,-0.00171,             # sp13 LM (=LP)
    0.0,0.0,0.0, 0.0,0.0,0.0, 0.0,0.0,0.0, 0.0,0.0,0.0, 0.0,0.0,0.0,   # sp14-18
    0.0,0.0,0.0, 0.0,0.0,0.0, 0.0,0.0,0.0, 0.0,0.0,0.0, 0.0,0.0,0.0,   # sp19-23
], 3, 23)

# ---------------------------------------------------------------------------
# UTAH 24-species mistletoe tables (misintut.f AFIT/ADGP/APMC). UT's species order
# DIFFERS from IE — DF(3)/LP(7)/PP(10) align, but UT's pinyon/woodland hosts PI(11)/
# PM(14)/GB(17) sit at UT-specific indices absent from the IE table. jl previously
# applied the IE table to UT ⇒ UT pinyon (FIA133→sp14) got mortality-rate 0 while live
# kills it (misintut.f AFIT(14)=1, surrogate LP coefficients) ⇒ UT over-grew mistletoe
# stands. LP=(.00112,.02170,-.00171) DF=(.01319,-.01627,.00822) GF/WF=(0,.00159,.00508)
# PP=(.00681,-.00580,.00935). Surrogates per misintut.f comments (PM→LP, GB→PP, …).
const UT_MIS_FIT = Int32[1,1,1,1,1,0,1,1,1,1, 1,0,0,1,0,0,1,0,0,0, 0,0,0,0]
const UT_MIS_PMC = reshape(Float32[
    0.00112,0.02170,-0.00171,   # 1 WB(LP)
    0.00112,0.02170,-0.00171,   # 2 LM(LP)
    0.01319,-0.01627,0.00822,   # 3 DF
    0.0,0.00159,0.00508,        # 4 WF(GF)
    0.00681,-0.00580,0.00935,   # 5 BS(PP)
    0.0,0.0,0.0,                # 6 AS
    0.00112,0.02170,-0.00171,   # 7 LP
    0.01319,-0.01627,0.00822,   # 8 ES(DF)
    0.0,0.00159,0.00508,        # 9 AF(GF)
    0.00681,-0.00580,0.00935,   # 10 PP
    0.00112,0.02170,-0.00171,   # 11 PI(LP)
    0.0,0.0,0.0,                # 12 WJ
    0.0,0.0,0.0,                # 13 GO
    0.00112,0.02170,-0.00171,   # 14 PM(LP)
    0.0,0.0,0.0,                # 15 RM
    0.0,0.0,0.0,                # 16 UJ
    0.00681,-0.00580,0.00935,   # 17 GB(PP)
    0.0,0.0,0.0, 0.0,0.0,0.0, 0.0,0.0,0.0,   # 18 NC, 19 FC, 20 MC
    0.0,0.0,0.0, 0.0,0.0,0.0, 0.0,0.0,0.0, 0.0,0.0,0.0,   # 21 BI, 22 BE, 23 OS, 24 OH
], 3, 24)
const UT_MIS_DGP = reshape(Float32[
    1.0,1.0,1.0,1.0,0.94,0.80,0.59,   # 1 WB(LP)
    1.0,1.0,1.0,1.0,0.94,0.80,0.59,   # 2 LM(LP)
    1.0,0.98,0.97,0.85,0.80,0.52,0.44,# 3 DF
    1.0,1.0,1.0,0.98,0.95,0.70,0.50,  # 4 WF(GF)
    1.0,1.0,1.0,0.98,0.86,0.73,0.50,  # 5 BS(PP)
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,      # 6 AS
    1.0,1.0,1.0,1.0,0.94,0.80,0.59,   # 7 LP
    1.0,0.98,0.97,0.85,0.80,0.52,0.44,# 8 ES(DF)
    1.0,1.0,1.0,0.98,0.95,0.70,0.50,  # 9 AF(GF)
    1.0,1.0,1.0,0.98,0.86,0.73,0.50,  # 10 PP
    1.0,1.0,1.0,1.0,0.94,0.80,0.59,   # 11 PI(LP)
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,      # 12 WJ
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,      # 13 GO
    1.0,1.0,1.0,1.0,0.94,0.80,0.59,   # 14 PM(LP)
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,      # 15 RM
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,      # 16 UJ
    1.0,1.0,1.0,0.98,0.86,0.73,0.50,  # 17 GB(PP)
    1.0,1.0,1.0,1.0,1.0,1.0,1.0, 1.0,1.0,1.0,1.0,1.0,1.0,1.0, 1.0,1.0,1.0,1.0,1.0,1.0,1.0,  # 18-20
    1.0,1.0,1.0,1.0,1.0,1.0,1.0, 1.0,1.0,1.0,1.0,1.0,1.0,1.0, 1.0,1.0,1.0,1.0,1.0,1.0,1.0, 1.0,1.0,1.0,1.0,1.0,1.0,1.0,  # 21-24
], 7, 24)

# ---------------------------------------------------------------------------
# EM/KT/BM/TT/CI per-variant mistletoe tables — parser-extracted verbatim from each
# misint{v}.f (AFIT/ADGP/APMC), Julia-normalized floats. Each variant's species ORDER
# differs; DF/LP/PP align with IE (validated) but variant-specific hosts (white pine,
# grand fir, woodland) need their own coef. Extraction verified against IE/UT.
const EM_MIS_FIT = Int32[1, 0, 1, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
const EM_MIS_PMC = reshape(Float32[
    0.00112, 0.02170, -0.00171,
    0.0, 0.0, 0.0,
    0.01319, -0.01627, 0.00822,
    0.00112, 0.02170, -0.00171,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.00112, 0.02170, -0.00171,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0
], 3, 19)
const EM_MIS_DGP = reshape(Float32[
    1.0, 1.0, 1.0, 1.0, 0.94, 0.80, 0.59,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 0.98, 0.97, 0.85, 0.80, 0.52, 0.44,
    1.0, 1.0, 1.0, 1.0, 0.94, 0.80, 0.59,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 0.94, 0.80, 0.59,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0
], 7, 19)

const KT_MIS_FIT = Int32[0, 1, 1, 0, 0, 0, 1, 0, 0, 1, 0]
const KT_MIS_PMC = reshape(Float32[
    0.0, 0.0, 0.0,
    0.01319, -0.01627, 0.00822,
    0.01319, -0.01627, 0.00822,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.00112, 0.02170, -0.00171,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.00681, -0.00580, 0.00935,
    0.0, 0.0, 0.0
], 3, 11)
const KT_MIS_DGP = reshape(Float32[
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 0.94, 0.92, 0.88, 0.84, 0.58, 0.54,
    1.0, 0.98, 0.97, 0.85, 0.80, 0.52, 0.44,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 0.94, 0.80, 0.59,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 0.98, 0.86, 0.73, 0.50,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0
], 7, 11)

const BM_MIS_FIT = Int32[0, 1, 1, 0, 0, 0, 1, 0, 0, 1, 1, 1, 0, 0, 0, 0, 0, 0]
const BM_MIS_PMC = reshape(Float32[
    0.0, 0.0, 0.0,
    0.01319, -0.01627, 0.00822,
    0.01319, -0.01627, 0.00822,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.00112, 0.02170, -0.00171,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.00681, -0.00580, 0.00935,
    0.00112, 0.02170, -0.00171,
    0.00112, 0.02170, -0.00171,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0
], 3, 18)
const BM_MIS_DGP = reshape(Float32[
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 0.94, 0.92, 0.88, 0.84, 0.58, 0.54,
    1.0, 0.98, 0.97, 0.85, 0.80, 0.52, 0.44,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 0.94, 0.80, 0.59,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 0.98, 0.86, 0.73, 0.50,
    1.0, 1.0, 1.0, 1.0, 0.94, 0.80, 0.59,
    1.0, 1.0, 1.0, 1.0, 0.94, 0.80, 0.59,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0
], 7, 18)

const TT_MIS_FIT = Int32[1, 1, 1, 1, 1, 0, 1, 0, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0]
const TT_MIS_PMC = reshape(Float32[
    0.00112, 0.02170, -0.00171,
    0.00112, 0.02170, -0.00171,
    0.01319, -0.01627, 0.00822,
    0.00112, 0.02170, -0.00171,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.00112, 0.02170, -0.00171,
    0.0, 0.0, 0.0,
    0.0, 0.00159, 0.00508,
    0.00681, -0.00580, 0.00935,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0
], 3, 18)
const TT_MIS_DGP = reshape(Float32[
    1.0, 1.0, 1.0, 1.0, 0.94, 0.80, 0.59,
    1.0, 1.0, 1.0, 1.0, 0.94, 0.80, 0.59,
    1.0, 0.98, 0.97, 0.85, 0.80, 0.52, 0.44,
    1.0, 1.0, 1.0, 1.0, 0.94, 0.80, 0.59,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 0.94, 0.80, 0.59,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 0.98, 0.95, 0.70, 0.50,
    1.0, 1.0, 1.0, 0.98, 0.86, 0.73, 0.50,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0
], 7, 18)

const CI_MIS_FIT = Int32[1, 1, 1, 1, 0, 0, 1, 0, 1, 1, 1, 0, 0, 0, 0, 1, 0, 0, 0]
const CI_MIS_PMC = reshape(Float32[
    0.00112, 0.02170, -0.00171,
    0.01319, -0.01627, 0.00822,
    0.01319, -0.01627, 0.00822,
    0.0, 0.00159, 0.00508,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.00112, 0.02170, -0.00171,
    0.0, 0.0, 0.0,
    0.0, 0.00159, 0.00508,
    0.00681, -0.00580, 0.00935,
    0.00112, 0.02170, -0.00171,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.00112, 0.02170, -0.00171,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0
], 3, 19)
const CI_MIS_DGP = reshape(Float32[
    1.0, 1.0, 1.0, 1.0, 0.94, 0.80, 0.59,
    1.0, 0.94, 0.92, 0.88, 0.84, 0.58, 0.54,
    1.0, 0.98, 0.97, 0.85, 0.80, 0.52, 0.44,
    1.0, 1.0, 1.0, 0.98, 0.95, 0.70, 0.50,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 0.94, 0.80, 0.59,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 0.98, 0.95, 0.70, 0.50,
    1.0, 1.0, 1.0, 0.98, 0.86, 0.73, 0.50,
    1.0, 1.0, 1.0, 1.0, 0.94, 0.80, 0.59,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 0.94, 0.80, 0.59,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0
], 7, 19)

# wc/misintwc.f (mistoe/misintwc.f:79-83 AFIT, :99-138 ADGP, :201-240 APMC; AHGP all 1.0 = inert). MAXSP=39.
const WC_MIS_FIT = Int32[1, 1, 1, 1, 1, 0, 1, 0, 0, 0, 1, 0, 0, 1, 1, 1, 0, 0, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]
const WC_MIS_PMC = reshape(Float32[
    0.0, 0.00159, 0.00508,
    0.0, 0.00159, 0.00508,
    0.0, 0.00159, 0.00508,
    0.0, 0.00159, 0.00508,
    0.0, 0.00159, 0.00508,
    0.0, 0.0, 0.0,
    0.0, 0.00159, 0.00508,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.00112, 0.02170, -0.00171,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.00112, 0.02170, -0.00171,
    0.00681, -0.00580, 0.00935,
    0.01319, -0.01627, 0.00822,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.00681, -0.00580, 0.00935,
    0.00681, -0.00580, 0.00935,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.00112, 0.02170, -0.00171,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0
], 3, 39)
const WC_MIS_DGP = reshape(Float32[
    1.0, 1.0, 1.0, .98, .95, .70, .50,
    1.0, 1.0, 1.0, .98, .95, .70, .50,
    1.0, 1.0, 1.0, .98, .95, .70, .50,
    1.0, 1.0, 1.0, .98, .95, .70, .50,
    1.0, 1.0, 1.0, .98, .95, .70, .50,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, .98, .95, .70, .50,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, .94, .80, .59,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, .94, .80, .59,
    1.0, 1.0, 1.0, .98, .86, .73, .50,
    1.0, .98, .97, .85, .80, .52, .44,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, .94, .80, .59,
    1.0, 1.0, 1.0, .98, .86, .73, .50,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, .94, .80, .59,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0
], 7, 39)

# pn/misintpn.f AFIT/ADGP/APMC (FVSpn_buildDir/misintpn.f DATA; parsed from source). MAXSP=39, PN species order
# (SS at 6). AHGP all 1.0 = inert. Same base MISTOE/MISMRT drivers as WC (mistoe.f/mismrt.f identical).
const PN_MIS_FIT = Int32[0, 0, 0, 1, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
const PN_MIS_PMC = reshape(Float32[
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.00159, 0.00508,
    0.0, 0.00159, 0.00508,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.00112, 0.0217, -0.00171,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.01319, -0.01627, 0.00822,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.00681, -0.0058, 0.00935,
    0.00681, -0.0058, 0.00935,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0
], 3, 39)
const PN_MIS_DGP = reshape(Float32[
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 0.98, 0.95, 0.7, 0.5,
    1.0, 1.0, 1.0, 0.98, 0.95, 0.7, 0.5,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 0.94, 0.8, 0.59,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 0.98, 0.97, 0.85, 0.8, 0.52, 0.44,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 0.82, 0.82, 0.82,
    1.0, 1.0, 1.0, 0.98, 0.86, 0.73, 0.5,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0
], 7, 39)

# ec/misintec.f (MISINT, East Cascades; AHGP all 1.0 = inert). MAXSP=32. EC links the same mistoe/mis*.f as WC
# (every other mis*.f byte-identical between FVSec_buildDir and FVSwc_buildDir).
const EC_MIS_FIT = Int32[1, 1, 1, 1, 0, 1, 1, 0, 1, 1, 1, 1, 0, 0, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
const EC_MIS_PMC = reshape(Float32[
    0.00112, 0.02170, -0.00171,
    0.01319, -0.01627, 0.00822,
    0.01319, -0.01627, 0.00822,
    0.0, 0.00159, 0.00508,
    0.0, 0.0, 0.0,
    0.0, 0.00159, 0.00508,
    0.00112, 0.02170, -0.00171,
    0.0, 0.0, 0.0,
    0.0, 0.00159, 0.00508,
    0.00681, -0.00580, 0.00935,
    0.00681, -0.00580, 0.00935,
    0.00681, -0.00580, 0.00935,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.00159, 0.00508,
    0.0, 0.00159, 0.00508,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
    0.0, 0.0, 0.0,
], 3, 32)
const EC_MIS_DGP = reshape(Float32[
    1.0, 1.0, 1.0, 1.0, 0.94, 0.80, 0.59,
    1.0, 0.94, 0.92, 0.88, 0.84, 0.58, 0.54,
    1.0, 0.98, 0.97, 0.85, 0.80, 0.52, 0.44,
    1.0, 1.0, 1.0, 0.98, 0.95, 0.70, 0.50,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 0.98, 0.95, 0.70, 0.50,
    1.0, 1.0, 1.0, 1.0, 0.94, 0.80, 0.59,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 0.98, 0.95, 0.70, 0.50,
    1.0, 1.0, 1.0, 0.98, 0.86, 0.73, 0.50,
    1.0, 1.0, 1.0, 1.0, 0.94, 0.80, 0.59,
    1.0, 1.0, 1.0, 0.98, 0.86, 0.73, 0.50,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 0.98, 0.95, 0.70, 0.50,
    1.0, 1.0, 1.0, 0.98, 0.95, 0.70, 0.50,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
    1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
], 7, 32)

# Per-variant mistletoe table dispatch (misint{v}.f DATA differs by species order). Every western
# Wykoff variant now uses its OWN table; IE is the fallback (native). Returns (FIT, DGP, PMC, MAXSP).
@inline function _mis_tables(v)
    v isa Utah          && return (UT_MIS_FIT, UT_MIS_DGP, UT_MIS_PMC, 24)
    v isa EasternMontana&& return (EM_MIS_FIT, EM_MIS_DGP, EM_MIS_PMC, 19)
    v isa Kootenai      && return (KT_MIS_FIT, KT_MIS_DGP, KT_MIS_PMC, 11)
    v isa BlueMountains && return (BM_MIS_FIT, BM_MIS_DGP, BM_MIS_PMC, 18)
    v isa Teton         && return (TT_MIS_FIT, TT_MIS_DGP, TT_MIS_PMC, 18)
    v isa CentralIdaho  && return (CI_MIS_FIT, CI_MIS_DGP, CI_MIS_PMC, 19)
    v isa BritishColumbia && return (BC_MIS_FIT, BC_MIS_DGP, BC_MIS_PMC, 15)  # NEWSPRED C6 payoff (misintbc.f)
    v isa WestCascades  && return (WC_MIS_FIT, WC_MIS_DGP, WC_MIS_PMC, 39)  # misintwc.f
    v isa PacificNorthwest && return (PN_MIS_FIT, PN_MIS_DGP, PN_MIS_PMC, 39)  # misintpn.f
    v isa EastCascades  && return (EC_MIS_FIT, EC_MIS_DGP, EC_MIS_PMC, 32)  # misintec.f
    v isa WestSierra    && return (WS_MIS_FIT, WS_MIS_DGP, WS_MIS_PMC, 43)  # misintws.f
    v isa CentralCalifornia && return (CA_MIS_FIT, CA_MIS_DGP, CA_MIS_PMC, 50)  # misintca.f
    v isa SouthCentralOregon && return (SO_MIS_FIT, SO_MIS_DGP, SO_MIS_PMC, 33)  # misintso.f
    v isa Klamath       && return (NC_MIS_FIT, NC_MIS_DGP, NC_MIS_PMC, 12)  # misintnc.f
    v isa SoutheastAlaska && return (AK_MIS_FIT, AK_MIS_DGP, AK_MIS_PMC, 23)  # misintak.f
    v isa Olympic       && return (OP_MIS_FIT, OP_MIS_DGP, OP_MIS_PMC, 39)  # misintop.f
    v isa OregonCoast   && return (OC_MIS_FIT, OC_MIS_DGP, OC_MIS_PMC, 50)  # misintoc.f
    return (IE_MIS_FIT, IE_MIS_DGP, IE_MIS_PMC, 23)   # InlandEmpire (native table)
end

# The DM growth/mortality EFFECTS gate. The N-Rockies variants always run the base mistoe model, so
# their effects apply whenever a tree carries DMR. BC's DM is KEYWORD-ACTIVATED (NEWSPRED/MISTOE) and
# its DMR comes from dm_tregro! — so BC's effects must be gated on the ACTIVE DM model, else a BC stand
# that merely carries DB damage codes (t.dmr>0) but has no MISTOE keyword would wrongly apply DM
# mortality/growth-loss. `_dm_effects_on(s)` is the s-aware gate the effect functions use.
@inline _dm_effects_variant(v)::Bool = _ie_mis_variant(v) || v isa BritishColumbia
# BC: misin0.f:86 MISFLG=.TRUE. by default (only MISTOFF clears it), so misdam.f:63-79 loads IMIST from damage codes
# 30-34 with no MISTOE/NEWSPRED keyword, and MISHGF/MISDGF/MISMRT act on it. MEASURED FVSbc (DB relink, tiered
# YSM029-265 none): every DM-damaged Pl's 2028 HtG is 0 live (misintbc.f never sets HGPDMR ⇒ MISHGF 0), undamaged exact.
# The base mistoe.f MISTOE (DMR spread + MISINF + MISMRT) runs for the N-Rockies Wykoff group and for BC: canada/bc's
# mistoe.f is the base one plus a NEWSI branch (NEWSI = NEWMOD .AND. MISFLG ⇒ DMTREG/DMMDMR replace the spread, DMFLAG
# stays .FALSE. ⇒ no MISMRT). So BC without NEWSPRED runs the base spread/MISMRT on the damage-code DMR.
@inline _base_mistoe_on(s)::Bool = _ie_mis_variant(s.variant) ||
    (s.variant isa BritishColumbia && !(s.mistletoe !== nothing && s.mistletoe.newmod && s.control.misflg))
@inline function _dm_effects_on(s)::Bool
    _ie_mis_variant(s.variant) && return true
    return s.variant isa BritishColumbia
end

# ============================================================================
# IE MISTOE effect kernels + apply steps (mistoe/misdgf.f + mismrt.f — the SHARED
# equations, IE coefficients). Mirrors the validated CentralRockies path
# (data/centralrockies/dwarf_mistletoe.jl + dwarf_mistletoe_model.jl). DMR is seeded
# generically from tree damage codes 30-34 in treeinput.jl (no IE-specific input needed).
# IE has NO height-growth reduction (AHGP all 1.0) and the INFECTION/SPREAD subsystem
# (misinf/mistoe.f DMR intensification) is a separate later layer — the damage-code path
# gives a STATIC per-tree DMR, sufficient to drive effects + mortality.
# ============================================================================

"misdgf.f: DG diameter-growth multiplier for (species, DMR). 1.0 for DMR 0 / unaffected species."
# The western dwarf-mistletoe EQUATIONS (mistoe.f/misdgf.f/mismrt.f) are shared, but the misint{v}.f species
# DATA (AFIT/ADGP/APMC) is PER-VARIANT — each variant's species ORDER differs. IE's table is correct for a
# variant only where its species index matches IE's (DF=3/LP=7/PP=10 align across the Wykoff cluster). UT's
# pinyon/woodland hosts (PI/PM/GB) sit at UT-specific indices ⇒ UT needs its own table (ported above);
# EM/KT/BM/TT/CI keep IE's for now (correct for their DF/LP/PP; variant woodland hosts = documented follow-up).
# CR has its own 38-sp cr_mistoe!. Gated per-tree DMR ⇒ INERT on stands without dwarf-mistletoe ratings.
# WC runs the same base mistoe model (wc links mistoe/mis*.f; misintwc.f DATA): DG loss dgdriv.f:232/245/250
# (×MISDGF on the record and both tripled copies), MISMRT mortality via mistoe.f:522.
# Variants whose MISDGF is applied inside the shared DG driver before DGBND (wc/dgdriv.f:216,245,252,260),
# because their DGBND has a DGMAX envelope where min(DG·m,cap) ≠ min(DG,cap)·m.
@inline _mis_dg_in_driver(v)::Bool = v isa WestCascades || v isa PacificNorthwest ||   # pn/dgdriv.f == wc/dgdriv.f
    v isa EastCascades ||                      # ec/dgdriv.f:286,313,320,328 MISDGF before DGBND :290,:334-336
    v isa WestSierra ||                        # ws/dgdriv.f:301,328,335,343 MISDGF before DGBND :305,:349-351
    v isa CentralCalifornia ||                 # ca/dgdriv.f:221,248,... MISDGF before DGBND :225
    v isa SouthCentralOregon ||                # so/dgdriv.f:230,257,... MISDGF before DGBND :234
    v isa Klamath ||                           # nc/dgdriv.f:219,246,... MISDGF before DGBND :223
    v isa SoutheastAlaska ||                   # ak/dgdriv.f:256,... MISDGF before DGBND :260
    v isa Olympic ||                           # op/dgdriv.f:550 — applied in OP's own driver (organon_hook_op.jl)
    v isa OregonCoast                          # oc/dgdriv.f:562 — applied in OC's own driver (organon_hook.jl)
@inline _ie_mis_variant(v)::Bool = v isa InlandEmpire || v isa Kootenai || v isa EasternMontana ||
    v isa BlueMountains || v isa Utah || v isa Teton || v isa CentralIdaho ||
    v isa WestCascades || v isa PacificNorthwest ||   # PN: pn links the same mistoe.f/mismrt.f (misintpn.f DATA)
    v isa EastCascades ||                            # EC: the same mistoe/mis*.f (misintec.f DATA)
    v isa WestSierra ||                              # WS: misintws.f
    v isa CentralCalifornia ||                       # CA: misintca.f
    v isa SouthCentralOregon ||                      # SO: misintso.f (AHGP all 1.0 ⇒ no MISHGF effect)
    v isa Klamath ||                                 # NC: misintnc.f (AHGP all 1.0)
    v isa SoutheastAlaska ||                         # AK: misintak.f (AHGP all 1.0)
    v isa Olympic ||                                 # OP: misintop.f (AHGP all 1.0)
    v isa OregonCoast                                # OC: oc links the same mistoe/mis*.f (misintoc.f DATA; HGPDMR
                                                     # was 0 for species 11+ until FVS 5d725206 fixed the WS/CA/OC
                                                     # first-wins AHGP DATA quirk — now 1.0 for every species)

"""
    mis_hg_mult(s, i) -> Float32

mishgf.f: MISHGF = HGPDMR(ISPC, DMR+1) for an infected record (1.0 when DMR=0), clamped to [0,1]. Only the
variants whose live HGPDMR is not all 1.0 carry an HGP table (_mis_hgp); everyone else returns 1 (inert).
"""
@inline function mis_hg_mult(s, i::Integer)::Float32
    _mis_mod_on(s) || return 1f0
    _mis_mod_fold!(s, Int32(2004))                       # mishgf.f:86-130: MISTHMOD folded at the cycle's first call
    hgp = s.control.acts.mis_hgp
    hgp === nothing && (hgp = _mis_hgp(s.variant))
    hgp === nothing && return 1f0
    dmr = Int(s.trees.dmr[i]); dmr == 0 && return 1f0
    sp = Int(s.trees.species[i]); (sp < 1 || sp > size(hgp, 2)) && return 1f0
    m = @inbounds hgp[dmr + 1, sp]
    return m > 1f0 ? 1f0 : (m < 0f0 ? 0f0 : m)
end
# BC: canada/bc misintbc.f loads MISFIT/DGPDMR/PMCSP only — HGPDMR (COMMON, zero-initialized) is never set, so
# mishgf.f:… MISHGF = HGPDMR(ISPC,IDMR+1) = 0 for every infected record: an infected BC tree gets no large-tree HTG.
const BC_MIS_HGP = zeros(Float32, 7, 15)
@inline _mis_hgp(v) = v isa WestSierra ? WS_MIS_HGP : v isa CentralCalifornia ? CA_MIS_HGP :
                      v isa BritishColumbia ? BC_MIS_HGP : v isa OregonCoast ? OC_MIS_HGP : nothing

# misdgf.f:150-161: MISDGF = DGPDMR(ISPC,IDMR+1), 1.0 when IDMR = 0, clamped to [0,1] (a MISTGMOD value may be > 1).
@inline function ie_dm_dg_mult(dgp, maxsp::Integer, sp::Integer, dmr::Integer)
    (sp < 1 || sp > maxsp || dmr == 0) && return 1f0
    m = Float32(@inbounds dgp[dmr + 1, sp])
    return m > 1f0 ? 1f0 : (m < 0f0 ? 0f0 : m)
end

# ---- MISTGMOD / MISTHMOD / MISTMORT (activities 2005 / 2004 / 2003) -------------------------------------------------
# misdgf.f:98-148 and mishgf.f:84-130 OPFIND their activity at the cycle's FIRST call (MISCYC(1|2,ICYC)), mismrt.f:93-120
# at every call (OPDONE makes the rest no-ops), and fold each card due this cycle, in order, into the MISCOM array:
# species ≠ 0 ⇒ that species, 0 ⇒ every species 1..MAXSP; a MISFIT host gets the card's value(s), a non-host 1.0 for
# DGPDMR/HGPDMR (misdgf.f:120-145) and value·MISFIT = 0 for DMMMLT (mismrt.f:110-118). The arrays persist for the stand.
# jl folds lazily at the same seams (the DG/HTG multipliers and every DM mortality-rate evaluation).
@inline _mis_mod_on(s)::Bool = s.variant isa CentralRockies || _dm_effects_on(s)

# `fvscyc` = the cycle whose activity list OPFIND searches: the projection seams run in cycle c.cycle+1; the end-of-cycle
# MISPRT report (fvs.f:410, MISMRT(.FALSE.) before ICYC=ICYC+1 at :441) in the cycle that just ended (= c.cycle when jl
# writes that row); the inventory MISPRT (fvs.f:337, ICYC 0) already sees cycle 1's list. MEASURED FVSem_up 196378260020004:
# a cycle-1 MISTMORT scales the inventory-row Mort_TPA, a cycle-3 one does not scale the 2032 (end-of-cycle-2) row.
function _mis_mod_fold!(s, code::Int32, fvscyc::Int32 = Int32(Int(s.control.cycle) + 1))
    a = s.control.acts
    isempty(a.mismod) && return
    c = s.control
    k = Int(code) - 2002
    a.mis_cyc[k] >= fvscyc && return
    a.mis_cyc[k] = fvscyc
    yr = Int(cycle_year_at(c, Int(fvscyc) - 1)); per = cycle_period_at(c, Int(fvscyc) - 1)
    due(x) = x.icflag == code && (opexpn_due(c, Int(x.year), yr, yr + per, fvscyc))
    any(due, a.mismod) || return
    is_cr = s.variant isa CentralRockies
    misfit, maxsp = is_cr ? (CR_DM_MISFIT, 38) : (let (mf, _, _, ms) = _mis_tables(s.variant); (mf, ms) end)
    mf(sp) = (1 <= sp <= length(misfit)) ? Int(misfit[sp]) : 0
    # OPFIND order (IOPSRT: date, then sequence): an every-cycle copy (date ≤ 0, opexpn.f:50-100) is dated IY(ICYC) and
    # sequenced after every original, so a same-cycle dated card does not override it. Done cards are dropped (OPDONE),
    # except a date ≤ 0 card, whose copy recurs in every cycle.
    keep = [x for x in a.mismod if !due(x) || Int(x.year) <= 0]
    order = sort!([k for k in eachindex(a.mismod) if due(a.mismod[k])];
                  by = k -> (Int(a.mismod[k].year) <= 0 ? yr : Int(a.mismod[k].year) < 1000 ? yr : Int(a.mismod[k].year),
                             Int(a.mismod[k].year) <= 0 ? 1 : 0, k))
    for x in a.mismod[order]
        isp = round(Int, x.params[1])
        sps = isp != 0 ? (isp:isp) : (1:maxsp)
        if code == Int32(2003)
            if a.mis_dmmmlt === nothing
                a.mis_dmmmlt = ones(Float32, maxsp)
            end
            for sp in sps
                a.mis_dmmmlt[sp] = x.params[2] * Float32(mf(sp))
            end
        else
            vals = (x.params[2], x.params[3], x.params[4], x.params[5], x.params[6], x.aux)
            m = code == Int32(2005) ? a.mis_dgp : a.mis_hgp
            if m === nothing
                m = code == Int32(2005) ? _mis_dgp_default(s, maxsp) : _mis_hgp_default(s, maxsp)
                code == Int32(2005) ? (a.mis_dgp = m) : (a.mis_hgp = m)
            end
            for sp in sps, idmr in 2:7
                m[idmr, sp] = mf(sp) == 1 ? vals[idmr - 1] : 1f0
            end
        end
    end
    a.mismod = keep
    return
end

function _mis_dgp_default(s, maxsp)
    if s.variant isa CentralRockies
        m = ones(Float32, 7, maxsp)
        for sp in 1:maxsp, j in 1:7
            m[j, sp] = Float32(CR_DM_DGPDMR[sp][j])
        end
        return m
    end
    return Matrix{Float32}(_mis_tables(s.variant)[2])
end
function _mis_hgp_default(s, maxsp)
    h = _mis_hgp(s.variant)
    return h === nothing ? ones(Float32, 7, maxsp) : Matrix{Float32}(h)
end

"the DGPDMR table MISDGF reads this cycle (MISTGMOD folded first)"
function _mis_dgp(s)
    _mis_mod_fold!(s, Int32(2005))
    d = s.control.acts.mis_dgp
    d !== nothing && return d
    return _mis_tables(s.variant)[2]
end

"DMMMLT(sp) as MISMRT reads it (MISTMORT folded first)"
@inline function _mis_dmmmlt(s, sp::Integer; report::Bool = false)::Float32
    _mis_mod_fold!(s, Int32(2003), Int32(report ? max(Int(s.control.cycle), 1) : Int(s.control.cycle) + 1))
    v = s.control.acts.mis_dmmmlt
    return (v === nothing || sp < 1 || sp > length(v)) ? 1f0 : v[sp]
end

"""
    ie_dm_mortality_rate(pmc, maxsp, sp, dmr, dbh, fint; dmmmlt=1.0) -> Float32

Periodic DM-induced mortality proportion (mismrt.f:155-183): quadratic in DMR, species
multiplier, +20% for DBH<9, floored at 0, capped 0.71(<9)/0.5(≥9), then annualized to the
cycle length. Returns 0 for DMR 0. `pmc`/`maxsp` are the per-variant table (see _mis_tables).
"""
function ie_dm_mortality_rate(pmc, maxsp::Integer, sp::Integer, dmr::Integer, dbh::Real, fint::Real; dmmmlt::Real = 1.0)
    dmr == 0 && return 0.0f0
    (sp < 1 || sp > maxsp) && return 0.0
    # mismrt.f:155-183 is all REAL*4: DMMORT=PMCSP1+PMCSP2*IDMR+PMCSP3*IDMR**2 (IDMR**2 an exact INTEGER power),
    # *DMMMLT, *1.2 if DBH<9, clamp [0, 0.71|0.5], then 1.0-(1.0-DMMORT)**(FINT/10.0) — a REAL-exponent powf.
    # (Was evaluated in Float64 with (b2·dmr)·dmr ⇒ WK2 1-ULP off on the MAX-combined DM kill: BM 504545927126144.)
    b0 = Float32(pmc[1, sp]); b1 = Float32(pmc[2, sp]); b2 = Float32(pmc[3, sp])
    m = b0 + b1 * Float32(dmr) + b2 * Float32(dmr * dmr)
    m *= Float32(dmmmlt)
    small = dbh < 9.0f0
    small && (m *= 1.2f0)
    m < 0.0f0 && (m = 0.0f0)
    cap = small ? 0.71f0 : 0.5f0
    m > cap && (m = cap)
    return 1.0f0 - fpow(1.0f0 - m, Float32(fint) / 10.0f0)
end

"""
    ie_dm_growth_loss!(s, stash)

misdgf.f (applied at dgdriv.f:230, post-DG-driver): multiply each infected tree's diameter
growth (central + tripled dgU/dgL) by IE_MIS_DGP[DMR+1,sp], using START-of-cycle DMR.
No-op for non-IE / uninfected. Deterministic.
"""
function ie_dm_growth_loss!(s::StandState, stash)
    _dm_effects_on(s) || return
    _mis_dg_in_driver(s.variant) && return   # applied inside the DG driver before DGBND (_misdrv)
    t = s.trees
    maxsp = _mis_tables(s.variant)[4]
    n = stash === nothing ? t.n : stash.nlive
    n > 0 || return
    dgp = _mis_dgp(s)
    @inbounds for i in 1:n
        dmr = Int(t.dmr[i]); dmr == 0 && continue
        m = Float32(ie_dm_dg_mult(dgp, maxsp, Int(t.species[i]), dmr))
        m == 1f0 && continue
        t.diam_growth[i] *= m
        stash !== nothing && (stash.dgU[i] *= m; stash.dgL[i] *= m)
    end
    return
end

"""
    ie_dm_mortality_combine!(killed, s, fint, n)

mismrt.f:185-191: MAX-combine per-tree DM mortality (WKI = PROB·rate) into `killed[]`
(WK2 = max(WK2, WKI)) — DM mortality REPLACES background when larger, not additive.
No-op for non-IE / uninfected. Order-independent (per-tree max).
"""
function ie_dm_mortality_combine!(killed::AbstractVector{Float32}, s::StandState, fint::Float32, n::Int)
    _dm_effects_on(s) || return
    _dm_mismrt_off(s) && return
    s.control.dm_mrt_defer && return   # tripling cycle: MISMRT runs post-TRIPLE (ie_dm_mismrt_post!), not in MORTS
    t = s.trees
    @inbounds for i in 1:n
        dmr = Int(t.dmr[i]); dmr == 0 && continue
        pr = t.tpa[i]; pr <= 0f0 && continue
        rate = _dm_mortality_rate(s, Int(t.species[i]), dmr, t.dbh[i], fint)
        wki = pr * rate
        killed[i] < wki && (killed[i] = wki)
    end
    return
end

"""
    ie_dm_mismrt_post!(s, full_prob, fint)

MISMRT on the post-TRIPLE record list (mistoe.f:522 → mismrt.f:155-191), for a non-fire TRIPLING cycle.
FVS runs MISTOE in GRADD after GRINCR's MORTS+TRIPLE, so MISMRT sees the tripled records at their full
pre-UPDATE PROB and the POST-spread / POST-MISINF DMR, and MAX-combines into WK2 (`WK2=MAX(WK2,PROB·rate)`)
before UPDATE subtracts it. Here `t.tpa` holds PROB−WK2 (WK2 = the tripled MORTS kill) and `full_prob` the
tripled PROB; raise the kill wherever the DM kill is larger.
"""
function ie_dm_mismrt_post!(s::StandState, full_prob::AbstractVector{Float32}, fint::Float32;
                            wk2::Union{Nothing,AbstractVector{Float32}} = nothing)
    (_dm_effects_on(s) || s.variant isa CentralRockies) || return   # CR: cr/mismrt.f, same seam
    _dm_mismrt_off(s) && return
    t = s.trees
    @inbounds for c in 1:t.n
        dmr = Int(t.dmr[c]); dmr == 0 && continue
        pr = full_prob[c]; pr <= 0f0 && continue
        wki = pr * _dm_mortality_rate(s, Int(t.species[c]), dmr, t.dbh[c], fint)
        # mismrt.f:191 IF(WK2(ITREE).LT.WKI) WK2(ITREE)=WKI — compare against WK2 itself when the caller tracks it
        cur = wk2 === nothing ? pr - t.tpa[c] : wk2[c]
        if cur < wki
            t.tpa[c] = pr - wki
            wk2 === nothing || (wk2[c] = wki)
        end
    end
    return
end

# MISTOE spread for the active DM model (cr_mistoe! for CR, ie_mistoe! for the shared western model).
_dm_spread!(s::StandState; fint::Float32) =
    s.variant isa CentralRockies ? cr_mistoe!(s; fint = fint) :
    _bc_newsi(s) ? bc_newsi_mistoe!(s; fint = fint) : ie_mistoe!(s; fint = fint)

"""
    ie_mistoe!(s; fint)

IE dwarf-mistletoe SPREAD/intensification for the cycle (mistoe.f MISTOE). Mutates `s.trees.dmr`
via the Hawksworth model: per host-species tree, prob-of-increase (PPLUS) intensifies existing
infection or introduces new infection into uninfected trees, prob-of-decrease (PMINUS) reduces it,
gated by the tallest-infected-tree height on the point (overstory vs understory branch). The
spread coefficients (BCONST/BDMR/BHTG/BTPA, DCONST/DDMR/DHTG/DTPA + the intensification thresholds)
are VARIANT-UNIFORM shared mistoe.f DATA (reused from the CR constants); only the host-species list
(IE_MIS_FIT) and species count (23) are IE-specific. YPLMLT/YNGMLT/DMMMLT default 1.0 (no MISTMULT).
Draws rann! per host tree ONLY when that species carries infection (SMR>0), matching FVS draw
count/order. No-op for non-IE. Mirrors the validated cr_mistoe! exactly.
"""
function ie_mistoe!(s::StandState; fint::Float32)
    _base_mistoe_on(s) || return s
    t = s.trees
    t.n == 0 && return s
    s.control.dm_flag = false                         # mistoe.f:193 DMFLAG=.FALSE. (after the ITRN=0 skip-out)
    species_sort!(s)
    isct = s.control.sp_count_tab
    ind1 = s.scratch.idx1
    rng  = s.rng
    fscale = fint / 10f0
    cur_year = current_cycle_year(s)                  # MISTMULT date gate (from-date-onward, latest-wins)
    mis_fit, _, _, mis_maxsp = _mis_tables(s.variant)
    nsp = min(mis_maxsp, nspecies(s.variant))
    @inbounds for ispc in 1:nsp
        mis_fit[ispc] == 0 && continue
        i1 = isct[ispc, 1]; i1 == 0 && continue
        i2 = isct[ispc, 2]
        tottpa = 0f0; smr = 0f0
        for i3 in i1:i2
            i = Int(ind1[i3]); p = t.tpa[i]
            tottpa += p; smr += Float32(t.dmr[i]) * p
        end
        tottpa <= 0f0 && continue
        smr /= tottpa
        smr == 0f0 && continue                        # mistletoe-free species ⇒ NO draws
        s.control.dm_flag = true                      # mistoe.f:267 at least one species has mistletoe
        # MISTMULT YPLMLT/YNGMLT (mistoe.f:219-227) — 1.0 by default (no keyword ⇒ byte-identical)
        yplmlt = active_multiplier(s.control, :dm_inc, ispc, cur_year)
        yngmlt = active_multiplier(s.control, :dm_dec, ispc, cur_year)
        dmtall = Dict{Int32,Float32}()
        for i3 in i1:i2
            i = Int(ind1[i3])
            if t.dmr[i] > 0
                pl = t.plot_id[i]; h = t.height[i]
                (get(dmtall, pl, 0f0) < h) && (dmtall[pl] = h)
            end
        end
        for i3 in i1:i2
            i = Int(ind1[i3])
            idmr = Int(t.dmr[i])
            htgr10 = t.ht_growth[i]
            pplus = 0f0
            if idmr < 6
                pplus = CR_DM_BCONST + CR_DM_BDMR[idmr + 1] +
                        CR_DM_BHTG * (htgr10 * 10f0 / fint) + CR_DM_BTPA * tottpa
                pplus != 0f0 && (pplus = (1f0 / (1f0 + fexp(-pplus))) * yplmlt)   # ×YPLMLT (mistoe.f:331)
                pplus = pplus >= 1f0 ? 1f0 : 1f0 - fpow(1f0 - pplus, fscale)
            end
            if idmr != 0
                pminus = CR_DM_DCONST + CR_DM_DDMR * idmr +
                         CR_DM_DHTG * (htgr10 * 10f0 / fint) + CR_DM_DTPA * tottpa
                pminus != 0f0 && (pminus = (1f0 / (1f0 + fexp(-pminus))) * yngmlt) # ×YNGMLT (mistoe.f:359)
                pminus = pminus >= 1f0 ? 1f0 : 1f0 - fpow(1f0 - pminus, fscale)
                xnum = rann!(rng)
                dtall = get(dmtall, t.plot_id[i], 0f0)
                if idmr != 6 && pplus > xnum
                    if dtall * 0.7f0 > t.height[i]
                        x2 = rann!(rng)
                        xnum = x2                     # mistoe.f: the 2nd CALL RANN(XNUM) OVERWRITES XNUM, so the
                                                      # PMINUS.GT.XNUM test below reads this draw, not the first
                        m = Int(t.dmr[i])
                        inc = if m == 1
                            x2 < 0.61f0 ? 1 : (x2 < 0.83f0 ? 2 : 3)
                        elseif m == 2 || m == 3
                            x2 < 0.34f0 ? 1 : (x2 < 0.67f0 ? 2 : 3)
                        elseif m == 4
                            x2 < 0.55f0 ? 1 : 2
                        else
                            1
                        end
                        t.dmr[i] += Int32(inc)
                    else
                        t.dmr[i] += Int32(1)
                    end
                    t.dmr[i] > 6 && (t.dmr[i] = Int32(6))
                end
                (pminus > xnum) && (t.dmr[i] -= Int32(1))
            else
                xnum = rann!(rng)
                dtall = get(dmtall, t.plot_id[i], 0f0)
                if dtall * 0.7f0 > t.height[i]
                    if xnum < 0.55f0
                        x2 = rann!(rng)
                        t.dmr[i] = x2 < 0.69f0 ? Int32(1) : (x2 < 0.87f0 ? Int32(2) : Int32(3))
                    end
                else
                    (pplus > xnum) && (t.dmr[i] = Int32(1))
                end
            end
        end
        for i3 in i1:i2
            i = Int(ind1[i3])
            t.dmr[i] >= 4 && (t.mort_code[i] = Int32(3))
        end
    end
    return s
end

# ============================================================================
# MISTPINF — forced initial dwarf-mistletoe infection (mistoe/misinf.f MISINF, activity 2006).
# Introduced infection, so RNG-bearing (the random method draws the MISRAN LCG). Runs each cycle
# AFTER the spread model (cr_mistoe!/ie_mistoe!, mistoe.f:517) and BEFORE DM mortality (the same
# order as mistoe.f: MISTOE spread → MISINF → MISMRT). Applies any MISTPINF card whose date falls
# in this cycle (single-cycle, OPDONE), then the DM mortality/growth-loss effects pick up the new
# per-tree DMR. No card due ⇒ byte-identical (the whole routine is skipped when s.control.mistpinf
# is empty, so mistletoe-free non-MISTPINF runs are untouched — RNG-safe: the JRAN LCG is a SEPARATE
# stream from rann!, advanced only here).
# ============================================================================

# MISRAN (mistoe/misran.f): fill iarray[1..isize] with a random permutation of 1..isize using the
# dwarf-mistletoe LCG (Numerical Recipes portable generator, IM/IA/IC below). The JRAN state lives
# in s.control.dm_jran (misin0.f seed 123231) and PERSISTS across MISINF calls within a stand.
function misran_perm!(iarray::Vector{Int}, isize::Int, s::StandState)
    isize < 1 && return iarray
    IM = 233280; IA = 1861; IC = 49297
    tarray = falses(isize)
    jran = Int(s.control.dm_jran)
    @inbounds for i in 1:isize
        iran = 0
        while true
            jran = mod(jran * IA + IC, IM)              # misran.f:91 JRAN=MOD(JRAN*IA+IC,IM)
            iran = 1 + (isize * jran ÷ IM)              # misran.f:92 IRAN=INT(1+(ISIZE*JRAN/IM))
            (1 <= iran <= isize) && break               # misran.f:96 reject out-of-range (never fires here)
        end
        while tarray[iran]                              # misran.f:102-107 linear-probe to next free slot
            iran += 1; iran > isize && (iran = 1)
        end
        tarray[iran] = true
        iarray[i] = iran
    end
    s.control.dm_jran = Int32(jran)
    return iarray
end

"""
    dm_misinf!(s)

MISTPINF forced initial dwarf-mistletoe infection (misinf.f). For CR and the N-Rockies Wykoff DM
variants: infects a proportion of a targeted species' TPA by setting DMR (0-trees only) round-robin
1..LEVEL, over a visit order chosen by METHOD (0 = random via MISRAN, 1 = tallest→shortest, 2 =
shortest→tallest). No-op when no card is due (⇒ byte-identical, RNG-safe).
"""
function dm_misinf!(s::StandState)
    isempty(s.control.mistpinf) && return s
    is_cr = s.variant isa CentralRockies
    (is_cr || _base_mistoe_on(s) || _bc_newsi(s)) || return s     # canada/newmist/mistoe.f:547 MISINF also under NEWSI
    t = s.trees; n = t.n; n == 0 && return s
    c = s.control
    yr = Int(current_cycle_year(s)); per = cycle_period_at(c, Int(c.cycle)); fvscyc = Int(c.cycle) + 1
    # cards due THIS cycle: calendar-year date in [yr, yr+per), OR cycle-number date (<1000) == this
    # 1-based cycle (mirrors the OPFIND/OPDONE single-cycle scheduling, same filter as establish!).
    due = [a for a in c.mistpinf if opexpn_due(s.control, Int(a.year), yr, yr + per, fvscyc)]
    isempty(due) && return s

    misfit, maxsp = is_cr ? (CR_DM_MISFIT, 38) :
                    (let (mf, _, _, ms) = _mis_tables(s.variant); (mf, ms) end)
    mfit(sp::Int) = (1 <= sp <= length(misfit)) ? Int(misfit[sp]) : 0

    newprp = zeros(Float32, maxsp); newlev = zeros(Int, maxsp); newtyp = zeros(Int, maxsp)
    # each due card assigns per-species (last card wins); species 0 ⇒ all species (misinf.f:142-156).
    # NEWPRP=PRM(2)·MISFIT, NEWLEV=INT(PRM(3))·MISFIT, NEWTYP=INT(PRM(4))·MISFIT (non-host ⇒ 0).
    for a in due
        ispc = round(Int, a.params[1])
        prop = a.params[2]; lvl = Int(floor(a.params[3])); mth = Int(floor(a.params[4]))
        if ispc != 0
            (1 <= ispc <= maxsp) || continue
            f = mfit(ispc); newprp[ispc] = prop * f; newlev[ispc] = lvl * f; newtyp[ispc] = mth * f
        else
            for sp in 1:maxsp
                f = mfit(sp); newprp[sp] = prop * f; newlev[sp] = lvl * f; newtyp[sp] = mth * f
            end
        end
    end

    # species TPA totals + validity translation (misinf.f:160-211).
    # SPTPAT(ISPC) sums PROB(IND1(I3)) over ISCT(ISPC,1..2) (misinf.f DO 135) — IND1 order, not record order: the
    # (NEWCNT+P) ≤ NEWINF test below is a Float32 knife edge for the last tree when NEWPRP=1 (MEASURED FVSem_g16
    # 196420598020004 MISTPINF 1.0: record 61 infected live, the record-order sum left it uninfected in jl).
    sptpat = zeros(Float32, maxsp)
    @inbounds for i in _ind1_order(s)
        sp = Int(t.species[i]); (1 <= sp <= maxsp) && (sptpat[sp] += t.tpa[i])
    end
    newinf = zeros(Float32, maxsp); newcnt = zeros(Float32, maxsp); newflg = false; nutype = -1
    for sp in 1:maxsp
        newprp[sp] < 0f0 && (newprp[sp] = 0f0)
        if newprp[sp] > 0f0
            newflg = true
            s.control.dm_flag = true                                   # misinf.f:182 DMFLAG=.TRUE. (any host species)
            newprp[sp] > 1f0 && (newprp[sp] = 1f0)
            newinf[sp] = sptpat[sp] * newprp[sp]
            (newlev[sp] < 1 || newlev[sp] > 6) && (newlev[sp] = 1)     # default DMR level 1
            (newtyp[sp] < 0 || newtyp[sp] > 2) && (newtyp[sp] = 0)     # default method random
            nutype == -1 && (nutype = newtyp[sp])                      # only the FIRST method is used
        end
    end
    newflg || return s

    # visit order over the ITRN records (misinf.f:222-255). RDPSRT(.TRUE.) reinitializes the index to
    # 1..ITRN then sorts DESCENDING on height, so both branches ultimately visit PHYSICAL records.
    trindx = collect(1:n)
    if nutype == 1 || nutype == 2
        htindx = Float32[t.height[i] for i in 1:n]
        rdpsrt!(n, htindx, trindx, true)          # tallest → shortest
        nutype == 2 && reverse!(trindx)           # shortest → tallest
    else
        misran_perm!(trindx, n, s)                # random (MISRAN / JRAN LCG)
    end

    # assign DMR round-robin 1..NEWLEV to uninfected trees of a targeted species until the desired
    # TPA is reached (misinf.f:260-286).
    idmptr = ones(Int, maxsp)
    @inbounds for k in 1:n
        indx = trindx[k]
        sp = Int(t.species[indx]); (1 <= sp <= maxsp) || continue
        p = t.tpa[indx]
        if t.dmr[indx] == 0 && newprp[sp] > 0f0 && (newcnt[sp] + p) <= newinf[sp]
            t.dmr[indx] = Int32(idmptr[sp])
            newcnt[sp] += p
            idmptr[sp] += 1
            idmptr[sp] > newlev[sp] && (idmptr[sp] = 1)
        end
    end
    return s
end
