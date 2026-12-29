# Container image

The container image runs with Docker or Podman and requires neither an installation of Julia nor compilation. It contains the web app, the command `fvsjl` and the compiled models of the most
frequently used variants (SN, NE, LS, CS, IE, CR, PN, WC). The image supports computers with an Intel or AMD processor.

## Web app

```bash
mkdir -p ~/FVSjl-projects
docker run --rm --user "$(id -u):$(id -g)" -p 127.0.0.1:8425:8425 -v ~/FVSjl-projects:/data ghcr.io/bahaelaila7/fvsjl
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

## Other variants

All variants can be run, but a variant that is not included in the image is compiled at each start, which takes several minutes. To avoid this, build an image with the required variants in the folder of the
repository:

```bash
docker build -t fvsjl --build-arg VARIANTS="IE EM KT" .
```

Each variant adds a few minutes to the build. Then use `fvsjl` instead of `ghcr.io/bahaelaila7/fvsjl` in the commands above.

## Podman

Use `podman` instead of `docker`. To run a stand in the current folder, use `--userns=keep-id` instead of `--user …`, and on Fedora, RHEL and openSUSE `-v "$PWD:/work:Z"`.
