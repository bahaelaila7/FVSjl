# Recipes

This page provides short examples for common tasks. Each example belongs in the `stand:` section of a `.yaml` file; `raw_keywords` accepts any FVS keyword.

## Harvest

**Thinning when the stand exceeds a given density**

```yaml
  raw_keywords:
    - IF: {}
    - raw: "BBA GT 150"
    - THEN: {}
    - THINBBA: { residual_basal_area: 100 }
    - ENDIF: {}
```

**Cutting a single species**

```yaml
  treatments:
    - thindbh: { year: 2035, dmin: 0, dmax: 999, species: GF }
```

**Cutting all trees above 16 inches**

```yaml
  treatments:
    - thindbh: { year: 2035, dmin: 16, dmax: 999 }
```

**Clearcutting and planting**: [tutorial 3](tutorials/03-planting.md).

## Cycle length

**Five-year cycles instead of ten**

```yaml
  numcycle: 20
  raw_keywords:
    - TIMEINT: { cycle: 0, length: 5 }      # 0: all cycles
```

## Output

**Table for a spreadsheet**

```bash
fvsjl run stand.yaml --output csv -o stand_result.csv
```

**Full FVS report**

```bash
fvsjl run stand.yaml --output mainout -o stand.out
```

**List of all trees in every cycle, in a database**: [tutorial 15](tutorials/15-database.md).

**Pictures**: add `- SVS: {}` under `raw_keywords`, run the stand, and then enter

```bash
fvsjl pictures --variant IE stand_index.svs
```

## Files

**Converting an FVS keyword file to YAML and back**

```bash
fvsjl convert stand.key stand.yaml
fvsjl convert stand.yaml stand.key
```

Tree files are converted in the same way, between `.tre` and `.csv`.

**Using FVSjl in place of the FVS program**: [FVS command line](COMMAND_LINE.md).

## Further information

The [keyword page](KEYWORDS.md) begins with a list of tasks. The search function of this website covers every keyword.
