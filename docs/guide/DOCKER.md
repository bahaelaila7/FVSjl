# FVSjl in a container

With Docker (or Podman) you need no Julia and compile nothing: the image holds the web app, the command `fvsjl` and the ready model of the most used variants
(SN, NE, LS, CS, IE, CR, PN, WC). The image works on computers with an Intel or AMD processor.

## The web app

```bash
docker run --rm -p 127.0.0.1:8425:8425 -v fvsjl:/data ghcr.io/bahaelaila7/fvsjl
```

Open the address it prints, with the key at its end. Your projects stay in the volume `fvsjl` when the container is gone. Stop it with Ctrl-C.

Keep `127.0.0.1` in the command. Without it, other computers in your network can reach the app.

## Run a stand

Go to the folder of your files. The container sees this folder only, and writes the results into it:

```bash
docker run --rm --user "$(id -u):$(id -g)" -v "$PWD:/work" ghcr.io/bahaelaila7/fvsjl run stand.key --variant IE
```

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
