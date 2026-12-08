#!/usr/bin/env bash
set -euo pipefail

output=${1:-$PWD/.work/release}
root=$(cd -- "$(dirname -- "$0")" && pwd -P)
config=${MODULE_TARGETS_FILE:-$root/build-inputs.json}

geoip_sha=$(jq -er '.geoip2_sha256 | select(test("^[0-9a-f]{64}$"))' "$config")
mkdir -p -- "$output"
output=$(cd -- "$output" && pwd -P)
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT

mkdir -- "$scratch/geoip2"
curl --proto '=https' --proto-redir '=https' -fsSL --max-time 120 --max-filesize 16777216 \
    https://codeload.github.com/leev/ngx_http_geoip2_module/tar.gz/refs/tags/3.4 -o "$scratch/upstream.tar.gz"
printf '%s  %s\n' "$geoip_sha" "$scratch/upstream.tar.gz" | sha256sum -c -
tar -xzf "$scratch/upstream.tar.gz" --strip-components=1 -C "$scratch/geoip2"
test -f "$scratch/geoip2/config"

tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner -czf "$scratch/source.tar.gz" -C "$scratch/geoip2" .
digest=$(sha256sum "$scratch/source.tar.gz" | cut -d ' ' -f 1)
archive="geoip2-source-${digest}.tar.gz"
mv -- "$scratch/source.tar.gz" "$output/$archive"
(cd -- "$output" && sha256sum "$archive" > SHA256SUMS)
printf 'Prepared %s/%s\n' "$output" "$archive"
