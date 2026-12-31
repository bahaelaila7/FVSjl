# Variant selection

Tree growth differs between regions. FVS provides a [variant](GLOSSARY.md#variant) for each region, with its own species, equations and site
classes. Select the variant of the region in which the stand is located, and specify its two-letter code in the file: `variant: IE`.

| Location of the stand | Variant |
|---|---|
| **East** | |
| Alabama, Arkansas, Florida, Georgia, Kentucky, Louisiana, Mississippi, North and South Carolina, Oklahoma, Tennessee, Texas, Virginia | [SN](../variants/SN.md) Southern |
| New England, New York, New Jersey, Pennsylvania, Ohio, West Virginia, Maryland, Delaware | [NE](../variants/NE.md) Northeast |
| Illinois, Indiana, Iowa, Missouri | [CS](../variants/CS.md) Central States |
| Michigan, Minnesota, Wisconsin | [LS](../variants/LS.md) Lake States |
| **Rocky Mountains** | |
| Arizona, Colorado, New Mexico, eastern Wyoming, Black Hills | [CR](../variants/CR.md) Central Rockies |
| Montana east of the Continental Divide | [EM](../variants/EM.md) Eastern Montana |
| Northern Idaho, western Montana, northeastern Washington | [IE](../variants/IE.md) Inland Empire |
| Northwestern corner of Montana (Kootenai National Forest) | [KT](../variants/KT.md) Kootenai |
| Central Idaho | [CI](../variants/CI.md) Central Idaho |
| Western Wyoming, southeastern Idaho | [TT](../variants/TT.md) Tetons |
| Utah | [UT](../variants/UT.md) Utah |
| Northeastern Oregon, southeastern Washington | [BM](../variants/BM.md) Blue Mountains |
| **Pacific** | |
| Coast of Oregon and Washington | [PN](../variants/PN.md) Pacific Northwest Coast, or [OP](../variants/OP.md) with the ORGANON growth equations |
| West side of the Cascades, Oregon and Washington | [WC](../variants/WC.md) West Cascades |
| East side of the Cascades in Washington and northern Oregon | [EC](../variants/EC.md) East Cascades |
| South central Oregon, northeastern California | [SO](../variants/SO.md) South Central Oregon |
| Southwestern Oregon and northwestern California | [NC](../variants/NC.md) Klamath Mountains, or [OC](../variants/OC.md) with the ORGANON growth equations |
| Inland northern California | [CA](../variants/CA.md) Inland California |
| Western slope of the Sierra Nevada | [WS](../variants/WS.md) Western Sierra Nevada |
| Southern coast of Alaska | [AK](../variants/AK.md) Southeast Alaska |
| **Canada** | |
| British Columbia | [BC](../variants/BC.md) British Columbia |
| Ontario | [ON](../variants/ON.md) Ontario |

The table is approximate near the borders of regions. In these areas the number of the national forest determines the variant, because each variant supports certain forests only. The Forest
Service provides [maps](https://www.fs.usda.gov/fvs/).

The Canadian variants use metric units for input and results; see [below](#units-of-the-keyword-cards-in-bc-and-on).

The page of each variant lists its species and particularities.

## Units of the keyword cards in BC and ON

The Canadian variants read the values of keyword cards in metric units. The numbers in the table are the fields of the card, counted from 1; a field that is not listed has no unit or is the same as in the other variants.
`PARMS( )` takes its values in the same units. The names of the fields are in the [keyword guide](KEYWORDS.md), whose examples have US units.

**Thinning and harvest**

| Card | Fields and units |
|---|---|
| `THINBTA`, `THINATA` | 2 per ha; 4, 5 cm; 6, 7 m |
| `THINBBA`, `THINABA` | 2 m²/ha; 4, 5 cm; 6, 7 m |
| `THINDBH` | 2, 3 cm; 6 per ha; 7 m²/ha |
| `THINHT` | 2, 3 m; 6 per ha; 7 m²/ha |
| `THINSDI`, `THINCC` | 5, 6 cm |
| `THINRDEN`, `THINRDSL` | 2 relative density, see below; 5, 6 cm |
| `THINPT` | 2 per ha, or m²/ha, by `SETPTHIN`; 5, 6 cm |
| `THINQFA` | 2, 3, 6 cm; 7 m²/ha, or per ha, by the second record |
| `THINMIST` | 3, 4 cm |
| `MINHARV` | 2, 5 m³/ha; 4 m²/ha |
| `PRUNE` | 3 m; 6, 7 cm |

**Stand, site and tree data**

| Card | Fields and units |
|---|---|
| `DESIGN` | 1 m²/ha (below 0: plots per ha); 2 per ha; 3 cm |
| `TFIXAREA` | 1 ha |
| `STDINFO` | 6 m |
| `TREEDATA` | 3, 4 cm |
| `DATASCRN` | 1, 2 cm |
| `BAMAX` | 1 m²/ha |
| `SDIMAX` | 2 per ha |
| `SDICALC` | 1, 2 cm |
| `SITECODE` | 2 m |
| `SETSITE` | 3 m²/ha; 5 m (or a percentage, with field 6); 7 per ha |
| `TREESZCP` | 2 cm; 5 m |
| `CWEQN` | 2 cm |
| `STRCLASS` | 3, 4 cm; 6 per ha |
| `VOLUME`, `BFVOLUME` | 3 to 5 cm |

**Growth and mortality**

| Card | Fields and units |
|---|---|
| `MORTMULT`, `FIXMORT` | 4, 5 cm |
| `MORTMSB` | 1, 4, 5 cm |
| `CRNMULT`, `FIXDG`, `FIXHTG`, `FIXCW` | 4, 5 cm |
| `TOPKILL`, `HTGSTOP` | 3, 4 m |

**Establishment, climate**

| Card | Fields and units |
|---|---|
| `PLANT`, `NATURAL` | 3 per ha; 6 m |
| `HTADJ` | 3 m |
| `SPROUT` | 5, 6 cm |
| `AUTOESTB` | 3 per ha |

**Dwarf mistletoe (BC)**

| Card | Fields and units |
|---|---|
| `MISTPRT` | 1 cm |

**Fire and fuels**

| Card | Fields and units |
|---|---|
| `SIMFIRE` | 2 km/h; 4 °C |
| `FLAMEADJ` | 3, 5 m |
| `FMORTMLT` | 4, 5 cm |
| `FIRECALC` | 4 to 6 1/m; 7, 8 kg/m³; 9 kJ/kg |
| `DEFULMOD` | 3 to 6, 13 1/m; 7 to 10, 14 kg/m²; 11 m |
| `POTFWIND` | 1, 2 km/h |
| `POTFTEMP` | 1, 2 °C |
| `FUELINIT` | 1 to 12 t/ha |
| `FUELSOFT` | 1 to 9 t/ha |
| `FUELMOVE` | 4, 6, 7 t/ha |
| `SALVAGE` | 2, 3 cm |
| `CARBCALC` | 4, 5 cm |
| `MORTCLAS` | 1 to 7 cm |
| `SNAGCLAS` | 1 to 6 cm |
| `SNAGINIT` | 2 cm; 3, 4 m; 6 per ha |
| `SNAGPBN` | 4 cm; 5 m |
| `CANCALC` | 2 m |

**Root disease (BC)**

| Card | Fields and units |
|---|---|
| `SAREA` | 1 ha |
| `RRINIT` | 3, 4 per ha; 6 ha |
| `SPREAD` | 3, 4 m |
| `SPORE`, `BORATE`, `PSTUMP` | 3 cm |
| `WINDTHR` | 3 per ha |
| `BBTYPE1`, `BBTYPE2`, `BBTYPE3`, `BBTYPE4` | 3 cm; 4 per ha |
| `SDIRMULT` | 1 per ha; 2 ha |
| `INOCLIFE` | 2, 4, 6 m; 3 m per cm; 5 years per cm |

Fields whose unit is not clear in FVS are used as follows:

- **Stand density index as a target:** `THINSDI`, `THINPT` with `SETPTHIN` 3 and `THINQFA` in BC read the target per acre. Divide an index per hectare, as the reports and `SDIMAX` have it, by 2.471. `THINQFA` in ON multiplies the target by 2.471 and then reads it per acre: divide an index per hectare by 6.106.
- **Relative density as a target:** `THINRDEN` and `THINRDSL` multiply the target by 4.356, the factor from m²/ha to square feet per acre. `THINPT` with `SETPTHIN` 5 or 6 uses it as it is.
- **`CFVOLEQU` and `BFVOLEQU` (ON):** the coefficients give cubic feet and board feet from diameters in inches and heights in feet. BC does not use these cards.
- **`CANCALC`:** the cutoff value in field 4 is used as it is.
