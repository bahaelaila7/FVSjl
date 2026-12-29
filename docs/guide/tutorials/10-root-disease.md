# 10. Root disease and insects

**Objectives:** simulating a root disease and selecting tree species for an infected site. **Time:** 15 minutes. **Prerequisites:** [Planting](03-planting.md).

*Armillaria* is a fungus that lives in the roots of trees. It spreads from tree to tree underground, kills susceptible trees and survives in stumps for decades. A stand that is cut and replanted can therefore
become infected again.

![Wood after replanting: Douglas-fir on a healthy site, Douglas-fir on an infected site, and larch on an infected site](img/disease_volume.svg)

## Run file

The Western Root Disease model is available in most western variants. Its keywords are written between `RDIN` and `END`:

<!-- file disease_fir.yaml -->
```yaml
format: fvs-stand/v1
variant: IE                      # Inland Empire: northern Idaho, eastern Washington, western Montana
stand:
  stdident: "BEAR_CREEK disease_fir"
  invyr: 2025                    # the year the trees were measured
  numcycle: 10                   # ten cycles of ten years
  noautoes: true                 # no automatic seedlings
  design: { fixed_plot: 10, break_dbh: 999, plots: 4 }        # four plots of 1/10 acre
  stdinfo: { forest: 117, habitat: 520, age: 45, aspect: 0, slope: 15, elev: 36 }
  echosum: true
  raw_keywords:
    - RDIN: {}
    - RRTYPE: { disease: 3 }     # Armillaria
    - SAREA: { acres: 20 }
    - RRINIT: { placement: 0, n_centers: 4, inf_tpa: 40, uninf_tpa: 60, root_prop: 0.2, area: 5, disease: 3 }
    - RSEED: { seed: 889347 }
    - END: {}
  treatments:
    - thindbh: { year: 2035, dmin: 0, dmax: 999, eff: 1 }
  estab: 2035
  regeneration:
    - plant: { year: 2036, species: DF, tpa: 350, survival: 90 }
  treelist: {}
```
<!-- end -->

| Line | Meaning |
|---|---|
| `RRTYPE` | 3 is *Armillaria*. The model also covers annosus root disease and laminated root rot. |
| `SAREA` | The stand has 20 acres. |
| `RRINIT` | The disease occurs in 4 centers on 5 acres, with 40 infected and 60 healthy trees per acre; 20 percent of the roots of the infected trees are affected. |
| `RSEED` | Start of the random numbers, so that the run can be repeated. |

The stand is cut in 2035 and replanted with Douglas-fir. In `disease_larch.yaml`, western larch is planted instead.

## Results

<!-- runs 2125 | healthy_fir = Healthy site, Douglas-fir | disease_fir = Infected site, Douglas-fir | healthy_larch = Healthy site, larch | disease_larch = Infected site, larch -->
| In 2125 | [Trees per acre](../GLOSSARY.md#trees-per-acre) | [Basal area](../GLOSSARY.md#basal-area), sq ft | [Average diameter](../GLOSSARY.md#quadratic-mean-diameter), in | [Volume](../GLOSSARY.md#total-volume), cu ft |
| --- | --: | --: | --: | --: |
| Healthy site, Douglas-fir | 161 | 308 | 18.7 | 10,676 |
| Infected site, Douglas-fir | 139 | 244 | 17.9 | 8,193 |
| Healthy site, larch | 146 | 208 | 16.2 | 7,637 |
| Infected site, larch | 145 | 208 | 16.2 | 7,622 |
<!-- end -->

- **Douglas-fir loses about a quarter of its volume** on the infected site. The losses begin about fifty years after planting, when the roots of neighboring trees are in contact.
- **Larch is hardly affected.** In 2125 its volume is still lower than that of the infected Douglas-fir, but it is increasing, while the volume of the Douglas-fir has almost stopped growing.

The choice therefore depends on the length of the rotation: over ninety years Douglas-fir produces more wood in spite of the disease.

## Other pests

| Pest | Keywords | Typical question |
|---|---|---|
| [Dwarf mistletoe](../keywords/mistletoe.md) | `MISTOE`, `THINMIST` | Is it sufficient to remove the infected trees? |
| [Western spruce budworm](../keywords/insects.md) | `WSBW` | How much growth does defoliation cost? |
| [Douglas-fir beetle, tussock moth, mountain pine beetle](../keywords/insects.md) | `DFB`, `DFTM`, `MPB` | How many trees does an outbreak kill? |
| [White pine blister rust](../keywords/blister-rust.md) | `BRUST` | Does pruning protect the pines? |

The spread of beetles from stand to stand is the subject of [tutorial 14](14-landscape-beetles.md).

## Exercises

1. Plant half Douglas-fir and half larch.
2. Remove the stumps: add `- raw: "PSTUMP          2035       0.9"` before the `END` of the `RDIN` block, and compare the volume of the Douglas-fir. Is the effort worthwhile?
3. Change `RSEED` several times. How large is the effect of chance?

All keywords are described in [Root disease](../keywords/root-disease.md).

**Next:** [Shared harvest target](11-landscape-harvest.md)
