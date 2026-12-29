# FVSjl in a container: the command `fvsjl` and the web app, with the model of some variants compiled in advance.
#
#   docker build -t fvsjl .                                          the variants below
#   docker build -t fvsjl --build-arg VARIANTS="IE" .                other ones; each takes a few minutes and about 0.7 GB of memory more
#   mkdir -p ~/FVSjl-projects && docker run --rm --user "$(id -u):$(id -g)" -p 127.0.0.1:8425:8425 -v ~/FVSjl-projects:/data fvsjl      the web app
#   docker run --rm --user "$(id -u):$(id -g)" -v "$PWD:/work" fvsjl run stand.key --variant IE
#
# Any variant runs; one that is not named here is compiled at each start. docs/guide/DOCKER.md has more.
FROM docker.io/library/julia:1.13-trixie AS build
ARG VARIANTS="SN NE LS CS IE CR PN WC"
# "generic": the compiled code must run on other processors than the one it is built on
ENV JULIA_DEPOT_PATH=/opt/julia-depot JULIA_CPU_TARGET=generic
COPY . /opt/FVSjl
# The app's environment holds FVSjl too: with it for everything the model is compiled once. The registry is only needed to fetch packages.
RUN cd /opt/FVSjl \
 && list=$(for v in $VARIANTS; do printf '"%s", ' "$v"; done) \
 && printf '[FVSjl]\nprecompile = [%s]\n' "${list%, }" | tee LocalPreferences.toml > app/LocalPreferences.toml \
 && julia --startup-file=no --project=app -e 'using Pkg; Pkg.instantiate(); using FVSjlApp' \
 && rm -rf /opt/julia-depot/registries /opt/julia-depot/logs

# The documentation as a website, which the app shows at /docs/
FROM docker.io/library/node:24-slim AS site
COPY docs /src/docs
RUN cd /src/docs && npm ci --no-audit --no-fund && npm run app

FROM docker.io/library/julia:1.13-trixie
LABEL org.opencontainers.image.source="https://github.com/bahaelaila7/FVSjl" \
      org.opencontainers.image.description="Forest Vegetation Simulator in Julia: web app and command line" \
      org.opencontainers.image.licenses="MIT"
RUN ln -s /opt/FVSjl/bin/fvsjl /usr/local/bin/fvsjl && mkdir -p /data /work && chmod 1777 /data /work
COPY --from=build /opt/julia-depot /opt/julia-depot
COPY --from=build /opt/FVSjl /opt/FVSjl
COPY --from=site /src/app/site /opt/FVSjl/app/site
# Julia writes into the first folder of its path: one that any user may use
ENV JULIA_DEPOT_PATH=/tmp/julia-depot:/opt/julia-depot JULIA_CPU_TARGET=generic HOME=/data FVSJL_PROJECTS=/data FVSJL_FILES=/files FVSJL_PROJECT=/opt/FVSjl/app FVSJL_PREPARE=no
USER 1000:1000
WORKDIR /work
EXPOSE 8425
ENTRYPOINT ["fvsjl"]
CMD ["app", "--listen", "0.0.0.0", "--no-browser"]
