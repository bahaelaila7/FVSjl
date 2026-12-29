# Recipes

Short answers. Each piece goes into the `stand:` part of a `.yaml` file; under `raw_keywords` any FVS keyword works.

## Cutting

**Thin whenever the stand gets too full**

```yaml
  raw_keywords:
    - IF: {}
    - raw: "BBA GT 150"
    - THEN: {}
    - THINBBA: { residual_basal_area: 100 }
    - ENDIF: {}
```

**Cut one species only**

```yaml
  treatments:
    - thindbh: { year: 2035, dmin: 0, dmax: 999, species: GF }
```

**Cut everything above 16 inches**

```yaml
  treatments:
    - thindbh: { year: 2035, dmin: 16, dmax: 999 }
```

**Clear and plant**: [tutorial 3](tutorials/03-planting.md).

## Time

**Five-year cycles instead of ten**

```yaml
  numcycle: 20
  raw_keywords:
    - TIMEINT: { cycle: 0, length: 5 }      # 0: all cycles
```

## Output

**A table for a spreadsheet**

```bash
julia --project bin/fvsjl-run.jl stand.yaml --output csv -o stand_result.csv
```

**The full FVS report**

```bash
julia --project bin/fvsjl-run.jl stand.yaml --output mainout -o stand.out
```

**Every tree in every cycle, in a database**: [tutorial 6](tutorials/06-database.md).

**Pictures**: add `- SVS: {}` under `raw_keywords`, run, then

```bash
julia bin/fvsjl-svs.jl --variant IE stand_index.svs
```

## Files

**From an FVS keyword file to YAML, and back**

```bash
julia --project bin/fvsjl-translate.jl stand.key stand.yaml
julia --project bin/fvsjl-translate.jl stand.yaml stand.key
```

The same for the trees, `.tre` and `.csv`.

**Run FVSjl in place of the FVS program**: [FVS command line](COMMAND_LINE.md).

## Do not find it?

The [keyword page](KEYWORDS.md) starts with a list of tasks, and the search at the top of this site knows every keyword.
