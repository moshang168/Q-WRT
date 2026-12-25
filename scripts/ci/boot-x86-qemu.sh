#!/usr/bin/env bash
set -euo pipefail

sudo apt-get update
sudo apt-get install -y --no-install-recommends qemu-system-x86 curl

image="$(find bin/targets/x86/64 -maxdepth 1 -type f -name '*generic-ext4-combined.img.gz' -print -quit)"
[[ -n "$image" && -s "$image" ]] || {
	echo "Missing x86_64 generic ext4 combined disk image" >&2
	exit 1
}

disk="$(mktemp --suffix=.img)"
serial_log="$(mktemp)"
qemu_log="$(mktemp)"
luci_response="$(mktemp)"
qemu_pid=""
cleanup() {
	if [[ -n "$qemu_pid" ]]; then
		kill "$qemu_pid" 2>/dev/null || true
		wait "$qemu_pid" 2>/dev/null || true
	fi
	rm -f "$disk" "$serial_log" "$qemu_log" "$luci_response"
}
trap cleanup EXIT

gzip -dc "$image" > "$disk"
qemu-system-x86_64 \
	-accel tcg \
	-machine pc \
	-m 512 \
	-display none \
	-serial "file:$serial_log" \
	-monitor none \
	-no-reboot \
	-drive "file=$disk,format=raw,if=ide" \
	-netdev user,id=net0,net=192.168.1.0/24,host=192.168.1.2,dhcpstart=192.168.1.100,hostfwd=tcp:127.0.0.1:18443-192.168.1.1:443 \
	-device e1000,netdev=net0 \
	> "$qemu_log" 2>&1 &
qemu_pid=$!

console_ready=0
modules_ready=0
tun_ready=0
for _ in $(seq 1 120); do
	if grep -q 'Please press Enter to activate this console\.' "$serial_log" 2>/dev/null; then
		console_ready=1
	fi
	if grep -q 'kmodloader: done loading kernel modules from /etc/modules.d/' "$serial_log" 2>/dev/null; then
		modules_ready=1
	fi
	if grep -q 'tun: Universal TUN/TAP device driver' "$serial_log" 2>/dev/null; then
		tun_ready=1
	fi
	if (( console_ready && modules_ready && tun_ready )); then
		break
	fi
	if ! kill -0 "$qemu_pid" 2>/dev/null; then
		break
	fi
	sleep 1
done

if (( ! console_ready )); then
	echo "x86 firmware did not reach the OpenWrt console in QEMU" >&2
	cat "$serial_log" >&2 || true
	cat "$qemu_log" >&2 || true
	exit 1
fi

if (( ! modules_ready )); then
	echo "x86 firmware did not finish loading its kernel modules in QEMU" >&2
	cat "$serial_log" >&2
	exit 1
fi
if (( ! tun_ready )); then
	echo "kmod-tun did not load in the x86 QEMU guest" >&2
	cat "$serial_log" >&2
	exit 1
fi

echo "Verified x86 firmware booted through OpenWrt init in QEMU"

# The generic x86 LAN defaults to 192.168.1.1. Test the actual HTTPS login page
# through a loopback-only QEMU port forward; the guest's first-boot certificate
# is self-signed. LuCI normally responds with 403 and a login form when logged out.
luci_ready=0
http_status=""
for _ in $(seq 1 90); do
  if ! kill -0 "$qemu_pid" 2>/dev/null; then
    break
  fi
  if http_status="$(curl --noproxy '*' --insecure --silent --max-time 3 \
      --output "$luci_response" --write-out '%{http_code}' \
      -H 'Accept-Language: zh-CN' https://127.0.0.1:18443/cgi-bin/luci/)"; then
    if [[ "$http_status" == 200 || "$http_status" == 403 ]] &&
        grep -q 'name="luci_username"' "$luci_response" &&
        grep -q 'name="luci_password"' "$luci_response"; then
      luci_ready=1
      break
    fi
  fi
  sleep 1
done
if (( ! luci_ready )); then
  echo "LuCI HTTPS login page unavailable in QEMU (last HTTP status: $http_status)" >&2
  tail -n 100 "$serial_log" >&2 || true
  cat "$qemu_log" >&2 || true
  exit 1
fi
echo "Verified x86 LuCI HTTPS login page in QEMU (HTTP $http_status)"
tail -n 40 "$serial_log"
