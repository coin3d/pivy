#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
    echo "Usage: $0 X.Y.Z" >&2
    exit 1
fi

version=$1
if [[ ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Error: version must have the form X.Y.Z (example: 0.6.12)" >&2
    exit 1
fi

root_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
meta_file="$root_dir/pivy/pivy_meta.py"
pixi_file="$root_dir/pixi.toml"

for file in "$meta_file" "$pixi_file"; do
    if [[ ! -f $file ]]; then
        echo "Error: file not found: $file" >&2
        exit 1
    fi
done

if ! grep -qE '^__version__ = "[^"]+"$' "$meta_file"; then
    echo "Error: could not find __version__ in $meta_file" >&2
    exit 1
fi

if ! grep -qE '^version = "[^"]+"$' "$pixi_file"; then
    echo "Error: could not find project version in $pixi_file" >&2
    exit 1
fi

tmp_meta=$(mktemp)
tmp_pixi=$(mktemp)
trap 'rm -f "$tmp_meta" "$tmp_pixi"' EXIT

sed -E "s|^__version__ = \"[^\"]+\"$|__version__ = \"${version}\"|" \
    "$meta_file" > "$tmp_meta"
sed -E "s|^version = \"[^\"]+\"$|version = \"${version}\"|" \
    "$pixi_file" > "$tmp_pixi"

cat "$tmp_meta" > "$meta_file"
cat "$tmp_pixi" > "$pixi_file"

printf 'Version set to %s in %s and %s\n' \
    "$version" "$meta_file" "$pixi_file"
