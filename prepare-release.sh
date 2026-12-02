#!/usr/bin/env bash
set -euo pipefail

nxpanel=${1:?Specify the NxPanel checkout}
repository=${2:?Specify the GitHub module repository (owner/repo)}
tag=${3:?Specify a new release tag (vMAJOR.MINOR.PATCH)}
stage=${4:?Specify source or local-host}
[[ $# -eq 4 ]]
[[ "$repository" =~ ^[A-Za-z0-9]([A-Za-z0-9-]{0,37}[A-Za-z0-9])?/[A-Za-z0-9_][A-Za-z0-9_.-]{0,99}$ ]]
[[ "$tag" =~ ^v(0|[1-9][0-9]{0,11})\.(0|[1-9][0-9]{0,11})\.(0|[1-9][0-9]{0,11})$ ]]
root=$(cd -- "$(dirname -- "$0")" && pwd -P)
config=${MODULE_TARGETS_FILE:-$root/build-inputs.json}
go_bin=${GO:-go}

die() { printf '%s\n' "$*" >&2; exit 1; }

case "$stage" in
    source) work=${MODULE_WORK_DIR:-$root/.work}; from_source=true ;;
    local-host) work=${MODULE_WORK_DIR:-$root/.work/local-host}; from_source=false ;;
    *) die "Unknown stage: $stage (use source or local-host)" ;;
esac
[[ -f "$nxpanel/go.mod" ]] || die "Missing NxPanel checkout: $nxpanel"
nxpanel=$(cd -- "$nxpanel" && pwd -P)
geoip_sha=$(jq -er '.geoip2_sha256 | select(test("^[0-9a-f]{64}$"))' "$config")
mkdir -p -- "$work"
work=$(cd -- "$work" && pwd -P)
bundle=$work/bundle
[[ ! -e "$bundle" ]] || die "Choose a new work directory: $bundle already exists"
scratch=$(mktemp -d "$work/.prepare.XXXXXX")
output=$scratch/builds/geoip2
mkdir -p -- "$output"
trap 'rm -rf -- "$scratch"' EXIT

pack_source() {
    mkdir -- "$scratch/geoip2"
    curl --proto '=https' --proto-redir '=https' -fsSL --max-time 120 --max-filesize 16777216 \
        https://codeload.github.com/leev/ngx_http_geoip2_module/tar.gz/refs/tags/3.4 -o "$scratch/upstream.tar.gz"
    printf '%s  %s\n' "$geoip_sha" "$scratch/upstream.tar.gz" | sha256sum -c -
    tar -xzf "$scratch/upstream.tar.gz" --strip-components=1 -C "$scratch/geoip2"
    test -f "$scratch/geoip2/config"
    tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner -czf "$output/source.tar.gz" -C "$scratch/geoip2" .
}

build_local_fixture() {
    local arch recipe os runtime image package runtime_sha expected mmdb_commit mmdb_sha builds=$work/builds/geoip2/local-host
    local -a options=()
    case "$(uname -m)" in x86_64) arch=amd64 ;; aarch64|arm64) arch=arm64 ;; *) die 'Unsupported build architecture' ;; esac
    recipe=$(bash "$root/modules/geoip2/local-host-target.sh" "$config" "$arch" "${MODULE_NGINX_BIN:?Supply an absolute Nginx binary path}")
    IFS=$'\t' read -r os runtime image package runtime_sha expected <<< "$(jq -er '[.os,.runtime,.image,.package_version,.runtime_sha256,.binary_sha256] | @tsv' <<< "$recipe")"
    mmdb_commit=$(jq -er '.mmdb_commit | select(test("^[0-9a-f]{40}$"))' "$config")
    mmdb_sha=$(jq -er '.mmdb_sha256 | select(test("^[0-9a-f]{64}$"))' "$config")
    if [[ ${MODULE_BUILD_USE_PROXY:-0} == 1 ]]; then
        export http_proxy=${http_proxy:-${HTTP_PROXY:-}} https_proxy=${https_proxy:-${HTTPS_PROXY:-}} no_proxy=${no_proxy:-${NO_PROXY:-}}
        options+=(--env http_proxy --env https_proxy --env no_proxy)
    fi
    mkdir -p -- "$(dirname -- "$builds")"
    mkdir -- "$builds" || die "Choose a new work directory: $builds already exists"
    docker run --rm --platform "linux/$arch" --user 0:0 "${options[@]}" --entrypoint /bin/bash \
        --mount "type=bind,source=$root/modules/geoip2/build-host.sh,target=/build-geoip2.sh,readonly" \
        --mount "type=bind,source=$builds,target=/out" "$image" \
        /build-geoip2.sh "$runtime" "$package" "$runtime_sha" "$geoip_sha" "$mmdb_commit" "$mmdb_sha" /out "$expected"
    test -s "$builds/ngx_http_geoip2_module.so"
    jq -e --arg os "$os" --arg arch "$arch" --arg runtime "$runtime" --arg digest "$expected" '
        keys == ["arch", "binary_sha256", "os", "runtime", "runtime_version"] and
        .os == $os and .arch == $arch and .runtime == $runtime and .binary_sha256 == $digest' "$builds/target.json" >/dev/null
    mkdir -- "$output/local-host"
    cp -- "$builds/ngx_http_geoip2_module.so" "$builds/target.json" "$output/local-host/"
}

case "$stage" in
    source) pack_source ;;
    local-host) build_local_fixture ;;
esac
sh "$root/modules/geoip2/package-scripts.sh" "$output"
jq -e --arg repo "$repository" --arg tag "$tag" --argjson from_source "$from_source" '
    if length == 1 and .[0].id == "geoip2" then
        .[0] += {version:$tag,release:{repository:$repo,tag:$tag},build_from_source:$from_source}
    else error("expected one GeoIP2 module definition") end' "$root/module-definitions.json" > "$scratch/metadata.json"
"$go_bin" -C "$nxpanel" run ./cmd/nxpanel-module-catalog -prepare -metadata "$scratch/metadata.json" -input "$scratch/builds" -output "$bundle"
sha256sum "$bundle/candidate.json"
