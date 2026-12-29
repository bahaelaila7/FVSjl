#!/bin/sh
# container.sh <image> [docker|podman] [number of prepared variants, 24]: runs a stand and the web app in the container image and looks at what comes out.
set -eu
image=$1; run="${2:-docker} run --rm"; root=$(cd "$(dirname "$0")/../.." && pwd); d=$(mktemp -d); chmod 777 "$d"
cp "$root"/docs/guide/tutorials/files/grow.* "$d"
$run -v "$d:/work" "$image" run grow.yaml | tee "$d/out"
grep -q '^2125 145    95 238  323 204 129 21.4 11278 10474     0 64075 ' "$d/out" || { echo "FAILED: other results than in the guide"; exit 1; }
[ -f "$d/grow_001.svs" ] || { echo "FAILED: no pictures"; exit 1; }
prepared=$($run "$image" variants); [ "$(echo "$prepared" | sed 's/\. Known.*//' | grep -oE '\b[A-Z][A-Z]\b' | wc -l)" = "${3:-24}" ] || { echo "FAILED: not all variants are prepared: $prepared"; exit 1; }
$run -v "$d:/work" "$image" convert grow.yaml other.key && cp "$d/grow.csv" "$d/other.csv" && s=$(date +%s) && $run -v "$d:/work" "$image" run other.key --variant KT > "$d/kt" && s=$(($(date +%s) - s))
{ [ $s -lt 60 ] && grep -q '^2125 ' "$d/kt"; } || { echo "FAILED: a variant with a unit of its own took $s s"; exit 1; }
name=fvsjl-test-$$; $run -d --name "$name" -p 127.0.0.1:8425:8425 "$image" >/dev/null; trap '${2:-docker} stop "$name" >/dev/null' EXIT
i=0; until ${2:-docker} logs "$name" 2>&1 | grep -q 'http://127'; do i=$((i + 1)); [ $i -lt 60 ] || { ${2:-docker} logs "$name"; echo "FAILED: the app does not start"; exit 1; }; sleep 2; done
url=$(${2:-docker} logs "$name" 2>&1 | grep -o 'http://127[^ ]*' | head -1)
curl -fsSL -c "$d/jar" "$url" | grep -q '<title>' || { echo "FAILED: the app does not answer"; exit 1; }
[ "$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8425/api/projects)" = 401 ] || { echo "FAILED: the app answers without its key"; exit 1; }
echo "The image works."
