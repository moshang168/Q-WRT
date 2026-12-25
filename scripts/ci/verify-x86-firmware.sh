#!/usr/bin/env bash
set -euo pipefail

image_dir="bin/targets/x86/64"
manifest="$(find "$image_dir" -maxdepth 1 -type f -name '*generic.manifest' -print -quit)"

[[ -n "$manifest" && -s "$manifest" ]] || {
	echo "Missing x86_64 generic package manifest" >&2
	exit 1
}

for package in dropbear dnsmasq firewall4 kmod-tun kmod-nf-conntrack-netlink luci luci-ssl luci-i18n-base-zh-cn uhttpd uhttpd-mod-ubus; do
	if ! awk -v package="$package" '$1 == package { found = 1 } END { exit !found }' "$manifest"; then
		echo "Required package is missing from the x86_64 firmware manifest: $package" >&2
		exit 1
	fi
done

bash scripts/ci/verify-uhttpd-version.sh "$manifest"

grep -q 'VERSION_NUMBER:.*25\.12\.7' include/version.mk || {
  echo "Source tree is not based on OpenWrt 25.12.7" >&2
  exit 1
}

echo "Verified required LuCI, HTTPS, Chinese localization, SSH, DHCP, firewall and OpenClash kernel modules in $manifest"
