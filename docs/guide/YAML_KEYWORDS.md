# Keyword files as YAML

## The YAML form — order-aware hierarchy

> **Order matters in FVS.** The keyword stream is an *ordered sequence*: activities schedule
> in input order, later keywords override earlier ones, and several keywords depend on the
> state a *prior* keyword established. The YAML form therefore stays an ordered list end-to-end
> — the hierarchy only **groups** that ordered stream into named, readable sections; it never
> reorders it.

The default (hierarchical) shape is a `stand:` map whose value is an **ordered list of section
blocks**, each block an **ordered list of keyword entries**:

```yaml
stand:
  - setup:               # ── stand setup & inventory ──
      - STDIDENT: { id: "my stand" }
      - STDINFO:  { forest_code: 80106, habitat: "231Dd", stand_age: 60 }
      - NUMCYCLE: { cycles: 5 }
  - species_groups:      # ── define groups BEFORE the THIN that names them ──
      - SPGROUP: { group: "MAPHIC" }
      - raw: "SM HI"     # the member-species list (carried verbatim)
  - treatments:          # ── ORDER MATTERS: same-cycle activities run top-to-bottom ──
      - THINBBA: { year: 2005, residual_basal_area: 90 }
      - THINDBH: { year: 2015, dbh_min: 0, dbh_max: 12, cut_efficiency: 0.8 }
  - setup:
      - TREEDATA: {}
      - PROCESS:  {}
      - STOP:     {}
```

**Flattening the blocks top-to-bottom reproduces the exact keyword order** — grouping is
strictly order-preserving (a section may appear more than once, e.g. `setup` above, precisely
so the original interleaving is kept). Section names are *labels only* on read; the list order
is the source of truth.

Each entry is one of:

| entry form | when used | example |
|---|---|---|
| `KEYWORD: { named: …, params: … }` | keyword is in the schema and every present field maps to a name | `THINBBA: { year: 2005, residual_basal_area: 90 }` |
| `keyword: "NAME"` + `params: [ … ]` | no schema, or a field has no name (positional, still lossless) | `keyword: "VOLEQNUM"`, `params: ["0", "203.0"]` |
| `raw: "…"` | a free-form continuation line (an `IF` condition, a `COMPUTE` body line, SPGROUP members, the `TREEFMT` format, a `READCOR*` value block) | `raw: "(FRAC(CYCLE/2.0) EQ 0.0)"` |

A legacy **flat** form is also accepted (and emitted with `--flat`): a single ordered
`keywords:` list of those same entries — no `stand:`/sections.

### Order-significant relationships you must preserve

These are the places where *relative order changes the result*. The hierarchical form keeps
each in a single contiguous, ordered block:

| relationship | rule | section |
|---|---|---|
| **SPGROUP → THIN** | a `SPGROUP` must come **before** any thinning that references the group (via a negative species code). | `species_groups` then `treatments` |
| **same-cycle activities** | two activities scheduled in the **same cycle/year** are applied in **input order** (e.g. a `THINBBA` then a `THINDBH` in 2005). | `treatments` |
| **COMPUTE def-before-use** | a `COMPUTE` variable must be **defined before** any later keyword or condition that uses it; variables defined in an earlier cycle persist. | `event_monitor` |
| **IF … THEN … ENDIF** | the condition and its guarded activities form one ordered block; the activities fire in order when the condition holds. | `event_monitor` |
| **ESTAB … END** | `PLANT` / `NATURAL` / `SPROUT` cards live **inside** the `ESTAB … END` packet, in order. | `regeneration` |
| **FMIN … END / ECON … END** | the FFE fire/fuels cards and the economics cards live **inside** their block, closed by `END`. | `fire_and_fuels` / `economics` |
| **override keywords** | a later `SETSITE`, multiplier, or merch-standard card **overrides** an earlier one for the overlapping date/species window. | various |

Everything else is grouped purely for readability; reordering *across* unrelated sections has
no effect, but the converter never does so — it preserves the input order.
