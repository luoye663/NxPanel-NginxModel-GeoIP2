#!/usr/bin/env bash
set -euo pipefail

# NxPanel Nginx 模块元数据与源码归档本地预检脚本
#
# 对齐 nginx-module-builder（internal/protocol/protocol.go 与 internal/builder/worker.go）的全部校验规则，
# 帮助开发者在推送 GitHub Release 前于本地零网络快速发现格式、符号名、路径或归档结构问题。
#
# 用法：
#   bash scripts/verify-source-archive.sh [--module-id <id>] [--definitions <module-definitions.json>] <archive.tar.gz>
#   bash scripts/verify-source-archive.sh --definitions-only <module-definitions.json>

module_id=""
definitions=""
definitions_only=false
archive=""

usage() {
    cat >&2 <<'EOF'
Usage:
  bash scripts/verify-source-archive.sh [--module-id <id>] [--definitions <path>] <archive.tar.gz>
  bash scripts/verify-source-archive.sh --definitions-only <path>
EOF
    exit 2
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --module-id)
            [[ $# -ge 2 ]] || usage
            module_id=$2
            shift 2
            ;;
        --definitions)
            [[ $# -ge 2 ]] || usage
            definitions=$2
            shift 2
            ;;
        --definitions-only)
            [[ $# -ge 2 ]] || usage
            definitions=$2
            definitions_only=true
            shift 2
            ;;
        -h|--help)
            usage
            ;;
        -*)
            usage
            ;;
        *)
            [[ -z "$archive" ]] || usage
            archive=$1
            shift
            ;;
    esac
done

if ! "$definitions_only" && [[ -z "$archive" ]]; then
    usage
fi

command -v python3 >/dev/null 2>&1 || {
    printf 'ERROR: Missing required command: python3\n' >&2
    exit 1
}

python3 - "$module_id" "$definitions" "$definitions_only" "$archive" <<'PY'
import hashlib
import json
import os
import posixpath
import re
import sys
import tarfile
import unicodedata

expected_id = sys.argv[1]
definitions_path = sys.argv[2]
definitions_only = sys.argv[3] == "true"
archive_path = sys.argv[4]

MAX_SOURCE_BYTES = 16 * 1024 * 1024
MAX_EXTRACTED_BYTES = 64 * 1024 * 1024
MAX_ENTRIES = 4096
MAX_PATH_LEN = 240
MAX_PACKAGES_OS = 16
MAX_PACKAGES_ITEM = 4

ID_RE = re.compile(r"^[a-z][a-z0-9_-]{0,39}$")
SYMBOL_RE = re.compile(r"^ngx_[a-zA-Z0-9_]{1,100}_module$")
SHARED_LIB_RE = re.compile(r"^[a-zA-Z0-9][a-zA-Z0-9._+-]{0,63}\.so(\.[0-9]+)*$")
OS_ID_RE = re.compile(r"^[a-z0-9][a-z0-9_-]{0,23}$")
PKG_NAME_RE = re.compile(r"^[a-z0-9][a-z0-9+._-]{0,63}$")
ARCHIVE_NAME_RE = re.compile(r"^([a-z][a-z0-9_-]{0,39})-source-([0-9a-f]{64})\.tar\.gz$")

errors = []


def fail(msg: str) -> None:
    errors.append(msg)


def valid_text(value: object, limit: int) -> bool:
    if not isinstance(value, str):
        return False
    if value != value.strip() or not value or len(value.encode("utf-8")) > limit:
        return False
    for ch in value:
        cat = unicodedata.category(ch)
        if cat in ("Cc", "Cf"):
            return False
    return True


def validate_definitions(path: str, expect_id: str) -> None:
    if not os.path.isfile(path):
        fail(f"definitions file not found: {path}")
        return
    try:
        with open(path, "r", encoding="utf-8") as fh:
            data = json.load(fh)
    except Exception as exc:
        fail(f"failed to parse {path} as JSON: {exc}")
        return

    if not isinstance(data, list) or len(data) == 0:
        fail(f"{path}: expected a non-empty JSON array of module definitions")
        return

    seen_ids = set()
    seen_symbols = set()
    for idx, mod in enumerate(data):
        prefix = f"{path}[{idx}]"
        if not isinstance(mod, dict):
            fail(f"{prefix}: expected JSON object")
            continue

        allowed_keys = {"id", "name", "description", "symbol", "runtime_deps"}
        unknown = set(mod.keys()) - allowed_keys
        if unknown:
            fail(f"{prefix}: unknown fields: {', '.join(sorted(unknown))}")

        mid = mod.get("id")
        name = mod.get("name")
        desc = mod.get("description")
        symbol = mod.get("symbol")

        if not isinstance(mid, str) or not ID_RE.match(mid):
            fail(f"{prefix}.id: invalid module ID {mid!r} (must match ^[a-z][a-z0-9_-]{{0,39}}$)")
        elif mid in seen_ids:
            fail(f"{prefix}.id: duplicate module ID {mid!r}")
        else:
            seen_ids.add(mid)

        if not valid_text(name, 128):
            fail(f"{prefix}.name: must be trimmed non-empty UTF-8 <= 128 bytes with no control characters")
        if not valid_text(desc, 768):
            fail(f"{prefix}.description: must be trimmed non-empty UTF-8 <= 768 bytes with no control characters")

        if not isinstance(symbol, str) or not SYMBOL_RE.match(symbol):
            fail(f"{prefix}.symbol: invalid Nginx symbol {symbol!r} (must match ^ngx_[a-zA-Z0-9_]{{1,100}}_module$)")
        elif symbol in seen_symbols:
            fail(f"{prefix}.symbol: duplicate symbol {symbol!r}")
        else:
            seen_symbols.add(symbol)

        if isinstance(mid, str) and isinstance(symbol, str):
            if (mid == "geoip2") != (symbol == "ngx_http_geoip2_module"):
                fail(f"{prefix}: module id 'geoip2' and symbol 'ngx_http_geoip2_module' must be paired exclusively")

        deps = mod.get("runtime_deps")
        if deps is not None:
            if not isinstance(deps, dict):
                fail(f"{prefix}.runtime_deps: expected object")
                continue
            unknown_deps = set(deps.keys()) - {"shared_lib", "packages"}
            if unknown_deps:
                fail(f"{prefix}.runtime_deps: unknown fields: {', '.join(sorted(unknown_deps))}")
            shared_lib = deps.get("shared_lib")
            packages = deps.get("packages")
            if not isinstance(shared_lib, str) or not SHARED_LIB_RE.match(shared_lib):
                fail(f"{prefix}.runtime_deps.shared_lib: invalid shared library name {shared_lib!r}")
            if not isinstance(packages, dict) or len(packages) == 0 or len(packages) > MAX_PACKAGES_OS:
                fail(f"{prefix}.runtime_deps.packages: must be a non-empty map with at most {MAX_PACKAGES_OS} OS entries")
            else:
                for os_id, pkgs in packages.items():
                    if not isinstance(os_id, str) or not OS_ID_RE.match(os_id):
                        fail(f"{prefix}.runtime_deps.packages[{os_id!r}]: invalid OS ID")
                        continue
                    if not isinstance(pkgs, list) or len(pkgs) == 0 or len(pkgs) > MAX_PACKAGES_ITEM:
                        fail(f"{prefix}.runtime_deps.packages[{os_id!r}]: must list 1..{MAX_PACKAGES_ITEM} package names")
                        continue
                    seen_pkgs = set()
                    for pkg in pkgs:
                        if not isinstance(pkg, str) or not PKG_NAME_RE.match(pkg) or pkg in seen_pkgs:
                            fail(f"{prefix}.runtime_deps.packages[{os_id!r}]: invalid or duplicate package {pkg!r}")
                        else:
                            seen_pkgs.add(pkg)

    if expect_id and expect_id not in seen_ids:
        fail(f"{path}: does not contain an entry for module_id {expect_id!r}")


def validate_archive(path: str, expect_id: str) -> None:
    if not os.path.isfile(path):
        fail(f"archive not found: {path}")
        return

    size = os.path.getsize(path)
    if size <= 0 or size > MAX_SOURCE_BYTES:
        fail(f"archive size {size} bytes out of allowed range (1..{MAX_SOURCE_BYTES})")

    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    actual_sha = h.hexdigest()

    base = os.path.basename(path)
    match = ARCHIVE_NAME_RE.match(base)
    if not match:
        fail(f"archive filename {base!r} does not match <module_id>-source-<sha256>.tar.gz")
    else:
        file_id, file_sha = match.group(1), match.group(2)
        if expect_id and file_id != expect_id:
            fail(f"archive module_id {file_id!r} does not match expected {expect_id!r}")
        if file_sha != actual_sha:
            fail(f"archive filename sha256 ({file_sha}) does not match content sha256 ({actual_sha})")

    seen = {}
    total_uncompressed = 0
    count = 0
    try:
        with tarfile.open(path, "r:gz") as tf:
            for member in tf.getmembers():
                count += 1
                if count > MAX_ENTRIES:
                    fail(f"archive exceeds max entry limit ({MAX_ENTRIES})")
                    break
                total_uncompressed += member.size
                if total_uncompressed > MAX_EXTRACTED_BYTES:
                    fail(f"archive uncompressed size exceeds limit ({MAX_EXTRACTED_BYTES} bytes)")
                    break
                cleaned = posixpath.normpath(member.name)
                if (
                    cleaned == ".."
                    or cleaned.startswith("../")
                    or posixpath.isabs(cleaned)
                    or len(cleaned) > MAX_PATH_LEN
                ):
                    fail(f"unsafe archive entry path: {member.name!r}")
                    continue
                if cleaned in seen:
                    fail(f"duplicate normalized archive entry: {cleaned!r}")
                    continue
                if not (member.isreg() or member.isdir()):
                    fail(
                        f"unsupported tar entry type for {member.name!r} "
                        "(only regular files and directories are allowed; symlinks/hardlinks are forbidden)"
                    )
                    continue
                seen[cleaned] = member.isreg()
    except Exception as exc:
        fail(f"failed to read tar.gz archive: {exc}")
        return

    if "config" not in seen:
        fail("archive must contain a root-level Nginx addon 'config' file")
    elif not seen["config"]:
        fail("root-level 'config' must be a regular file, not a directory")


if definitions_path:
    validate_definitions(definitions_path, expected_id)

if not definitions_only:
    validate_archive(archive_path, expected_id)

if errors:
    for err in errors:
        print(f"FAIL: {err}", file=sys.stderr)
    sys.exit(1)

if definitions_only:
    print(f"OK: {definitions_path} passed NxPanel module definitions validation.")
else:
    print(f"OK: {os.path.basename(archive_path)} passed NxPanel source archive validation.")
PY
