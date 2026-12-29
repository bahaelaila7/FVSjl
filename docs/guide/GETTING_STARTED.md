# Install and first run

You need a computer with Linux, about 2 GB of free disk space and a terminal. You do not need to know Julia or forestry.

## 1. Install Julia

Get it from [julialang.org/downloads](https://julialang.org/downloads/). Then check that it answers:

```bash
julia --version
```

It should say 1.10 or newer. FVSjl is tested with 1.13 on Linux. It has not been tried on Windows or macOS.

## 2. Get FVSjl

```bash
git clone https://github.com/bahaelaila7/FVSjl
cd FVSjl
julia --project -e 'using Pkg; Pkg.instantiate()'
```

The last line fetches the few packages FVSjl needs. If `gfortran` is installed, FVSjl also builds a small math library on its first run; with it
the last printed digit is the same as in FVS.

## 3. Grow a forest

Copy the example stands into a folder of your own and run the first one:

```bash
mkdir mystands
cp docs/guide/tutorials/files/* mystands/
julia --project bin/fvsjl-run.jl mystands/grow.yaml
```

**The first run takes a few minutes**, because Julia translates FVSjl for your computer. Then a table appears: one line for every ten years.

```text
2025  45   250  77  158  92  71  7.5  1956 ...
2035  55   233 107  203 122  79  9.2  3056 ...
2045  65   216 137  244 150  87 10.8  4292 ...
```

The first line says: in 2025 the stand is 45 years old and has 250 trees per acre. [Read the results](SUMMARY_TABLE.md) explains every column.

## 4. Look at it

The run also wrote pictures of the stand. Turn them into images and open one in your browser:

```bash
julia bin/fvsjl-svs.jl --variant IE mystands/grow_index.svs
```

![One acre of young conifers in 2025, with a person for scale](tutorials/img/grow/01.svg)

## Make later runs start fast

Keep the translated code. Write this into a file `LocalPreferences.toml` in the folder `FVSjl`, with the [variants](VARIANTS.md) you use:

```toml
[FVSjl]
precompile = ["IE"]
```

The next start takes some minutes once more. After that a run starts in seconds. Name only the variants you need; each one costs time and memory.

## Where to go now

- [Your first stand](tutorials/01-first-stand.md): what is in the files you just ran, and how to change them
- [Forests in ten minutes](FOREST_BASICS.md): the few ideas behind it all
- You have FVS keyword files already? Run them the same way, `--variant` names the variant:
  `julia --project bin/fvsjl-run.jl stand.key --variant SN`. Or use FVSjl [in place of the FVS program](COMMAND_LINE.md).
