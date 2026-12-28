# FVSjl documentation

Start with the [project README](../README.md) for what FVSjl is and how to install and run it.

## Where things stand

| Document | What it tells you |
|---|---|
| [CERTIFICATION_STATUS.md](CERTIFICATION_STATUS.md) | what is compared with live FVS, the numbers per variant, what is not covered |
| [ROADMAP.md](ROADMAP.md) | what is left to do, and how changes reach master |
| [INTEGRATION_HISTORY.md](INTEGRATION_HISTORY.md) | what each merge changed (record) |
| [PORT_STATUS.md](PORT_STATUS.md) | the ported parts, extension by extension |

## Using FVSjl

| Document | What it tells you |
|---|---|
| [KEYWORDS.md](KEYWORDS.md) | every keyword, its fields and an example, in keyword-file and YAML form |
| [FORMATS.md](FORMATS.md) | the input and output file formats |
| [COMMAND_LINE.md](COMMAND_LINE.md) | the command line of FVS, its stop points and restart, and the session functions in Julia |
| [LIBRARY.md](LIBRARY.md) | FVS's API from Julia, and the shared libraries that stand in for `FVS<v>.so` |
| [TOOLS.md](TOOLS.md) | the command-line tools and scripts |

## How it works and how it is checked

| Document | What it tells you |
|---|---|
| [ARCHITECTURE.md](ARCHITECTURE.md) | how the source code is organised |
| [DECISION_FLOW.md](DECISION_FLOW.md), [DECISION_FLOW_DETAILED.md](DECISION_FLOW_DETAILED.md) | the order of steps in a run |
| [DOCTRINE.md](DOCTRINE.md) | the rules for porting and for judging a difference |
| [PORTING.md](PORTING.md) | how a Fortran routine becomes Julia code |
| [Tiered suite](../test/harness/tiered/README.md) | the cell-by-cell comparison with live FVS |
| [COVERAGE_MATRIX.md](COVERAGE_MATRIX.md) | which keywords have a test against live FVS |
| [TEST_MAP.md](TEST_MAP.md) | which test protects which behaviour and which database table |

## Differences from FVS and faults in FVS

| Document | What it tells you |
|---|---|
| [FVS_SOURCE_BUGS.md](FVS_SOURCE_BUGS.md) | faults found in the Fortran source, and what FVSjl does about each |
| [patches/](patches/) | the patches that go with them |
| [DIVERGENCES.md](DIVERGENCES.md) | differences studied during the port |
| [UPSTREAM_RECONCILE_2026-12.md](UPSTREAM_RECONCILE_2026-12.md) | how the December 2026 upstream changes were taken over |

## Variants

Each variant has a file with its current state, followed by the record of its port:

| Variant | File |
|---|---|
| SN, Southern | [SN_STATUS.md](SN_STATUS.md) |
| NE, Northeast | [NE_PORT_STATUS.md](NE_PORT_STATUS.md) |
| CS, Central States | [CS_PORT_STATUS.md](CS_PORT_STATUS.md) |
| LS, Lake States | [LS_VARIANT_PORT_SCOPE.md](LS_VARIANT_PORT_SCOPE.md) |
| ON, Ontario | [ON_VARIANT_PORT_AUDIT.md](ON_VARIANT_PORT_AUDIT.md) |
| CR, Central Rockies | [CR_VARIANT_PORT_AUDIT.md](CR_VARIANT_PORT_AUDIT.md) |
| KT, Kootenai | [KT_VARIANT_PORT_AUDIT.md](KT_VARIANT_PORT_AUDIT.md) |
| IE, Inland Empire | [IE_VARIANT_PORT_AUDIT.md](IE_VARIANT_PORT_AUDIT.md) |
| EM, Eastern Montana | [EM_VARIANT_PORT_AUDIT.md](EM_VARIANT_PORT_AUDIT.md) |
| BM, Blue Mountains | [BM_VARIANT_PORT_AUDIT.md](BM_VARIANT_PORT_AUDIT.md) |
| TT, Tetons | [TT_VARIANT_PORT_AUDIT.md](TT_VARIANT_PORT_AUDIT.md) |
| UT, Utah | [UT_VARIANT_PORT_AUDIT.md](UT_VARIANT_PORT_AUDIT.md) |
| CI, Central Idaho | [CI_VARIANT_PORT_AUDIT.md](CI_VARIANT_PORT_AUDIT.md) |
| CA, Inland California | [CA_VARIANT_PORT_AUDIT.md](CA_VARIANT_PORT_AUDIT.md) |
| EC, East Cascades | [EC_VARIANT_PORT_AUDIT.md](EC_VARIANT_PORT_AUDIT.md) |
| WC, West Cascades | [WC_VARIANT_PORT_AUDIT.md](WC_VARIANT_PORT_AUDIT.md) |
| WS, Western Sierra | [WS_VARIANT_PORT_AUDIT.md](WS_VARIANT_PORT_AUDIT.md) |
| SO, South Central Oregon | [SO_VARIANT_PORT_AUDIT.md](SO_VARIANT_PORT_AUDIT.md) |
| NC, Klamath Mountains | [NC_VARIANT_PORT_AUDIT.md](NC_VARIANT_PORT_AUDIT.md) |
| PN, Pacific Northwest Coast | [PN_VARIANT_PORT_AUDIT.md](PN_VARIANT_PORT_AUDIT.md) |
| OC, Southwest Oregon, ORGANON | [OC_VARIANT_PORT_AUDIT.md](OC_VARIANT_PORT_AUDIT.md) |
| OP, Northwest Oregon, ORGANON | [OP_VARIANT_PORT_AUDIT.md](OP_VARIANT_PORT_AUDIT.md) |
| BC, British Columbia | [BC_VARIANT_PORT_AUDIT.md](BC_VARIANT_PORT_AUDIT.md) |
| AK, Southeast Alaska | [AK_VARIANT_PORT_AUDIT.md](AK_VARIANT_PORT_AUDIT.md) |

## Records

The other files are finished plans, audits, sweep reports and work logs. They carry a "Historical record" note at the top and are
kept for their reasoning and measurements. [audit/](audit/) holds the subsystem audits of June 2026.
