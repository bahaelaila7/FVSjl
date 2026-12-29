# Stands of the sweep pilot

The pilot of the final certification sweep (December 2026) ran 100 stands with a random mix of keywords in each of the 24 variants. These are stands on which it found a difference between FVSjl and FVS; all of them are equal now.
`make_goldens.py` creates the reference data; `test/integration/test_pilot_cases.jl` compares.

| Case | Difference |
|---|---|
| ak_51 | report scratch file after a run that the fire extension stops |
| bm_16, wc_5 | root disease with more shrinking centers than centers (`rdshrk.f`) |
| ca_59 | crowns of stand pictures after `COMPRESS` and a fire |
| cs_45 | `SPMCDBH` of the residual stand: order of the sum after records without trees are deleted |
| em_64 | sprouts after a pile burn and a wildfire in one cycle |
| ie_51 | tally more than 20 years after its disturbance |
| kt_84 | root disease spore centers with cycles of unequal length |
| kt_88 | random numbers after a second tally with another habitat type |
| nc_81 | thinning after `SETPTHIN` |
| ne_64 | structure class of the last report year |
| oc_30 | snags of a record that loses more trees than it has |
| pn_55 | planted heights after a clearcut with sprouts |
| tt_0 | height growth of young trees, last digit |
| ut_80 | cubic volume of a tree over 100 inches in region 4 |

The other cases cover the remaining entries for the pilot in [CHANGELOG.md](../../../CHANGELOG.md).
