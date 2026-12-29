# 5. Let the stand decide

**You will learn:** how to write a rule instead of a date. **Time:** 10 minutes. **Before:** [Thin the stand](02-thinning.md).

"Thin in 2035" is a plan for one stand. "Thin whenever it gets too crowded" is a plan for all stands. FVS can follow such rules. The part that does it is
called the [event monitor](../GLOSSARY.md#event-monitor).

<StandPlayer runs="rule:Thinned by the rule,grow:Left alone">

![Basal area with the rule](img/rule_ba.svg)

</StandPlayer>

## The rule

<!-- file rule.yaml -->
```yaml
format: fvs-stand/v1
variant: IE                      # Inland Empire: northern Idaho, eastern Washington, western Montana
stand:
  stdident: "BEAR_CREEK rule"
  invyr: 2025                    # the year the trees were measured
  numcycle: 10                   # ten cycles of ten years
  noautoes: true                 # no automatic seedlings
  design: { fixed_plot: 10, break_dbh: 999, plots: 4 }        # four plots of 1/10 acre
  stdinfo: { forest: 117, habitat: 520, age: 45, aspect: 0, slope: 15, elev: 36 }
  echosum: true
  raw_keywords:
    - SVS: {}                    # pictures of the stand
    - IF: {}                     # in every cycle:
    - raw: "BBA GT 150"          # is the basal area above 150?
    - THEN: {}
    - THINBBA: { residual_basal_area: 100 }     # then thin to 100
    - ENDIF: {}
  treelist: {}
```
<!-- end -->

Read it aloud: *if the basal area before a cut is greater than 150, then thin from below to 100.*

- `BBA` is the basal area at the start of the cycle ("before"). FVS knows many such words: `BTPA` for the trees per acre, `AGE`, `YEAR` and more.
- `GT` means "greater than". `LT` is "less than", `EQ` "equal", and you can join conditions with `AND` and `OR`.
- The thinning has no year. It happens in the cycle in which the condition is true.

## What happens

![Basal area over a hundred years: the rule thins twice](img/rule_ba.svg)

<!-- table rule | Year | Tpa | BA | QMD | RTpa | RBdFt | ATBA -->
| Year | [Trees per acre](../GLOSSARY.md#trees-per-acre) | [Basal area](../GLOSSARY.md#basal-area), sq ft | [Average diameter](../GLOSSARY.md#quadratic-mean-diameter), in | Trees cut | Board feet cut | ATBA |
| --- | --: | --: | --: | --: | --: | --: |
| 2025 | 250 | 77 | 7.5 | 0 | 0 | 77 |
| 2035 | 233 | 107 | 9.2 | 0 | 0 | 107 |
| 2045 | 216 | 137 | 10.8 | 0 | 0 | 137 |
| 2055 | 198 | 162 | 12.2 | 120 | 8,367 | 100 |
| 2065 | 74 | 115 | 16.9 | 0 | 0 | 115 |
| 2075 | 69 | 128 | 18.5 | 0 | 0 | 128 |
| 2085 | 64 | 141 | 20.0 | 0 | 0 | 141 |
| 2095 | 60 | 151 | 21.5 | 27 | 11,655 | 100 |
| 2105 | 32 | 108 | 24.9 | 0 | 0 | 108 |
| 2115 | 31 | 116 | 26.4 | 0 | 0 | 116 |
| 2125 | 29 | 123 | 27.8 | 0 | 0 | 123 |
<!-- end -->

The rule fires in 2055 and again in 2095, when the basal area has passed 150. In 2045 it was 137: not yet.

## A name of your own

You can compute values and use them in rules. This one looks at the average diameter too, and thins only when the trees are worth it:

```yaml
    - COMPUTE: { date: 0 }                  # 0: in every cycle
    - raw: "READY = BBA GT 150 AND BADBH GT 12"
    - END: {}
    - IF: {}
    - raw: "READY EQ 1"
    - THEN: {}
    - THINBBA: { residual_basal_area: 100 }
    - ENDIF: {}
```

## Try it

1. Change 150 to 120. How often does it fire now?
2. Let it happen once only, with a condition on the year: `BBA GT 150 AND YEAR LT 2080`.

All about conditions: [Event monitor](../keywords/events.md).

**Next:** [Results in a database](06-database.md)
