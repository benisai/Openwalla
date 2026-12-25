#!/bin/sh
# Mode changes are small persistent transactions; the phone never owns rollback.
set -eu
umask 077
export LC_ALL=C
STATE="${OPENWALLA_MODE_STATE:-/etc/openwalla/router-mode}"
CONFIG="${OPENWALLA_MODE_CONFIG:-/etc/config}"
SYS="${OPENWALLA_MODE_SYS:-/sys/class/net}"
RUN="${OPENWALLA_RUNTIME_DIR:-/tmp/openwalla}"
INIT="${OPENWALLA_MODE_INIT:-/etc/init.d/openwalla-router-mode}"
NET="${OPENWALLA_MODE_NETWORK:-/etc/init.d/network}"
DNS="${OPENWALLA_MODE_DNS:-/etc/init.d/dnsmasq}"
ODHCP="${OPENWALLA_MODE_ODHCP:-/etc/init.d/odhcpd}"
SELF="${OPENWALLA_MODE_SELF:-/usr/bin/openwalla-router-mode}"
PENDING="$STATE/pending"
get() { uci -q -c "$CONFIG" get "$1" 2>/dev/null || true; }
read_file() { cat "$1" 2>/dev/null || true; }
fail() { echo "$*" >&2; exit 1; }
put() { printf '%s\n' "$2" >"$1.new" || return 1; mv -f "$1.new" "$1"; }
uptime_seconds() { cut -d . -f 1 "${OPENWALLA_MODE_UPTIME:-/proc/uptime}"; }
boot_id() { cat "${OPENWALLA_MODE_BOOT_ID:-/proc/sys/kernel/random/boot_id}"; }
valid_id() { case "$1" in ''|*[!a-zA-Z0-9-]*) return 1;; esac; [ "${#1}" -ge 16 ] && [ "${#1}" -le 64 ]; }
lock() {
	command -v flock >/dev/null || fail 'Install flock using Basic Router Setup.'
	mkdir -p "$RUN" "$STATE"; chmod 700 "$STATE"
	exec 9>"$RUN/router-mode.lock"
	flock -n 9 || fail 'Another mode operation is finishing. Try again shortly.'
}
sections() { uci -q -c "$CONFIG" -X show "$1" | sed -n "s/^$1\.\([a-zA-Z0-9_]*\)=$2$/\1/p"; }
mutate() { timeout 10 uci -q -c "$CONFIG" "$@"; }
del() { mutate delete "$1" || true; }
mode() { value="$(read_file "$STATE/mode")"; printf '%s' "${value:-router}"; }
preflight_guard() {
	[ -x "$INIT" ] && "$INIT" enabled || fail 'Update Basic Router Setup to enable boot recovery.'
	[ "$(sed -n 's/^START=//p' "$INIT" | head -n 1)" = 18 ] || fail 'The Router Mode recovery boot priority is not supported.'
	for service in "$NET" "$DNS" "$ODHCP"; do
		[ -x "$service" ] || continue
		priority="$(sed -n 's/^START=//p' "$service" | head -n 1 | tr -d "\"' \t")"
		case "$priority" in ''|*[!0-9]*) fail 'Cannot verify network-service boot order on this firmware.';; esac
		[ "$priority" -gt 18 ] || fail 'This firmware starts networking before the mode recovery hook.'
	done
	command -v timeout >/dev/null || fail 'The timeout command is required for safe switching.'
	command -v flock >/dev/null || fail 'The flock command is required for safe switching.'
	[ -z "$(uci -q -c "$CONFIG" changes network)$(uci -q -c "$CONFIG" changes dhcp)" ] || fail 'Apply or discard other pending network/DHCP edits first.'
}
preflight_ap() {
	preflight_guard
	[ "$(mode)" = router ] || fail 'Already in Access Point mode. Switch back to Router first.'
	[ -z "$(get glconfig.general)" ] || fail 'Vendor-managed GL.iNet firmware needs a verified native mode adapter.'
	[ "$(get network.lan.proto)" = static ] || fail 'A static LAN Router configuration is required.'
	[ "$(get dhcp.lan)" = dhcp ] && [ "$(get dhcp.lan.interface)" = lan ] || fail 'A standard LAN DHCP configuration section is required.'
	bridge="$(get network.lan.device)"
	[ -n "$bridge" ] || fail 'Legacy bridge layouts are not supported for automatic switching yet.'
	bridge_section=''
	for section in $(sections network device); do
		if [ "$(get network.$section.name)" = "$bridge" ] && [ "$(get network.$section.type)" = bridge ]; then
			[ -z "$bridge_section" ] || fail 'Ambiguous LAN bridge configuration.'
			bridge_section="$section"
		fi
	done
	[ -n "$bridge_section" ] || fail 'Cannot identify the LAN bridge device section.'
	[ "$(get network.$bridge_section.vlan_filtering)" != 1 ] || fail 'Bridge VLAN filtering requires a dedicated mode adapter.'
	[ -z "$(sections network bridge-vlan)$(sections network switch_vlan)" ] || fail 'VLAN-aware switch layouts require a dedicated mode adapter.'
	for section in $(sections network interface); do
		case "$section" in loopback|lan|wan|wan6) ;; *) fail 'Additional networks or VPN interfaces must be removed from this simple-mode layout first.';; esac
	done
	for section in $(sections wireless wifi-iface); do
		[ "$(get wireless.$section.disabled)" = 1 ] || [ "$(get wireless.$section.mode)" = ap ] || fail 'Disable repeater, mesh, and WDS station links before switching.'
	done
	wan="$(get network.wan.device)"
	case "$wan" in ''|*[!a-zA-Z0-9_-]*) fail 'A single untagged Ethernet WAN port is required.';; esac
	[ "$(read_file "$SYS/$wan/type")" = 1 ] && [ ! -d "$SYS/$wan/wireless" ] && [ ! -d "$SYS/$wan/bridge" ] && [ ! -e "$SYS/$wan/tun_flags" ] || fail 'The WAN device is not a supported Ethernet uplink.'
	[ -e "$SYS/$wan/device" ] || [ -e "$SYS/$wan/phydev" ] || fail 'The WAN port cannot be verified as physical Ethernet.'
	case " $(get network.$bridge_section.ports) " in *" $wan "*) fail 'WAN is already in the LAN bridge; no saved Router profile is available.';; esac
	case "$(get network.wan.proto)" in dhcp|static|pppoe) ;; *) fail 'Unsupported WAN protocol for reversible mode switching.';; esac
	mac="$(read_file "$SYS/$bridge/address")"
	printf '%s' "$mac" | grep -Eq '^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$' || fail 'The existing LAN bridge identity is unavailable.'
	[ "$(get openwalla.quarantine.enabled)" != 1 ] || fail 'Disable Quarantine before using Access Point mode.'
	[ "$(get adblock.global.adb_nftforce)" != 1 ] || fail 'Disable AdBlock forced DNS redirection before switching.'
	[ "$(get pbr.config.enabled)" != 1 ] || fail 'Disable policy routing before switching.'
	[ "$(get mwan3.wan.enabled)" != 1 ] || fail 'Disable Multi-WAN before switching.'
	[ "$(get banip.global.ban_enabled)" != 1 ] || fail 'Disable Geo Blocking before switching.'
	for section in $(sections sqm queue); do
		[ "$(get sqm.$section.enabled)" != 1 ] || fail 'Disable Smart Queue before switching.'
	done
	for section in $(sections firewall rule); do
		case "$(get firewall.$section.name)" in openwalla_*|owrt_*|moci_*)
			[ "$(get firewall.$section.enabled)" = 0 ] || fail 'Disable active Openwalla device/parental firewall rules before switching.';; esac
	done
}
check_router_subnet() {
	awk -v ip="$(read_file "$STATE/router-profile/ip")" -v mask="$(read_file "$STATE/router-profile/mask")" -v gateway="$(get network.lan.gateway)" '
	function addr(s,a,n,i,v) {n=split(s,a,".");if(n!=4)return -1;v=0;for(i=1;i<=4;i++){if(a[i]!~/^[0-9]+$/||a[i]>255)return -1;v=v*256+a[i]};return v}
	BEGIN {a=addr(ip);m=addr(mask);g=addr(gateway);if(a<0||m<0||g<0)exit 1;size=4294967296-m;p=1;while(p<size)p*=2;if(p!=size||size<4||size>=4294967296)exit 1;if(int(a/size)==int(g/size))exit 1}
	' || fail 'Saved Router LAN conflicts with the current upstream subnet, or its gateway cannot be verified. Resolve this before switching.'
}
validate_address() {
	awk -v ip="$1" -v mask="$2" -v gw="$3" '
	function addr(s,a,n,i,v) {n=split(s,a,".");if(n!=4)return -1;v=0;for(i=1;i<=4;i++){if(a[i]!~/^[0-9]+$/ || length(a[i])>3 || a[i]>255)return -1;v=v*256+a[i]};return v}
	BEGIN {a=addr(ip);m=addr(mask);g=addr(gw);if(a<0||m<0||g<0)exit 1;
	zero=0;prefix=0;for(i=31;i>=0;i--){bit=int(m/(2^i))%2;if(bit){if(zero)exit 1;prefix++}else zero=1};if(prefix<1||prefix>30)exit 1;
	size=2^(32-prefix);net=int(a/size)*size;if(a==net||a==net+size-1||g<=net||g>=net+size-1||a==g)exit 1;
	first=int(a/16777216);gf=int(g/16777216);if(first<1||first>=224||first==127||gf<1||gf>=224||gf==127)exit 1;
	}' || fail 'Enter a complete unicast AP address, contiguous subnet mask, and different gateway in the same subnet.'
}
apply_dns_state() {
	state_dir="$1"
	for which in dns odhcp; do
		service="$DNS"; [ "$which" != odhcp ] || service="$ODHCP"
		[ -x "$service" ] || continue
		action=stop; [ "$(read_file "$state_dir/$which-running")" != 1 ] || action=restart
		timeout 15 "$service" "$action" || return 1
	done
}
restore_configs() {
	dir="$1"; previous="$2"; reload="${3:-yes}"
	# Discard our uncommitted CLI deltas as well as restoring committed files.
	del_config=network; mutate revert "$del_config" || true
	del_config=dhcp; mutate revert "$del_config" || true
	if [ "$previous" = ap ]; then
		cp "$dir/dhcp" "$CONFIG/dhcp.mode-new" || return 1
		mv "$CONFIG/dhcp.mode-new" "$CONFIG/dhcp" || return 1
		if [ "$reload" = yes ]; then
			apply_dns_state "$dir" || return 1
		fi
	fi
	cp "$dir/network" "$CONFIG/network.mode-new" || return 1
	mv "$CONFIG/network.mode-new" "$CONFIG/network" || return 1
	if [ "$reload" = yes ]; then
		timeout 15 "$NET" reload || return 1
		if [ "$previous" = router ]; then
			bridge="$(read_file "$PENDING/bridge")"; wan="$(read_file "$PENDING/wan")"; attempts=0
			while [ -e "$SYS/$bridge/brif/$wan" ]; do
				attempts=$((attempts+1)); [ "$attempts" -lt 15 ] || return 1
				sleep 1
			done
		fi
	fi
	if [ "$previous" = router ]; then
		cp "$dir/dhcp" "$CONFIG/dhcp.mode-new" || return 1
		mv "$CONFIG/dhcp.mode-new" "$CONFIG/dhcp" || return 1
		if [ "$reload" = yes ]; then
			apply_dns_state "$dir" || return 1
		fi
	fi
}
check_pending() {
	valid_id "$1" && [ "$(read_file "$PENDING/id")" = "$1" ] || fail 'This mode transaction is no longer pending.'
}
guard_alive() {
	guard_pid="$(read_file "$PENDING/guard-pid")"
	case "$guard_pid" in ''|*[!0-9]*) return 1;; esac
	kill -0 "$guard_pid" 2>/dev/null
}
expired() {
	[ "$(read_file "$PENDING/boot")" != "$(boot_id)" ] || [ "$(uptime_seconds)" -ge "$(read_file "$PENDING/deadline")" ]
}
verify_target() {
	[ "$(read_file "$PENDING/phase")" = applied ] || return 1
	[ "$(get network.lan.ipaddr)" = "$(read_file "$PENDING/ip")" ] || return 1
	bridge="$(read_file "$PENDING/bridge")"; wan="$(read_file "$PENDING/wan")"
	ip -4 addr show dev "$bridge" | grep -Fq "inet $(read_file "$PENDING/ip")/" || return 1
	if [ "$(read_file "$PENDING/target")" = ap ]; then
		[ "$(get dhcp.lan.ignore)" = 1 ] && [ "$(get dhcp.lan.ra)" = disabled ] && [ "$(get dhcp.lan.dhcpv6)" = disabled ] && [ "$(get network.wan.proto)" = none ] && [ -e "$SYS/$bridge/brif/$wan" ]
	else
		[ ! -e "$SYS/$bridge/brif/$wan" ] && [ "$(get network.wan.proto)" != none ]
	fi
}
status() {
	current="$(mode)"; supported=0; reason=''
	if reason="$(preflight_ap 2>&1)"; then supported=1; fi
	restore_ip="$(read_file "$STATE/router-profile/ip")"
	id="$(read_file "$PENDING/id")"; target="$(read_file "$PENDING/target")"; ip="$(read_file "$PENDING/ip")"; remaining=0; ready=0
	if [ -n "$id" ]; then
		remaining=$(( $(read_file "$PENDING/deadline") - $(uptime_seconds) )); [ "$remaining" -gt 0 ] || remaining=0
		if verify_target && ! expired; then ready=1; fi
	fi
	printf 'S|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n' "$current" "$supported" "$reason" "$(get network.lan.ipaddr)" "$restore_ip" "$id" "$target" "$ip" "$remaining" "$ready" "$(read_file "$STATE/last-id")" "$(read_file "$STATE/last-result")" "$(read_file "$PENDING/previous-ip")"
}
prepare() {
	lock
	id="$1"; target="$2"; valid_id "$id" || fail 'Invalid transaction identifier.'
	case "$target" in ap|router) ;; *) fail 'Mode must be ap or router.';; esac
	[ ! -d "$PENDING" ] || { check_pending "$id"; printf 'T|%s|%s|%s|%s\n' "$id" "$(read_file "$PENDING/ip")" "$(read_file "$PENDING/previous-ip")" "$(( $(read_file "$PENDING/deadline") - $(uptime_seconds) ))"; exit 0; }
	[ -x "$INIT" ] && "$INIT" enabled || fail 'Install Basic Router Setup and enable the recovery service first.'
	if [ "$target" = ap ]; then
		preflight_ap
		validate_address "$3" "$4" "$5"
		ip="$3"; mask="$4"; gateway="$5"
	else
		[ "$(mode)" = ap ] && [ -s "$STATE/router-profile/network" ] && [ -s "$STATE/router-profile/dhcp" ] || fail 'No saved Router configuration. Automatic reconstruction is not safe.'
		preflight_guard
		check_router_subnet
		ip="$(read_file "$STATE/router-profile/ip")"; bridge="$(read_file "$STATE/router-profile/bridge")"; wan="$(read_file "$STATE/router-profile/wan")"; mask=''; gateway=''; mac=''; bridge_section=''
	fi
	tmp="$(mktemp -d "$STATE/.prepare.XXXXXX")"
	trap 'rm -rf "$tmp"' EXIT
	cp -p "$CONFIG/network" "$tmp/network"; cp -p "$CONFIG/dhcp" "$tmp/dhcp"
	for which in dns odhcp; do
		service="$DNS"; [ "$which" != odhcp ] || service="$ODHCP"
		running=0; if [ -x "$service" ] && "$service" running >/dev/null 2>&1; then running=1; fi
		printf '%s\n' "$running" >"$tmp/$which-running"
	done
	for pair in "id:$id" "target:$target" "ip:$ip" "mask:$mask" "gateway:$gateway" "bridge:$bridge" "wan:$wan" "bridge_section:$bridge_section" "mac:$mac" "previous:$(mode)" "boot:$(boot_id)" "deadline:$(( $(uptime_seconds)+180 ))" "phase:armed"; do
		name="${pair%%:*}"; printf '%s\n' "${pair#*:}" >"$tmp/$name"
	done
	printf '%s\n' "$(get network.lan.ipaddr)" >"$tmp/previous-ip"
	printf '%s\n' "$(get network.lan.netmask)" >"$tmp/previous-mask"
	sync
	mv "$tmp" "$PENDING"
	sync
	trap - EXIT
	if ! "$INIT" restart; then rollback "$id" no-reload; fail 'Could not arm the recovery service; networking was not changed.'; fi
	attempts=0
	until guard_alive; do
		attempts=$((attempts+1))
		if [ "$attempts" -ge 5 ]; then rollback "$id" no-reload; fail 'Recovery guard did not start; networking was not changed.'; fi
		sleep 1
	done
	printf 'T|%s|%s|%s|180\n' "$id" "$ip" "$(read_file "$PENDING/previous-ip")"
}
apply_pending() {
	lock; check_pending "$1"; ! expired || fail 'The confirmation window has expired.'
	guard_alive || fail 'The recovery guard is not running.'
	[ "$(read_file "$PENDING/phase")" = armed ] || exit 0
	put "$PENDING/phase" applying
	if [ "$(read_file "$PENDING/target")" = ap ]; then
		# Turn off all LAN address servers BEFORE connecting the upstream broadcast domain.
		mutate set dhcp.lan.ignore=1; mutate set dhcp.lan.ra=disabled; mutate set dhcp.lan.dhcpv6=disabled; mutate set dhcp.lan.ndp=disabled; mutate commit dhcp
		apply_dns_state "$PENDING"
		section="$(read_file "$PENDING/bridge_section")"; wan="$(read_file "$PENDING/wan")"
		mutate set network.wan.proto=none; mutate set network.wan.auto=0; del network.wan.device; del network.wan.ifname
		if [ -n "$(get network.wan6)" ]; then mutate set network.wan6.proto=none; mutate set network.wan6.auto=0; del network.wan6.device; del network.wan6.ifname; fi
		mutate set "network.$section.macaddr=$(read_file "$PENDING/mac")"
		mutate add_list "network.$section.ports=$wan"
		mutate set "network.lan.ipaddr=$(read_file "$PENDING/ip")"; mutate set "network.lan.netmask=$(read_file "$PENDING/mask")"
		mutate set "network.lan.gateway=$(read_file "$PENDING/gateway")"; del network.lan.dns; mutate add_list "network.lan.dns=$(read_file "$PENDING/gateway")"
		del network.lan.ip6assign; mutate commit network
		timeout 15 "$NET" reload
	else
		restore_configs "$STATE/router-profile" router
	fi
	put "$PENDING/phase" applied
}
rollback() {
	check_pending "$1"
	reload=yes; [ "${2:-}" != no-reload ] || reload=no
	restore_configs "$PENDING" "$(read_file "$PENDING/previous")" "$reload" || return 1
	put "$STATE/mode" "$(read_file "$PENDING/previous")"
	put "$STATE/last-id" "$1"; put "$STATE/last-result" rolled_back
	sync; rm -rf "$PENDING"; sync
	if [ "${MODE_BOOT_RECOVERY:-0}" != 1 ]; then timeout 5 "$INIT" stop || true; fi
}
confirm() {
	if [ ! -d "$PENDING" ] && [ "$(read_file "$STATE/last-id")" = "$1" ] && [ "$(read_file "$STATE/last-result")" = confirmed ]; then exit 0; fi
	lock; check_pending "$1"; ! expired || fail 'The confirmation window has expired.'
	verify_target || fail 'The new network state is not ready to confirm.'
	if [ "$(read_file "$PENDING/target")" = ap ]; then
		tmp="$(mktemp -d "$STATE/.profile.XXXXXX")"
		cp "$PENDING/network" "$tmp/network"; cp "$PENDING/dhcp" "$tmp/dhcp"
		cp "$PENDING/previous-ip" "$tmp/ip"; cp "$PENDING/bridge" "$tmp/bridge"; cp "$PENDING/wan" "$tmp/wan"
		cp "$PENDING/previous-mask" "$tmp/mask"
		cp "$PENDING/dns-running" "$tmp/dns-running"; cp "$PENDING/odhcp-running" "$tmp/odhcp-running"
		rm -rf "$STATE/router-profile"; mv "$tmp" "$STATE/router-profile"
	fi
	put "$STATE/mode" "$(read_file "$PENDING/target")"
	put "$STATE/last-id" "$1"; put "$STATE/last-result" confirmed
	sync; rm -rf "$PENDING"; sync
	timeout 5 "$INIT" stop || true
}
case "${1:-status}" in
status) status;;
prepare) [ "$#" -ge 3 ] || fail 'Missing transaction and target mode.'; prepare "$2" "$3" "${4:-}" "${5:-}" "${6:-}";;
_apply) apply_pending "${2:-}";;
confirm) confirm "${2:-}";;
revert) lock; rollback "${2:-}";;
recover-boot) MODE_BOOT_RECOVERY=1; lock; if [ -d "$PENDING" ]; then rollback "$(read_file "$PENDING/id")" no-reload; fi;;
worker) sleep 2; id="$(read_file "$PENDING/id")"; [ -n "$id" ] || exit 0; timeout 75 "$SELF" _apply "$id" || "$SELF" revert "$id";;
watch)
	[ -d "$PENDING" ] || exit 0
	put "$PENDING/guard-pid" "$$"
	while [ -d "$PENDING" ]; do
		if expired; then "$SELF" revert "$(read_file "$PENDING/id")" || true; fi
		sleep 2
	done;;
*) fail 'Usage: openwalla-router-mode {status|prepare ID ap IP MASK GATEWAY|prepare ID router|confirm ID|revert ID|recover-boot}';;
esac
