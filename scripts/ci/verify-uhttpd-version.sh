#!/usr/bin/env bash
set -euo pipefail
manifest="${1:?usage: verify-uhttpd-version.sh MANIFEST}"
# Match the exact upstream v25.12.7 package source and revision.
expected='2026.11.05~93b05e0b-r3'
for package in uhttpd uhttpd-mod-ubus; do
  version="$(awk -v package="$package" '$1 == package { print $3 }' "$manifest")"
  if [[ -n "$version" && "$version" != "$expected" ]]; then
    echo "$package is $version; expected patched version $expected" >&2
    exit 1
  fi
  if [[ -n "$version" ]]; then
    echo "Verified patched $package $version"
  fi
done
