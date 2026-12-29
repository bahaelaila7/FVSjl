# When something goes wrong

FVSjl prints FVS's own messages. They have a number, like `FVS08`, and are at the place in the report where the problem was found. To see them all, run with
`--output mainout`.

## The run stops

| You see | It means | Do this |
|---|---|---|
| `FVS38 ERROR: MORE PLOTS FOUND IN TREE DATA THAN SPECIFIED` | the trees are on more plots than `design` says | correct `plots`, or the plot numbers in the tree file |
| an error that names a parameter and lists others | a word in the `.yaml` file is not known for this keyword | use one of the names in the list |
| `SystemError: opening file … No such file` | the path is wrong, or you are in another folder | give the path from where you are |

## The run ends, but the numbers are odd

**No trees, or far too few.** The tree file was not found or not read. It must have the same name as the run and lie next to it: `grow.yaml` and `grow.csv`.
Check also `history`: 1 is a living tree, 6 to 9 are dead ones.

**Twice or ten times too many trees.** Look at `design`. Trees on small plots stand for more trees per acre than those on large ones. `fixed_plot: 10` means 1/10
of an acre, not 10 acres.

**All trees of a species grow oddly.** Its code may not exist in this variant, and FVS then takes "other species". The
[variant pages](VARIANTS.md) have the lists.

**Trees appear that you did not plant.** In the west, FVS can add natural seedlings. `noautoes: true` turns it off.

**A keyword seems to do nothing.** In a `.key` file every value has its own ten columns; a value one column off lands in the next field or is cut in two. In
YAML this cannot happen. Look at the "options selected" part of the report: it repeats what FVS understood.

**A treatment does not happen.** The year must lie within the run. FVS does it in the cycle that contains the year.

## It is slow

**Only the first run**: Julia compiles the model of that region for your computer. `fvsjl run` keeps the result, so the next run starts in seconds ([more](GETTING_STARTED.md#good-to-know)).

**Every run**: start Julia once and run many stands in it, see [Many stands at once](tutorials/07-many-stands.md).

## It differs from FVS

FVSjl should give the same numbers as FVS. [Certification status](../status/CERTIFICATION_STATUS.md) says how this is checked and which differences are
known; in a few places FVS itself has a [fault](../FVS_SOURCE_BUGS.md). If you find another difference, please
[open an issue](https://github.com/bahaelaila7/FVSjl/issues) with the keyword file and the tree file.
