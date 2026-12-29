# FVSjl documentation

The [project README](../README.md) introduces FVSjl and describes its installation. Changes in each version are listed in the [change log](../CHANGELOG.md).

| Folder | Audience | Contents |
|---|---|---|
| [guide/](guide/) | FVSjl users | keywords, file formats, command line, library, tools |
| [variants/](variants/) | FVSjl users | one page for each of the 24 variants |
| [status/](status/) | users and contributors | certification, port status, roadmap, integration history |
| [design/](design/) | contributors | architecture, simulation flow, porting guidelines |
| [testing/](testing/) | contributors and reviewers | test coverage |
| [FVS_SOURCE_BUGS.md](FVS_SOURCE_BUGS.md), [patches/](patches/) | FVS users and developers | faults found in the Fortran source, with patches |
| [archive/](archive/) | reference | completed plans, audits, sweep reports and port records |

## Guide

New users are advised to read the following documents in order. They are also available as a searchable website with a built-in glossary and stand
visualizations: `cd docs && npm install && npm run dev`.

1. [Installation and first run](guide/GETTING_STARTED.md)
2. [Introduction to forest terms](guide/FOREST_BASICS.md)
3. [The summary table](guide/SUMMARY_TABLE.md)
4. Tutorials
   - Basics: [first stand](guide/tutorials/01-first-stand.md), [thinning](guide/tutorials/02-thinning.md), [planting](guide/tutorials/03-planting.md), [fire](guide/tutorials/04-fire.md), [conditional rules](guide/tutorials/05-rules.md), [web app](guide/tutorials/06-web-app.md), [own inventory](guide/tutorials/07-own-inventory.md)
   - Management questions: [economics](guide/tutorials/08-economics.md), [climate change](guide/tutorials/09-climate.md), [root disease and insects](guide/tutorials/10-root-disease.md)
   - Landscapes: [shared harvest target](guide/tutorials/11-landscape-harvest.md), [clear cuts and neighboring stands](guide/tutorials/12-landscape-neighbors.md), [alternative treatments](guide/tutorials/13-landscape-alternatives.md), [pine beetle outbreak](guide/tutorials/14-landscape-beetles.md)
   - Data and programs: [databases](guide/tutorials/15-database.md), [multiple stands](guide/tutorials/16-many-stands.md), [FIA stands](guide/tutorials/17-fia-stands.md), [stepwise simulation](guide/tutorials/18-step-through.md), [FVSjl for FVS users](guide/tutorials/19-fvs-users.md)

Reference:

- [Glossary](guide/GLOSSARY.md), [variant selection](guide/VARIANTS.md), [recipes](guide/RECIPES.md), [troubleshooting](guide/TROUBLESHOOTING.md)
- [KEYWORDS.md](guide/KEYWORDS.md): all keywords by task, by topic and in alphabetical order; [YAML_KEYWORDS.md](guide/YAML_KEYWORDS.md): keywords in YAML files
- [FORMATS.md](guide/FORMATS.md): input and output file formats
- [DOCKER.md](guide/DOCKER.md): the container image with the web app and the `fvsjl` command
- [TOOLS.md](guide/TOOLS.md): running stands, converting files, extracting stands from an FIA database
- [COMMAND_LINE.md](guide/COMMAND_LINE.md): the FVS command line, stop points and restart
- [RESTART_FILES.md](guide/RESTART_FILES.md): contents and limitations of restart files written by the Fortran programs
- [LIBRARY.md](guide/LIBRARY.md): the FVS API in Julia and the shared libraries that replace `FVS<v>.so`; [API.md](guide/API.md): function reference

## Status

- [CERTIFICATION_STATUS.md](status/CERTIFICATION_STATUS.md): scope and results of the comparison with FVS, by variant
- [PORT_STATUS.md](status/PORT_STATUS.md): status of each variant and extension
- [ROADMAP.md](status/ROADMAP.md): remaining work and the integration process
- [INTEGRATION_HISTORY.md](status/INTEGRATION_HISTORY.md): changes introduced by each merge

## Design

- [ARCHITECTURE.md](design/ARCHITECTURE.md): organization of the source code
- [DECISION_FLOW.md](design/DECISION_FLOW.md): the steps of a simulation, with diagrams; [DECISION_FLOW_DETAILED.md](design/DECISION_FLOW_DETAILED.md): the branches within each step
- [call_graph.html](design/call_graph.html): interactive call graph (download and open in a browser)
- [DOCTRINE.md](design/DOCTRINE.md): guidelines for porting and for evaluating differences
- [PORTING.md](design/PORTING.md): translation of Fortran routines to Julia
- [PPE_PORT.md](design/PPE_PORT.md): landscape runs, by keyword and routine
- [DIVERGENCES.md](design/DIVERGENCES.md): differences examined during the port; [FAITHFUL_ARTIFACTS.md](design/FAITHFUL_ARTIFACTS.md): unusual code retained for agreement with FVS

## Testing

- [TEST_MAP.md](testing/TEST_MAP.md): tests by behavior and database table
- [COVERAGE_MATRIX.md](testing/COVERAGE_MATRIX.md): keywords tested against FVS
- [Tiered suite](../test/harness/tiered/README.md): value-by-value comparison with FVS
- DEBUG output by routine: [base](testing/DEBUG_TRACE_BASE.md), [growth and volume](testing/DEBUG_TRACE_GROWTH_VOLUME.md), [regeneration](testing/DEBUG_TRACE_REGENERATION.md), [extensions](testing/DEBUG_TRACE_EXTENSIONS.md)

## Variants

| Region | Variants |
|---|---|
| East | [SN](variants/SN.md) Southern, [NE](variants/NE.md) Northeast, [CS](variants/CS.md) Central States, [LS](variants/LS.md) Lake States |
| Rocky Mountains | [CR](variants/CR.md) Central Rockies, [KT](variants/KT.md) Kootenai, [IE](variants/IE.md) Inland Empire, [EM](variants/EM.md) Eastern Montana, [CI](variants/CI.md) Central Idaho, [TT](variants/TT.md) Tetons, [UT](variants/UT.md) Utah, [BM](variants/BM.md) Blue Mountains |
| Pacific | [PN](variants/PN.md) Pacific Northwest Coast, [WC](variants/WC.md) West Cascades, [EC](variants/EC.md) East Cascades, [SO](variants/SO.md) South Central Oregon, [NC](variants/NC.md) Klamath Mountains, [CA](variants/CA.md) Inland California, [WS](variants/WS.md) Western Sierra Nevada, [AK](variants/AK.md) Southeast Alaska |
| ORGANON | [OC](variants/OC.md) Southwest Oregon, [OP](variants/OP.md) Pacific Northwest |
| Canada | [BC](variants/BC.md) British Columbia, [ON](variants/ON.md) Ontario |
