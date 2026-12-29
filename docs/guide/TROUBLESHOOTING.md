# Troubleshooting

FVSjl prints the messages of FVS. Each message has a number, such as `FVS08`, and appears in the report at the point where the problem was found. To see all messages, run with
`--output mainout`.

## The run stops with an error

| Message | Cause | Solution |
|---|---|---|
| `FVS38 ERROR: MORE PLOTS FOUND IN TREE DATA THAN SPECIFIED` | the trees are on more plots than `design` specifies | correct `plots`, or the plot numbers in the tree file |
| an error that names a parameter and lists others | a name in the `.yaml` file is not valid for this keyword | use one of the listed names |
| `SystemError: opening file … No such file` | the path is incorrect, or the command was started in another folder | specify the path relative to the current folder |

## Unexpected results

**No trees, or far too few trees.** The tree file was not found or not read. It must have the same name as the run and be located in the same folder: `grow.yaml` and `grow.csv`.
Also verify `history`: 1 is a living tree, 6 to 9 are dead trees.

**Too many trees, by a factor of two or ten.** Verify `design`. Trees on small plots represent more trees per acre than trees on large plots. `fixed_plot: 10` means 1/10
of an acre, not 10 acres.

**Implausible growth of all trees of a species.** The species code may not exist in this variant, in which case FVS uses "other species". The
[variant pages](VARIANTS.md) contain the species lists.

**Trees that were not planted.** In the western variants, FVS can add natural seedlings. `noautoes: true` disables this function.

**A keyword has no effect.** In a `.key` file each value occupies its own field of ten columns; a value that is shifted by one column falls into the next field or is divided. This
cannot occur in YAML. The "options selected" part of the report shows the values that FVS has read.

**A treatment is not carried out.** The year must lie within the run. FVS carries out the treatment in the cycle that contains the year.

## Long run times

**First run only**: Julia compiles the model of the region. `fvsjl run` stores the result, so the next run starts within seconds ([details](GETTING_STARTED.md#managing-variants-and-updates)).

**Every run**: start Julia once and run many stands in the same process, as described in [Multiple stands](tutorials/16-many-stands.md).

## Differences from FVS

FVSjl is intended to give the same values as FVS. [Certification status](../status/CERTIFICATION_STATUS.md) describes how this is verified and which differences are
known; in a few cases FVS itself has a [fault](../FVS_SOURCE_BUGS.md). Please report other differences by
[opening an issue](https://github.com/bahaelaila7/FVSjl/issues) with the keyword file and the tree file.
