# FVSjl in a container: the command `fvsjl` and the web app, with the models of all variants compiled in advance.
#
#   docker build -t fvsjl .                                          all variants
#   docker build -t fvsjl --build-arg VARIANTS="IE SN" .             only these; the others run too, and are compiled at each start
#   mkdir -p ~/FVSjl-projects && docker run --rm --user "$(id -u):$(id -g)" -p 127.0.0.1:8425:8425 -v ~/FVSjl-projects:/data fvsjl      the web app
#   docker run --rm --user "$(id -u):$(id -g)" -v "$PWD:/work" fvsjl run stand.key --variant IE
#
# Each variant is compiled in a step of its own (FVSjl.prepare_variant): 6 GB of memory for the first, 3 GB for each other. JOBS of them run at the same time.
# build/container/ makes the image small: a Julia runtime and compiled code without tables for debuggers, and of the system only the C library and BusyBox
# (sh, sed, ls and the like). docs/guide/DOCKER.md has more.
FROM docker.io/library/julia:1.13-trixie AS build
ARG VARIANTS=ALL
ARG JOBS=3
# "generic": the compiled code must run on other processors than the one it is built on
ENV JULIA_DEPOT_PATH=/opt/julia-depot JULIA_CPU_TARGET=generic
# "strip" is in binutils. (The option lets apt work in builds without root, where it cannot change its user.)
RUN echo 'APT::Sandbox::User "root";' > /etc/apt/apt.conf.d/10user && apt-get update && apt-get install -y --no-install-recommends binutils busybox
COPY build/container/system.sh /tmp/
RUN sh /tmp/system.sh /system
COPY build/container/runtime.sh /tmp/
RUN sh /tmp/runtime.sh /usr/local/julia /opt/julia
ENV PATH=/opt/julia/bin:$PATH
WORKDIR /opt/FVSjl
COPY Project.toml Manifest.toml LICENSE ./
COPY src src
COPY data data
COPY bin bin
COPY docs docs
COPY app app
# The app's environment holds FVSjl too: with it for everything the model is compiled once.
COPY build/container/compile.jl /tmp/
RUN JULIA_PKG_PRECOMPILE_AUTO=0 julia --startup-file=no --project=app -e 'using Pkg; Pkg.instantiate()' \
 && julia --startup-file=no -g0 --project=app /tmp/compile.jl
RUN FVSJL_PROJECT=/opt/FVSjl/app FVSJL_JOBS=$JOBS bin/fvsjl variants $VARIANTS
COPY build/container/clean.jl /tmp/
RUN julia --startup-file=no -g0 --project=app /tmp/clean.jl final && rm docs/images/app.gif \
 && find /opt/julia-depot/artifacts -name '*.so*' -type f -exec strip {} +

FROM docker.io/library/node:24-slim AS site
COPY docs /src/docs
RUN cd /src/docs && npm ci --no-audit --no-fund && npm run app

FROM scratch
LABEL org.opencontainers.image.source="https://github.com/bahaelaila7/FVSjl" \
      org.opencontainers.image.description="Forest Vegetation Simulator in Julia: web app and command line" \
      org.opencontainers.image.licenses="MIT"
COPY --from=build /system /
COPY --from=build /opt/julia /opt/julia
COPY --from=build /opt/julia-depot /opt/julia-depot
COPY --from=build /opt/FVSjl /opt/FVSjl
COPY README.md /opt/FVSjl/
COPY --from=site /src/app/site /opt/FVSjl/app/site
# Julia writes into the first folder of its path: one that any user may use
ENV LANG=C.UTF-8 PATH=/opt/julia/bin:/usr/local/bin:/usr/bin JULIA_DEPOT_PATH=/tmp/julia-depot:/opt/julia-depot JULIA_CPU_TARGET=generic HOME=/data FVSJL_PROJECTS=/data FVSJL_FILES=/files FVSJL_PROJECT=/opt/FVSjl/app FVSJL_PREPARE=no
USER 1000:1000
WORKDIR /work
EXPOSE 8425
ENTRYPOINT ["fvsjl"]
CMD ["app", "--listen", "0.0.0.0", "--no-browser"]
