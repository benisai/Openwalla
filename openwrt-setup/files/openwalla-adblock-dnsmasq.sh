# Sourced by openwalla-adblock-reports. Own only the settings we change.
dnsmasq_section() {
	index="$(get adblock.global.adb_dnsinstance)"; index="${index:-0}"
	case "$index" in *[!0-9]*) fail 'dnsmasq reporting currently supports one AdBlock DNS instance.';; esac
	section="$(uci -q -X show "dhcp.@dnsmasq[$index]" | sed -n '1s/^dhcp\.\([a-zA-Z0-9_]*\)=dnsmasq$/\1/p')"
	[ -n "$section" ] || fail 'Cannot identify the AdBlock dnsmasq instance.'
}
dnsmasq_preflight() {
	[ "$(get adblock.global.adb_dns)" = dnsmasq ] || fail 'dnsmasq reporting requires AdBlock DNS backend dnsmasq.'
	[ ! -L "$DNS_LOG" ] && [ ! -L "$DNS_LOG.1" ] || fail 'DNS log paths must not be symbolic links.'
	dnsmasq_section
}
saved_option() {
	value="$(get "$1")"; [ -n "$value" ] || value=__unset__
	uci set "openwalla.adblock_reports.$2=$value"
}
restore_option() {
	value="$(get "openwalla.adblock_reports.$2")"
	if [ "$value" = __unset__ ] || [ -z "$value" ]; then uci -q delete "$1" || true
	else uci set "$1=$value"; fi
}
dnsmasq_log_key() {
	inode="$(ls -i "$1" | awk '{print $1}')"
	prefix="$(head -n 1 "$1" | cksum | awk '{print $1}')"
	case "$inode:$prefix" in *[!0-9:]*) return 1;; esac
	key="dnsmasq_offset_${boot}_${inode}_$prefix"
}
dnsmasq_configure() {
	owner="$(get openwalla.adblock_reports.dnsmasq_owner)"
	if [ "$BACKEND" = dnsmasq ] && [ "$1" = 1 ]; then
		dnsmasq_preflight
		if [ -n "$owner" ] && [ "$owner" != "$section" ]; then fail 'Restore the previous dnsmasq backend before changing DNS instances.'; fi
		if [ -z "$owner" ]; then
			saved_option "dhcp.$section.logqueries" dnsmasq_previous_queries
			saved_option "dhcp.$section.logfacility" dnsmasq_previous_facility
			saved_option adblock.global.adb_report dnsmasq_previous_native
			uci set "openwalla.adblock_reports.dnsmasq_owner=$section"
		fi
		if [ "$(get dhcp.$section.logqueries)" = 1 ] && [ "$(get dhcp.$section.logfacility)" = "$DNS_LOG" ] && [ "$(get adblock.global.adb_report)" = 0 ]; then return 0; fi
		touch "$DNS_LOG"; chmod 600 "$DNS_LOG"
		uci set "dhcp.$section.logqueries=1"
		uci set "dhcp.$section.logfacility=$DNS_LOG"
		uci commit openwalla
		uci commit dhcp
		# Native LuCI capture is paused, not deleted. Switching back re-enables it.
		uci set adblock.global.adb_report=0
		uci commit adblock
		if ! "$DNSMASQ_INIT" restart || ! "$ADBLOCK_INIT" restart; then
			BACKEND=tcpdump
			dnsmasq_configure 0
			uci commit openwalla
			if [ "$(get openwalla.adblock_reports.enabled)" = 1 ]; then "$INIT" start || true; fi
			fail 'Could not enable dnsmasq reporting; previous settings were restored. Re-enable the previous report backend.'
		fi
	elif [ -n "$owner" ]; then
		case "$owner" in *[!a-zA-Z0-9_]*) fail 'Invalid dnsmasq ownership record';; esac
		# Preserve edits made outside Openwalla after we enabled this backend.
		if [ "$(get dhcp.$owner.logfacility)" = "$DNS_LOG" ]; then
			restore_option "dhcp.$owner.logfacility" dnsmasq_previous_facility
			if [ "$(get dhcp.$owner.logqueries)" = 1 ]; then restore_option "dhcp.$owner.logqueries" dnsmasq_previous_queries; fi
		fi
		if [ "$(get adblock.global.adb_report)" = 0 ]; then restore_option adblock.global.adb_report dnsmasq_previous_native; fi
		uci commit dhcp; uci commit adblock
		"$DNSMASQ_INIT" restart || fail 'Could not restore dnsmasq logging.'
		if [ "$(get adblock.global.adb_enabled)" = 1 ]; then "$ADBLOCK_INIT" restart || fail 'Could not restore native AdBlock reporting.'; fi
		for option in dnsmasq_owner dnsmasq_previous_queries dnsmasq_previous_facility dnsmasq_previous_native; do
			uci -q delete "openwalla.adblock_reports.$option" || true
		done
	fi
}
collect_dnsmasq() {
	[ "$(get dhcp.$section.logqueries)" = 1 ] && [ "$(get dhcp.$section.logfacility)" = "$DNS_LOG" ] || fail 'Apply the dnsmasq backend settings before collecting.'
	init_db || return 1
	for log in "$DNS_LOG" "$DNS_LOG.1"; do [ ! -f "$log" ] || chmod 600 "$log"; done
	sql 'CREATE TABLE IF NOT EXISTS dnsmasq_pending(key TEXT PRIMARY KEY,stamp INTEGER NOT NULL,client TEXT NOT NULL,domain TEXT NOT NULL,qtype TEXT NOT NULL) WITHOUT ROWID;' || return 1
	snapshot_identities
	: >"$work/log"; : >"$work/cursors"
	boot="${OPENWALLA_BOOT_ID:-$(cat /proc/sys/kernel/random/boot_id 2>/dev/null || echo boot)}"
	case "$boot" in *[!a-zA-Z0-9_-]*) fail 'Invalid boot identifier';; esac
	: >"$work/pending"
	if [ "$(sql "SELECT value FROM metadata WHERE key='dnsmasq_boot';")" = "$boot" ]; then
		sql "SELECT key,stamp,client,domain,qtype FROM dnsmasq_pending WHERE stamp>=$((now-120));" >"$work/pending" || return 1
	fi
	for log in "$DNS_LOG.1" "$DNS_LOG"; do
		[ -f "$log" ] && [ ! -L "$log" ] || continue
		dnsmasq_log_key "$log" || return 1
		offset="$(sql "SELECT COALESCE((SELECT value FROM metadata WHERE key='$key'),0);")" || return 1
		case "$offset" in ''|*[!0-9]*) offset=0;; esac
		size="$(wc -c <"$log" | tr -d ' ')"
		[ "$offset" -le "$size" ] || offset=0
		[ "$((size-offset))" -le "$((budget*1048576))" ] || fail 'DNS log backlog exceeds max_snapshot_mb. Increase the import budget or shorten the interval.'
		# Read a fixed-size prefix, ignoring a partially written final line.
		tail -c "+$((offset+1))" "$log" | head -c "$((size-offset))" >"$work/newlog"
		[ "$(wc -c <"$work/newlog" | tr -d ' ')" = "$((size-offset))" ] || fail 'DNS log changed during import; retrying.'
		[ "$(ls -i "$log" | awk '{print $1}')" = "$inode" ] || fail 'DNS log rotated during import; retrying.'
		if [ "$size" -gt "$offset" ] && [ "$(tail -c 1 "$work/newlog" | od -An -tu1 | tr -d ' ')" != 10 ]; then
			sed '$d' "$work/newlog" >"$work/complete"; mv "$work/complete" "$work/newlog"
		fi
		consumed="$(wc -c <"$work/newlog" | tr -d ' ')"
		cat "$work/newlog" >>"$work/log"
		printf '%s|%s\n' "$key" "$((offset+consumed))" >>"$work/cursors"
	done
	# Mirror AdBlock's dnsmasq directory resolution; read only its active file.
	rules_dir="$(get adblock.global.adb_dnsdir)"
	[ -n "$rules_dir" ] || rules_dir="$(get dhcp.$section.confdir)"
	rules_dir="${rules_dir:-/tmp/dnsmasq.$section.d}"
	rules_file="${OPENWALLA_ADBLOCK_RULES:-$rules_dir/adb_list.overall}"
	[ -r "$rules_file" ] || fail 'Active AdBlock rules unavailable; refusing to guess blocked outcomes.'
	# Retain only relevant suffix rules, not the whole blocklist in memory.
	awk '
	function want(d) {d=tolower(d); if(d !~ /^[a-z0-9_.-]+\.[a-z0-9_-]+$/) return; while(d ~ /\./) {if(!(d in wanted)) {if(wanted_count>=32768) {dropped++;return};wanted_count++};wanted[d]=1;sub(/^[^.]*\./,"",d)}}
	FILENAME==ARGV[1] {split($0,p,"|");want(p[4]);next}
	FILENAME==ARGV[2] {for(i=1;i<=NF;i++)want($i);next}
	/^local=\// {n=split($0,a,"/"); for(i=2;i<n;i++)if(a[i] in wanted) print a[i] "|" (a[n]=="#" ? "allow" : "blocked")}
	END {if(dropped)print "dnsmasq rule-candidate limit reached: " dropped > "/dev/stderr"}
	' "$work/pending" "$work/log" "$rules_file" >"$work/rules" || return 1
	year="$(date +%Y)"
	awk -v identities="$work/identities" -v pending="$work/pending" -v rules="$work/rules" -v cursors="$work/cursors" -v boot="$boot" -v now="$now" -v year="$year" -v interval="$interval" -v retention_hours="$hours" -v retention_rows="$rows" -f "$DNSMASQ_PARSER" "$work/log" >"$work/dns.sql" || return 1
	"$SQLITE" -batch -bail "$DB" <"$work/dns.sql" >/dev/null || return 1
	# Rotation is owned by this backend. Never modify native AdBlock captures.
	if [ -f "$DNS_LOG" ] && [ "$(wc -c <"$DNS_LOG")" -ge 1048576 ]; then
		# dnsmasq's jail may bind-mount this inode. Preserve it with copy/truncate;
		# carry the imported prefix into the copy so its unread tail is not skipped.
		processed="$(tail -n 1 "$work/cursors" | cut -d '|' -f 2)"
		cp "$DNS_LOG" "$work/rotated" || return 1
		dnsmasq_log_key "$work/rotated" || return 1
		sql "INSERT OR REPLACE INTO metadata VALUES('$key','$processed');" || return 1
		mv -f "$work/rotated" "$DNS_LOG.1" || return 1
		: >"$DNS_LOG"
	fi
}
