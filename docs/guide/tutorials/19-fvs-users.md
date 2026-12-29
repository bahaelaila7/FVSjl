# 19. FVSjl for FVS users

**Objectives:** using FVSjl with existing keyword files, scripts and programs. **Time:** 20 minutes. **Prerequisites:** experience with FVS and [an installation of FVSjl](../GETTING_STARTED.md).

FVSjl reads the same keyword and tree files as FVS and writes the same output. Existing projects can therefore be used without changes.

## Running existing keyword files

```bash
fvsjl variants IE SN                     # once: prepare the variants that you use
fvsjl run stand.key --variant IE
```

The variant must be specified, because a keyword file does not contain it. This command prints the summary table. To obtain all files that FVS writes, such as `stand.out`, `stand.sum` and `FVSOut.db`, use the
arguments of FVS:

```bash
fvsjl run --variant IE --keywordfile=stand.key
```

## Replacing the FVS program

Scripts and programs that start `FVSie` can start FVSjl instead. The program takes the variant from its name:

```bash
ln -s /path/to/FVSjl/bin/FVS FVSie
./FVSie --keywordfile=stand.key
echo $?                                  # 0, or 10 and more after warnings and errors, as in FVS
```

Arguments, file names and exit status are the same as those of FVS. See [Command line](../COMMAND_LINE.md).

## Stopping and restarting

A run can be stopped at a given point and continued later, for example in order to change the stand in between:

```bash
./FVSie --keywordfile=stand.key --stoppoint=2,2055,stand.stop
./FVSie --restart=stand.stop
```

The first command stops in the cycle of 2055, before the thinnings, and stores the stand. The second continues to the end. Together they give the same results as a single run. With `--stopformat=fvs`, FVSjl
writes the file in the format of the Fortran program, and it can read files written by that program.

## Controlling a run from a program

The routines of the FVS programming interface are available in three ways:

| Language | Access |
|---|---|
| Julia | functions of the package, [tutorial 18](18-step-through.md) |
| Python | shared library `FVSie.so`, see below |
| R | rFVS with the shared library, see [rFVS](../LIBRARY.md#rfvs) |

### Building the library

```bash
julia build/library/build.jl lib IE
```

The folder `lib` then contains `FVSie.so`. The build takes 10 to 30 minutes, requires about 14 GB of memory and is needed only once. The library has the same functions as the one compiled from the Fortran source.

### Python

The folder `python` of the example files contains `fvs.py`, a small module that calls the library with `ctypes` from the Python standard library. The following script stops in every cycle and thins the stand when it is
too dense:

<!-- file python/decide.py -->
```python
# Steps through a run and thins when the stand gets too full.
import sys
from fvs import FVS

fvs = FVS(sys.argv[1])                       # for example lib/FVSie.so
fvs.start("--keywordfile=grow.key")
fvs.stop_at(2, -1)                           # stop in every cycle, when the values of the stand are known

while fvs.run():
    if fvs.at_end_of_stand():
        continue
    year, ba = int(fvs.value("year")), fvs.value("bba")
    print(f"{year}: basal area {ba:.0f}, thickest tree {max(fvs.trees('dbh')):.1f} inches")
    if ba > 150:
        fvs.add_activity(year, 225, [100, 1, 0, 999, 0, 999])       # 225 is THINBBA: from below to 100
        print("      thinned to 100")
```
<!-- end -->

The stand of [tutorial 1](01-first-stand.md) is used as a keyword file:

```bash
cd mystands
fvsjl convert grow.yaml grow.key
python3 python/decide.py ../lib/FVSie.so
```

<!-- out decide.jl -->
```text
2025: basal area 77, thickest tree 13.0 inches
2035: basal area 107, thickest tree 16.8 inches
2045: basal area 137, thickest tree 20.5 inches
2055: basal area 162, thickest tree 22.2 inches
      thinned to 100
2065: basal area 115, thickest tree 24.2 inches
2075: basal area 128, thickest tree 26.0 inches
2085: basal area 141, thickest tree 27.6 inches
2095: basal area 151, thickest tree 28.9 inches
      thinned to 100
2105: basal area 108, thickest tree 30.4 inches
2115: basal area 116, thickest tree 31.9 inches
```
<!-- end -->

The output is identical to that of the Julia script in tutorial 18. The module is described in the [library guide](../LIBRARY.md#python).

## Differences from FVS

- FVSjl gives the same numbers as FVS, including known faults. It departs from FVS only where FVS crashes, does not terminate or uses uninitialized values. [These cases are documented](../../FVS_SOURCE_BUGS.md).
- Keyword files can also be written in [YAML](../FORMATS.md). `fvsjl convert` translates in both directions.
- The insect and disease models and the landscape runs that were removed from FVS are available.
- The Acadian variant is not included.

**Next:** the [recipes](../RECIPES.md) provide short examples for common tasks, and all keywords are described in the [keyword reference](../KEYWORDS.md).
