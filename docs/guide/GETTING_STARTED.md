# Installation and first run

These instructions apply to Linux; [Windows](#installation-on-windows) is described at the end. An installation requires about 2 GB of free disk space and a terminal. No knowledge of Julia or forestry is required.
The [container image](DOCKER.md) can be used instead of an installation if Docker is available.

## 1. Installing Julia

Julia is available from [julialang.org/downloads](https://julialang.org/downloads/). Verify the installation:

```bash
julia --version
```

The version must be 1.10 or later. FVSjl is tested with Julia 1.13 on Linux and Windows; macOS has not been tested.

## 2. Installing FVSjl

```bash
git clone https://github.com/bahaelaila7/FVSjl
cd FVSjl
./install.sh
```

The script installs the required packages and adds the command `fvsjl` to the path. If it reports that a folder is not on the path, add the line it prints, or use
`bin/fvsjl` instead of `fvsjl` in this folder.

On Linux, FVSjl uses the same math functions as FVS, and its results are identical to the last digit. These functions are not available on macOS and Windows, where FVSjl
uses those supplied with Julia and the last digits can differ. In rare cases a value differs by more, where the order of equally tall trees decides which tree represents a layer.

## 3. Running the first stand

Copy the example stands into a new folder and run the first one:

```bash
mkdir mystands
cp -r docs/guide/tutorials/files/* mystands/
fvsjl run mystands/grow.yaml
```

**The first run of a [variant](VARIANTS.md) takes a few minutes.** A variant is the version of FVS for one region; this stand is in the Inland Empire, `IE`.
Julia compiles the model of that region and stores the result, so subsequent runs start within seconds. The output is a table with one line for every ten years:

```text
2025  45   250  77  158  92  71  7.5  1956 ...
2035  55   233 107  203 122  79  9.2  3056 ...
2045  65   216 137  244 150  87 10.8  4292 ...
```

The first line shows that the stand is 45 years old in 2025 and has 250 trees per acre. All columns are described in [The summary table](SUMMARY_TABLE.md).

## 4. Viewing the results

The [web app](../../app/README.md) provides graphical access to the simulation. It opens in the browser with an example stand:

```bash
fvsjl app
```

The run also writes pictures of the stand as `.svs` files. The following command converts them to images; `mystands/grow_001.svg` can then be opened in a browser:

```bash
fvsjl pictures --variant IE mystands/grow_index.svs
```

![One acre of young conifers in 2025, with a person for scale](tutorials/img/grow/01.svg)

## Installation on Windows

Install [Julia](https://julialang.org/downloads/) and [Git](https://git-scm.com/downloads), then run in PowerShell:

```powershell
git clone https://github.com/bahaelaila7/FVSjl
cd FVSjl
julia --project=app -e "using Pkg; Pkg.instantiate()"
julia --project=app app/run.jl                                              # the web app
julia --project=. bin/fvsjl-run.jl docs/guide/tutorials/files/grow.yaml      # one stand on the command line
```

The `fvsjl` command itself is a shell script and is not available on Windows.

## Managing variants and updates

```bash
fvsjl variants            # which variants are prepared
fvsjl variants IE SN      # prepare these now, for example before a course; others are dropped
fvsjl variants ALL        # prepare all 24: about 50 minutes and 300 MB
fvsjl update              # get the newest version of FVSjl
```

Each prepared variant requires disk space, and additional time at the next update.

## Next steps

- [First stand](tutorials/01-first-stand.md): the contents of the example files and how to modify them
- [Introduction to forest terms](FOREST_BASICS.md): the concepts used in the tutorials
- Existing FVS keyword files are run in the same way, with `--variant` naming the variant: `fvsjl run stand.key --variant SN`. FVSjl can also be used
  [in place of the FVS program](COMMAND_LINE.md).
