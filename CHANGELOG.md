# Change log

The version number follows the [roadmap](docs/status/ROADMAP.md): 0.4 is phase 4, the complete port that the certification sweep
runs on. Faults found by the sweep are corrected in 0.4.2, 0.4.4 and so on.

## 0.4.4

FVSjl 0.4.4 corrects the differences from FVS that a large trial found: 6,508 runs with random combinations of stands, keywords, reports and extensions in all 24 variants, each compared with FVS in every table, report,
tree list and picture. All 6,471 runs that both programs can complete are equal: 1,561 to the official FVS programs, and 4,910 to FVS with the corrections listed below and in [FVS_SOURCE_BUGS.md](docs/FVS_SOURCE_BUGS.md). The update is recommended for all users. Results can change; please read the next four sections before you compare them with earlier runs.

**Not certified yet.** This version comes before the final certification sweep, which tests all functions of FVS on a frozen version. Faults that the sweep finds will be corrected in the next versions.
[CERTIFICATION_STATUS.md](docs/status/CERTIFICATION_STATUS.md) has the numbers.

### Ordinary projections differ from official FVS

Faults of FVS in the growth and mortality equations are corrected in FVSjl (see "Corrected faults of FVS"). Ordinary projections of the variants below therefore differ from the official FVS programs, also without any
special keyword. The numbers are from FVS with and without the correction.

- **BM, EC and SO: the height curve of Douglas-fir** had a misplaced bracket; **PN, WC, OP and AK: density mortality** counted the trees of one species twice. Of 1,030 stands of the FIA database, projected over 100 years,
  217 changed: 97 of 144 in EC, 83 of 135 in BM, 20 of 172 in SO, 11 of 145 in WC, 4 of 141 in PN, 2 of 146 in OP and none of 147 in AK. The final volume changed by 0 to 0.2 percent in the median of these stands (0.9 in PN, 1.9
  in OP) and by 8 percent at most.
- **TT and EM: small trees.** Ponderosa pine under 5 inches in TT no longer loses height in dense stands, and the species that TT and EM take from UT and CR have no negative growth in the sum of a record.
- **WS, SO, EM, IE and KT: cycles of other than 10 years.** The height growth of mountain-mahogany (WS), the diameter growth of small hardwoods (SO) and the smallest height growth of a copy of a record (EM, IE, KT) take the
  length of the cycle as the other trees do.
- **ON: mostly small differences, large in a few stands.** FVS applies one bark factor, that of the last tree of the stand, to all trees in place of the factor of each tree. In 151 stands from the Lake States, with
  their data in metric units, the basal area after 50 years changed by a median of 0.2 percent, by more than 5 percent in 8 stands and by more than 10 percent in 7. The merchantable volume changed by a median
  of 0.5 percent and by more than 5 percent in 10 stands. After 100 years the basal area changed by more than 5 percent in 17 stands (median 0.4) and the merchantable volume in 22 (median 0.6). Changes in both
  directions are equally frequent.
- **BC: large differences in stands with dwarf mistletoe.** In FVS the height of an infected large tree does not grow. In 9 of 10 stands whose tree data have mistletoe codes, the top height after 50 years is
  1 to 14 m higher and the merchantable volume 6 to 135 percent larger (median 27 percent). Stands without mistletoe do not change.
- **CS, LS, PN and WC: small differences in a minority of the stands.** The basal area changed in 10 of 175 stands in CS, 6 of 178 in LS, 17 of 162 in PN and 16 of 151 in WC, mostly by less than 5 percent; the
  largest changes are 4, 14, 13 and 10 percent. In OP no basal area or volume changed.

- **BC: height growth of small trees.** In the zones SBS and SBPS, FVS had two coefficients with the wrong sign, random errors in centimetres that were used as feet, and the wrong formula for pine and hardwoods. Pines planted at 0.3 m were up to 23 m tall after 5 years in one subzone, and still 0.3 m
  after 25 years in another. With the corrections their mean height is 1.7 and 0.7 m after 5 years. In the zones IDF and ICH the mean heights hardly change, but the trees of a stand differ more, because the random error is now relative to the growth. Trees up to 4 inches are affected; the zones ESSF, MS and PP are not.
- **BC: paper birch and other hardwood outside the zones IDF and ICH.** FVS has no diameter growth for them in the zones SBS and SBPS: each of these trees grows by the amount of the tree that was computed before it, whatever its
  species. They now have the general equation, as the other species without coefficients in these zones.

### Fire, regeneration, root disease and insects differ from official FVS

- **Runs with several stands (all variants):** every stand starts afresh and gives the results that it gives in a run of its own. FVS keeps some values of the stand before, and FVSjl did the same: fuel models, moistures and
  down wood of its last fire, habitat code and canopy cover for the first stand picture, growth coefficients of another zone (BC), sample plots, cover tables, switches of the root disease outputs, ORGANON growth (OC, OP), the path of
  the plume in `USECFIM` (BC, ON), and the year of the budworm tables. Of 1,558 later stands in 886 random runs, 13 changed. Settings for the whole run (`RANNSEED`, `TREEFMT`, `SPCODES`, `REUSCORD` and the like) stay, as documented.
- **BC, zones ESSF, MS and PP: runs that are stopped and restarted** keep their background mortality and the limits of the growth of large trees. In FVS only crowding kills trees after a restart (3,031 instead of 2,307 trees per hectare in a test stand after ten years), and the largest trees grow on.
- **Shrub calibration:** with `SHRBLAYR` and `SHRUBHT` or `SHRUBPC` in the same run only the values by species count. FVS applies them twice.
- **Pictures of a fire:** a tree that lost its top or a part of its crown in the same year keeps its crown in the picture when it dies. In FVS it has none, and during a crown fire the program can hang; FVSjl did the same.
- **Activity summary:** the bark beetles of the root disease model and the budworm outbreaks stand where they were done. In FVS they can stand ahead of earlier activities.
- **Tree lists:** a second `TREELIST` card of the same year without values is a list of its own. In FVS it repeats the values of the card before it, for example the list of dead trees.
- **SN and CS: `POTSRATE(3)` and `POTSRATE(4)`,** the total spread rate of the potential fire, have the rate of the surface fire. They were always 0.
- **Flame length with a given share of crowns burned (`FLAMEADJ`) in a stand without a canopy** comes from the spread rate of the surface fire. It was 0, or came from an earlier fire.
- **`FIAVBC` with a tree file:** dead trees have the decay code 3, as dead trees without a code in a database. They had 0, or the code of a tree of the stand before.
- **SO: fuel consumption.** Six slips in the equations of fire/so/fmcons.f are corrected: in our test fires the smoke, the consumption of wood of 1 inch and more, the duff and the bare mineral soil change.
- **Fires with several fuel models (all variants):** there is a fire if one of the models can burn. FVS lets the last model decide, however small its weight.
- **Crown weights of small trees** (CS, LS, NE, SN, ON), and with them fuels, canopy, flame length and carbon.
- **BC and ON: `USECFIM`** gives the intensity in the right unit and the flame length in place of the flame height. The torching index uses 100 trees per hectare for the top height.
- **Crowns of top-killed trees:** after the tussock moth, the budworm or blister rust, the fire model took the crown of a top-killed tree for 1 percent of its height.
- **NE: a stand without trees** and with a forest type from `MODTYPE` starts with the fuels of non-stocked land.
- **COVER:** a fire in the first year of the next cycle no longer changes the statistics of the cycle before.
- **Hemlock regeneration (IE, KT, CI)** after `MECHPREP`, `BURNPREP` or a fire uses the effect of hemlock. It used that of western redcedar.
- **Root disease:** every `SPORE` card acts. Without a `BORATE` card only the first did.
- **Budworm:** earlier top kill counts in the top kill equation, and a height class without host trees is no longer taken as defoliated by the regeneration model.
- **Mistletoe in BC:** the ratings leave out trees under 1 inch, as in the other variants, and `DMBCA` (biological control) works. FVS always refuses the card.
- **`GROWTH`:** the period of the height growth on the card is used in the calibration of small trees, as it is when it comes from a database. The tree list shows the period of the diameter growth.
- **Seedlings on a sample point that a thinning has emptied (CI, WC, PN, OP):** when it was one of the last points of the stand, they grew in their first years as if the trees that were cut still stood there, in a later
  stand of a run with the trees of the stand before.
- **Mean annual increment in the last row of the summary:** it contains the removals of the last cycle and the age of `RESETAGE`. A run with one more cycle gave another value for the same year.
- **Last row of `FVS_Summary2`:** `SDIMax` and `RDSDI`, and the structure class of the last year, use the maximum density of that year. FVS keeps the one of a cycle before: for planted bare ground after one cycle it writes a maximum of 1 and a relative density of 600 percent, where 820 and 0.7 percent are right.
- **Size and stocking class in `FVS_Summary2`** are those of the year of the row, as in `FVS_Summary`. FVS writes those of the next cycle in every row but the last; in BC and ON the forest type as well. In BC and ON the last row no longer repeats the growth and the mortality of the cycle before.
- **Library interface, species set by a caller** (`fvsTreeAttr("species", "set", …)`): growth and mortality use the new species from the same cycle. FVS uses it for volumes at once and for growth after the next sort: in a stand of SO 579 trees per acre after 40 years, where FVS has 591.
- **Library interface, blister rust:** trees that a caller adds (`fvsAddTrees`), and trees that a caller makes a white pine, are hosts of the `BRUST` model with the values of a new tree. In FVS they have the values of an unused place of memory.
- **Expressions in the first cycle:** `MXDENMLT` and `CRNMULT` with `PARMS( )` have the values of the inventory (`BBA`, `BTPA` and so on), as `SETSITE` has in both programs. FVS reads these two cards before it has computed the values and uses 0.
- **Volume equations `8011DVEE` and its relatives** in `VOLEQNUM` no longer shorten some trees to 47.5 feet for the calculations that follow.
- **`CRNMULT`** without a multiplier means 1. It meant 0: missing crown ratios became 0, and FVS stops. After a restart from a stop file the multiplier goes on.
- **`FIAVBC` in BC and ON and `PRMFROST` in ON,** which these variants do not have, are refused with a message. They were taken for `PROCESS` and ended the stand.
- **`ADDFILE`** inside an added file works. FVS loses the way back to the keyword file.
- **`CHEAPO`:** the label line has the whole stand identifier.

### Eight cards of BC and ON give other results

FVS converts the metric values of these cards wrongly or not at all; FVSjl did the same until 0.4.3. **Runs of BC and ON with one of these cards give other results from this version on, and other results than FVS.**
Remove any factor that you put on these cards to make up for the fault.

- `THINHT`: the height limits are heights. Limits of 10 and 20 m acted as 1.2 and 2.4 m, so that usually nothing was cut.
- `THINPT` with a target in trees or basal area: the target is per hectare. 300 trees left 741.
- `SETSITE`: the maximum basal area (m2 per hectare), the site index (m) and the maximum SDI (per hectare) act like those of `BAMAX`, `SITECODE` and `SDIMAX`. A maximum of 25 m2 acted as 5.7.
- `FIRECALC`: the three surface to volume ratios are per metre. They were about 11 times too high, which gave much too high flames.
- `FMORTMLT`: the multiplier and the diameter limits of the card are used. The fire killed the same trees as without the card.
- `AUTOESTB` (climate model, BC): the number of trees is per hectare. About 6 times too many trees were added.
- `WINDTHR` (root disease, BC): the smallest number of stems is per hectare. It was read per acre, so that some windthrows did not take place.
- `DNSCALC` (root disease, BC): the exponent in field 4 is used as it is. It was multiplied by 1.028.
- `PARMS( )`: the values have the units of the card. This changes `PARMS( )` of the cards above and of `THINSDI`, `THINCC`, `THINRDEN`, `THINRDSL`, `THINQFA`, `THINMIST`, `SIMFIRE` (temperature), `DEFULMOD` and `MCDEFECT`. The list of
  activities in the main report shows the values of these cards in the same units.

The tables `FVS_Summary_East_Metric` (ON) and `FVS_Climate_Metric` (BC), which were always empty, have their rows, and the number of established trees in the climate report of BC is per hectare.

### Event Monitor values of BC and ON have metric units

20 values and three kinds of results of functions had US units or a wrong factor in BC and ON, as in FVS: `BCCF`, `LAT`, `BHTWTBA`, `AHTWTBA`, `BDBHWTBA`, `ADBHWTBA`, `BGMD`, `AGMD`, `ASDI`, `ASDIMAX`, `BSDI2`, `ASDI2`, `MAI`, `CROWNIDX`, `TORCHIDX`, `CRBASEHT`, `BMAXHS`, `AMAXHS`, `BMINHS`, `AMINHS`,
`SNAGS(1,...)`, `SNAGS(2,...)` and, in ON, `ACORNS(1,...)`. **Please check the limits in conditions (`IF`) that use one of them:** a condition can now decide differently, and with it the treatments that follow. Other variants do not change.
The ready conditions of the web app need no change.

### Merchantable volume, MAI and MINHARV in BC and ON

Since August 2025 FVS has no merchantable volume of the stand in BC and ON: a change of its volume arrays left out the files of the two variants. FVSjl did the same until 0.4.3. The values are back, and equal to those of FVS before that change in all of 403 cases.
**In these places, runs of BC and ON therefore differ from FVS of today.** Trees and total volumes do not change, except where a `MINHARV` card or a condition of the Event Monitor decides on a cut.

- **Merchantable volume:** `MCuM` and `RMCuM` in the summary, which were 0, the merchantable line of the stand composition in the main report, the files of `CHEAPO`, the library, and `BMCUFT`, `AMCUFT`, `RMCUFT` in `IF` and `COMPUTE`. The tree lists had the volume already.
- **MAI:** in BC from the merchantable volume, in ON from the total volume in every row (FVS has 0 in all rows but the last).
- **`MINHARV`:** the four minimum values are compared with what they name. A minimum basal area cancelled every cut, a minimum merchantable volume was compared with the basal area, and a minimum total volume had no effect. Please check runs with this card.

### Revenue per 100 cubic feet in the US variants

**Economic results with a price or a cost per 100 cubic feet are wrong after a cut in all versions of FVSjl up to 0.4.3, and in FVS since August 2025. Please calculate them again.** FVS prices each cut tree with the cubic volume of another tree, and FVSjl did the same. After a thinning from below the revenue
was mostly much too high: of our 228 test runs with such a cut, 112 had revenue, and in half of these it was more than 7 times the right amount or should have been 0.

- Affected are prices and costs per 100 cubic feet (`HRVRVN` with unit 3 or 5, `HRVVRCST` and `PCTVRCST` with unit 3) and what follows from them: net present value, benefit/cost ratio, rates of return and the value of harvested trees. The merchantable cubic volume of the economic summary is affected in every run with ECON.
- With a `PCTSPEC` card in cubic feet (unit 3), a cut can also change between a sale and a pre-commercial cut, and with it all its costs and revenue, including prices per tree. In CS, LS, NE and SN this card counts sawtimber only: a cut without sawtimber is not a sale. Without the card every cut is a sale.
  The economics tutorial used the card and is corrected.
- Otherwise, prices and costs per tree, per acre and per 1,000 board feet are not affected, nor is the growth of the stand.
- The volume of the economic summary is now the removed volume of the stand summary.

### Snags from dead trees with broken tops (fire model, all variants)

The fire model puts the dead trees of the inventory into classes (species, diameter, height) and makes one snag record for each class. FVS averages the diameter and the height at death over the trees of a class, but takes the current
height, which is the height of the break for a broken tree, from one tree only. Which one depends on the order of the trees in the data. FVSjl had the same rule and now uses the mean.

- Affected are stands with two or more dead trees in one class, at least one of them with a broken top (`HTTOPK`). In the test runs this was about one in four stands with the fire model.
- In 65 such stands, the carbon in standing dead trees in the first year changed by more than 1 percent in 38 and by more than 10 percent in 16, in either direction. Fuels, down wood, snag volumes, potential fires and salvage change as well.
- A BC run no longer stops when a snag would have been taller than the tree at its death.
- All other stands are not affected.

### Changes that can affect results

- **OC: `MISTPINF` with the tallest or the shortest trees first** takes the heights before the growth of the cycle. FVSjl took those after it, which infected other trees in cycles that do not triple the records.
- **OC: insect models in a run with the fire model.** The dead trees of a cycle with an active insect model become snags with their size before the growth of the cycle, and the torching index and the smoke of the potential fire use
  the trees before the growth too. FVSjl took the grown trees.
- **Root disease, annual centers after a harvest:** the infection probabilities of the year after a harvest, and the shrinking of centers without infected trees, follow FVS. FVSjl skipped one step in such years.
- **BC: young stands.** FVSjl stopped with an error when the mean height of the largest trees was exactly breast height, which is what seedlings without a measured height get. FVS runs these stands, and FVSjl now gives the same results.
- **KT: young stands with a mean height of 4.5 feet** (seedlings measured at 4.5 feet). FVS stops there, or loses all trees within a cycle; FVSjl did too. The rule of EM, IE and BC now holds in KT as well.
- **BC and ON, table `FVS_Cases`:** the row of a stand with an error message before `PROCESS` has the identifier of the stand and its sampling weight. FVS leaves the identifier empty and writes -1E25 as the weight.
- **AK: tall seedlings.** In cycles of 20 years and more, a seedling on a good site can become taller than the limit of its height-diameter curve. FVS stops there, and in FVSjl its diameter and volume were no number (`NaN`). It now grows by the
  rule of thumb that FVS has for seedlings without a diameter from the curve.
- **`SIMFIRE` with `PARMS( )`:** the limits of the card hold, 0 to 100 percent for the share of the stand that burns. With 150 percent, FVS and FVSjl removed more dead wood than there was.
- **ORGANON (OC, OP) in an extremely dense stand:** a species whose predicted crown ratios are all 0 is not calibrated. FVS stops there.
- **Inventory records with practically no trees:** when they are dropped ahead of the first cuts, the densities of the first cycle are those of the inventory, as in FVS.
- **Restart from a stop file with several stands:** the sprouting reports come in the order of FVS.
- **Stand pictures (`SVS`):** a number that is too wide for its column is printed as asterisks, as in FVS. It moved the rest of the line.
- **Fires ordered by an event after a thinning:** `SIMFIRE` and `PILEBURN` inside an `IF` that looks at the stand left by the cuts of the same cycle, for example `IF ATPA GT 0`, now give the same fuels, snags, carbon and
  summary as the cards alone, as in FVS. FVSjl decided too early that the cycle had no fire, and burned with the wrong fuels.
- **Shrubs after a year in which only piles were burned (CA, NC, WS, OC):** the fuel model follows the age of the shrubs as in FVS. FVSjl took the fire for one of the whole stand and could choose another fuel model in the next years.
- **Stumps after burned piles and a fire in the same year:** no more stumps than trees, as in FVS.
- **Root disease together with blister rust:** blister rust acts first, as in FVS. The trees that it kills leave stumps for the root disease of the same cycle, and the root disease sees the heights after the top kill. FVSjl let
  the root disease act first, which changed its area and mortality in later cycles by a few percent.
- **WC, PN and OP: planted trees in cycles of less than 5 years** have the height of FVS to the last digit.
- **Root disease together with the budworm or the tussock moth:** in a cycle that does not triple the tree records, root disease sees the heights after the top kill of the insects, as in FVS. The spread and the deaths of trees under
  3.5 inches could differ.
- **`MINHARV` in BC:** the board feet of the card are ignored, as in FVS.
- **Structure class of planted bare ground:** a stand with exactly the smallest number of trees (200 per acre unless `STRCLASS` says otherwise) is stand initiation and not bare ground, as in FVS.
- **Order of two messages:** the warnings of `FERTILIZ` stand ahead of those of a fire in the same cycle.
- **`TreeAge` after a thinning:** trees of the inventory keep their age.
- **Root disease report:** `Live_Merch_CuFt` is the merchantable volume. It was a sum of diameter growth in the US variants.
- **Dead trees:** no tree record loses more trees than it has. After a `FIXMORT` with a rate above 1 and an option above 3 there were too many snags and too much carbon; in ON the last digits of `MortPH` can change, and in very dense stands fewer trees stay alive, as the density limit asks for.
- **Text report of KT:** a `SITECODE` card with an error no longer leaves out the table of site indices.
- **BC and ON:** the net volume in `FVS_Summary2_East_Metric` is no longer 0 (ON); the lines of the removed volume in the text report have the right species and the right total; the site index in the calibration file is rounded and not cut off.
- **YAML files of BC and ON:** the parameter names of `MINHARV` stand for the fields of the card of these variants. They stood for the fields of the US card.
- **`PARMS( )` with fewer values than the card has fields:** the missing values are those of blank fields, and the report names them ("FIELDS  5 TO  7 HAVE NO VALUE AND ARE TAKEN AS BLANK."). FVSjl took 0 until 0.4.3; FVS takes 0 or what an earlier activity has left in memory. `THINBBA 2026 PARMS(70)` cut nothing (an
  efficiency of 0), the trees of `PLANT 2026 PARMS(13, 300)` were not there (a survival of 0 percent), and the fire of `SIMFIRE 2026 PARMS(10, 1, 25)` killed no trees. All now act like the card with the same values and blank fields. A list without a value that the card needs is refused, and the report says so.
  Please check runs with such lists; complete lists do not change.
- **`PARMS( )` that cannot be computed**, for example because a variable has no value yet: the card does nothing, and the report says so once, after the text that `DEBUG` prints for it. `RESETAGE` was listed as done in this case, a `SIMFIRE` with such a list changed the fuels of its cycle,
  and `FMODLIST` was computed also where nothing reads it. FVS carries out some of these cards (`CRNMULT`, `MORTMULT`, the fire and the regeneration cards) with values that nothing has set.
- **Thinning (TT, UT):** a `THINAUTO` without its two stocking limits uses 20 and 35 percent, as in FVS. FVSjl used 45 and 60 percent, the values of the other variants, and left more trees: 3,913 per acre where FVS leaves 1,754 in a test stand of TT.
- **Thinning:** `THINRDSL` with `PARMS( )` is ignored with a message in all variants but NE, as the plain card is, and as in FVS. FVSjl cut trees.
- **Expressions:** a `CRNMULT` with `PARMS( )` in the first cycle also applies to the crown ratios that are missing in the tree data, as in FVS and as with the plain card.
- **Climate model:** the table `FVS_Climate` and its report no longer count the sprouts of the same cycle (trees per acre, basal area and rows of the species in the cycle of a cut). If `SPROUT` follows `AUTOESTB`, these sprouts no longer keep `AUTOESTB` from adding trees.
- **Climate model:** the expressions of `MXDENMLT` with `PARMS( )` are computed before the Event Monitor runs, so that `YEAR`, `BBA` and so on have the values of the cycle before, as in FVS.
- **Fire (SO):** a `SNAGPBN` card that leaves the proportions of the soft or the small snags blank keeps their defaults, 1.0 and 0.9 on the forests of California. FVSjl used 0, as FVS does: after a fire these snags fell no faster than others.
- **WS:** the latitude of a stand, which the growth equations of some species use, is set as in FVS. A `LATITUDE` of the stand table or a `LOCATE` card now counts for a location code with a district (for example 50351); FVSjl used the latitude of the
  district. A stand table without `LATITUDE`, but with `REGION` and `FOREST`, gives the latitude of the forest; FVSjl used 39 degrees. Stands with a location code of three digits and their latitude, as in the FIA database, do not change.
- **THINAUTO in the first cycle:** in a stand without dead trees and with several tree records of the same diameter, the number of trees cut could differ from FVS by the last rounding step (less than 0.001 trees per acre).
- **Root disease in stands with many tree records:** if the root disease model compresses the inventory (`RRTREIN` with more records than `RRCOMP`, 400 unless given; `RRINIT` with more than 1500), the density of the full inventory holds until the first cut, as in FVS.
  FVSjl computed it again from the compressed records. In the first cycle `BCCF`, `BTOPHT` and `BGMD` of the Event Monitor were off (`BTOPHT` 39.6 instead of 54.7 feet in a test stand), and so was `GMD` in the first row of `FVS_Summary2`; with `STRCLASS` the
  growth changed, in a test stand with a fire by up to 9 percent of the basal area. If such an inventory has no dead trees, records of the same diameter now also come in the order of FVS (last digits, and the tree list after a cut).
- **CI:** the fuel conditions of 43 habitat types are assigned as in FVS.
- **NC (0.4.2 and 0.4.3):** the crown ratio of a redwood could differ from FVS by 1 percentage point, if its value was close to the limit of rounding.
- **OC (0.4.2 and 0.4.3):** after a fire that kills every tree, in a cycle that does not triple the tree records, the tree lists have the crown ratios and crown widths of before the cycle, as in FVS. The summary is the same.
- **Library interface:** trees that a caller adds or changes at stop point 6, between the growth and the regeneration, count for the establishment model, the sprouts and the climate model as in FVS. `THINAUTO`, and the other thinnings that compare with the trees of the stand, take the number of trees from before a caller's change at stop points 1 and 2; FVSjl counted the added trees and cut them as well (in a test stand of CR 1,289 in place of 1,206 trees per acre). In IE a tree that a caller adds in the first cycle enters the mortality without a growth of the past (1,458 in place of 1,461 trees per acre).
- **Root disease:** `DBHDIST` and the establishment model use the volumes of the inventory in the first cycle.
- **Fire:** after a pile burn that kills trees the stand density is that of FVS.
- **Last digits:** the tree records without trees are removed at the start of the cuts in every cycle, and a restart file written at stop point 3 or 4 has the stand density of the last density calculation. Some densities (`ASDI`, `ARDEN2`, `AHTWTBA`) differed in the last digits.
- **Restart files of FVS** (`--stopformat=fvs`): a message says that cut stumps have no place in the file, so that those of this cycle do not sprout after the restart.
- **Text report:** the climate report comes before the economic summary, and a `STANDSQL` command that fails is printed, as in FVS. In ON a line without a keyword gives FVS11.
- **`DEBUG` (0.4.2 and 0.4.3):** a run with `DEBUG` gives the same results as one without. With root disease, the fire model or `COVER`, and trees that a caller of the library changed at stop point 1, 2 or 6, it gave other numbers, because three steps
  of the cycle (the start values of the root disease model, the crown weights of the fire model and the shrub cover) ran at the place FVS has them only when `DEBUG` was on. `DEBUG` also no longer stops runs in OC, and runs with a `TALLYONE` or `TALLYTWO`
  date before the disturbance (CI, EM, IE, KT).
- **Growth and mortality:** calibration with `READCORR` in SN, the eastern variants and OC; the site index of small aspen in BM, CI, EM, TT and UT after another stand; mortality limits of `SDIMAX` in WS, BC
  and OP; sprouts after a stand without trees; percentiles after a cut in SO; last digits of root disease sums and of some volume equations.
- **Thinning:** `THINRDEN`, `THINRDSL`, `THINSDI` and `THINCC` together with `SETPTHIN`, if the stand as a whole has nothing to remove; `THINCC` by points with `CCADJ`.
- **Thinning:** a `THINPT` after a `SETPTHIN` whose point does not exist is cancelled, and one after a `SETPTHIN` for all points starts at the first point, as in FVS.
- **Thinning (0.4.2 and 0.4.3):** a proportion of 0 on `THINDBH` or `THINHT`, without a residual, removes nothing and cancels the cut, as in FVS. FVSjl treated the 0 as an empty field and cut with the
  default efficiency of 1.
- **Tree data from a database (0.4.2 and 0.4.3):** a dead tree with the tree value 8 no longer makes its plot nonstockable; as in FVS, dead trees get the value 7 or 9 when they are read. FVSjl expanded
  the trees of such stands to too few stockable plots.
- **Data from a database (0.4.2 and 0.4.3):** a tree age of 0 is a known age and is written to the tree lists; a table with a `DBH` and a `DIAMETER` column is read from `DBH`; numbers stored as text are read up to
  the first other character; `MODEL_TYPE` sets the ORGANON version in OC and OP.
- **Fire (0.4.2 and 0.4.3):** a `FUELMODL` list with a model 0 keeps the other models and their weights. FVSjl ended the list there.
- **Fire (0.4.2 and 0.4.3):** an explicit 0 on `SNAGDCAY` leaves the snags of the ordinary mortality hard until the year after their death; a root decay rate of 0 on `CARBCALC` is reported as in FVS; a season,
  wind speed, temperature or burned share of 0 or below on the `POTF...` keywords is used instead of the default.
- **Potential fire report (CR):** with `POTFIRE` and no other report of fuels or carbon, the first row was computed without the down wood of the inventory: another fuel model and too low flames (in a test stand
  0.8 instead of 1.9 feet). The later rows and runs with a fuel or carbon report were right.
- **Potential fire report (SN):** if a `PILEBURN` kills trees and a fire burns in the same year, the row of that year uses the crown cover after the pile burn, as in FVS.
- **Last digits (BM):** the site productivity that the growth of white pine and some missing crown ratios use is rounded as in FVS.
- **Root disease (0.4.2 and 0.4.3):** `PLREAD` and `PLOTINF` with a disease type outside 1-4 no longer stop the run.
- **Site (CI, 0.4.2 and 0.4.3):** a basal area maximum of a `SETSITE` card also applies to the crown ratios, as in FVS.
- **Reports:** the message "POOR SELECTION OF GROWTH SAMPLE TREES DETECTED" is also written if all trees of the growth sample have the same predicted growth (FVS stops there), and in SO.
- **Reports (0.4.2 and 0.4.3):** a `TREESZCP` card with a value that is refused marks the mortality as changed by the user; in the activity summary a `PRUNE` stands after the cuts of its year, and a `SPROUT` with
  `PARMS( )` is listed as not done in a cycle without cuts.
- **Large stands (ON, BC; 0.4.2 and 0.4.3):** a stand with more than 3,000 tree records no longer stops the run when FVSjl is used as a library (rFVS), or with `DEBUG`. FVSjl reaches that number from about
  1,000 inventory trees.
- **Reports (0.4.2 and 0.4.3):** output directed to unit 0 or 6 goes to the terminal, as in FVS, not to a file `fort.0` or `fort.6`; the moistures of `POTFMOIS` have the last digit of FVS in FVS_PotFire_Cond; a budworm keyword error inside an added file names the unit of that file.
- **Site (EM, 0.4.2 and 0.4.3):** the habitat code 999 takes the diameter growth constants of an unknown code, as in FVS.
- **Stand data (0.4.2 and 0.4.3):** the location code of the region and forest columns keeps its defaults when a `LOCATION` follows, as in FVS.
- **Point density (AK, CA, NC, OC, OP, PN, WC, WS; 0.4.2 and 0.4.3):** with a number of plots of 0 the points have no density of their own, as in FVS.
- **Regeneration (CI, EM, IE, KT; 0.4.2 and 0.4.3):** the number of species that can regenerate is counted before the probabilities are scaled, and they are added in the order of FVS; at the limits of the elevation
  another species could be chosen.
- **Thinning (0.4.2 and 0.4.3):** an upper diameter of 0 in a `PARMS( )` list of `THINSDI`, `THINCC`, `THINRDEN`, `THINRDSL` or `THINPT` is an empty class, as in FVS: nothing is cut. FVSjl cut all diameters.
- **Tussock moth (0.4.2 and 0.4.3):** the probability of an outbreak is computed after `COMPRESS`, as in FVS.
- **Fire (0.4.2 and 0.4.3):** a fuel with a heat content of 0 (`FIRECALC`) burns with a flame of 0 and consumes fuel, as in FVS; FVSjl reported no fire.
- **Expressions (0.4.2 and 0.4.3):** a card with `PARMS( )` keeps its place among the cards of the same date, as in FVS. FVSjl applied it after the plain cards of `FIXMORT`, the growth and mortality
  multipliers, `FIXDG`, `FIXHTG`, `HTGSTOP`, `TOPKILL`, `FERTILIZ`, the defect keywords, `FIXCW`, `PRMFROST`, `SEVSTART` and the fire keywords.
- **Expressions:** if several cards with `PARMS( )` act in one cycle, their lists are computed in the order in which FVS reads the cards. This matters for lists with random numbers (`RANN`, `NORMAL`). The text of `DEBUG` has
  them in the same places as FVS.
- **Fire (0.4.2 and 0.4.3):** a fuel model below 0 (`FUELMODL`, or `FUEL_MODEL` of the stand table) gives model 8 and return code 20, as in FVS.
- **Fire (0.4.2 and 0.4.3):** the snags of the trees that a `PILEBURN` with `PARMS( )` kills are in the reports of the same year and fall and decay from then on, as in FVS. FVSjl added them after the
  reports and the fuel changes of that cycle, so that the snag list, the fuels and the carbon differed from that year on. A `PILEBURN` with plain values was right.
- **Fire (0.4.2 and 0.4.3):** a `DEFULMOD` whose values fail a check is listed as cancelled in the activity summary, as in FVS.
- **Establishment (0.4.2 and 0.4.3):** `MECHPREP` and `BURNPREP` with the date 0 apply in every cycle. FVSjl applied them in the first cycle only.
- **Root disease (0.4.2 and 0.4.3):** a stand that is tripled while its only root disease is in stumps waiting for spores no longer stops the program (seen in NC with two thinnings).
- **OP (0.4.2 and 0.4.3):** a maximum stand density index above 1000 leaves the calibration of ORGANON at 1.00, as in FVS; OP and OC count the missing heights of trees with a broken top that ORGANON fills.
- **Stand data (0.4.2 and 0.4.3):** a sampling weight of 0 stays 0; a photo code without a photo reference is reported and sets the exit code 20; in SN, an unknown location code keeps the forest of the code
  before it, as in FVS.
- **Expressions (0.4.2 and 0.4.3):** a `PARMS( )` list with fewer values than a fire keyword reads no longer stops the run.
- **Species groups (0.4.2 and 0.4.3):** a negative species number of a group that was not defined with `SPGROUP` no longer stops the run; as in FVS, it stands for no species.
- **Regeneration (0.4.2 and 0.4.3):** a negative seed on `ESRANSD` gives the same random numbers as FVS.
- **Snags (0.4.2 and 0.4.3):** a `SNAGINIT` card without an age: the snags fall from the first year on, as in FVS. FVSjl started a year later.
- **Reports (0.4.2 and 0.4.3):** a snag list (`SNAGOUT`) sent to unit 0 or 6 goes to the terminal in the first year and to the file `.sng` in the later years, as in FVS.
- **Mistletoe tables (0.4.2 and 0.4.3):** after a clearcut the tables have one more row, with zeros, as in FVS.
- **Root disease:** a dead tree with a missing height is no longer read as an infected stump, and the year in the table of the initial simulations is right for stands without trees.
- **Establishment:** the habitat type in the `.es1` file is the code of the keyword or the stand data.
- **Site:** stand data that are read a second time without a habitat type keep the one of the first read (BM, EM, IE, PN, WC).
- **Site:** the mean annual increment of the site species stays as it was at the start of the run after a `SETSITE` (BM, EM, IE, TT, UT).
- **Fire and fuels (BC, SO):** woody material left on the ground by yarding, and the fire report after a stand-ending error.
- **Fire and carbon (BC):** the fate of harvested wood in `FVS_Hrv_Carbon` for stands with forest code 621 from a database.
- **Fire:** the burn conditions report lists only fuel models with a weight, as in FVS.
- **Cover:** a run with the cover report no longer stops with an error when all trees of a stand die in one cycle from another cause than a cut or a fire, for example climate or `FIXMORT`. FVS stops there too. The report then has no foliage in that cycle.
- **Douglas-fir beetle:** a run no longer hangs when an outbreak is scheduled in a year in which the stand has no trees of 9 inches and more. The report then says that 0 trees are killed.
- **Crown cover (0.4.2 and 0.4.3):** a `CCADJ` in a run with 40 cycles no longer stops the program after the last cycle.
- **Fire (LS, ON; 0.4.2 and 0.4.3):** the live fuels of a stand that has lost all its trees, with a forest type given by `MODTYPE`, are those of the smallest size class, as in FVS.
- **Stop and restart (0.4.2 and 0.4.3):** a run that is stopped before the year of an `ADDTREES` card runs its command after the restart. The command of `ADDTREES` goes to the shell, as in FVS, so that it can contain quotes
  and redirections.
- **Stop files in the format of FVS (BC, ON; 0.4.2 and 0.4.3):** the values a stand starts with are those of the corrected FVS: the height growth of trees with mistletoe (BC), the crown cover (ON), and the fire data of
  four species (ON). FVS had 0 for them, and used it after a restart from a file written by FVSjl.
- **Reports (BC, ON; 0.4.2 and 0.4.3):** after `CFVOLEQU` and `BFVOLEQU` the volumes in the report have the label of volumes that the user has changed, as in FVS.
- **User SQL (0.4.2 and 0.4.3):** `%FVSCASE%` stands for the identifier of the case (`CaseID` of `FVS_Cases`), as in FVS. FVSjl gave the control number of the stand.
- **Computed variables (0.4.2 and 0.4.3):** the row of `FVS_Compute` for a `COMPUTE` with the date 0 has the year 1, as in FVS.
- **Volume:** `BFVOLUME` methods and board foot equations of `VOLEQNUM` together with `FIAVBC`; `FIXDG` and `FIXHTG` in OC.
- **Fire:** `STATFUEL` in CA, NC, OC and WS; the crown ratio after a fire in the structure class; the shrub cover after two fires.
- **Landscape runs:** the weight of an alternative without a number, ties between stands of equal priority in a harvest policy, the age in the summary after `RESETAGE`, and fire intensity and wind in the beetle
  model, which the FVS code truncates to whole numbers.
- **Landscape runs:** `MSPOLICY` with a value in field 5 writes the trace of the harvest policy, as in FVS.
- **Root disease:** very large areas of infection no longer take minutes.
- **Stop and restart:** the mean annual increment in SO, undated activities, tree labels, ORGANON increments, root disease and mistletoe values and the snags of the stand pictures are the same after a restart as in FVS.
- **Stand pictures:** numbers and positions of dead trees in stands with more deaths than trees in a record, and after a stand with too many objects; the crown width of the dead trees of the inventory with `FIXCW`.
- **Library interface:** `fvsStandID` returns the control number of the stand.
- **Library interface, values at the stop points (0.4.2 and 0.4.3):** they are those that FVS has there. In OC at stop point 5 the diameters, heights and crown ratios are those before the growth of the cycle,
  and changes made there have their effect; a crown ratio that a fire has reduced is negative at stop points 5 and 6, and a new value replaces it; after a change of the trees `BGMD`, `AGMD`, the row before
  thinning of `FVS_Summary2` and the weight of the down wood in the stand pictures keep the values of the last density calculation. `fisherin` and `silvahft` at stop point 1 of the first cycle and the crown ratios of OC at stop point 6 are those of FVS.
- **Library interface, trees added by a caller** (`fvsAddTrees`; 0.4.2 and 0.4.3): to a stand without trees they no longer stop the run (BM, CA, PN, SO) and grow with the density FVS gives them, also a large aspen in CI, EM, IE and TT; to a stand with root
  disease they enter the root disease model at once, as established trees do, and the clock of that model no longer runs ahead by one cycle in a stand without trees; in BC, IE, EM and KT their crown ratios are those of FVS.
- **Library interface, trees changed by a caller (0.4.2 and 0.4.3):** after a change of a crown ratio or a height, the tree lists have the crown width of before the change until FVS computes it again. After trees are added or changed before a thinning, the trees
  per acre before the cut, which `COVER` (foliage biomass and crown shape) and the dwarf mistletoe model of BC use, are those of the last density calculation, as in FVS.
- **Reports (AK):** stump volume and inventory forest type in the `DEBUG` text.
- **Reports:** order and content of several `DEBUG` lines, `CALIBRATION STATISTICS`, `COVER` and `FVS_Compute` columns.
- **Guide:** the card that protects a species from cuts is [`SPLEAVE`](docs/guide/keywords/thinning.md#spleave). The guide also named `LEAVESP`, which is not a keyword: FVS and FVSjl refuse it, and the species was not
  protected. New is a section on [`PARMS( )`](docs/guide/keywords/events.md#expressions-as-field-values-parms-).
- **Tree files:** text in a number column of a tree record ends the run with an error that names the record and the columns. It was read as 0. FVS stops there, too. Numbers such as `1.5D2` are read as FVS reads them.
- **Runs that end before `PROCESS`** leave the files that their cards have opened, as in FVS.

### Known limitations

The 16 cases in which FVSjl still differed from FVS at the end of the trials are settled: the [table](docs/testing/FINAL_SWEEP.md#the-16-open-cases-of-the-trials) names the program that had the fault.

- **Logs wider than 120 inches (CS, LS, NE, SN):** FVS reads behind the end of its Scribner table and stops or prints arbitrary board feet. FVSjl uses the last entry of the table.
- **`TALLYONE` and `TALLYTWO` with a disturbance year far outside the projection:** the activity summary of FVS shows a value from outside its table of years.
- **Known differences:** FVSjl does not copy the limits of FVS where the input can be used:
  - A latitude or longitude of 0 in the stand table means a missing value: the value of the forest is used. FVS treats a 0 so itself (`IF(TLAT.EQ.0)`, forkod.f), but dbsstandin.f:558-566 writes the 0 over it afterwards.
  - A tree of more than 20 logs, above about 333 feet, has a volume in the Region 4 equations (CI, TT, UT and Region 4 forests). In FVS it has none: its arrays have 20 places (r4vol.f:18-23, 324).
  - `FIXMORT` with a rate above 1 and an option code above 3 kills the trees of a record, and no more are listed. FVS limits the options 0 to 3 (morts.f:790-798, 1039-1048) and the living trees (update.f:73-76), but
    lists more dead trees than the record had, and has more snags and carbon from them.
  - An FIA species code without its leading zero in a tree file ("19" for 019) is read as the species. FVS reads it as other species; its database readers add the zero (dbstreesin.f:123, dbsstandin.f:736).

- **SDI and relative density as a target in ON and BC:** `THINSDI`, `THINPT` and `THINQFA` do not take an SDI in the unit of the reports (per hectare), and `THINPT` does not take a relative density in the unit of `THINRDEN`. FVSjl does the
  same as FVS, because it is not clear which unit is meant. The [guide](docs/guide/VARIANTS.md#units-of-the-keyword-cards-in-bc-and-on) says how the numbers are read.
- **Sprouts close to the maximum height of their species:** their diameter becomes impossibly large, and above that height 0.1 inch, as in FVS, because the height curve ends there. Ordinary runs do not reach it: it takes a height multiplier on the `SPROUT` card,
  long cycles or a very high site index. FVS has two rules for the end of the curve that disagree, so the question goes to the FVS team ([details](docs/FVS_SOURCE_BUGS.md)).

### Corrected faults of FVS

From this version on, FVSjl no longer reproduces errors of FVS whose cause and correction are proven. Each one was read in the source, shown in a run of FVS, and corrected in FVSjl and in a patch for FVS;
[Faults found in the FVS source](docs/FVS_SOURCE_BUGS.md) has the evidence, the variants and the patch of each. Results of FVSjl and FVS differ in these cases and in those under Known limitations. Behaviour whose
intention is not clear is still the same as in FVS.

- **Growth and mortality:** the height cap of `TREESZCP` for tripled trees; height growth below 3 inches (SO); mean annual increment with Shasta red fir, noble fir, redwood or giant sequoia as site species; mortality multipliers for a species group; the
  diameter cap with a proportion (AK, OP, PN, WC); snags of long ORGANON cycles (OC); calibration near the maximum height (ON); height growth of tripled mountain-mahogany (WS) and very large junipers (IE,
  EM); diameters of slender small trees (AK, NC); age of sprouts after a fire with `SNAGPBN`.
- **Volume and biomass:** western ponderosa pine in subregion 23 (EC); Honer equations for species with a row of their own; `FIAVBC` columns of tripled trees, of OC and OP, and of stands after a stand with `FIAVBC`;
  the red alder plantation version of ORGANON.
- **Diameter growth:** the bark factor of each tree in ON; the limit of the stand diameter for some species in CS and LS; the weight of the growth model in the calibration in PN, WC and OP. In ON most
  projections of mixed stands change, mostly by less than 1 percent; [FVS_SOURCE_BUGS.md](docs/FVS_SOURCE_BUGS.md) gives the size of the changes.
- **Height growth (BC):** large trees infected with mistletoe grow in height.
- **Heights:** missing heights of small and dead trees in KT and of dead trees in ON stands without living trees; stands with dead trees only run in KT and WS, where FVS stops.
- **Reports:** the order of cancelled thinnings by point groups in the activity summary of a stand without trees.
- **Crowns:** crown width of knobcone pine; crown ratios of BC stands with version 2 zones after a stand with version 3; limber pine with a very high site index (CI, IE);
  dead trees (TT); tripled small trees (BM, SO).
- **Tree data (ON):** a tree without a species code is read like the code `OT`, as in the other variants: non-commercial hardwood (49), not commercial hardwood (44).
- **Establishment and site:** `PLANT` and `NATURAL` cards without a single species are cancelled; `SETSITE` with a habitat code; `PLOTINFO` cards in another order than the tree data; tree value class of planted trees;
  the best trees of the last point; site limits of other conifers in the Kamloops region (BC).
- **Event Monitor:** a function whose last argument is undefined has no value.
- **Event Monitor:** `SPMCDBH` with option 1, the trees that died, in a `COMPUTE` or `IF` that is evaluated after a thinning. FVS gives thinning priorities (negative numbers) or the removed volume of the cut trees there, and FVSjl gave the removed volume; it
  is now the trees that died in the last cycle.
- **Event Monitor (BC, ON):** expressions that contain a number, in `COMPUTE` and `IF`, have a value.
- **Economics:** the cubic volume of the cut tree; harvests count without a `PCTSPEC` card; the costs of `PCTVRCST`; a price for all species in the stands after the first; prices and weights for a species group, which FVS gives to other species; runs of several hundred years no longer stop
  in the search for the rate of return.
- **Cards of BC and ON:** the units of `THINHT`, `THINPT`, `SETSITE`, `FIRECALC`, `FMORTMLT`, `AUTOESTB`, `WINDTHR` and `DNSCALC`, and of the values in `PARMS( )`; the tables `FVS_Summary_East_Metric` and `FVS_Climate_Metric`
  (see [above](#eight-cards-of-bc-and-on-give-other-results)).
- **Volume of BC and ON:** the merchantable volume of the stand, the mean annual increment of ON, and the order of the values of `MINHARV` (see [above](#merchantable-volume-mai-and-minharv-in-bc-and-on)).
- **Thinning:** `THINCC` in ON cuts to its target (FVS cuts nothing); a `THINQFA` target in trees or basal area in BC is per hectare, as in ON; `THINQFA` on a stand that is at its target already cuts nothing;
  `THINQFA` with an SDI target after another thinning of the same cycle takes an equal share of each class and counts the trees that are left; `THINAUTO` in NE with paper birch.
- **Crown ratio (ON):** `CRNMULT` applies to the species of the card; in FVS the species is never set, and the card is ignored, acts on another species or stops the run.
- **Structure class (ON):** the canopy cover of the strata, which is 0 in FVS, and the structure class that depends on it.
- **Blister rust:** the canker status of all host species; `DEVFACT` and `STOCK` for the second host; the smallest diameter of a dated `EXSPECS`; the diameter classes of the
  report; the trees per acre of tripled records.
- **Stand Visualization:** the number of logs from trees that a fire killed, with tripled records; trees removed by `COMPRESS` with 0 records leave the picture.
- **Fire and fuels:** crowns pruned with `PRUNE` enter the fuels for all trees of the record; `DROUGHT` no longer replaces the dryness class of the habitat type (BC, IE, KT); carbon and fuels of cut trees (BC); first-cycle cuts, lodgepole pine and blank fields of `SNAGPBN` (SO); oaks (CR); fuel models of spruce and larch stands (EC); fuel model 106; the snag and fuel cards for a species group; moisture columns of
  `FVS_PotFire_Cond_Metric` (BC, ON).
- **Stop and restart:** a stop in the first cycle no longer changes the growth measurement period, and with it diameter growth and mortality; the stand after a restarted one no longer stops with the error FVS19.
- **Root disease with stump sprouts; this changes ordinary runs:** sprouts after a cut or a fire enter the root disease model as planted trees do, uninfected, and inside and outside the disease centers by their areas. In FVS they stand outside all centers or have the infections of an
  earlier tree. Of 82 test runs with root disease and sprouts, results change in 39, and the summary in 34. Most changes are small (volume by less than 4 percent), but
  they can be large: in one stand in NC 901 trees per acre in place of 382.
- **CR, runs with several stands and the fire model; this changes ordinary runs:** ponderosa pine has the crowns of the Black Hills only in the forests 203 and 207. In FVS every stand that comes after such a stand has them too, and with them other
  fires and mortality. Of 24 stands of ponderosa pine with a fire behind a Black Hills stand the summary changes in 20, in one from 3 trees per acre after the fire to 46.
- **Tree lists:** in a run with several stands, a stand whose inventory has only dead trees no longer shows percentiles, point numbers (`ActPt`) and ages (`TreeAge`) of trees of the stand before.
- **Root disease:** the infections of cycle 40 no longer pass to the next stand of 40 cycles.
- **Cards:** a `PARMS( )` list with fewer values than the card has fields takes the defaults of the card (see above); an `IF` with an error is no longer evaluated; an activity of an event takes precedence over one without a date; `THINPRSC` with cut code -1 no longer affects the next thinning, and in a keyword file, where only a calling program could give the shares, it selects no tree; `CRNMULT` and `CALBSTAT` act only on their
  own stand; the year of spore infections in the root disease model.
- **Cover:** foliage biomass and crown shapes of the species of AK and NC, and of redwood in CA and OC, which took the coefficients of other species; codes of `SHRUBS` outside their range; the canopy cover rows of a cycle that was stopped at stop point 6, which were 0.
- **Mistletoe (BC):** the diameter classes of the report; the spread model no longer stops the run on a value that was never set.
- **Output tables:** the cards `CALBSTDB` and `ECONRPTS` are valid for their own stand only, like all other table cards. FVS leaves these two on for the later stands of the run.
- **Tables and reports:** `FVS_Climate` and `FVS_DM_Stnd_Sum_Metric` contain all cycles; `STANDIN`, `%FVSCASE%`, Event Monitor names and long commands in user SQL; status of point thinnings; several echo lines; two `TREELIST` units on one `.trl` file (BC, ON); names of output
  files, and of the tree data file that is read, when the keyword file is given without its extension.
- **Library interface:** the attributes `agmd`, `plotsize` and `bapctile`, and plot size and cutting code of added trees; trees added to a stand without trees, which grew by 990 inches in ten years or not at all (ten variants: the logarithm of a basal area of 0);
  trees added to a stand with root disease, which had the infections of an earlier tree or stood outside all disease centers; `mort` at the stop points 3 and 4, which gave thinning priorities (negative numbers) or removed volume; the tree and Event Monitor values
  at stop point 7 of the second and later stands, which were those of the stand before; the fall times of dead crowns (`fallyrs0` to `fallyrs5`) in SO, which FVS forgot when they were set before the growth of the first cycle.

### Web app

- **British Columbia and Ontario:** treatments that are carried out only under a condition, and thinnings by a share of the stand, now have an effect (known limitation of 0.4.3). For the thinnings, the app also converted
  the target to other units although FVS does this itself.
- **BC and ON:** the form "Smallest cut worth doing" writes its values in the order of the `MINHARV` card of these variants; until 0.4.3 they came in the order of the US card, so that a cut was compared with the wrong minimum. The conditions "growth has passed its
  peak", "stocking is above or below normal" and the density index after Zeide compare values of the same unit. Please check plans in BC and ON that use one of these four.
- **ON:** the merchantable volume of the results is the gross merchantable volume (GMV); the app showed the total volume in its place, and no net volume in the tables by species and size. Results of a run without a database are shown in BC and ON as well.
- A tree file (`.tre`) that does not fit the usual columns: the app says what does not fit and asks for the columns. It showed trees with zeros.

### Updating

- Installation from source: `fvsjl update`
- Container: `docker pull ghcr.io/bahaelaila7/fvsjl:0.4.4`
- Results of projects in the web app are those of the version that calculated them. Run a plan again to get the results of 0.4.4.

## 0.4.3

FVSjl 0.4.3 corrects the web app. The update is recommended for all users of the web app and of the container, because it also closes two gaps in the question that the app asks before a keyword file starts a program.

The simulation itself is unchanged: runs from the command line, from Julia and through the shared library give the same results as version 0.4.2. In the web app, results can differ where one of the corrections below applies. The corrections found by the trials of the final sweep will follow in version 0.4.4.

### Security

- Keyword files can start programs and open files, and the app asks before it runs such a file. Some of these lines were not noticed, for example behind a comment that contains the word “If”, and the consent was saved with the project, so that a person who opened the project was not asked. Both are corrected. With version 0.4.2 or earlier, run only keyword files and saved projects from sources you trust.

### Corrections in the web app

- **Map of the stands.** The map showed only the first table of the project. FIA stands that were added to a project with other stands did not appear. It now shows the stands of the list, with county boundaries and zoom.
- **Stands of FIA databases** can be marked together, removed from the project and found with the search. Their species, which are stored as FIA numbers, now have names and colors.
- **Plans for stands that were measured in different years** showed no charts. The stands now first grow to the latest of these years.
- **Trees by size** added up all stands of a plan although the unit is trees per acre. It now shows their mean.
- **Results are calculated again when the data of a stand change.** Before, the results of the earlier data remained without a notice.
- **Links in the help pages** that led to missing pages.
- **Thinnings limited by species or size.** With some settings the keyword line was longer than FVS reads, and nothing was cut. The line is now continued on the next one.
- **British Columbia and Ontario.** Stand density index and relative density are entered per hectare, as in the results. The first look at a stand uses metric units. Costs and income, which FVS does not offer there, are no longer shown.
- **Weights.** A weight entered in a plan was ignored if the stand had one of its own.
- **“Left alone”** kept earlier results if a stand was changed during a run.
- **Import.** Databases with single plots (`FVS_PlotInit`) can be added. Trees are no longer doubled when a stand is imported again, “Replace all” removes all earlier stands, FIA numbers in Excel files are read as names, and text files in UTF-16 are recognized. A zip file with a keyword file and its trees is read as such.
- **Names.** Plans follow when a stand is renamed. Rows without a name and names that occur twice are reported.
- **Long runs** no longer block the app while a tree file is imported. Two browser windows can work on two projects.
- **A damaged project** no longer prevents the app from starting.

### Known limitation

- **British Columbia and Ontario:** treatments that are carried out only under a condition, and thinnings by a share of the stand, have no effect. The cause is an error in FVS that FVSjl reproduces in this version. It will be corrected in 0.4.4.

### Updating

- Installation from source: `fvsjl update`
- Container: `docker pull ghcr.io/bahaelaila7/fvsjl:0.4.3`

## 0.4.2

FVSjl 0.4.2 is a maintenance release with improved agreement with FVS, support for FVS restart files, eleven new tutorials, and the complete documentation in the web app. It is recommended for all users.

Before this release, 2,400 stands with random combinations of keywords, reports and extensions were run in all 24 variants and compared with FVS in every output file. The differences traced to FVSjl are corrected in this version, and the corrections were checked on 57 selected stands. The complete comparison will be repeated for the final certification of the variants, which is still in progress ([status](docs/status/CERTIFICATION_STATUS.md)).

A further trial with 2,491 other combinations is being evaluated. 2,288 (92%) are equal to FVS in every output file; 148 differ or stop only in FVSjl, and the others stop in FVS itself. These combinations are deliberately unusual. The corrections will follow in version 0.4.4.

Version 0.4.1 was not published; its changes are included here.

### New features

- **Restart files.** FVSjl reads the restart files of the Fortran program and writes them with `--stopformat=fvs` ([restart files](docs/guide/RESTART_FILES.md)).
- **FIA databases in the web app.** Stands of a large FIA database can be selected on a map or in a list. The database is read in place and is never modified. `fvsjl app --files DIR`, or the folder `/files` of the container, makes local files available without an upload.
- **Documentation in the web app.** Help contains all pages of the documentation. The container image also provides them as a searchable website at `/docs/`.
- **Simpler installation.** A Fortran compiler is no longer required.
- **Windows.** Every release is tested on Windows as well as Linux. macOS has not been tested. On Windows and macOS the last digits of results can differ from those of FVS ([numerical differences](docs/design/DIVERGENCES.md)).
- **All variants prepared.** The container image contains the compiled models of all 24 variants and has a size of 694 MB ([what it consists of](docs/guide/DOCKER.md#size)). Future releases are planned to be smaller. In an installation from source, each variant is now stored separately: `fvsjl variants` adds a variant without compiling the others again and requires
  3 GB of memory per variant (`fvsjl variants ALL` for all).
- **Smaller shared libraries.** The library with four variants compiled in advance has a size of 424 MB, including the Julia runtime; before, with two variants, one of its files alone had 640 MB. Each further variant adds about 10 MB. The functions are the same.
- **Faster first runs.** A run with a new combination of output tables no longer waits for the compilation of the simulation cycle (about 17 seconds). A stand of a prepared variant starts in one to two seconds.
- **Faster database output.** Runs that write many tables are up to nine times faster.

### Changes that can affect results

The previous version differed from FVS in the following cases; results can change accordingly.

- **Growth:** height growth of young trees in TT, UT and EM (last digit); diameter growth limits of small trees with `TREESZCP` in CR and in the first cycle of OP; tree ages in OC on the forests of region 5; `COMPRESS` in the first cycle in CI; crown calibration and crown competition factor of ORGANON in OC and OP.
- **Regeneration:** a tally more than 20 years after its disturbance adds no trees; planted heights in WC and PN after a clearcut with sprouts; random numbers of a second tally after `SETSITE` has changed the habitat type; habitat group of the plant association reference code in KT; stocking probability of species without trees.
- **Thinning and salvage:** thinning after `SETPTHIN`; `THINRDSL` with a SILVAH forest type after another thinning; `SALVAGE` and `SALVSP` are applied in the order given.
- **Fire and fuels:** fuel models after a complete removal of the trees, after a weak fire and directly after a fire with `FIRECALC`; oak-brush fuel models in UT, CR and TT; starting fuels of NE stands without trees; `TOPKILL` and `FERTILIZ` after a fire; sprouts after a pile burn and a wildfire in one cycle; snags from `SNAGINIT` in the year of a fire; potential fire report in the year of a fire.
- **Root disease:** snags of trees killed by the disease, crowns of new trees after a fire, and spore centers when cycles differ in length or centers exceed their number.
- **Carbon and volume:** harvested carbon with the Jenkins method and with alternative `VOLUME` methods; merchantable carbon in KT on the Colville forest; snag volumes in OP (red alder, Siuslaw) and KT (Colville); logs over 75 inches in region 4; trees with a stump higher than breast height.
- **Cover, mistletoe and structure:** crown shapes of `COVER` in AK, CA and OC; `CWEQN` with widths over 99.9 feet, and in metric units in BC and ON; several mistletoe damage codes on one tree; the structure class of the last report year and of stands with small height gaps.
- **Run control:** `RANNSEED` applies to all following stands of a run; the 40th cycle has 10 years in SN, NC, OC and OP; `NOTREES`, `CRNMULT` and the measurement periods of BC and ON follow FVS; the event monitor evaluates very long expressions as FVS does.

### Stability

- Ctrl-C ends the web app, and `docker stop` its container, also while a page is open in the browser.
- `fvsjl export` uses the variant that the database gives for each stand (previously SN for all), writes long coordinates correctly and accepts long lists of stands. Stands without growth measurement periods in the database no longer stop it.
- A misspelled section in a YAML stand file stops the run with an error; previously it was ignored.
- Runs no longer stop or continue indefinitely in these cases: 40 cycles; an output database that cannot be opened or written; a `VOLUME` stump height above a broken top; `SERLCORR` values without a solution; ON stands with trees up to 150 inches or with very low stocking; root disease with more spore centers than disease centers.
- `COVER`, `CLIMATE` or another extension that a variant does not include no longer invalidates the keywords of a later `MISTOE` block (BC, AK).

### Reports, tables and stand pictures

- `FVS_ATRTList`, `FVS_CalibStats`, `FVS_Hrv_Carbon`, `FVS_InvReference` and `FVS_Regen_Ingrow` are written under the same conditions and with the same content as in FVS. Sprout and statistics tables use the codes of `SPCODES`.
- The text report follows FVS in the order of the activity summary, the display of rejected cards, warnings, blank lines and values that exceed their field. A run that ends early leaves the same work files.
- Stand pictures follow FVS after fires, cuts with root disease, `COMPRESS` and added seedlings, and for stands without trees.

### Documentation

- **Eleven new tutorials.** Four present [landscape runs](docs/guide/tutorials/11-landscape-harvest.md): a shared harvest target, limits for contiguous clear cuts, alternative treatments of a stand and the spread of a pine beetle outbreak. The others cover the [web app](docs/guide/tutorials/06-web-app.md), [your own inventory](docs/guide/tutorials/07-own-inventory.md), [economics](docs/guide/tutorials/08-economics.md), [climate change](docs/guide/tutorials/09-climate.md), [root disease](docs/guide/tutorials/10-root-disease.md), [FIA stands](docs/guide/tutorials/17-fia-stands.md) and [FVSjl for FVS users](docs/guide/tutorials/19-fvs-users.md).
- The [library guide](docs/guide/LIBRARY.md#python) describes the use from Python, with a small module that also works with the Fortran library.
- Code blocks show their language.
- All pages have been revised. Installation steps for Windows were added.
- 52 stands of the comparison are now part of the test suite. Faults found in FVS during this work are described in [FVS_SOURCE_BUGS.md](docs/FVS_SOURCE_BUGS.md).

### Updating

- Installation from source: `fvsjl update`
- Container: `docker pull ghcr.io/bahaelaila7/fvsjl:0.4.2`

## 0.4.1

Not published separately. Its changes are included in 0.4.2.

## 0.4.0

The first release.

- All 24 geographic variants of FVS and all extensions of its source tree, except the Acadian variant (ACD), which was left out by choice.
- Input: keyword files and tree files of FVS, the same in readable form (YAML, CSV), and SQLite databases, FIA data included.
- Output: the summary (`.sum`), the database tables, the main text report (`.out`), tree lists, stand pictures, and the text of the `DEBUG` keyword.
- A web app (`fvsjl app`): plan what happens to a stand and see pictures, numbers and charts next to the same stand left alone.
- A container image with the app and the command, `ghcr.io/bahaelaila7/fvsjl`.
- `./install.sh` and one command, `fvsjl`, to run stands, draw pictures, convert files and store compiled variants.
- The command line of FVS with stop points and restart, and shared libraries with the names of FVS's own routines.
- Landscape runs (Parallel Processing Extension) and the insect and disease models, which current FVS programs no longer contain.
- 24 variants, 2,488 test cases and 12.5 million values compared with programs built from the Fortran source, without a difference.
- Known limits: [CERTIFICATION_STATUS.md](docs/status/CERTIFICATION_STATUS.md), "What is not covered". Faults found in FVS, and what FVSjl does about each: [FVS_SOURCE_BUGS.md](docs/FVS_SOURCE_BUGS.md).

No variant is certified yet: the final sweep of the FIA stands runs on this version.
