# Keywords

A keyword tells FVS one thing: how long to run, what to cut, when a fire comes. A run is a list of them. You will use about ten again and
again; the rest is for special cases. New to this? Do [the first tutorial](tutorials/01-first-stand.md) first.

- [I want to …](#i-want-to-): find the keyword for a task
- [Topics](#topics): the pages, with all details and an example for each keyword
- [How to read an entry](#how-to-read-an-entry), and [how a card is laid out](#how-a-card-is-laid-out)
- [A to Z](#a-to-z)

## I want to …

| Task | Keyword |
|---|---|
| **Set up a run** | |
| name the stand | [`STDIDENT`](keywords/run-setup.md#stdident) |
| say where it is, its slope, aspect, elevation and age | [`STDINFO`](keywords/run-setup.md#stdinfo) |
| give the site index | [`SITECODE`](keywords/run-setup.md#sitecode) |
| describe the sample plots | [`DESIGN`](keywords/run-setup.md#design) |
| set the first year, the number and the length of the cycles | [`INVYEAR`](keywords/run-setup.md#invyear), [`NUMCYCLE`](keywords/run-setup.md#numcycle), [`TIMEINT`](keywords/run-setup.md#timeint) |
| start from bare ground | [`NOTREES`](keywords/run-setup.md#notrees) |
| read stand and trees from a database | [`DATABASE`](keywords/output.md#database) |
| **Cut trees** | |
| thin down to a basal area | [`THINBBA`](keywords/thinning.md#thinbba) from below, [`THINABA`](keywords/thinning.md#thinaba) from above |
| thin down to a number of trees | [`THINBTA`](keywords/thinning.md#thinbta), [`THINATA`](keywords/thinning.md#thinata) |
| thin to a stand density index or a crown cover | [`THINSDI`](keywords/thinning.md#thinsdi), [`THINCC`](keywords/thinning.md#thincc) |
| cut a range of diameters, or everything | [`THINDBH`](keywords/thinning.md#thindbh) |
| cut by height | [`THINHT`](keywords/thinning.md#thinht) |
| thin whenever the stand gets too dense | [`THINAUTO`](keywords/thinning.md#thinauto), or [`IF`](keywords/events.md#if) with any thinning |
| spare or prefer a species | [`SPECPREF`](keywords/thinning.md#specpref), [`LEAVESP`](keywords/thinning.md#leavesp) |
| prune | [`PRUNE`](keywords/thinning.md#pruning-and-the-northeastern-density-thinning) |
| **Get new trees** | |
| plant | [`PLANT`](keywords/regeneration.md#plant) in an [`ESTAB`](keywords/regeneration.md#estab) block |
| add natural seedlings | [`NATURAL`](keywords/regeneration.md#natural) |
| turn stump sprouts off or change them | [`NOSPROUT`](keywords/regeneration.md#nosprout), [`SPROUT`](keywords/regeneration.md#sprout) |
| **Let things happen** | |
| do something when a condition is met | [`IF`](keywords/events.md#if) … `THEN` … `ENDIF` |
| compute a value of my own | [`COMPUTE`](keywords/events.md#compute) |
| burn the stand | [`SIMFIRE`](keywords/fire.md#simfire) in an [`FMIN`](keywords/fire.md#fmin) block |
| see how a fire would behave without burning | [`POTFIRE`](keywords/fire.md#potfire) |
| pile or treat the slash | [`FUELTRET`](keywords/fire.md#fueltret), [`PILEBURN`](keywords/fire.md#pileburn) |
| simulate insects or disease | [insects](keywords/insects.md), [blister rust](keywords/blister-rust.md), [mistletoe](keywords/mistletoe.md), [root disease](keywords/root-disease.md) |
| use a climate scenario | [`CLIMATE`](keywords/climate.md#climate) |
| **Change growth** | |
| make trees grow faster or slower | [`BAIMULT`](keywords/growth.md#baimult), [`HTGMULT`](keywords/growth.md#htgmult) |
| change mortality | [`MORTMULT`](keywords/growth.md#mortmult), [`FIXMORT`](keywords/growth.md#fixmort) |
| set the greatest density | [`SDIMAX`](keywords/run-setup.md#sdimax), [`BAMAX`](keywords/run-setup.md#bamax) |
| fertilize | [`FERTILIZ`](keywords/run-setup.md#fertiliz) |
| **Get results** | |
| write the summary table to a file | [`ECHOSUM`](keywords/output.md#echosum) |
| list every tree | [`TREELIST`](keywords/output.md#treelist-cutlist-atrtlist-and-fvsstand-text-files) |
| write tables to a database | [`DATABASE`](keywords/output.md#database) |
| get carbon | [`CARBREPT`](keywords/fire.md#carbrept) |
| get costs and revenues | [`ECON`](keywords/economics.md#econ) |
| get pictures of the stand | [`SVS`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords), drawn with [`bin/fvsjl-svs.jl`](TOOLS.md) |
| set the smallest log and the defect | [`VOLUME`](keywords/volume.md#volume), [`BFVOLUME`](keywords/volume.md#bfvolume), [`MCDEFECT`](keywords/volume.md#mcdefect) |

## Topics

| Page | Contents |
|---|---|
| [Stand and run setup](keywords/run-setup.md) | the stand, its site and plots, cycles, density limits, species groups, compression |
| [Growth and mortality](keywords/growth.md) | multipliers, calibration, fixed mortality, crowns |
| [Thinning and harvest](keywords/thinning.md) | every way to cut, preferences, pruning |
| [Planting and regeneration](keywords/regeneration.md) | planting, natural seedlings, sprouts, site preparation |
| [Volume and merchandising](keywords/volume.md) | log sizes, defect, volume equations |
| [Output and database](keywords/output.md) | the summary, tree lists, database tables |
| [Event monitor](keywords/events.md) | conditions and computed variables |
| [Fire, fuels and snags](keywords/fire.md) | fires, fuels, snags, salvage, carbon |
| [Economics](keywords/economics.md) | costs, revenues, present value |
| [Bark beetles, tussock moth and budworm](keywords/insects.md) | insect outbreaks |
| [White pine blister rust](keywords/blister-rust.md) | the rust, resistant stock, pruning |
| [Dwarf mistletoe](keywords/mistletoe.md) | infection, spread, control |
| [Western Root Disease](keywords/root-disease.md) | disease centers |
| [Westwide pine beetle](keywords/pine-beetle.md) | the beetle in one stand and between stands |
| [Climate-FVS](keywords/climate.md) | climate scenarios |
| [Canopy and shrub cover](keywords/cover.md) | the COVER reports |
| [ORGANON](keywords/organon.md) | variants OC and OP |
| [Landscape runs](keywords/landscape.md) | many stands together |

## How to read an entry

Most entries have the same parts: what the keyword does, its **parameters**, and an **example** in both forms.

- The number in `(n)` is the field on the card. The name before it is the name in YAML.
- A **date** is a year, or a cycle number from 1 to 40. Blank means cycle 1. Most keywords take 0 for "every cycle".
- A **species** is a letter code (`DF`), an FIA or PLANTS code, or the number of the species in the variant. 0, blank or `ALL` means all species,
  `-2` the second [species group](keywords/run-setup.md#species-groups). The codes of each variant are on its [page](../variants/).
- Rare keywords stand in tables, one row each.
- The keywords are the same in all 24 variants. A few do nothing in some of them; the entry says so.

The variant is not a keyword. You choose it when you start the run: `--variant IE`, or `variant: IE` in a YAML file.

## How a card is laid out

In a keyword file each line is a card: the keyword in columns 1 to 10, then fields of ten columns each.

```text
         1         2         3         4         5
12345678901234567890123456789012345678901234567890
THINBBA       2010.0      80.0
|         |         |
keyword   field 1   field 2
          year      basal area to leave
```

The same in YAML, where names replace columns:

```yaml
- THINBBA: { year: 2010, residual_basal_area: 80 }
```

Both forms give the same run. `bin/fvsjl-translate.jl` turns one into the other ([TOOLS.md](TOOLS.md)). There are two kinds of YAML file. The
[short one](FORMATS.md) describes a stand in plain names and is the best start; the [other](YAML_KEYWORDS.md) is an exact image of a keyword file.

**The order counts.** Keywords take effect in the order they are written: a species group must be defined before a thinning uses it, and of two
contradicting cards the later one wins. More in [YAML_KEYWORDS.md](YAML_KEYWORDS.md#order-significant-relationships-you-must-preserve).

## A to Z

<!-- A-Z: written by tools/gen_keyword_index.py -->

[A](#a) · [B](#b) · [C](#c) · [D](#d) · [E](#e) · [F](#f) · [G](#g) · [H](#h) · [I](#i) · [L](#l) · [M](#m) · [N](#n) · [O](#o) · [P](#p) · [Q](#q) · [R](#r) · [S](#s) · [T](#t) · [U](#u) · [V](#v) · [W](#w) · [Y](#y)


### A

| Keyword | Topic | What it does |
|---|---|---|
| [`ACTSRF`](keywords/insects.md#keywords-of-the-population-model-of-the-mountain-pine-beetle) | Bark beetles, tussock moth and budworm | Yearly values: bark surface actually killed, for calibration |
| [`ACTSUM`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Summary table and activity summary of each stand; table of all selected stands together, weighted by … |
| [`ADDFILE`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Unit from which keywords are read next |
| [`ADDFILE`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | Unit from which keywords are read from here on |
| [`ADDSTAND`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Number of copies of the stand, each with random numbers of its own |
| [`ADDTREES`](keywords/regeneration.md#addtrees) | Planting and regeneration | Bridges regeneration to an external regeneration-model executable |
| [`AGGPHERM`](keywords/insects.md#keywords-of-the-population-model-of-the-mountain-pine-beetle) | Bark beetles, tussock moth and budworm | Yearly values: multipliers of the population for attracting, repelling pheromones |
| [`AGGTHRES`](keywords/insects.md#keywords-of-the-population-model-of-the-mountain-pine-beetle) | Bark beetles, tussock moth and budworm | Threshold at which beetles gather |
| [`AGPLABEL`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | Next record(s), inside `IF` … `THEN`: labels of this group of activities |
| [`ALSOTRY`](keywords/events.md#then-alsotry-endif) | Event monitor | Starts another set of activities for the same condition |
| [`AMP`](keywords/insects.md#keywords-of-the-population-model-of-the-mountain-pine-beetle) | Bark beetles, tussock moth and budworm | By how much a tree that sends out attractant seems larger, default 1200 and 600 |
| [`ANIN`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | Old root disease models |
| [`ANNUCST`](keywords/economics.md#annucst) | Economics | Adds a fixed annual management cost ($/ac/yr) that accrues every year of the analysis horizon … |
| [`ANNURVN`](keywords/economics.md#further-economics-keywords) | Economics | Yearly revenue |
| [`APHERO`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Repelling, attracting pheromone |
| [`AREALOCS`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Unit, (2) factor for x and y, (3) factor for the area |
| [`AREALOCS`](keywords/pine-beetle.md#the-beetle-in-an-ordinary-run) | Westwide pine beetle | The area of the stand; form as in Landscape runs |
| [`ASHDEPTH`](keywords/insects.md#ashdepth) | Bark beetles, tussock moth and budworm | Sets the soil-ash depth (inches, `TMASHD`) used by the Mika-Moore stand-outbreak probability methods (2 … |
| [`ATRTLIDB`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_TreeList`, `FVS_CutList`, `FVS_ATRTList` |
| [`ATRTLIST`](keywords/output.md#treelist-cutlist-atrtlist-and-fvsstand-text-files) | Output and database | These cards write one line per tree record to a text file next to the keyword file |
| [`ATTRACT`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Beetle, (2) smallest DBH that attracts, (3) multiplier for damaged trees, default 1, (4) factor from the … |
| [`AUTALLY`](keywords/regeneration.md#autally) | Planting and regeneration | Enables automatic tallies after thinnings (`LAUTAL = true`) — the AUTOES trigger that runs a … |
| [`AUTOESTB`](keywords/climate.md#autoestb) | Climate-FVS | Turns on climate-driven automatic establishment — the model adds ingrowth on its own when stand stocking … |
| [`AUTOID`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Makes management ids |

### B

| Keyword | Topic | What it does |
|---|---|---|
| [`BAIMULT`](keywords/growth.md#baimult) | Growth and mortality | Multiplies large-tree diameter growth — specifically the diameter- squared / basal-area increment … |
| [`BAMAX`](keywords/run-setup.md#bamax) | Stand and run setup | Pins the stand's maximum basal area (BAMAX, ft²/acre — basal area is the cross-sectional area of tree … |
| [`BBCLEAR`](keywords/root-disease.md#bbclear) | Western Root Disease | Suppresses the model's default bark-beetle coupling: clears the auto-enabled bark-beetle-on-root-disease … |
| [`BBOUT`](keywords/root-disease.md#rrdout--rrecho--smcout--bbout--report-requests) | Western Root Disease | Request WRD diagnostic / echo outputs — `RRDOUT` the root-disease detail output, `RRECHO` the keyword … |
| [`BBTYPE1`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | Attack when many trees are large |
| [`BBTYPE2`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | After windthrow: the same fields; defaults 0, 10, 0.88 |
| [`BBTYPE3`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | On infected trees |
| [`BBTYPE4`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | Fields of `BBTYPE3`, defaults 4, 1, 0.4, 0.75 |
| [`BEETLES`](keywords/insects.md#keywords-of-the-population-model-of-the-mountain-pine-beetle) | Bark beetles, tussock moth and budworm | Beetles per acre at the start, default 500 |
| [`BETTER`](keywords/insects.md#keywords-of-the-population-model-of-the-mountain-pine-beetle) | Bark beetles, tussock moth and budworm | Weight of each tree attribute when trees are put into classes, default 1 and 4 |
| [`BFDEFECT`](keywords/volume.md#bfdefect) | Volume and merchandising | Sets a per-species board-foot defect curve with the same 5/10/15/20/25″ layout, interpolation, and flat … |
| [`BFFDLN`](keywords/volume.md#bffdln) | Volume and merchandising | Sets the two board-foot log-linear form-model coefficients B0/B1 — the board-side analogue of `MCFDLN` |
| [`BFVOLEQU`](keywords/volume.md#defect-by-diameter-fia-volumes-and-old-equations) | Volume and merchandising | BC and ON: (1) species, (2) size at which the equation changes and (3) its code; two more records of 14 … |
| [`BFVOLUME`](keywords/volume.md#bfvolume) | Volume and merchandising | Overrides the board-foot merchantability standards — the minimum DBH, top diameter inside bark, and … |
| [`BIOMASS`](keywords/insects.md#biomass) | Bark beetles, tussock moth and budworm | Selects the foliage-biomass assignment method (`IBMTYP`, 1–4) that gives each host tree its … |
| [`BKPKILL`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Bad years for the beetles |
| [`BKPOUT`](keywords/pine-beetle.md#bmin) | Westwide pine beetle | `<stem>.bmb` or `FVS_BM_BKP`: beetle kill by size class |
| [`BMDAMAGE`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Attacks found in the inventories count, if the inventory is at most (1) years old, default 2 |
| [`BMDETAIL`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Obsolete |
| [`BMDVOUT`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Obsolete |
| [`BMFDBK`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | The outbreak dampens itself once the mean beetle kill of the landscape exceeds (1), default 50 |
| [`BMHIST`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Trees attacked before the start |
| [`BMIN`](keywords/pine-beetle.md#bmin) | Westwide pine beetle | Opens the Westwide Pine Beetle stand-level keyword block and marks WWPB active |
| [`BMIN`](keywords/pine-beetle.md#the-beetle-in-an-ordinary-run) | Westwide pine beetle | The tables |
| [`BMOUT`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Blank or 0 = file `<stem>.bmc`, one line per stand and year |
| [`BMPARM`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Beetle: 1 mountain pine, 2 western pine, 3 *Ips*, 4 both pine beetles (FVS reads outside its arrays there |
| [`BMPPIN`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | The Westwide Pine Beetle for all stands (every variant but CS, LS, NE, ON and SN, which give error 11) |
| [`BMPPIN`](keywords/pine-beetle.md#the-beetle-in-an-ordinary-run) | Westwide pine beetle | The options of the model |
| [`BMTOTALS`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Read as `BMOUT` |
| [`BORATE`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | Borax on fresh stumps, annosus only |
| [`BRCLST`](keywords/blister-rust.md#brust) | White pine blister rust | List of trees, list of cankers |
| [`BROUT`](keywords/blister-rust.md#brust) | White pine blister rust | Summary table, 0 = off, default on |
| [`BRSEED`](keywords/blister-rust.md#brust) | White pine blister rust | Seed of the random numbers of the model |
| [`BRTLST`](keywords/blister-rust.md#brust) | White pine blister rust | List of trees, list of cankers |
| [`BRUST`](keywords/blister-rust.md#brust) | White pine blister rust | Opens the block |
| [`BUDWORM`](keywords/regeneration.md#age-budworm-survey-and-random-numbers) | Planting and regeneration | First and (2) last year of a budworm outbreak, up to 20 cards |
| [`BURNCST`](keywords/economics.md#further-economics-keywords) | Economics | Cost of a burn, of mechanical site preparation |
| [`BURNPREP`](keywords/regeneration.md#burnprep) | Planting and regeneration | Schedules broadcast-burn site preparation (activity 491) |
| [`BURNREDB`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_BurnReport` |
| [`BURNREPT`](keywords/fire.md#fire-reports-and-their-classes) | Fire, fuels and snags | Conditions of each fire: moisture, wind, fuel models, flame length, scorch height, type of fire |
| [`BWOUTPUT`](keywords/insects.md#wsbw) | Bark beetles, tussock moth and budworm | 1 = write `<stem>_WITHIN.TAB`, `_CANOPY`, `_DEFSUM`, `_PARAMS`, `_ANNUAL`, `_DEFOL`, `_DYNAMICS` |
| [`BWSPRAY`](keywords/insects.md#wsbw) | Bark beetles, tussock moth and budworm | 1 = in year (2), 2 = when defoliation exceeds (2) percent |
| [`BYMGMID`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Groups the output of `YIELDS`, with a composite table for each group |
| [`BYMSPLB`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Groups the output of `YIELDS`, with a composite table for each group |
| [`BYSPLAB`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Groups the output of `YIELDS`, with a composite table for each group |
| [`BYSTAND`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Groups the output of `YIELDS`, with a composite table for each group |

### C

| Keyword | Topic | What it does |
|---|---|---|
| [`CALBSTAT`](keywords/output.md#calbstat) | Output and database | Writes the calibration statistics to a text file: a heading with the stand and its site, a line CAL … |
| [`CALBSTDB`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_CalibStats`: the scale factors found by calibration |
| [`CANCALC`](keywords/fire.md#cancalc) | Fire, fuels and snags | Sets how the FFE computes canopy base height and canopy bulk density for the potential-fire and … |
| [`CANFMT`](keywords/blister-rust.md#brust) | White pine blister rust | Next record |
| [`CANFPROF`](keywords/fire.md#fire-reports-and-their-classes) | Fire, fuels and snags | Canopy fuel by height, one row per foot, to the database table `FVS_CanProfile` |
| [`CANKDATA`](keywords/blister-rust.md#brust) | White pine blister rust | Canker inventory |
| [`CANOPY`](keywords/cover.md#canopy) | Canopy and shrub cover | Enables the canopy model: per-tree crown width, crown shape, and foliage biomass, aggregated into the … |
| [`CARBCALC`](keywords/fire.md#carbcalc) | Fire, fuels and snags | Selects the carbon-accounting method and reporting units for the Stand Carbon Report |
| [`CARBCUT`](keywords/fire.md#fire-reports-and-their-classes) | Fire, fuels and snags | Carbon in harvested products: in use, in landfills, emitted |
| [`CARBREDB`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_Carbon`, `FVS_Hrv_Carbon` |
| [`CARBREPT`](keywords/fire.md#carbrept) | Fire, fuels and snags | Requests the per-cycle Stand Carbon Report, which tallies the stand's carbon pools — live … |
| [`CARRY`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | Accepted |
| [`CCADJ`](keywords/growth.md#crown-width-canopy-cover-and-frozen-ground) | Growth and mortality | Date, (2) coefficient of crown overlap in percent canopy cover, default 1 |
| [`CFIMCALC`](keywords/fire.md#cfimcalc) | Fire, fuels and snags | Sets the time steps of the CFIM model (USECFIM) |
| [`CFVOLEQU`](keywords/volume.md#defect-by-diameter-fia-volumes-and-old-equations) | Volume and merchandising | BC and ON: (1) species, (2) size at which the equation changes and (3) its code; two more records of 14 … |
| [`CHEAPO`](keywords/output.md#cheapo) | Output and database | Writes the text file of the old CHEAPO economics program: in each cycle, for every 1-inch DBH class from … |
| [`CHEMICAL`](keywords/insects.md#chemical) | Bark beetles, tussock moth and budworm | Applies a larvicide treatment: reduces the tussock-moth survival for one life-phase / instar by the … |
| [`CLIMATE`](keywords/climate.md#climate) | Climate-FVS | Opens the Climate-FVS block and reads sub-keyword cards (`CLIMDATA`, `GROWMULT`, `MORTMULT`, `MXDENMLT` … |
| [`CLIMDATA`](keywords/climate.md#climdata) | Climate-FVS | Supplies the climate attribute-score table that drives the whole extension |
| [`CLIMREDB`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_Climate` |
| [`CLIMREPT`](keywords/climate.md#climrept) | Climate-FVS | Requests the Climate-FVS output report, printed in the main text report (run_keyfile(...; output = … |
| [`CLOSE`](keywords/insects.md#wsbw) | Bark beetles, tussock moth and budworm | Management id (next record), seed, first year for a run without FVS, files, text up to `END` |
| [`CLOSE`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Unit |
| [`CLOSE`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | Unit to close, (2) unit from which keywords are read next, default 15 = the keyword file |
| [`CMUNIT`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Stands with one management id are chosen together / one by one (default) |
| [`COMPID`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Next record: 4 characters that name the composite tables, the label records |
| [`COMPOSIT`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Summary table and activity summary of each stand; table of all selected stands together, weighted by … |
| [`COMPRESS`](keywords/run-setup.md#compress) | Stand and run setup | Schedules tree-record compression at a given date: the record list is clustered down to a target number … |
| [`COMPUTDB`](keywords/output.md#computdb) | Output and database | `COMPUTDB` (inside a `DATABASE` block) enables the FVS_Compute table: the per-cycle values of the … |
| [`COMPUTDB`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_Compute`: the variables of `COMPUTE` |
| [`COMPUTE`](keywords/events.md#compute) | Event monitor | `COMPUTE` opens an event-monitor user-variable block, read as `NAME = expression` assignments until a … |
| [`COPYCOMP`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Unit, default 4 = `.sum`: the same tables without headings |
| [`COPYSUM`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Unit, default 4 = `.sum`: the same tables without headings |
| [`COVER`](keywords/cover.md#cover) | Canopy and shrub cover | Opens the COVER block and schedules the cover report |
| [`CRITAD`](keywords/insects.md#keywords-of-the-population-model-of-the-mountain-pine-beetle) | Bark beetles, tussock moth and budworm | Beetles per unit of bark surface that kill a tree, default 1.5 |
| [`CRNMULT`](keywords/growth.md#crnmult) | Growth and mortality | Multiplies the crown-ratio change of the selected species, adjusting how quickly crowns recede or expand … |
| [`CRTSTART`](keywords/insects.md#crtstart) | Bark beetles, tussock moth and budworm | Critical-probability start method (`ITMETH=2`): a scheduled outbreak begins on this stand only when the … |
| [`CUROUTBK`](keywords/insects.md#curoutbk) | Bark beetles, tussock moth and budworm | Declares that an outbreak is already in progress at the start of the run (`LINPRG`), so the first cycle … |
| [`CURRMORT`](keywords/insects.md#currmort) | Bark beetles, tussock moth and budworm | Supplies the current (already-observed) mortality by size class (`CURRMR`) and schedules a cycle-1 … |
| [`CUTEFF`](keywords/thinning.md#cuteff) | Thinning and harvest | Sets the default cut efficiency — the proportion of the selected trees that a thin actually removes when … |
| [`CUTLIDB`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_TreeList`, `FVS_CutList`, `FVS_ATRTList` |
| [`CUTLIST`](keywords/output.md#cutlist) | Output and database | `CUTLIST` requests the list of trees removed by thinning/harvest — the FVS_CutList table |
| [`CUTLIST`](keywords/output.md#treelist-cutlist-atrtlist-and-fvsstand-text-files) | Output and database | These cards write one line per tree record to a text file next to the keyword file |
| [`CVNOHEAD`](keywords/cover.md#cvnohead) | Canopy and shrub cover | Also writes the cover data, one line per row and without headings, to the unit in field 1 |
| [`CVOUTPUT`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Prints the `COVER` reports |
| [`CWEQN`](keywords/growth.md#crown-width-canopy-cover-and-frozen-ground) | Growth and mortality | Species, blank = all, (2) DBH where the equation changes |
| [`CYCLEAT`](keywords/run-setup.md#cycleat) | Stand and run setup | Requests an extra cycle boundary at a specific calendar year |

### D

| Keyword | Topic | What it does |
|---|---|---|
| [`DAMAGE`](keywords/insects.md#wsbw) | Bark beetles, tussock moth and budworm | Table of the damage to each tree class / none (default) |
| [`DATABASE`](keywords/output.md#database) | Output and database | `DATABASE` opens the DBS (DataBase Structured output) block, read line-by-line until a closing `END` |
| [`DATASCRN`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | Smallest and (2) largest DBH of the tree records to read (largest is excluded), (3) species they apply … |
| [`DATELIST`](keywords/insects.md#datelist) | Bark beetles, tussock moth and budworm | Requests a date-list report of scheduled outbreaks |
| [`DCFOUND`](keywords/insects.md#keywords-of-the-population-model-of-the-mountain-pine-beetle) | Bark beetles, tussock moth and budworm | Direct control, yearly values: share of attacked trees sprayed, share of beetles killed |
| [`DCPKILL`](keywords/insects.md#keywords-of-the-population-model-of-the-mountain-pine-beetle) | Bark beetles, tussock moth and budworm | Direct control, yearly values: share of attacked trees sprayed, share of beetles killed |
| [`DEBUG`](keywords/cover.md#debug) | Canopy and shrub cover | Nothing |
| [`DEBUG`](keywords/insects.md#debug--nodebug) | Bark beetles, tussock moth and budworm | Makes the DFB model write its debug text to the main report |
| [`DEBUG`](keywords/insects.md#debug--debutree) | Bark beetles, tussock moth and budworm | Makes the model write its debug text to the main report (and forces the report level to 2) |
| [`DEBUG`](keywords/insects.md#debug--nodebug-1) | Bark beetles, tussock moth and budworm | Makes the MPB model write its debug text to the main report |
| [`DEBUG`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Unit of the report |
| [`DEBUG`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Debug output, text up to `END` |
| [`DEBUG`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | Writes the debug text of FVS's routines to the text report |
| [`DEBUTREE`](keywords/insects.md#debug--debutree) | Bark beetles, tussock moth and budworm | Makes the model write its debug text to the main report (and forces the report level to 2) |
| [`DEFCCUT`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | A stand is clear cut below (1) a top height, default 10 ft, and (2) a density, default 60 trees per acre |
| [`DEFECT`](keywords/volume.md#defect-by-diameter-fia-volumes-and-old-equations) | Volume and merchandising | 0 or blank both volumes, 1 cubic feet (east: pulpwood), 2 board feet (east: sawtimber) |
| [`DEFOL`](keywords/insects.md#wsbw) | Bark beetles, tussock moth and budworm | Date, (2) species, 0 = all hosts, (3) part of the crown (tree size and third), 0 = all, defoliation in … |
| [`DEFULMOD`](keywords/fire.md#defulmod) | Fire, fuels and snags | Defines a new custom fuel model or alters an existing standard one, so the user can supply a … |
| [`DELOTAB`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | Table to leave out of the text report: 1 stand composition, 2 sample trees, 3 summary, 4 activity … |
| [`DESIGN`](keywords/run-setup.md#design) | Stand and run setup | Describes the inventory sampling design so FVS can expand the tree records to per-acre values |
| [`DETLARVA`](keywords/insects.md#detlarva) | Bark beetles, tussock moth and budworm | Sets a deterministic egg-mass distribution (`IEGTYP=2`) for one host: the egg counts in the three tree … |
| [`DEVFACT`](keywords/blister-rust.md#brust) | White pine blister rust | Date, 0 = now, (2) species, (3)–(6) spread of the infection between trees for the stock types 1–4, 0.01 … |
| [`DFB`](keywords/insects.md#dfb) | Bark beetles, tussock moth and budworm | Opens the Douglas-fir beetle block and activates the model for the stand (`LDFBON`) |
| [`DFBECHO`](keywords/insects.md#dfbecho) | Bark beetles, tussock moth and budworm | Requests the DFB post-processor output file (`JODFBX`); the following record names the file |
| [`DFBIOMAS`](keywords/insects.md#dfbiomas--gfbiomas) | Bark beetles, tussock moth and budworm | Override the foliage-biomass and percent-new-foliage distribution parameters for Douglas-fir … |
| [`DFTM`](keywords/insects.md#dftm) | Bark beetles, tussock moth and budworm | Opens the Douglas-fir tussock moth block and activates the model for the stand |
| [`DFTMECHO`](keywords/insects.md#dftmecho) | Bark beetles, tussock moth and budworm | Requests the DFTM post-processor output file; the following record names the file |
| [`DGSTDEV`](keywords/growth.md#dgstdev) | Growth and mortality | Sets `DGSD`, the number of standard deviations to which the stochastic serial-correlation … |
| [`DISPERSE`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Starts the model |
| [`DMAUTO`](keywords/mistletoe.md#dmauto) | Dwarf mistletoe | Sets the two decay terms of the NISI double-exponential falls off with distance for like-class (`alpha`) … |
| [`DMBCA`](keywords/mistletoe.md#keywords-of-the-spatial-model-bc) | Dwarf mistletoe | Biological control |
| [`DMBCI`](keywords/mistletoe.md#keywords-of-the-spatial-model-bc) | Dwarf mistletoe | Biological control |
| [`DMCAP`](keywords/mistletoe.md#keywords-of-the-spatial-model-bc) | Dwarf mistletoe | Species, (2) greatest density of infection, default 3 |
| [`DMCLUMP`](keywords/mistletoe.md#keywords-of-the-spatial-model-bc) | Dwarf mistletoe | Date, (2) variance divided by mean of the number of stems per plot: how clumped the trees stand |
| [`DMCRTHRD`](keywords/mistletoe.md#keywords-of-the-spatial-model-bc) | Dwarf mistletoe | Five records of three fields (10 columns): how ratings 1 to 5 are divided over the upper, middle and … |
| [`DMDEATH`](keywords/mistletoe.md#keywords-of-the-spatial-model-bc) | Dwarf mistletoe | Species, (2) yearly death rate of mistletoe plants, default 0.08 |
| [`DMETUNE`](keywords/mistletoe.md#keywords-of-the-spatial-model-bc) | Dwarf mistletoe | Species, (2) multiplier of spread to other trees, of increase within a tree, of both |
| [`DMFLOWER`](keywords/mistletoe.md#keywords-of-the-spatial-model-bc) | Dwarf mistletoe | Species, (2) years until a mistletoe plant flowers, default 4 |
| [`DMITUNE`](keywords/mistletoe.md#keywords-of-the-spatial-model-bc) | Dwarf mistletoe | Species, (2) multiplier of spread to other trees, of increase within a tree, of both |
| [`DMKTUNE`](keywords/mistletoe.md#keywords-of-the-spatial-model-bc) | Dwarf mistletoe | Species, (2) rating from which a tree spreads seeds, 0 to 6 |
| [`DMLIGHT`](keywords/mistletoe.md#keywords-of-the-spatial-model-bc) | Dwarf mistletoe | Species |
| [`DMOPAQ`](keywords/mistletoe.md#keywords-of-the-spatial-model-bc) | Dwarf mistletoe | How much foliage stops seeds |
| [`DMOPQMLT`](keywords/mistletoe.md#keywords-of-the-spatial-model-bc) | Dwarf mistletoe | How much foliage stops seeds |
| [`DMSED`](keywords/mistletoe.md#keywords-of-the-spatial-model-bc) | Dwarf mistletoe | Seed, 0 = from the clock |
| [`DMSTUNE`](keywords/mistletoe.md#keywords-of-the-spatial-model-bc) | Dwarf mistletoe | Species, (2) multiplier of spread to other trees, of increase within a tree, of both |
| [`DMTABLE`](keywords/mistletoe.md#keywords-of-the-spatial-model-bc) | Dwarf mistletoe | Accepted; nothing in FVS reads it |
| [`DNSCALC`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | Density in `BBTYPE1` |
| [`DRIVERS`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | No longer supported by FVS. No effect |
| [`DROUGHT`](keywords/fire.md#drought--no-op-in-sn) | Fire, fuels and snags | Marks a span of drought years that (in the UT/CR/LS variants) dry the fuel model and raise fire intensity |
| [`DSNESTAB`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | No longer supported by FVS. No effect |
| [`DSNIN`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | Next record: name of the output / input database |
| [`DSNOUT`](keywords/output.md#dsnout) | Output and database | `DSNOUT` names the output SQLite database file for the `DATABASE` block |
| [`DSNOUT`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | Next record: name of the output / input database |
| [`DUFFPROD`](keywords/fire.md#duffprod) | Fire, fuels and snags | Sets the proportion of each decayed fuel pool that becomes duff (versus being respired to the air) as it … |
| [`DWDCVDB`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_Down_Wood_Vol`, `FVS_Down_Wood_Cov` |
| [`DWDCVOUT`](keywords/fire.md#fire-reports-and-their-classes) | Fire, fuels and snags | Volume (cubic feet per acre), cover (percent) of down wood by size and hardness |
| [`DWDVLDB`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_Down_Wood_Vol`, `FVS_Down_Wood_Cov` |
| [`DWDVLOUT`](keywords/fire.md#fire-reports-and-their-classes) | Fire, fuels and snags | Volume (cubic feet per acre), cover (percent) of down wood by size and hardness |

### E

| Keyword | Topic | What it does |
|---|---|---|
| [`ECHO`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | The keywords are listed in the text report (default) / are not |
| [`ECHOSUM`](keywords/output.md#echosum) | Output and database | `ECHOSUM` requests that FVS write the stand-summary table (the `.sum` file) to output |
| [`ECON`](keywords/economics.md#econ) | Economics | Opens (and, with its matching `END`, closes) the economic-analysis block |
| [`ECONRPTS`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_EconSummary`, `FVS_EconHarvestValue` |
| [`EMERINC`](keywords/insects.md#keywords-of-the-population-model-of-the-mountain-pine-beetle) | Bark beetles, tussock moth and budworm | Number of steps in which beetles emerge, default 10 |
| [`ENDFILE`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Unit |
| [`ENDFILE`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | Unit, default the summary file: ends the file |
| [`ENDIF`](keywords/events.md#then-alsotry-endif) | Event monitor | Ends the `IF` |
| [`EPIPROB`](keywords/insects.md#epiprob) | Bark beetles, tussock moth and budworm | Overrides the model-computed stand-outbreak probability used by `RANSTART` with a fixed value (`EPIPRB` … |
| [`ESRANSD`](keywords/regeneration.md#age-budworm-survey-and-random-numbers) | Planting and regeneration | Seed of the random numbers of the establishment model; 0 = from the clock, blank = the original seed |
| [`ESTAB`](keywords/regeneration.md#estab) | Planting and regeneration | Opens an establishment packet and reads cards until `END` |
| [`EXACT`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Split the last stand so that the target is met exactly (default) / take whole stands |
| [`EXCISE`](keywords/blister-rust.md#brust) | White pine blister rust | Cuts cankers out of the stem |
| [`EXSPECS`](keywords/blister-rust.md#brust) | White pine blister rust | Limits for `EXCISE` |
| [`EXYRMORT`](keywords/insects.md#exyrmort) | Bark beetles, tussock moth and budworm | Sets the mean and standard deviation of the number of Douglas-fir trees killed per acre per outbreak-year |
| [`EZCRUISE`](keywords/regeneration.md#age-budworm-survey-and-random-numbers) | Planting and regeneration | Regeneration is predicted at the time of the disturbance or of the inventory |

### F

| Keyword | Topic | What it does |
|---|---|---|
| [`FERTILIZ`](keywords/run-setup.md#fertiliz) | Stand and run setup | Schedules a fertilizer application, modeling a 200-lb-nitrogen dose |
| [`FIAVBC`](keywords/volume.md#defect-by-diameter-fia-volumes-and-old-equations) | Volume and merchandising | Cubic volumes, biomass and carbon by the FIA's national equations |
| [`FIRECALC`](keywords/fire.md#firecalc) | Fire, fuels and snags | Selects the fire-behavior calculation logic |
| [`FIXCW`](keywords/growth.md#crown-width-canopy-cover-and-frozen-ground) | Growth and mortality | Date, (2) species, (3) multiplier of crown width, default 1, for trees with (4) DBH at least 0 and (5) … |
| [`FIXDG`](keywords/growth.md#fixdg) | Growth and mortality | A one-shot diameter-growth scaler |
| [`FIXHTG`](keywords/growth.md#fixhtg) | Growth and mortality | The one-shot height-growth analogue of `FIXDG`: in the cycle containing the date, multiply the height … |
| [`FIXMORT`](keywords/growth.md#fixmort) | Growth and mortality | A one-shot forced-mortality override applied in the cycle containing the date, after the normal … |
| [`FLAMEADJ`](keywords/fire.md#flameadj) | Fire, fuels and snags | Adjusts the fire's computed flame length and the fraction of crown material consumed, letting the user … |
| [`FMIN`](keywords/fire.md#fmin) | Fire, fuels and snags | Opens the Fire and Fuels Extension keyword block and activates the FFE for the stand |
| [`FMODLIST`](keywords/fire.md#fire-reports-and-their-classes) | Fire, fuels and snags | Date, (2) fuel model, (3) 0 = the model may be chosen, 1 = it may not, −1 = as by default |
| [`FMORTMLT`](keywords/fire.md#fmortmlt) | Fire, fuels and snags | Multiplies the fire-caused mortality probability for a species within a DBH window — a knob to calibrate … |
| [`FQUALDEV`](keywords/insects.md#wsbw) | Bark beetles, tussock moth and budworm | 1 = during an outbreak parasitism rises, larvae take longer, pupae weigh less (default); 2 = it stays … |
| [`FQUALWT`](keywords/insects.md#wsbw) | Bark beetles, tussock moth and budworm | 1 = during an outbreak parasitism rises, larvae take longer, pupae weigh less (default); 2 = it stays … |
| [`FUELDCAY`](keywords/fire.md#fueldcay) | Fire, fuels and snags | Sets the annual decay rate of specific fuel size classes for one fuel decay class (the species-group … |
| [`FUELFOTO`](keywords/fire.md#fire-reports-and-their-classes) | Fire, fuels and snags | Initial fuels from a photo guide |
| [`FUELINIT`](keywords/fire.md#fuelinit) | Fire, fuels and snags | Sets the stand's initial hard (sound) surface-fuel loadings, in tons/acre, by piece-size class … |
| [`FUELMODL`](keywords/fire.md#fuelmodl) | Fire, fuels and snags | Forces the fire to use one or more specified standard fire-behavior fuel models (instead of the FFE … |
| [`FUELMOVE`](keywords/fire.md#fuelmove) | Fire, fuels and snags | Transfers fuel from one size pool to another on a given date — used to model mechanical treatments … |
| [`FUELMULT`](keywords/fire.md#fuelmult) | Fire, fuels and snags | Scales the total fuel decay rate of every size class by a per-decay-class multiplier — a quick way to … |
| [`FUELOUT`](keywords/fire.md#fire-reports-and-their-classes) | Fire, fuels and snags | All fuels, year by year: surface fuel by size, snags, live trees, removals |
| [`FUELPOOL`](keywords/fire.md#fuelpool) | Fire, fuels and snags | Assigns a species to a fuel decay class, controlling how fast that species' dead wood rots once it … |
| [`FUELREDB`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_Consumption` |
| [`FUELREPT`](keywords/fire.md#fire-reports-and-their-classes) | Fire, fuels and snags | Fuel consumed by each fire, exposed mineral soil, smoke |
| [`FUELSOFT`](keywords/fire.md#fuelsoft) | Fire, fuels and snags | Sets the stand's initial soft (rotten/decayed) surface-fuel loadings, in tons/acre, for the nine woody … |
| [`FUELSOUT`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_Fuels` |
| [`FUELTRET`](keywords/fire.md#fueltret) | Fire, fuels and snags | Adjusts the surface-fuel bed depth after a fuel treatment (piling, lop-and-scatter, crushing), which … |
| [`FVSSTAND`](keywords/output.md#treelist-cutlist-atrtlist-and-fvsstand-text-files) | Output and database | These cards write one line per tree record to a text file next to the keyword file |

### G

| Keyword | Topic | What it does |
|---|---|---|
| [`GENDEFOL`](keywords/insects.md#wsbw) | Bark beetles, tussock moth and budworm | Defoliation comes from BUDLITE. (1) 1 = an outbreak is going on, (2) year in which the last one started … |
| [`GENOTYPE`](keywords/insects.md#keywords-of-the-population-model-of-the-mountain-pine-beetle) | Bark beetles, tussock moth and budworm | Number of genotypes, 1–3, default 2, (2)–(4) feet each can fly, default 3000, 500, 500 |
| [`GFBIOMAS`](keywords/insects.md#dfbiomas--gfbiomas) | Bark beetles, tussock moth and budworm | Override the foliage-biomass and percent-new-foliage distribution parameters for Douglas-fir … |
| [`GROWMULT`](keywords/climate.md#growmult) | Climate-FVS | Applies a climate-caused growth multiplier to a species (or all species) starting at a cycle |
| [`GROWRATE`](keywords/blister-rust.md#brust) | White pine blister rust | Canker growth in centimeters per year |
| [`GROWTH`](keywords/growth.md#growth) | Growth and mortality | Declares the *type and measurement period* of the input growth data that FVS uses when it … |

### H

| Keyword | Topic | What it does |
|---|---|---|
| [`HABGROUP`](keywords/regeneration.md#habgroup) | Planting and regeneration | Requests a printed listing of the habitat-type groups table |
| [`HABSUIT`](keywords/insects.md#keywords-of-the-population-model-of-the-mountain-pine-beetle) | Bark beetles, tussock moth and budworm | Suitability of the habitat, default 1 |
| [`HRVFXCST`](keywords/economics.md#further-economics-keywords) | Economics | Fixed cost of each harvest |
| [`HRVRVN`](keywords/economics.md#hrvrvn) | Economics | Defines harvest revenue by species and DBH/DIB class — the per-unit price received for removed trees of … |
| [`HRVVRCST`](keywords/economics.md#hrvvrcst) | Economics | Defines a variable harvest cost by DBH class — the per-unit cost of cutting trees whose DBH falls in … |
| [`HTADJ`](keywords/regeneration.md#htadj) | Planting and regeneration | Sets a per-species height adjustment (`HTADJ`) added to each established tree's height before the … |
| [`HTGMULT`](keywords/growth.md#htgmult) | Growth and mortality | Multiplies large-tree height growth of the selected species from the given date onward |
| [`HTGSTOP`](keywords/growth.md#htgstop) | Growth and mortality | A scheduled top-damage event that *scales height growth* — a way to model a top-damaging disturbance … |

### I

| Keyword | Topic | What it does |
|---|---|---|
| [`IF`](keywords/events.md#if) | Event monitor | `IF` begins an event-monitor conditional |
| [`INACT`](keywords/blister-rust.md#brust) | White pine blister rust | Date, 0 = now, share of cankers that become inactive each year (2) on branches, default 0.05, (3) on the … |
| [`INFCOLO`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | Share of the roots that the disease takes over after death |
| [`INFKILL`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | Share of the roots that is infected when a tree dies |
| [`INFMULT`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | Probability of infection: fields as in `TTDMULT` |
| [`INFSIMS`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | Number of simulations of the infection inside centers, default 1, (2) any value = report, (3) its unit |
| [`INGROW`](keywords/regeneration.md#ingrow) | Planting and regeneration | Enables automatic ingrowth (`LINGRW = true`) — the model's periodic addition of ingrowth trees on the … |
| [`INITMORT`](keywords/insects.md#initmort) | Bark beetles, tussock moth and budworm | Overrides the Cole initial mortality by size class (`ZINMOR`, the fraction of each class killed in the … |
| [`INOCLIFE`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | Decay of dead roots |
| [`INOCSPAN`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | Shortest life of the disease in dead roots, in years |
| [`INPFILE`](keywords/organon.md#organon) | ORGANON | Next record: an ORGANON input file (`.INP`) with the stand and the trees |
| [`INTERACT`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Year whose master cycle is done in two phases, so that stands see each other in the middle of the cycle |
| [`INVMORT`](keywords/insects.md#invmort) | Bark beetles, tussock moth and budworm | Uses inventoried attack data from the tree list (`LINVMR`): trees flagged as successfully attacked … |
| [`INVSTATS`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_Stats_Species`, `FVS_Stats_Stand`: statistics of the inventory |
| [`INVYEAR`](keywords/run-setup.md#invyear) | Stand and run setup | Records the calendar year of the inventory, i.e. the year the tree list was measured |
| [`IPSDV`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | *Ips* weaken trees for the main beetle |

### L

| Keyword | Topic | What it does |
|---|---|---|
| [`LABWTS`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Unit: writes labels and weights of the stands |
| [`LABWTSID`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Next record: 4 characters that name the composite tables, the label records |
| [`LANDOUT`](keywords/fire.md#fire-reports-and-their-classes) | Fire, fuels and snags | For landscape runs |
| [`LATITUDE`](keywords/insects.md#latitude) | Bark beetles, tussock moth and budworm | Sets the forest latitude (`FORLAT`) used by the population-dynamics resistance/emergence model |
| [`LBSCFV`](keywords/economics.md#further-economics-keywords) | Economics | Pounds per cubic foot, (2) species: puts tons into the log stock table |
| [`LDMGMTID`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Unit of records "stand id, new management id (columns 10-13)", ended by `-999` |
| [`LEAVESP`](keywords/thinning.md#leavesp) | Thinning and harvest | Marks a species as protected (leave) — a "leave" species is excluded from *every* thin: its trees count … |
| [`LIGHTN`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Date, (2) strikes per acre and year, default 0.002 |
| [`LOCATE`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | Latitude, (2) longitude, (3) state code, (4) county code |

### M

| Keyword | Topic | What it does |
|---|---|---|
| [`MAINOUT`](keywords/pine-beetle.md#bmin) | Westwide pine beetle | `<stem>.bmm` or `FVS_BM_Main`: main numbers of the stand |
| [`MANAGED`](keywords/run-setup.md#managed) | Stand and run setup | Flags the stand as managed/planted, which switches on the "planted/managed" diameter-growth term in the … |
| [`MANSCHED`](keywords/insects.md#mansched) | Bark beetles, tussock moth and budworm | Manually schedules a regional Douglas-fir-beetle outbreak at a given date (sets the scheduling mode to … |
| [`MANSCHED`](keywords/insects.md#mansched-1) | Bark beetles, tussock moth and budworm | Manually schedules a regional tussock-moth outbreak at a date (sets the schedule mode to manual … |
| [`MANSTART`](keywords/insects.md#manstart) | Bark beetles, tussock moth and budworm | Deterministic stand-inclusion: the stand is included in every regional outbreak (`ISMETH=1`), skipping … |
| [`MANSTART`](keywords/insects.md#manstart-1) | Bark beetles, tussock moth and budworm | Deterministic start method (`ITMETH=1`, the default): a scheduled regional outbreak always begins on … |
| [`MANSTART`](keywords/insects.md#mpbstart--manstart) | Bark beetles, tussock moth and budworm | Schedule a mountain-pine-beetle outbreak at a date (OPNEW activity 555, `MPBON=1`); the two spellings … |
| [`MAXYEARS`](keywords/insects.md#maxyears) | Bark beetles, tussock moth and budworm | Sets the maximum number of years the Cole epidemic runs in a projection cycle (`MPMXYR`); the effective … |
| [`MCDEFECT`](keywords/volume.md#mcdefect) | Volume and merchandising | Sets a per-species cubic defect curve: the fraction of *gross* cubic volume treated as cull/rot at DBH … |
| [`MCFDLN`](keywords/volume.md#mcfdln) | Volume and merchandising | Sets the two cubic log-linear form-model coefficients B0/B1, activating an alternate cubic defect source |
| [`MECHCST`](keywords/economics.md#further-economics-keywords) | Economics | Cost of a burn, of mechanical site preparation |
| [`MECHPREP`](keywords/regeneration.md#mechprep) | Planting and regeneration | Schedules mechanical site preparation (activity 493) |
| [`MGMTID`](keywords/insects.md#wsbw) | Bark beetles, tussock moth and budworm | Management id (next record), seed, first year for a run without FVS, files, text up to `END` |
| [`MGMTID`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | Next record: management id, 4 characters, printed in the report headings and written to the tables |
| [`MINHARV`](keywords/thinning.md#minharv) | Thinning and harvest | Sets minimum-harvest thresholds that gate a cut: after a cutting cycle's thins are computed, if the … |
| [`MINPLOTS`](keywords/regeneration.md#minplots) | Planting and regeneration | Sets the minimum number of establishment plots to project (`MINREP`) |
| [`MISRPTS`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_DM_Spp_Sum`, `FVS_DM_Stnd_Sum`, `FVS_DM_Sz_Sum`: dwarf mistletoe |
| [`MISTABLE`](keywords/mistletoe.md#growth-mortality-and-switching-mistletoe-off) | Dwarf mistletoe | Date, (2) species: table by diameter class for that species in the text report |
| [`MISTGMOD`](keywords/mistletoe.md#growth-mortality-and-switching-mistletoe-off) | Dwarf mistletoe | Date, (2) species, 0 = all |
| [`MISTHMOD`](keywords/mistletoe.md#growth-mortality-and-switching-mistletoe-off) | Dwarf mistletoe | Date, (2) species, 0 = all |
| [`MISTMORT`](keywords/mistletoe.md#growth-mortality-and-switching-mistletoe-off) | Dwarf mistletoe | Date, (2) species, (3) multiplier of mistletoe mortality, default 1 |
| [`MISTMULT`](keywords/mistletoe.md#mistmult) | Dwarf mistletoe | Scales the yearly chances that the mistletoe rating of a tree goes up or down |
| [`MISTOE`](keywords/mistletoe.md#mistoe) | Dwarf mistletoe | Opens the block of mistletoe keywords |
| [`MISTOFF`](keywords/mistletoe.md#growth-mortality-and-switching-mistletoe-off) | Dwarf mistletoe | The stand is projected without mistletoe |
| [`MISTPINF`](keywords/mistletoe.md#mistpinf) | Dwarf mistletoe | Infects trees that have no mistletoe yet, once, in the cycle of the date (date 0: in every cycle) |
| [`MISTPREF`](keywords/mistletoe.md#mistpref) | Dwarf mistletoe | Makes the mistletoe rating count when trees are chosen for a thinning |
| [`MISTPRT`](keywords/mistletoe.md#mistprt) | Dwarf mistletoe | Requests the dwarf-mistletoe summary reports — the by-DBH-class DMR / DMI statistical tables (emitted … |
| [`MODTYPE`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | CR only: model type, 1 southwestern mixed conifer, 2 southwestern ponderosa pine, 3 Black Hills … |
| [`MOISTURE`](keywords/fire.md#moisture) | Fire, fuels and snags | Overrides the seven fuel-moisture values used by a scheduled fire on a given date, replacing the … |
| [`MOREOUT`](keywords/fire.md#fire-reports-and-their-classes) | Fire, fuels and snags | Accepted; nothing in FVS reads it |
| [`MORTCLAS`](keywords/fire.md#fire-reports-and-their-classes) | Fire, fuels and snags | Lower DBH bounds of the classes of `MORTREPT` |
| [`MORTDIS`](keywords/insects.md#mortdis) | Bark beetles, tussock moth and budworm | Switches the mortality-distribution method from the default DBH-weighted allocation to the basal-area … |
| [`MORTMSB`](keywords/growth.md#mortmsb) | Growth and mortality | Enables the alternate "mature-stand breakup" mortality model — a DBH-range kill routine that replaces … |
| [`MORTMULT`](keywords/climate.md#mortmult) | Climate-FVS | Applies a climate-caused mortality multiplier to a species (or all species) starting at a cycle |
| [`MORTMULT`](keywords/growth.md#mortmult) | Growth and mortality | Multiplies the background mortality rate of matching trees from the given date onward — a persistent … |
| [`MORTREDB`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_Mortality` |
| [`MORTREPT`](keywords/fire.md#fire-reports-and-their-classes) | Fire, fuels and snags | Trees killed by each fire, by species and diameter class |
| [`MPB`](keywords/insects.md#mpb) | Bark beetles, tussock moth and budworm | Opens the mountain pine beetle block and activates the model for the stand (`LMPB1`) |
| [`MPBECHO`](keywords/insects.md#keywords-of-the-population-model-of-the-mountain-pine-beetle) | Bark beetles, tussock moth and budworm | Next record: name of a file for the numbers of the outbreak |
| [`MPBGRF`](keywords/insects.md#keywords-of-the-population-model-of-the-mountain-pine-beetle) | Bark beetles, tussock moth and budworm | Prints the graphs of the outbreak in the text report (default) / does not |
| [`MPBSTART`](keywords/insects.md#mpbstart--manstart) | Bark beetles, tussock moth and budworm | Schedule a mountain-pine-beetle outbreak at a date (OPNEW activity 555, `MPBON=1`); the two spellings … |
| [`MSPOLICY`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Opens a policy |
| [`MSTRCYCS`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Number of master cycles, 1 to 40 |
| [`MSTRINT`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Master cycle, blank = all |
| [`MXCLRCUT`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Largest contiguous clear cut in acres, default 40 |
| [`MXDENMLT`](keywords/climate.md#mxdenmlt) | Climate-FVS | Applies a climate-caused maximum-density multiplier starting at a cycle |

### N

| Keyword | Topic | What it does |
|---|---|---|
| [`NATURAL`](keywords/regeneration.md#natural) | Planting and regeneration | Schedules natural regeneration — seedlings arriving on their own (seed-fall/advance regeneration) after … |
| [`NBDENEFF`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Stand size in acres, default 1 |
| [`NEIGHBOR`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Unit, (2) factor |
| [`NEMULT`](keywords/insects.md#wsbw) | Bark beetles, tussock moth and budworm | Group of natural enemies 1–4, (2)–(4) multipliers of their effect, default 1 |
| [`NEWEIGHT`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Next record: internal stand number (columns 2-11) and its new branch weight (columns 21-30) |
| [`NEWSPRED`](keywords/pine-beetle.md#newspred) | Westwide pine beetle | Switches the BC dwarf-mistletoe extension to the NISI (New Interference / spatial … |
| [`NOACTSUM`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Summary table and activity summary of each stand; table of all selected stands together, weighted by … |
| [`NOAUTALY`](keywords/regeneration.md#noautaly) | Planting and regeneration | Disables automatic tallies after thinnings (`LAUTAL = false`), so a heavy harvest does not itself … |
| [`NOAUTOES`](keywords/regeneration.md#noautoes) | Planting and regeneration | Disables automatic establishment — the model's would-be spontaneous ingrowth/auto stump-sprouting |
| [`NOAUTOID`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Makes management ids |
| [`NOBYGRP`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Groups the output of `YIELDS`, with a composite table for each group |
| [`NOCALIB`](keywords/growth.md#nocalib) | Growth and mortality | Turns off FVS's diameter-growth *self-calibration* (`LDGCAL`) for a species |
| [`NOCMUNIT`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Stands with one management id are chosen together / one by one (default) |
| [`NOCOMPOS`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Summary table and activity summary of each stand; table of all selected stands together, weighted by … |
| [`NOCOPCMP`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Unit, default 4 = `.sum`: the same tables without headings |
| [`NOCOPSUM`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Unit, default 4 = `.sum`: the same tables without headings |
| [`NOCOVOUT`](keywords/cover.md#nocovout) | Canopy and shrub cover | Suppresses the canopy-cover output section |
| [`NODAMAGE`](keywords/insects.md#wsbw) | Bark beetles, tussock moth and budworm | Table of the damage to each tree class / none (default) |
| [`NODEBUG`](keywords/insects.md#debug--nodebug) | Bark beetles, tussock moth and budworm | Makes the DFB model write its debug text to the main report |
| [`NODEBUG`](keywords/insects.md#debug--nodebug-1) | Bark beetles, tussock moth and budworm | Makes the MPB model write its debug text to the main report |
| [`NODEBUG`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Unit of the report |
| [`NODEBUG`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Debug output, text up to `END` |
| [`NODEBUG`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | Ends all `DEBUG` cards read so far |
| [`NODFRUN`](keywords/insects.md#nodfrun) | Bark beetles, tussock moth and budworm | Turns off simulation on Douglas-fir (`LDF=false`); the outbreak then acts only on grand/white fir |
| [`NOECHO`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | The keywords are listed in the text report (default) / are not |
| [`NOGFRUN`](keywords/insects.md#nogfrun) | Bark beetles, tussock moth and budworm | Turns off simulation on grand/white fir (`LGF=false`); the outbreak acts only on Douglas-fir |
| [`NOHTDREG`](keywords/growth.md#nohtdreg) | Growth and mortality | Switches the per-species height–diameter (HT-DBH) calibration (`LHTDRG`) |
| [`NOINGROW`](keywords/regeneration.md#noingrow) | Planting and regeneration | Disables automatic ingrowth (`LINGRW = false`), so no periodic ingrowth trees are added — only the … |
| [`NOLABWTS`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Unit: writes labels and weights of the stands |
| [`NOMPBGRF`](keywords/insects.md#keywords-of-the-population-model-of-the-mountain-pine-beetle) | Bark beetles, tussock moth and budworm | Prints the graphs of the outbreak in the text report (default) / does not |
| [`NONSTOCK`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Unit |
| [`NOPERDAM`](keywords/insects.md#wsbw) | Bark beetles, tussock moth and budworm | The same for each cycle / none (default) |
| [`NOPOPDYN`](keywords/insects.md#popdyn--nopopdyn) | Bark beetles, tussock moth and budworm | `POPDYN` switches to the beetle population-dynamics path (`LPOPDY`, the `MPBDRV`/`MPGR` tree-resistance … |
| [`NOREDIST`](keywords/insects.md#redist--noredist) | Bark beetles, tussock moth and budworm | Control larval redistribution across the stand |
| [`NOSCREEN`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | Prints the summary table while the run goes on, (1) = unit / does not |
| [`NOSELECT`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Reports all stands again |
| [`NOSHBOUT`](keywords/cover.md#noshbout) | Canopy and shrub cover | Suppresses the shrub output section |
| [`NOSMPTRE`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Stand composition and sample tree tables from the history file |
| [`NOSNDCMP`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Stand composition and sample tree tables from the history file |
| [`NOSPROUT`](keywords/regeneration.md#nosprout) | Planting and regeneration | Disables stump sprouting |
| [`NOSUM`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Summary table and activity summary of each stand; table of all selected stands together, weighted by … |
| [`NOSUM`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | No summary table in the text report |
| [`NOSUMOUT`](keywords/cover.md#nosumout) | Canopy and shrub cover | Suppresses the summary output section |
| [`NOTABLE`](keywords/economics.md#further-economics-keywords) | Economics | 1 = no economic tables in the text report, 2 = no log stock table |
| [`NOTEXACT`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Split the last stand so that the target is met exactly (default) / take whole stands |
| [`NOTOTAL`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | No tables of the landscape |
| [`NOTREES`](keywords/run-setup.md#notrees) | Stand and run setup | Declares that the stand starts with no trees — a bare stand |
| [`NOTRIPLE`](keywords/run-setup.md#notriple) | Stand and run setup | Disables record tripling entirely for the stand by setting the tripling-cycle count (`ICL4`) to 0 |
| [`NPV2`](keywords/insects.md#npv2--npv3) | Bark beetles, tussock moth and budworm | Apply a nucleopolyhedrosis-virus override, setting four population-model coefficients (`NPV2` → … |
| [`NPV3`](keywords/insects.md#npv2--npv3) | Bark beetles, tussock moth and budworm | Apply a nucleopolyhedrosis-virus override, setting four population-model coefficients (`NPV2` → … |
| [`NUMCLASS`](keywords/insects.md#numclass) | Bark beetles, tussock moth and budworm | Sets the number of DFTM tree-classes built for Douglas-fir and grand fir (`NCLAS`), and optionally the … |
| [`NUMCLASS`](keywords/insects.md#numclass-1) | Bark beetles, tussock moth and budworm | Sets the number of lodgepole DBH size classes the model builds (`NCLASS`) |
| [`NUMCYCLE`](keywords/run-setup.md#numcycle) | Stand and run setup | Sets how many projection cycles FVS runs — the stand is grown forward one cycle at a time, and this is … |
| [`NUMTRIP`](keywords/run-setup.md#numtrip) | Stand and run setup | Sets how many early cycles use record tripling (the `ICL4` count) |

### O

| Keyword | Topic | What it does |
|---|---|---|
| [`OBSCHED`](keywords/insects.md#wsbw) | Bark beetles, tussock moth and budworm | When outbreaks come |
| [`OLENGTH`](keywords/insects.md#olength) | Bark beetles, tussock moth and budworm | Sets the outbreak length in years (`ILENTH`), which scales the total kill: the per-year expected kill is … |
| [`OPEN`](keywords/insects.md#wsbw) | Bark beetles, tussock moth and budworm | Management id (next record), seed, first year for a run without FVS, files, text up to `END` |
| [`OPEN`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Unit |
| [`OPEN`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | Connects a file to a unit, as in the main keywords |
| [`OPEN`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | Unit, and the status and format codes of FVS; next record: file name |
| [`ORGANON`](keywords/organon.md#organon) | ORGANON | Opens the block |
| [`ORGINFO`](keywords/organon.md#organon) | ORGANON | Version: 1 southwest Oregon (OC), 2 northwest Oregon, 3 Stand Management Cooperative (OP) |
| [`ORGOFF`](keywords/organon.md#organon) | ORGANON | FVS grows all trees |
| [`ORGVOLS`](keywords/organon.md#organon) | ORGANON | 1 = volumes by the equations of Oregon State University |
| [`OSUBFVOL`](keywords/organon.md#organon) | ORGANON | Board feet |
| [`OSUCFVOL`](keywords/organon.md#organon) | ORGANON | For these, cubic feet |
| [`OTHERBB`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Other bark beetles |
| [`OUTBRLOC`](keywords/insects.md#wsbw) | Bark beetles, tussock moth and budworm | Region of that record: 1 Southwest, 2 Northwest (default), 3 Montana |
| [`OUTPUT`](keywords/regeneration.md#output) | Planting and regeneration | Controls the establishment `.out` report: field 1 is the print flag and field 2 the output unit |
| [`OWIPSDV`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | The same for *Ips*: (1) date, (2) beetle kill, (3) basal area, (4), (5) damaged trees |
| [`OWTYPE`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | 0 = there is nothing outside, (2) outside follows the average of the landscape, −1 = stays constant, (3) … |
| [`OWVALUES`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Date, (2) beetle kill, (3) host basal area, (4) basal area and (5) density of damaged trees, (6) total … |

### P

| Keyword | Topic | What it does |
|---|---|---|
| [`PARASITE`](keywords/insects.md#wsbw) | Bark beetles, tussock moth and budworm | 1 = during an outbreak parasitism rises, larvae take longer, pupae weigh less (default); 2 = it stays … |
| [`PARTIAL`](keywords/insects.md#keywords-of-the-population-model-of-the-mountain-pine-beetle) | Bark beetles, tussock moth and budworm | Year of the outbreak the inventory was taken in, (2) bark surface of dead lodgepole pine, blank = … |
| [`PASSALL`](keywords/regeneration.md#passall) | Planting and regeneration | Sets `PASMAX`, the maximum number of excess regeneration trees passed per plot and species |
| [`PAUSE`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Saves everything and stops: now, or after master cycle (1) |
| [`PCTFXCST`](keywords/economics.md#further-economics-keywords) | Economics | The same for each pre-commercial thinning |
| [`PCTSPEC`](keywords/economics.md#further-economics-keywords) | Economics | What counts as pre-commercial: a cut whose trees have a quadratic mean diameter below (1), or a volume … |
| [`PCTVRCST`](keywords/economics.md#further-economics-keywords) | Economics | Variable cost of pre-commercial thinning: fields of `HRVVRCST` (dollars, unit 1–3, smallest and largest … |
| [`PERDAM`](keywords/insects.md#wsbw) | Bark beetles, tussock moth and budworm | The same for each cycle / none (default) |
| [`PILEBURN`](keywords/fire.md#pileburn) | Fire, fuels and snags | Simulates a jackpot or pile burn — igniting concentrations of activity fuels (slash piles) rather than a … |
| [`PLANT`](keywords/regeneration.md#plant) | Planting and regeneration | Schedules a planting — an operator-established cohort (`MANAGD`/artificial regeneration) of a chosen … |
| [`PLANTCST`](keywords/economics.md#further-economics-keywords) | Economics | Cost of planting |
| [`PLOTINF`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | Disease |
| [`PLOTINFO`](keywords/regeneration.md#plotinfo) | Planting and regeneration | Says that per-plot site cards (ID, slope, aspect, habitat, physiography, site preparation) follow, and … |
| [`PLREAD`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | Disease |
| [`POINTREF`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | 1 = point numbers in keywords are those of the tree data (default), 2 = FVS's own numbers 1, 2, 3 … |
| [`POPDYN`](keywords/insects.md#popdyn--nopopdyn) | Bark beetles, tussock moth and budworm | `POPDYN` switches to the beetle population-dynamics path (`LPOPDY`, the `MPBDRV`/`MPGR` tree-resistance … |
| [`POTFIRDB`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_PotFire` (east |
| [`POTFIRE`](keywords/fire.md#potfire) | Fire, fuels and snags | Requests the Potential Fire report, which characterizes how a fire *would* behave in each cycle under … |
| [`POTFMOIS`](keywords/fire.md#potfmois) | Fire, fuels and snags | Sets the fuel moisture values for one Potential Fire weather scenario (severe or moderate), overriding … |
| [`POTFPAB`](keywords/fire.md#potfwind--potftemp--potfseas--potfpab) | Fire, fuels and snags | Each of these sets one weather/effect parameter for the two Potential Fire scenarios (a severe value in … |
| [`POTFSEAS`](keywords/fire.md#potfwind--potftemp--potfseas--potfpab) | Fire, fuels and snags | Each of these sets one weather/effect parameter for the two Potential Fire scenarios (a severe value in … |
| [`POTFTEMP`](keywords/fire.md#potfwind--potftemp--potfseas--potfpab) | Fire, fuels and snags | Each of these sets one weather/effect parameter for the two Potential Fire scenarios (a severe value in … |
| [`POTFWIND`](keywords/fire.md#potfwind--potftemp--potfseas--potfpab) | Fire, fuels and snags | Each of these sets one weather/effect parameter for the two Potential Fire scenarios (a severe value in … |
| [`PPBMBKP`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_BM_Main`, `_Tree`, `_BKP`, `_Vol` |
| [`PPBMMAIN`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_BM_Main`, `_Tree`, `_BKP`, `_Vol` |
| [`PPBMTREE`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_BM_Main`, `_Tree`, `_BKP`, `_Vol` |
| [`PPBMVOL`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_BM_Main`, `_Tree`, `_BKP`, `_Vol` |
| [`PPSINIT`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Starts over with no stands and the default options |
| [`PRBSCALE`](keywords/insects.md#prbscale) | Bark beetles, tussock moth and budworm | Scales the model-computed stand-outbreak probability (`PRBSCL`) used by the `RANSTART` draw |
| [`PRETEND`](keywords/economics.md#further-economics-keywords) | Economics | Values harvests without removing the trees |
| [`PRMFROST`](keywords/growth.md#crown-width-canopy-cover-and-frozen-ground) | Growth and mortality | AK only |
| [`PRNSPECS`](keywords/blister-rust.md#brust) | White pine blister rust | Limits for `PRUNE` |
| [`PROBMETH`](keywords/insects.md#probmeth) | Bark beetles, tussock moth and budworm | Selects the stand-outbreak conditional-probability method (`IPRBMT`): 1 = Heller … |
| [`PROCESS`](keywords/run-setup.md#process) | Stand and run setup | Terminates the current stand's keyword block and runs its projection |
| [`PROJECT`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Projects all stands |
| [`PRUNE`](keywords/blister-rust.md#brust) | White pine blister rust | Year, default 1, (2) success, default 0.9, (3) 1 = prune infected trees that can be saved, (4) 1 = prune … |
| [`PRUNE`](keywords/thinning.md#pruning-and-the-northeastern-density-thinning) | Thinning and harvest | Date, (2) method: 1 to a height of (3) feet, 2 (default) the same but at most the share (4) of the … |
| [`PSDBHLIM`](keywords/insects.md#keywords-of-the-population-model-of-the-mountain-pine-beetle) | Bark beetles, tussock moth and budworm | Preventive spraying, yearly values: share of the target surface found and sprayed, smallest DBH treated … |
| [`PSFOUND`](keywords/insects.md#keywords-of-the-population-model-of-the-mountain-pine-beetle) | Bark beetles, tussock moth and budworm | Preventive spraying, yearly values: share of the target surface found and sprayed, smallest DBH treated … |
| [`PSPKILL`](keywords/insects.md#keywords-of-the-population-model-of-the-mountain-pine-beetle) | Bark beetles, tussock moth and budworm | Preventive spraying, yearly values: share of the target surface found and sprayed, smallest DBH treated … |
| [`PSTUMP`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | Pushes stumps out |
| [`PTGROUP`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | Name of a group of sample points, blank = `PTGROUP01`, … Next record(s): point numbers, up to 50 |
| [`PUNCH`](keywords/insects.md#punch) | Bark beetles, tussock moth and budworm | Writes what each tussock moth outbreak starts from to a file: the tree classes and the model's parameters |

### Q

| Keyword | Topic | What it does |
|---|---|---|
| [`QDEFOL`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Defoliators |
| [`QFIRE`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Date, (2) years, (3) strength 1 to 4, default 3 |
| [`QMORT`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Any other cause |
| [`QRROT`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Root rot, stem rust |
| [`QSRUST`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Root rot, stem rust |
| [`QVALUES`](keywords/insects.md#qvalues) | Bark beetles, tussock moth and budworm | Overrides the Cole Q survival values by size class (`PRNOIN`, the per-class survival base raised to the … |
| [`QWINDTH`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Windthrow |

### R

| Keyword | Topic | What it does |
|---|---|---|
| [`RANLARVA`](keywords/insects.md#ranlarva) | Bark beetles, tussock moth and budworm | Sets a random egg-mass distribution (`IEGTYP=1`) for one host: the mean, within-tree variance, and … |
| [`RANNSEED`](keywords/growth.md#rannseed) | Growth and mortality | Reseeds the run's main random-number stream (`RANSED`) — the source for all stochastic draws (DG … |
| [`RANNSEED`](keywords/insects.md#rannseed) | Bark beetles, tussock moth and budworm | Sets the seed of the DFB model's own random-number generator (`DFBRAN`, `ORSEED`) |
| [`RANNSEED`](keywords/insects.md#rannseed-1) | Bark beetles, tussock moth and budworm | Reseeds the DFTM random stream (`TMRANN`) |
| [`RANNSEED`](keywords/insects.md#rannseed-2) | Bark beetles, tussock moth and budworm | Sets the seed of the MPB model's random-number generator (`MPRANN`, `ORSEED`); an even seed is bumped to … |
| [`RANNSEED`](keywords/insects.md#wsbw) | Bark beetles, tussock moth and budworm | Management id (next record), seed, first year for a run without FVS, files, text up to `END` |
| [`RANNSEED`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Seed |
| [`RANSCHED`](keywords/insects.md#ransched) | Bark beetles, tussock moth and budworm | Auto-schedules regional outbreaks (`IDBSCH=2`, the default scheduling mode) |
| [`RANSCHED`](keywords/insects.md#ransched-1) | Bark beetles, tussock moth and budworm | Auto-schedules regional outbreaks (`ITMSCH=2`): the model draws outbreak years off the `TMRANN` stream … |
| [`RANSTART`](keywords/insects.md#ranstart) | Bark beetles, tussock moth and budworm | Stochastic stand inclusion (`ISMETH=2`, the default) |
| [`RANSTART`](keywords/insects.md#ranstart-1) | Bark beetles, tussock moth and budworm | Stochastic start method (`ITMETH=3`): a scheduled outbreak begins on this stand when a `TMRANN` random … |
| [`RANSTART`](keywords/insects.md#ranstart-2) | Bark beetles, tussock moth and budworm | Stochastic-inclusion outbreak method (`LRANST`): starting at a given date, each eligible cycle the model … |
| [`RDACCESS`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Unit, (2) factor |
| [`RDBBMORT`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_RD_Sum`, `FVS_RD_Det`, `FVS_RD_Beetle` |
| [`RDDETAIL`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_RD_Sum`, `FVS_RD_Det`, `FVS_RD_Beetle` |
| [`RDIN`](keywords/root-disease.md#rdin) | Western Root Disease | Opens the Western Root Disease keyword block and activates WRD for the stand (`IROOT = 1`, loads the … |
| [`RDSUM`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_RD_Sum`, `FVS_RD_Det`, `FVS_RD_Beetle` |
| [`READCORD`](keywords/growth.md#readcord) | Growth and mortality | Reads a table of per-species large-tree diameter-growth corrections (`COR2`) |
| [`READCORH`](keywords/growth.md#readcorh) | Growth and mortality | Reads a table of per-species large-tree height-growth corrections (`HCOR2`) |
| [`READCORR`](keywords/growth.md#readcorr) | Growth and mortality | Reads a table of per-species small-tree height-growth corrections (`RCOR2`) |
| [`READHIST`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Unit: reads the history file of an earlier run for `STNDTABS` |
| [`RECOVERY`](keywords/insects.md#wsbw) | Bark beetles, tussock moth and budworm | FVS prints "under development" |
| [`REDIST`](keywords/insects.md#redist--noredist) | Bark beetles, tussock moth and budworm | Control larval redistribution across the stand |
| [`REGDMULT`](keywords/growth.md#regdmult) | Growth and mortality | Multiplies small-tree (regeneration) diameter growth for the selected species from the given date — the … |
| [`REGHMULT`](keywords/growth.md#reghmult) | Growth and mortality | Multiplies small-tree (regeneration) height growth for the selected species from the given date — the … |
| [`REGREPTS`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_Regen_SitePrep`, `_HabType`, `_Tally`, `_Ingrow`, `_Sprouts` |
| [`REPORT`](keywords/insects.md#report) | Bark beetles, tussock moth and budworm | Sets the DFTM report verbosity (`ITMREP`); higher is more detailed |
| [`REPPHERM`](keywords/insects.md#keywords-of-the-population-model-of-the-mountain-pine-beetle) | Bark beetles, tussock moth and budworm | Yearly values: multipliers of the population for attracting, repelling pheromones |
| [`REPRODN`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Beetle, (2) DBH at which a tree gives as many beetles as attacked it, default 6, (3) greatest increase … |
| [`RESETAGE`](keywords/regeneration.md#age-budworm-survey-and-random-numbers) | Planting and regeneration | Date, (2) new stand age, as the main keyword |
| [`RESETAGE`](keywords/run-setup.md#resetage) | Stand and run setup | Rebases the stand age so that at the activity's date the stand age equals field 2 — i.e |
| [`RESTORE`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Continues from that file |
| [`REUSCORD`](keywords/growth.md#reuscord) | Growth and mortality | Re-enables the previously-read `READCORD` diameter corrections without reading a new block — the … |
| [`REUSCORH`](keywords/growth.md#reuscorh) | Growth and mortality | Re-enables the previously-read `READCORH` height corrections without reading a new block (the … |
| [`REUSCORR`](keywords/growth.md#reuscorr) | Growth and mortality | Re-enables the previously-read `READCORR` small-tree height corrections without reading a new block (the … |
| [`REWIND`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Unit |
| [`REWIND`](keywords/run-setup.md#rewind) | Stand and run setup | In stock FVS, rewinds an input unit so the next stand re-reads it from the beginning — `REWIND 2` … |
| [`RIBES`](keywords/blister-rust.md#brust) | White pine blister rust | *Ribes* bushes per acre |
| [`RPHERO`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Repelling, attracting pheromone |
| [`RRCOMP`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | Number of records that may stand for the trees inside centers, 1 to 400, default 400 |
| [`RRDOUT`](keywords/root-disease.md#rrdout--rrecho--smcout--bbout--report-requests) | Western Root Disease | Request WRD diagnostic / echo outputs — `RRDOUT` the root-disease detail output, `RRECHO` the keyword … |
| [`RRECHO`](keywords/root-disease.md#rrdout--rrecho--smcout--bbout--report-requests) | Western Root Disease | Request WRD diagnostic / echo outputs — `RRDOUT` the root-disease detail output, `RRECHO` the keyword … |
| [`RRHOSTS`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | Species, 0 = values on the next record, (2) annosus type of the species: 0 no host, 1 P, 2 S |
| [`RRIN`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | Old root disease models |
| [`RRINIT`](keywords/root-disease.md#rrinit) | Western Root Disease | Manually seeds the initial infection centers |
| [`RRJUMP`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | By how many root radii the centers of each disease grow after a cut, default 0, 0, 1, 0 |
| [`RRMINK`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | Smallest number of years in which each disease kills a tree, default 0 |
| [`RRTREIN`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | The start of the disease is taken from the damage codes of the tree data instead of `RRINIT` |
| [`RRTYPE`](keywords/root-disease.md#rrtype) | Western Root Disease | Selects the active root-disease type(s) |
| [`RSEED`](keywords/root-disease.md#rseed) | Western Root Disease | Reseeds the root-disease Monte-Carlo RNG so a spread realization is reproducible |
| [`RUSTINDX`](keywords/blister-rust.md#brust) | White pine blister rust | How strong the rust is |
| [`RVDENSE`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | The rating does not depend on stand density |

### S

| Keyword | Topic | What it does |
|---|---|---|
| [`SALVAGE`](keywords/fire.md#salvage-ffe) | Fire, fuels and snags | Schedules a salvage operation that removes standing snags (dead-tree harvest) on a given date, within a … |
| [`SALVAGE`](keywords/insects.md#salvage) | Bark beetles, tussock moth and budworm | Enables post-outbreak salvage (`ITMSLV=1`): after each outbreak, survivors are salvaged when defoliation … |
| [`SALVAGE`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Cuts dead trees |
| [`SALVAGE`](keywords/thinning.md#salvage--outside-fmin-not-a-keyword) | Thinning and harvest | Nothing |
| [`SALVSP`](keywords/fire.md#salvsp) | Fire, fuels and snags | Defines a species cut/leave list that scopes which species a co-scheduled FFE `SALVAGE` acts on — a … |
| [`SANITIZE`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Cuts attacked trees |
| [`SAREA`](keywords/root-disease.md#sarea) | Western Root Disease | Sets the total stand area used by the root-disease spatial model |
| [`SCREEN`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | Prints the summary table while the run goes on, (1) = unit / does not |
| [`SDICALC`](keywords/run-setup.md#sdicalc) | Stand and run setup | Selects how Stand Density Index is computed and the minimum DBH each method counts |
| [`SDIMAX`](keywords/run-setup.md#sdimax) | Stand and run setup | Overrides the maximum Stand Density Index (SDImax) and the self-thinning mortality band |
| [`SDIRMULT`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | Root radius depends on density |
| [`SELISN`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Next record: first and last stand id (columns 1-26, 29-54), management id (1-4, 11-14), internal number … |
| [`SELMGMID`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Next record: first and last stand id (columns 1-26, 29-54), management id (1-4, 11-14), internal number … |
| [`SELMSPLB`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Next record: labels; only stands with one of them, or of that policy, are reported |
| [`SELSPLAB`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Next record: labels; only stands with one of them, or of that policy, are reported |
| [`SELSTAND`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Next record: first and last stand id (columns 1-26, 29-54), management id (1-4, 11-14), internal number … |
| [`SERLCORR`](keywords/growth.md#serlcorr) | Growth and mortality | Sets the two ARMA(1,1) serial-correlation parameters of the stochastic diameter growth. "Serial … |
| [`SETATTR`](keywords/climate.md#setattr) | Climate-FVS | Replaces the values of one climate attribute for the first four years of the `CLIMDATA` table |
| [`SETPRBIO`](keywords/insects.md#wsbw) | Bark beetles, tussock moth and budworm | Foliage at the start |
| [`SETPTHIN`](keywords/thinning.md#setpthin) | Thinning and harvest | Sets the point-thinning prescription that a same-cycle `THINPT` reads: which sample point to treat (0 = … |
| [`SETSITE`](keywords/run-setup.md#setsite) | Stand and run setup | Schedules a mid-run change to site parameters |
| [`SHOWSHRB`](keywords/cover.md#showshrb) | Canopy and shrub cover | Selects up to 6 shrub species for the output report |
| [`SHRBLAYR`](keywords/cover.md#shrblayr) | Canopy and shrub cover | Calibrates the shrub model to observed shrub layers: up to three observed (height, cover) pairs |
| [`SHRUBHT`](keywords/cover.md#shrubht) | Canopy and shrub cover | Calibrates observed shrub heights by species |
| [`SHRUBPC`](keywords/cover.md#shrubpc) | Canopy and shrub cover | Calibrates observed shrub percent-cover by species |
| [`SHRUBS`](keywords/cover.md#shrubs) | Canopy and shrub cover | Enables the shrub model and sets its stand descriptors: time since disturbance, habitat type … |
| [`SIMFIRE`](keywords/fire.md#simfire) | Fire, fuels and snags | Schedules a simulated fire and specifies the weather it burns under |
| [`SITECODE`](keywords/run-setup.md#sitecode) | Stand and run setup | Sets the site index — the height (in feet) that dominant/codominant trees of the site species reach at a … |
| [`SLASHMGT`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Date, (2) unit, share of slash removed (3) below 3 inches, 0, (4) above, 0.8 |
| [`SMCOUT`](keywords/root-disease.md#rrdout--rrecho--smcout--bbout--report-requests) | Western Root Disease | Request WRD diagnostic / echo outputs — `RRDOUT` the root-disease detail output, `RRECHO` the keyword … |
| [`SMPTRE`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Stand composition and sample tree tables from the history file |
| [`SNAGBRK`](keywords/fire.md#snagbrk) | Fire, fuels and snags | Sets per-species snag breakage (height-loss) rates — how a standing dead tree loses its top over time … |
| [`SNAGCLAS`](keywords/fire.md#fire-reports-and-their-classes) | Fire, fuels and snags | Lower DBH bounds of the classes of `SNAGOUT` |
| [`SNAGDCAY`](keywords/fire.md#snagdcay) | Fire, fuels and snags | Sets a per-species snag decay-rate multiplier (`DECAYX`), controlling how fast a hard snag decays into a … |
| [`SNAGFALL`](keywords/fire.md#snagfall) | Fire, fuels and snags | Sets per-species snag fall-rate parameters — how quickly standing dead trees topple to the ground and … |
| [`SNAGINIT`](keywords/fire.md#snaginit) | Fire, fuels and snags | Adds user-specified snags (standing dead trees) to the stand at the start of the run, letting you … |
| [`SNAGOUDB`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_SnagDet` |
| [`SNAGOUT`](keywords/fire.md#fire-reports-and-their-classes) | Fire, fuels and snags | List of snags |
| [`SNAGPBN`](keywords/fire.md#snagpbn) | Fire, fuels and snags | Sets the post-burn snag-fall parameters — how fire-killed trees fall in the years after a fire, which … |
| [`SNAGPSFT`](keywords/fire.md#snagpsft) | Fire, fuels and snags | Sets the per-species proportion of newly-created snags that start out soft (already partly decayed) at … |
| [`SNAGSUDB`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_SnagSum` |
| [`SNAGSUM`](keywords/fire.md#fire-reports-and-their-classes) | Fire, fuels and snags | Snag summary: hard and soft snags above six diameters |
| [`SNDCMP`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Stand composition and sample tree tables from the history file |
| [`SOILHEAT`](keywords/fire.md#soilheat--report-only) | Fire, fuels and snags | Requests the soil-heating report — how deeply a fire heats the soil (relevant to root and seed-bank … |
| [`SPCODES`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | Species, blank = all |
| [`SPECCST`](keywords/economics.md#further-economics-keywords) | Economics | One cost, one revenue |
| [`SPECMULT`](keywords/regeneration.md#specmult) | Planting and regeneration | Sets a per-species establishment-occupancy multiplier (`XESMLT`) |
| [`SPECPREF`](keywords/thinning.md#specpref) | Thinning and harvest | Sets a per-species removal preference that biases the ordering of any thin: the preference value is … |
| [`SPECRVN`](keywords/economics.md#further-economics-keywords) | Economics | One cost, one revenue |
| [`SPGROUP`](keywords/run-setup.md#spgroup) | Stand and run setup | Defines a species group |
| [`SPLABEL`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | Next record(s): labels of the stand, separated by commas |
| [`SPLEAVE`](keywords/thinning.md#spleave) | Thinning and harvest | Identical to `LEAVESP` (same handler, cut code 206): flags a species as a leave species that is excluded … |
| [`SPORE`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | New annosus centers from stumps |
| [`SPRAY`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Date, (2) unit, (3) share protected |
| [`SPREAD`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | Date, (2) 0 fixed rates, 1 computed each cycle, 2 computed and averaged, (3), (4) fixed rates in feet … |
| [`SPROUT`](keywords/regeneration.md#sprout) | Planting and regeneration | Enables (and parameterizes) stump sprouting — vegetative regeneration where cut or killed hardwood … |
| [`SQLIN`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | Next records, up to `ENDSQL`: a command for the output / input database |
| [`SQLOUT`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | Next records, up to `ENDSQL`: a command for the output / input database |
| [`STANDCN`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | Next record: the control number of the stand in a database |
| [`STANDIN`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | Next records, up to `ENDSQL`: names of columns to read from `FVS_StandInit` for this stand and inventory … |
| [`STANDSQL`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | Next records, up to `ENDSQL`: the query that gives the stand, the trees |
| [`STARTYR`](keywords/insects.md#wsbw) | Bark beetles, tussock moth and budworm | Management id (next record), seed, first year for a run without FVS, files, text up to `END` |
| [`STARTYR`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | First year of the master schedule |
| [`STATFUEL`](keywords/fire.md#fire-reports-and-their-classes) | Fire, fuels and snags | One fuel model at a time instead of a weighted set of models |
| [`STATS`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | Significance level, default 0.05 |
| [`STDIDENT`](keywords/run-setup.md#stdident) | Stand and run setup | Assigns the stand its identifying label and descriptive title |
| [`STDINFO`](keywords/run-setup.md#stdinfo) | Stand and run setup | Supplies the stand's location, site, and topography attributes |
| [`STNDSIZE`](keywords/insects.md#keywords-of-the-population-model-of-the-mountain-pine-beetle) | Bark beetles, tussock moth and budworm | Size of the stand in acres, default 640 |
| [`STNDTABS`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Stand composition and sample tree tables from the history file |
| [`STOCK`](keywords/blister-rust.md#brust) | White pine blister rust | Kinds of planting stock |
| [`STOCKADJ`](keywords/regeneration.md#stockadj) | Planting and regeneration | Sets the stockability adjustment — a multiplier on the establishment stocking probability |
| [`STOP`](keywords/run-setup.md#stop) | Stand and run setup | Ends the entire run |
| [`STOPROB`](keywords/insects.md#stoprob) | Bark beetles, tussock moth and budworm | Overrides the model-computed stand-outbreak probability used by the `RANSTART` inclusion draw with a … |
| [`STRCLASS`](keywords/output.md#strclass) | Output and database | `STRCLASS` activates the stand structural-stage classification and can override its classification … |
| [`STRCLSDB`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_StrClass` |
| [`STREAD`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | One group of old stumps per card |
| [`STRONG`](keywords/insects.md#keywords-of-the-population-model-of-the-mountain-pine-beetle) | Bark beetles, tussock moth and budworm | Share of beetles in the first, strong genotype, default 0.95 |
| [`STRTECON`](keywords/economics.md#strtecon) | Economics | Sets the start of the economic analysis, the discount rate, and how the soil expectation value (SEV) is … |
| [`SUMMARY`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Summary table and activity summary of each stand; table of all selected stands together, weighted by … |
| [`SUMMARY`](keywords/output.md#summary) | Output and database | `SUMMARY` (inside a `DATABASE` block) enables the FVS_Summary table, the SQLite mirror of the text … |
| [`SUMMARY`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_Summary` |
| [`SVIMAGES`](keywords/fire.md#fire-reports-and-their-classes) | Fire, fuels and snags | Number of Stand Visualization System images per fire, default 3 |
| [`SVS`](keywords/run-setup.md#more-run-setup-input-and-printing-keywords) | Stand and run setup | Writes files for the Stand Visualization System |
| [`SYSTEM`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Next record: a command that is run (`run_landscape(…; system = false)` only notes it) |

### T

| Keyword | Topic | What it does |
|---|---|---|
| [`TALLY`](keywords/regeneration.md#tally) | Planting and regeneration | Schedules a user establishment tally at a date — a one-off request to run the establishment model … |
| [`TALLYONE`](keywords/regeneration.md#tallyone) | Planting and regeneration | Schedules establishment tally #1 (activity 428, `NTALLY = 1` — the disturbance tally) at a date |
| [`TALLYTWO`](keywords/regeneration.md#tallytwo) | Planting and regeneration | Schedules establishment tally #2 (activity 429, `NTALLY = 2` — the continuation tally) at a date, i.e. a … |
| [`TCONDMLT`](keywords/economics.md#tcondmlt) | Economics | A cut modifier (not a thinning method itself) that adjusts each tree's cut-priority weight during a … |
| [`TDISTN`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | Year in which the pattern changes to the other one, (2) trees stand 0 at random (default), 1 in a … |
| [`TEMPLATE`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | The options of the next stand are kept and given to every later stand |
| [`TFIXAREA`](keywords/run-setup.md#tfixarea) | Stand and run setup | Sets the total fixed-plot area (`TFPA`) used when expanding the small-tree (DBH < break) sample to a … |
| [`THEN`](keywords/events.md#then-alsotry-endif) | Event monitor | Ends the condition of an `IF` |
| [`THINABA`](keywords/thinning.md#thinaba) | Thinning and harvest | Thins from above to a residual basal area |
| [`THINATA`](keywords/thinning.md#thinata) | Thinning and harvest | Thins from above to a residual trees-per-acre — largest stems removed first until TPA reaches the target |
| [`THINAUTO`](keywords/thinning.md#thinauto) | Thinning and harvest | Automatic density-triggered thinning |
| [`THINBBA`](keywords/thinning.md#thinbba) | Thinning and harvest | Thins from below to a residual basal area |
| [`THINBTA`](keywords/thinning.md#thinbta) | Thinning and harvest | Thins from below to a residual trees-per-acre |
| [`THINCC`](keywords/thinning.md#thincc) | Thinning and harvest | Thins to a residual crown/canopy cover percent |
| [`THINDBH`](keywords/thinning.md#thindbh) | Thinning and harvest | Removes a proportion of trees within a DBH class down to a residual density |
| [`THINHT`](keywords/thinning.md#thinht) | Thinning and harvest | Removes trees within a total-height class down to a residual density |
| [`THINMIST`](keywords/mistletoe.md#thinmist) | Dwarf mistletoe | A thinning that removes infected trees |
| [`THINPRSC`](keywords/thinning.md#thinprsc) | Thinning and harvest | A prescription thin: it removes exactly the tree records the user pre-marked with a cut code in the … |
| [`THINPT`](keywords/thinning.md#thinpt) | Thinning and harvest | A point-level thin: each sample point is thinned independently to a residual, in the metric and on the … |
| [`THINQFA`](keywords/thinning.md#thinqfa) | Thinning and harvest | Thins a diameter distribution to a target Q-factor (a De Liocourt reverse-J: each smaller 1-inch-class … |
| [`THINRDEN`](keywords/thinning.md#thinrden) | Thinning and harvest | Thins to a residual Curtis relative density (RD, a density index linearised about QMD) |
| [`THINRDSL`](keywords/thinning.md#pruning-and-the-northeastern-density-thinning) | Thinning and harvest | NE only; elsewhere FVS prints that the keyword is not valid and goes on |
| [`THINSDI`](keywords/thinning.md#thinsdi) | Thinning and harvest | Thins to a residual Stand Density Index (Zeide summation SDI in SN: `Σ tpa·(DBH/10)^1.605`) |
| [`THRSHOLD`](keywords/regeneration.md#thrshold) | Planting and regeneration | Sets the removal-fraction thresholds that gate automatic (AUTOES) tallies after a thinning |
| [`TIMEDEAD`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | Years since death of dead trees in the inventory, for DBH up to 12, 24, 48, 100 and above, default 5 … |
| [`TIMEINT`](keywords/run-setup.md#timeint) | Stand and run setup | Sets the length (in years) of a projection cycle |
| [`TITLE`](keywords/insects.md#wsbw) | Bark beetles, tussock moth and budworm | Next record: title of the tables, 72 characters |
| [`TMPARMS`](keywords/insects.md#tmparms) | Bark beetles, tussock moth and budworm | Sets a single element of the population-model coefficient arrays by (row, column) |
| [`TMPLINIT`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Forgets the template |
| [`TOPKILL`](keywords/growth.md#topkill) | Growth and mortality | A scheduled top-damage event that *top-kills* part of a tree's height — a stronger disturbance than … |
| [`TOPO`](keywords/insects.md#topo) | Bark beetles, tussock moth and budworm | Sets the stand topographic-position code used by the stand-outbreak probability (methods that read … |
| [`TREEDATA`](keywords/run-setup.md#treedata) | Stand and run setup | Triggers reading of the stand's tree records |
| [`TREEFMT`](keywords/run-setup.md#treefmt) | Stand and run setup | Supplies a custom FORTRAN FORMAT statement describing the column layout of the fixed-column `.tre` … |
| [`TREELIDB`](keywords/output.md#treelidb) | Output and database | `TREELIDB` (inside a `DATABASE` block) enables the FVS_TreeList table: a per-tree snapshot for each cycle |
| [`TREELIDB`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_TreeList`, `FVS_CutList`, `FVS_ATRTList` |
| [`TREELIST`](keywords/output.md#treelist-cutlist-atrtlist-and-fvsstand-text-files) | Output and database | These cards write one line per tree record to a text file next to the keyword file |
| [`TREEOUT`](keywords/pine-beetle.md#bmin) | Westwide pine beetle | `<stem>.bmt` or `FVS_BM_Tree`: trees by size class |
| [`TREESQL`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | Next records, up to `ENDSQL`: the query that gives the stand, the trees |
| [`TREESZCP`](keywords/growth.md#treeszcp--sizcap) | Growth and mortality | Imposes a per-species maximum tree size (a diameter cap, and optionally a height cap) |
| [`TTDMULT`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | Multiplier of the time to death |

### U

| Keyword | Topic | What it does |
|---|---|---|
| [`USECFIM`](keywords/fire.md#usecfim) | Fire, fuels and snags | BC and ON only (elsewhere the keyword is unknown |

### V

| Keyword | Topic | What it does |
|---|---|---|
| [`VARYRAIN`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Date, (2) 0 = random drought, −1 = off, else a fixed change, (3) standard deviation, default 3, or the … |
| [`VBCATRDB`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_FIAVBC_Summary`, `_TreeList`, `_CutList`, `_ATRTList` |
| [`VBCCUTDB`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_FIAVBC_Summary`, `_TreeList`, `_CutList`, `_ATRTList` |
| [`VBCSUMDB`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_FIAVBC_Summary`, `_TreeList`, `_CutList`, `_ATRTList` |
| [`VBCTRLDB`](keywords/output.md#all-keywords-of-the-database-block) | Output and database | `FVS_FIAVBC_Summary`, `_TreeList`, `_CutList`, `_ATRTList` |
| [`VOLEQNUM`](keywords/volume.md#voleqnum) | Volume and merchandising | Overrides the NVEL cubic volume-equation identifier for a species, so that species' cubic profile is … |
| [`VOLOUT`](keywords/pine-beetle.md#bmin) | Westwide pine beetle | `<stem>.bmv` or `FVS_BM_Vol`: volume by size class |
| [`VOLUME`](keywords/volume.md#volume) | Volume and merchandising | Overrides the cubic merchandising standards — for the merch-cubic product and, separately, the … |

### W

| Keyword | Topic | What it does |
|---|---|---|
| [`WEATHER`](keywords/insects.md#wsbw) | Bark beetles, tussock moth and budworm | 1 = weather varies at random (default), 2 = averages |
| [`WEIGHT`](keywords/insects.md#weight) | Bark beetles, tussock moth and budworm | Sets the two weighting factors (`WEIGHT`, percent-new-foliage and biomass weights) applied when … |
| [`WETSCORE`](keywords/pine-beetle.md#keywords-of-the-bmppin-block-landscape-runs) | Westwide pine beetle | Unit |
| [`WINDTHR`](keywords/insects.md#windthr) | Bark beetles, tussock moth and budworm | Schedules a windthrow event at a given date (OPNEW activity 2210) |
| [`WINDTHR`](keywords/root-disease.md#further-root-disease-keywords) | Western Root Disease | Windthrow inside and outside centers |
| [`WSBW`](keywords/insects.md#wsbw) | Bark beetles, tussock moth and budworm | Opens the block |
| [`WSBWALL`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Prints that the option is not available |

### Y

| Keyword | Topic | What it does |
|---|---|---|
| [`YARDLOSS`](keywords/thinning.md#yardloss) | Thinning and harvest | Models yarding / logging loss — a fraction of the harvested volume that is left on site during … |
| [`YIELDS`](keywords/landscape.md#landscape-runs-ppe-master-keywords) | Landscape runs | Prints the reports that are switched on, for the selected stands |

<!-- end of A-Z -->
