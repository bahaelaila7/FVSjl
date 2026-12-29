# Install and first run

You need a computer with Linux, about 2 GB of free disk space and a terminal. You do not need to know Julia or forestry.
If you have Docker, [the container](DOCKER.md) saves you the installation.

## 1. Install Julia

Get it from [julialang.org/downloads](https://julialang.org/downloads/). Then check that it answers:

```bash
julia --version
```

It should say 1.10 or newer. FVSjl is tested with 1.13 on Linux. It has not been tried on Windows or macOS.

## 2. Install FVSjl

```bash
git clone https://github.com/bahaelaila7/FVSjl
cd FVSjl
./install.sh
```

The installer fetches the packages and puts the command `fvsjl` on your path. If it says that a folder is not on your path yet, follow its line, or write `bin/fvsjl`
instead of `fvsjl` in this folder.

On Linux FVSjl uses the same math functions as FVS, so its numbers are the same to the last digit. macOS and Windows do not have them; there FVSjl uses those that come
with Julia, and the last digits can differ. In rare cases a value differs by more, where the order of equally tall trees decides which tree stands for a layer. FVSjl has not been tried on these two systems yet.

## 3. Grow a forest

Copy the example stands into a folder of your own and run the first one:

```bash
mkdir mystands
cp docs/guide/tutorials/files/* mystands/
fvsjl run mystands/grow.yaml
```

**The first run of a [variant](VARIANTS.md) takes a few minutes.** A variant is the version of FVS for one region; this stand is in the Inland Empire, `IE`.
Julia compiles the model of that region for your computer and keeps it, so the next run starts in seconds. Then a table appears: one line for every ten years.

```text
2025  45   250  77  158  92  71  7.5  1956 ...
2035  55   233 107  203 122  79  9.2  3056 ...
2045  65   216 137  244 150  87 10.8  4292 ...
```

The first line says: in 2025 the stand is 45 years old and has 250 trees per acre. [Read the results](SUMMARY_TABLE.md) explains every column.

## 4. Look at it

The easiest way to try things is the [web app](../../app/README.md). It opens in your browser with an example stand:

```bash
fvsjl app
```

The run also wrote pictures of the stand, as `.svs` files. Turn them into images, and open `mystands/grow_001.svg` in your browser:

```bash
fvsjl pictures --variant IE mystands/grow_index.svs
```

![One acre of young conifers in 2025, with a person for scale](tutorials/img/grow/01.svg)

## Good to know

```bash
fvsjl variants            # which variants are prepared
fvsjl variants IE SN      # prepare these now, for example before a course; others are dropped
fvsjl update              # get the newest version of FVSjl
```

Each prepared variant costs disk space, and time at the next update.

## Where to go now

- [Your first stand](tutorials/01-first-stand.md): what is in the files you just ran, and how to change them
- [Forests in ten minutes](FOREST_BASICS.md): the few ideas behind it all
- You have FVS keyword files already? Run them the same way, `--variant` names the variant:
  `fvsjl run stand.key --variant SN`. Or use FVSjl [in place of the FVS program](COMMAND_LINE.md).
