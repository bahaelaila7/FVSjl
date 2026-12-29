# FVSjl documentation

What FVSjl is and how to install it: the [project README](../README.md). What changed in each version: the [change log](../CHANGELOG.md).

| Folder | For | Contents |
|---|---|---|
| [guide/](guide/) | people who run FVSjl | keywords, file formats, command line, library, tools |
| [status/](status/) | what is done and tested | certification, port status, roadmap, history of merges |
| [design/](design/) | people who work on the code | architecture, flow of a run, rules for porting |
| [testing/](testing/) | people who check it | which test protects what |
| [variants/](variants/) | one variant | a page for each of the 24 variants |
| [FVS_SOURCE_BUGS.md](FVS_SOURCE_BUGS.md), [patches/](patches/) | users and developers of FVS | faults found in the Fortran source and the patches for them |
| [archive/](archive/) | the curious | finished plans, audits, sweep reports and port records |

## Guide

New here? Read these in order. They are also a website with search, explanations of the technical words and stand pictures you can move through the
years: `cd docs && npm install && npm run dev`.

1. [Install and first run](guide/GETTING_STARTED.md)
2. [Forests in ten minutes](guide/FOREST_BASICS.md): the forestry you need
3. [Read the results](guide/SUMMARY_TABLE.md)
4. Tutorials: [your first stand](guide/tutorials/01-first-stand.md), [thinning](guide/tutorials/02-thinning.md), [planting](guide/tutorials/03-planting.md),
   [fire](guide/tutorials/04-fire.md), [rules](guide/tutorials/05-rules.md), [database](guide/tutorials/06-database.md),
   [many stands](guide/tutorials/07-many-stands.md), [step through a run](guide/tutorials/08-step-through.md)

To look something up:

- [Glossary](guide/GLOSSARY.md), [which variant is mine?](guide/VARIANTS.md), [recipes](guide/RECIPES.md), [when something goes wrong](guide/TROUBLESHOOTING.md)
- [KEYWORDS.md](guide/KEYWORDS.md): every keyword, by task, by topic and from A to Z; [YAML_KEYWORDS.md](guide/YAML_KEYWORDS.md): the same in YAML files
- [FORMATS.md](guide/FORMATS.md): the input and output files
- [DOCKER.md](guide/DOCKER.md): the web app and the command without installing Julia
- [TOOLS.md](guide/TOOLS.md): run a stand, convert its files, take stands from an FIA database
- [COMMAND_LINE.md](guide/COMMAND_LINE.md): FVS's own command line, stop points and restart
- [RESTART_FILES.md](guide/RESTART_FILES.md): restart files of the Fortran programs: what they hold, and what a run loses
- [LIBRARY.md](guide/LIBRARY.md): FVS's API from Julia, and the shared libraries that stand in for `FVS<v>.so`; [API.md](guide/API.md): the functions

## Status

- [CERTIFICATION_STATUS.md](status/CERTIFICATION_STATUS.md): what is compared with live FVS, the numbers per variant, what is not covered
- [PORT_STATUS.md](status/PORT_STATUS.md): variants and extensions, one by one
- [ROADMAP.md](status/ROADMAP.md): what is left to do, and how changes reach master
- [INTEGRATION_HISTORY.md](status/INTEGRATION_HISTORY.md): what each merge changed

## Design

- [ARCHITECTURE.md](design/ARCHITECTURE.md): how the source code is organised
- [DECISION_FLOW.md](design/DECISION_FLOW.md): the steps of a run, with diagrams; [DECISION_FLOW_DETAILED.md](design/DECISION_FLOW_DETAILED.md): the branches inside each step
- [call_graph.html](design/call_graph.html): the clickable call graph; download it and open it in a browser
- [DOCTRINE.md](design/DOCTRINE.md): the rules for porting and for judging a difference
- [PORTING.md](design/PORTING.md): how a Fortran routine becomes Julia code
- [PPE_PORT.md](design/PPE_PORT.md): landscape runs, keyword by keyword and routine by routine
- [DIVERGENCES.md](design/DIVERGENCES.md): differences studied during the port; [FAITHFUL_ARTIFACTS.md](design/FAITHFUL_ARTIFACTS.md): code that looks odd but must stay

## Testing

- [TEST_MAP.md](testing/TEST_MAP.md): which test protects which behaviour and which database table
- [COVERAGE_MATRIX.md](testing/COVERAGE_MATRIX.md): which keywords have a test against live FVS
- [Tiered suite](../test/harness/tiered/README.md): the cell-by-cell comparison with live FVS
- DEBUG text, routine by routine: [base](testing/DEBUG_TRACE_BASE.md), [growth and volume](testing/DEBUG_TRACE_GROWTH_VOLUME.md), [regeneration](testing/DEBUG_TRACE_REGENERATION.md), [extensions](testing/DEBUG_TRACE_EXTENSIONS.md)

## Variants

| Region | Variants |
|---|---|
| East | [SN](variants/SN.md) Southern, [NE](variants/NE.md) Northeast, [CS](variants/CS.md) Central States, [LS](variants/LS.md) Lake States |
| Rocky Mountains | [CR](variants/CR.md) Central Rockies, [KT](variants/KT.md) Kootenai, [IE](variants/IE.md) Inland Empire, [EM](variants/EM.md) Eastern Montana, [CI](variants/CI.md) Central Idaho, [TT](variants/TT.md) Tetons, [UT](variants/UT.md) Utah, [BM](variants/BM.md) Blue Mountains |
| Pacific | [PN](variants/PN.md) Pacific Northwest Coast, [WC](variants/WC.md) West Cascades, [EC](variants/EC.md) East Cascades, [SO](variants/SO.md) South Central Oregon, [NC](variants/NC.md) Klamath Mountains, [CA](variants/CA.md) Inland California, [WS](variants/WS.md) Western Sierra Nevada, [AK](variants/AK.md) Southeast Alaska |
| ORGANON | [OC](variants/OC.md) Southwest Oregon, [OP](variants/OP.md) Pacific Northwest |
| Canada | [BC](variants/BC.md) British Columbia, [ON](variants/ON.md) Ontario |
