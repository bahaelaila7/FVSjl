# FVSjl in a container

With Docker (or Podman) you need no Julia and compile nothing: the image holds the web app, the command `fvsjl` and the ready model of the most used variants
(SN, NE, LS, CS, IE, CR, PN, WC). The image works on computers with an Intel or AMD processor.

## The web app

```bash
mkdir -p ~/FVSjl-projects
docker run --rm --user "$(id -u):$(id -g)" -p 127.0.0.1:8425:8425 -v ~/FVSjl-projects:/data ghcr.io/bahaelaila7/fvsjl
```

Open the address it prints, with the key at its end. Stop it with Ctrl-C.

**Your files.** A container sees only the folders you give it with `-v`:

- Projects are ordinary files in `FVSjl-projects` in your home folder, with their keyword files, reports and result databases (`FVSOut.db`). They stay when the
  container is gone, and the app without Docker uses the same folder.
- Large databases, such as those of the FIA, need not go through the browser. Give the container their folder, for reading only: add `-v /path/to/your/data:/files:ro` to the
  command. The files then appear below “Bring a file”. A database is read where it is, and only the stands you choose, in a list or on a map, are copied into your project.
- “Bring a file” takes files from anywhere on your computer, and “Save” puts results into your download folder. Both go through the browser, as on any web page.

Keep `127.0.0.1` in the command. Without it, other computers in your network can reach the app.

## Run a stand

Go to the folder of your files. The container sees this folder only, and writes the results into it:

```bash
docker run --rm --user "$(id -u):$(id -g)" -v "$PWD:/work" ghcr.io/bahaelaila7/fvsjl run stand.key --variant IE
```

If the keyword file names a file in another folder, such as a database (`DSNIN`), give the container that folder under the same name, here for reading only:
`-v /my/data:/my/data:ro`.

All [commands](TOOLS.md) of `fvsjl` work this way. To type less, make a short form of it for this terminal:

```bash
alias fvsjl='docker run --rm --user "$(id -u):$(id -g)" -v "$PWD:/work" ghcr.io/bahaelaila7/fvsjl'
```

## Other variants

Every variant runs, but one that is not in the image is compiled again at each start, which takes minutes. Build an image with the variants you use, in the folder of the
repository:

```bash
docker build -t fvsjl --build-arg VARIANTS="IE EM KT" .
```

Each variant adds a few minutes to the build. Then write `fvsjl` instead of `ghcr.io/bahaelaila7/fvsjl` in the commands above.

## Podman

Write `podman` instead of `docker`. For a run in your folder use `--userns=keep-id` instead of `--user …`, and on Fedora, RHEL and openSUSE `-v "$PWD:/work:Z"`.
