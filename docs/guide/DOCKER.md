# Container image

The container image runs with Docker or Podman and requires neither an installation of Julia nor compilation. It contains the web app, the command `fvsjl` and the compiled models of all 24 variants. The image supports computers with an Intel or AMD processor.

## Web app

```bash
mkdir -p ~/FVSjl-projects
docker run --rm --user "$(id -u):$(id -g)" -p 127.0.0.1:8425:8425 -v ~/FVSjl-projects:/data ghcr.io/bahaelaila7/fvsjl
```

With Podman:

```bash
mkdir -p ~/FVSjl-projects
podman run --rm --userns=keep-id -p 127.0.0.1:8425:8425 -v ~/FVSjl-projects:/data:Z ghcr.io/bahaelaila7/fvsjl
```

Open the printed address, including the key at its end. Ctrl-C stops the app.

**Files.** A container has access only to the folders specified with `-v`:

- Projects are ordinary files in `FVSjl-projects` in the home folder, with their keyword files, reports and result databases (`FVSOut.db`). They remain available after the
  container has been removed, and the app without Docker uses the same folder.
- Large databases, such as those of the FIA, do not have to be transferred through the browser. Provide their folder to the container in read-only mode by adding `-v /path/to/your/data:/files:ro` to the
  command. The files then appear below “Bring a file”. A database is read in place, and only the stands selected in the list or on the map are copied into the project.
- “Bring a file” accepts files from any location on the computer, and “Save” writes results to the download folder. Both use the browser.

Keep `127.0.0.1` in the command. Without it, other computers in the network can access the app.

## Running a stand

Start the command in the folder that contains the input files. The container has access to this folder only and writes the results to it:

```bash
docker run --rm --user "$(id -u):$(id -g)" -v "$PWD:/work" ghcr.io/bahaelaila7/fvsjl run stand.key --variant IE
```

If the keyword file names a file in another folder, such as a database (`DSNIN`), provide that folder to the container under the same name, in this example read-only:
`-v /my/data:/my/data:ro`.

All [commands](TOOLS.md) of `fvsjl` can be used in this way. An alias shortens the command for the current terminal session:

```bash
alias fvsjl='docker run --rm --user "$(id -u):$(id -g)" -v "$PWD:/work" ghcr.io/bahaelaila7/fvsjl'
```

## Building the image

The published image contains the compiled models of all 24 variants. To build a smaller image, name the required variants in the folder of the repository:

```bash
docker build -t fvsjl --build-arg VARIANTS="IE EM KT" .
```

Then use `fvsjl` instead of `ghcr.io/bahaelaila7/fvsjl` in the commands above. The other variants can still be run in this image, but are compiled at each start, which takes about two minutes. The build compiles three variants at the same time
and requires up to 9 GB of memory; `--build-arg JOBS=1` reduces this to 6 GB.

### Size

The image with all 24 variants has an uncompressed size of 694 MB:

| Part | Size |
|---|---|
| Julia runtime and compiler | 260 MB |
| Compiled models of the 24 variants, about 10 MB each | 250 MB |
| Compiled packages for the web app, databases and files | 80 MB |
| Compiled code of FVSjl that all variants share | 50 MB |
| Source code, coefficient tables, web app and documentation | 45 MB |
| Operating system and libraries | 10 MB |

The linker and the tools of the package manager are not included, so further Julia packages cannot be installed in the image.

No function of FVSjl is left out: the image contains the Julia compiler, which compiles functions that were not compiled in advance when they are first needed.
Future releases are planned to be smaller: once the certification sweep has recorded which functions FVSjl uses, all of them can be compiled in advance, and the compiler
can be left out. Of the operating system the image contains only the C library and [BusyBox](https://busybox.net), which provides a shell and the usual commands.

## Podman

Use `podman` instead of `docker`, with two differences:

- `--userns=keep-id` replaces `--user "$(id -u):$(id -g)"`. Without it, the container cannot write to the folders of the user who starts it.
- `:Z` at the end of a folder (`-v "$PWD:/work:Z"`) gives the container access to it on systems with SELinux, such as Fedora, RHEL and openSUSE. It changes the SELinux label of the
  folder and everything in it, so use it only for folders that hold projects or input files, not for the home folder itself. On other systems it has no effect.

To run a stand in the current folder:

```bash
podman run --rm --userns=keep-id -v "$PWD:/work:Z" ghcr.io/bahaelaila7/fvsjl run stand.key --variant IE
```

### FIA databases with Podman

The web app with a folder of databases, for example the state files of the [FIA DataMart](https://research.fs.usda.gov/products/dataandtools/fia-datamart), in `~/FIA`:

```bash
podman run --rm --userns=keep-id --security-opt label=disable -p 127.0.0.1:8425:8425 \
  -v ~/FVSjl-projects:/data -v ~/FIA:/files:ro ghcr.io/bahaelaila7/fvsjl
```

`--security-opt label=disable` replaces `:Z` here: the container can read the databases without a change to the SELinux labels of their folder. The files must be in the folder itself or in its
subfolders; links to files elsewhere are not followed. In the app, select **Stands** and **Bring a file**; the databases are listed below “Or take a file from your folder”. A project takes up to 5,000 stands
at a time.

## “403 Forbidden” or “denied” during the download

The image is public, and downloading it requires no login. Docker and Podman nevertheless send a login for `ghcr.io` if one is saved, and GitHub refuses the download if that login has expired.
Remove the saved login with `docker logout ghcr.io` or `podman logout ghcr.io`. Podman also reads the logins saved by Docker in `~/.docker/config.json`, which `podman logout` does not remove. The following
commands download the image without using any saved login:

```bash
echo '{}' > /tmp/noauth.json
podman pull --authfile /tmp/noauth.json ghcr.io/bahaelaila7/fvsjl
```
