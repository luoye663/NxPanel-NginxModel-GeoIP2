#!/usr/bin/env bash
set -euo pipefail

# NxPanel Nginx 模块纯源码归档打包脚本
#
# 用法：
#   bash prepare-release.sh [输出目录]
#
# 可选环境变量：
#   MODULE_SOURCE_CONFIG   指向自定义 module-source.json（默认读取仓库根目录 module-source.json）
#   MODULE_DEFINITIONS     指向对应 module-definitions.json（存在时会一并做字段规范校验）
#
# 支持两种源码模式（由 module-source.json 中的 mode 决定）：
#   1. upstream_tarball : 下载上游开源模块压缩包并校验 SHA-256（如本仓库默认的 GeoIP2）
#   2. local_dir        : 直接打包本仓库内的 C 模块源码目录（见 examples/hello-module/）

output=${1:-$PWD/.work/release}
root=$(cd -- "$(dirname -- "$0")" && pwd -P)
config=${MODULE_SOURCE_CONFIG:-$root/module-source.json}
definitions=${MODULE_DEFINITIONS:-}

die() {
    printf 'ERROR: %s\n' "$*" >&2
    exit 1
}

command -v jq >/dev/null 2>&1 || die 'Missing required command: jq'
command -v tar >/dev/null 2>&1 || die 'Missing required command: tar'
command -v gzip >/dev/null 2>&1 || die 'Missing required command: gzip'
command -v sha256sum >/dev/null 2>&1 || die 'Missing required command: sha256sum'

[[ -f "$config" ]] || die "Source config not found: $config"

module_id=$(jq -er '.module_id | select(type == "string" and test("^[a-z][a-z0-9_-]{0,39}$"))' "$config") \
    || die "Invalid or missing .module_id in $config"
mode=$(jq -er '.mode | select(. == "upstream_tarball" or . == "local_dir")' "$config") \
    || die "Invalid .mode in $config (expected upstream_tarball or local_dir)"

mkdir -p -- "$output"
output=$(cd -- "$output" && pwd -P)
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT

stage="$scratch/stage"
mkdir -p -- "$stage"

if [[ "$mode" == "upstream_tarball" ]]; then
    command -v curl >/dev/null 2>&1 || die 'Missing required command: curl'

    upstream_url=$(jq -er '.upstream.url | select(type == "string" and startswith("https://"))' "$config") \
        || die "Invalid or missing .upstream.url (must be https://) in $config"
    upstream_sha=$(jq -er '.upstream.sha256 | select(type == "string" and test("^[0-9a-f]{64}$"))' "$config") \
        || die "Invalid or missing .upstream.sha256 in $config"
    strip_components=$(jq -er '(.upstream.strip_components // 1) | select(type == "number" and . >= 0 and . == floor)' "$config") \
        || die "Invalid .upstream.strip_components in $config"
    subdir=$(jq -er '(.upstream.subdir // "") | select(type == "string")' "$config") \
        || die "Invalid .upstream.subdir in $config"

    if [[ -n "$subdir" ]]; then
        [[ "$subdir" != /* && "$subdir" != *..* ]] || die "Unsafe .upstream.subdir: $subdir"
    fi

    printf 'Downloading upstream source for %s...\n' "$module_id"
    curl --proto '=https' --proto-redir '=https' -fsSL --max-time 120 --max-filesize 16777216 \
        "$upstream_url" -o "$scratch/upstream.tar.gz"
    printf '%s  %s\n' "$upstream_sha" "$scratch/upstream.tar.gz" | sha256sum -c -

    mkdir -p -- "$scratch/extract"
    tar -xzf "$scratch/upstream.tar.gz" --strip-components="$strip_components" -C "$scratch/extract"

    source_dir="$scratch/extract"
    if [[ -n "$subdir" ]]; then
        source_dir="$scratch/extract/$subdir"
    fi
    [[ -d "$source_dir" ]] || die "Extracted source directory not found: $source_dir"
    cp -a -- "$source_dir/." "$stage/"
else
    local_dir=$(jq -er '.local.dir | select(type == "string" and length > 0)' "$config") \
        || die "Invalid or missing .local.dir in $config"
    [[ "$local_dir" != /* && "$local_dir" != *..* ]] || die "Unsafe .local.dir (must be a clean relative path): $local_dir"

    source_dir="$root/$local_dir"
    [[ -d "$source_dir" ]] || die "Local source directory not found: $source_dir"
    printf 'Staging local source directory %s for %s...\n' "$local_dir" "$module_id"
    cp -a -- "$source_dir/." "$stage/"
fi

[[ -f "$stage/config" && ! -L "$stage/config" ]] \
    || die "Module source root must contain a regular Nginx addon 'config' file."

# 生成字节级确定性 .tar.gz（固定排序、mtime、属主，并使用 gzip -n 去除压缩头时间戳）
tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner -cf - -C "$stage" . \
    | gzip -n > "$scratch/source.tar.gz"

digest=$(sha256sum "$scratch/source.tar.gz" | cut -d ' ' -f 1)
archive="${module_id}-source-${digest}.tar.gz"
mv -- "$scratch/source.tar.gz" "$output/$archive"
(cd -- "$output" && sha256sum "$archive" > SHA256SUMS)

# 自动运行与 nginx-module-builder 对齐的源码包校验
verify_args=(--module-id "$module_id")
if [[ -n "$definitions" ]]; then
    verify_args+=(--definitions "$definitions")
elif [[ "$config" == "$root/module-source.json" && -f "$root/module-definitions.json" ]]; then
    verify_args+=(--definitions "$root/module-definitions.json")
fi
bash "$root/scripts/verify-source-archive.sh" "${verify_args[@]}" "$output/$archive"

printf 'Prepared %s/%s\n' "$output" "$archive"
