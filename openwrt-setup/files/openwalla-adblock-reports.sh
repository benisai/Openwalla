#!/bin/sh
# Batch-import the selected DNS backend; SQLite is the Openwalla history.
set -u
umask 077
export LC_ALL=C

get() { uci -q get "$1" 2>/dev/null || true; }
fail() { echo "$*" >&2; exit 1; }
SQLITE="$(command -v sqlite3 || command -v sqlite3-cli || true)"
DB="$(get openwalla.adblock_reports.db_path)"
DB="${DB:-/tmp/openwalla/openwalla-adblock.sqlite}"
PARSER="${OPENWALLA_ADBLOCK_PARSER:-/usr/libexec/openwalla-adblock-reports.awk}"
INIT="${OPENWALLA_ADBLOCK_INIT:-/etc/init.d/openwalla-adblock-reports}"
DNSMASQ_INIT="${OPENWALLA_DNSMASQ_INIT:-/etc/init.d/dnsmasq}"
RUNTIME="${OPENWALLA_RUNTIME_DIR:-/tmp/openwalla}"
ADBLOCK_INIT="${OPENWALLA_ADBLOCK_SERVICE:-/etc/init.d/adblock}"
LEASES="${OPENWALLA_DHCP_LEASES:-/tmp/dhcp.leases}"
DNSMASQ_HELPER="${OPENWALLA_DNSMASQ_HELPER:-/usr/libexec/openwalla-adblock-dnsmasq.sh}"
DNSMASQ_PARSER="${OPENWALLA_DNSMASQ_PARSER:-/usr/libexec/openwalla-adblock-dnsmasq.awk}"
DNS_LOG="${OPENWALLA_DNS_LOG:-/tmp/openwalla-dnsmasq.log}"
backend() {
	BACKEND="${1:-$(get openwalla.adblock_reports.backend)}"; BACKEND="${BACKEND:-tcpdump}"
	case "$BACKEND" in tcpdump|dnsmasq) ;; *) fail 'Backend must be tcpdump or dnsmasq';; esac
}
if [ -r "$DNSMASQ_HELPER" ]; then . "$DNSMASQ_HELPER"; fi

number() { case "$1" in ''|*[!0-9]*) return 1;; esac; [ "$1" -gt 0 ] 2>/dev/null; }
poll_interval() {
	interval="$(get openwalla.adblock_reports.interval_seconds)"; number "$interval" || interval=60
	[ "$interval" -ge 10 ] || interval=10
	[ "$interval" -le 3600 ] || interval=3600
}
sql() { [ -n "$SQLITE" ] || fail 'Install SQLite using the AdBlock installer.'; "$SQLITE" -batch -bail -noheader -list -separator '|' "$DB" '.timeout 5000' "$@"; }
init_db() {
	mkdir -p "$(dirname "$DB")" || return 1
	sql "PRAGMA journal_mode=WAL; PRAGMA journal_size_limit=1048576;
	CREATE TABLE IF NOT EXISTS events(id INTEGER PRIMARY KEY AUTOINCREMENT,timestamp INTEGER NOT NULL,client_ip TEXT NOT NULL,client_mac TEXT NOT NULL DEFAULT '',device_name TEXT NOT NULL DEFAULT '',domain TEXT NOT NULL,qtype TEXT NOT NULL,matched_rule TEXT NOT NULL,event_key TEXT NOT NULL UNIQUE);
	CREATE INDEX IF NOT EXISTS events_time ON events(timestamp);
	DROP TABLE IF EXISTS rules;
	CREATE TABLE IF NOT EXISTS identities(ip TEXT PRIMARY KEY,mac TEXT NOT NULL,name TEXT NOT NULL,updated_at INTEGER NOT NULL) WITHOUT ROWID;
	CREATE TABLE IF NOT EXISTS metadata(key TEXT PRIMARY KEY,value TEXT);" >/dev/null || return 1
	if ! sql 'PRAGMA table_info(events);' | grep -q '|outcome|'; then
		sql "ALTER TABLE events ADD COLUMN outcome TEXT NOT NULL DEFAULT 'blocked' CHECK(outcome IN ('allowed','blocked'));" || return 1
	fi
	chmod 600 "$DB"
}
check() {
	backend "${1:-}"
	[ -n "$SQLITE" ] && [ -r "$PARSER" ] && [ -x "$INIT" ] || fail 'Update AdBlock in Router Setup to install SQLite reporting.'
	if [ "$BACKEND" = tcpdump ]; then
		command -v tcpdump >/dev/null 2>&1 || fail 'Install tcpdump-mini (or full tcpdump for interface any).'
	else
		[ -r "$DNSMASQ_HELPER" ] && [ -r "$DNSMASQ_PARSER" ] || fail 'Update AdBlock in Router Setup to install the dnsmasq backend.'
		dnsmasq_preflight
	fi
	command -v flock >/dev/null 2>&1 || fail 'flock is required for capture import locking.'
}
configure() (
	set -e
	wanted="$1"; case "$wanted" in 0|1) ;; *) fail 'Expected 0 or 1';; esac
	previous_backend="$(get openwalla.adblock_reports.backend)"; previous_backend="${previous_backend:-tcpdump}"
	backend "${2:-}"
	# No helper is required for normal AdBlock operation when reports were never enabled.
	active=0
	[ "$wanted" != 1 ] || [ "$(get adblock.global.adb_enabled)" != 1 ] || active=1
	if [ "$active" = 1 ]; then check "$BACKEND"; fi
	uci -q get openwalla.adblock_reports >/dev/null || uci set openwalla.adblock_reports=adblock_reports
	"$INIT" stop
	mkdir -p "$RUNTIME"
	exec 9>"$RUNTIME/adblock-import.lock"
	flock -n 9 || fail 'A DNS import is finishing; try switching again shortly.'
	if [ "$active" = 1 ]; then init_db || fail 'Cannot initialize AdBlock database.'; fi
	owner="$(get openwalla.adblock_reports.logging_section)"
	# Retire logging owned by the previous collector without changing user-owned logging.
	if [ -n "$owner" ]; then
		case "$owner" in *[!a-zA-Z0-9_]*) fail 'Invalid saved dnsmasq instance';; esac
		old="$(get openwalla.adblock_reports.previous_logqueries)"
		if [ "$(get dhcp.$owner.logqueries)" = 1 ] && [ "$old" != 1 ]; then
			if [ "$old" = __unset__ ] || [ -z "$old" ]; then uci -q delete "dhcp.$owner.logqueries" || true
			else uci set "dhcp.$owner.logqueries=$old"; fi
			changed=1
		fi
		uci -q delete openwalla.adblock_reports.logging_section || true
		uci -q delete openwalla.adblock_reports.previous_logqueries || true
	fi
	if [ -r "$DNSMASQ_HELPER" ]; then dnsmasq_configure "$active"; fi
	if [ "$active" = 1 ]; then
		if [ "$BACKEND" = tcpdump ] && [ "$previous_backend" != tcpdump ]; then
			sql "INSERT OR REPLACE INTO metadata VALUES('capture_watermark','$(date +%s)');" || exit 1
		fi
		if [ "$BACKEND" = tcpdump ] && [ "$(get adblock.global.adb_report)" != 1 ]; then
			uci set adblock.global.adb_report=1
			uci commit adblock
			"$ADBLOCK_INIT" restart || fail 'Could not start native DNS capture.'
		fi
	fi
	uci set "openwalla.adblock_reports.enabled=$wanted"
	uci set "openwalla.adblock_reports.backend=$BACKEND"
	uci commit openwalla || fail 'Cannot save report settings.'
	if [ "${changed:-0}" = 1 ]; then
		uci commit dhcp && "$DNSMASQ_INIT" restart || fail 'Could not apply DNS logging settings.'
	fi
	flock -u 9
	exec 9>&-
	if [ "$active" = 1 ]; then "$INIT" enable && "$INIT" start
	else "$INIT" stop; "$INIT" disable; fi
)
snapshot_identities() {
	now="$(date +%s)"
	devices="$(get openwalla.devices.db_path)"; devices="${devices:-/tmp/openwalla/openwalla-devices.sqlite}"
	: >"$work/names"
	if [ -f "$devices" ]; then
		"$SQLITE" -batch -noheader -list -separator '|' "$devices" '.timeout 1000' "SELECT lower(mac),replace(replace(replace(hostname,'|',' '),char(10),' '),char(13),' ') FROM devices WHERE hostname<>'';" >"$work/names" 2>/dev/null || true
	fi
	{ ip -4 neigh show; ip -6 neigh show; } >"$work/neighbors" 2>/dev/null
	if [ -f "$LEASES" ]; then cp "$LEASES" "$work/leases"; else : >"$work/leases"; fi
	awk -v now="$now" '
	FILENAME==ARGV[1] {split($0,a,"|"); names[tolower(a[1])]=a[2];next}
	FILENAME==ARGV[2] {if(($1==0 || $1>now) && $2 ~ /:/) {ip=$3;mac=tolower($2);name=$4; if(name=="*")name=""; clients[ip]=mac; labels[ip]=name};next}
	{for(i=1;i<NF;i++) if($i=="lladdr" && $NF!="FAILED" && $NF!="INCOMPLETE") {ip=$1; if(!(ip in clients))clients[ip]=tolower($(i+1))}}
	END {for(ip in clients) {mac=clients[ip]; name=names[mac]; if(name=="")name=labels[ip];gsub(/[|\r\n]/," ",name);print ip "|" mac "|" name}}
	' "$work/names" "$work/leases" "$work/neighbors" >"$work/identities" 2>/dev/null
}
collect() (
	check
	if [ "$BACKEND" = tcpdump ]; then
		[ "$(get adblock.global.adb_report)" = 1 ] || fail 'Native DNS capture is disabled. Enable DNS Report in LuCI or Openwalla.'
	fi
	mkdir -p "$RUNTIME"
	exec 9>"$RUNTIME/adblock-import.lock"
	flock -n 9 || exit 0
	init_db || exit 1
	hours="$(get openwalla.adblock_reports.retention_hours)"; number "$hours" || hours=24
	rows="$(get openwalla.adblock_reports.retention_rows)"; number "$rows" || rows=10000
	poll_interval
	budget="$(get openwalla.adblock_reports.max_snapshot_mb)"; number "$budget" || budget=16
	dir="$(get adblock.global.adb_reportdir)"; dir="${dir:-/tmp/adblock-report}"
	work="$(mktemp -d "$RUNTIME/.adblock-reports.XXXXXX")" || exit 1
	cleanup() {
		trap '' TERM INT
		for pid in ${parser_pid:-} ${writer_pid:-}; do kill "$pid" 2>/dev/null || true; done
		for pid in ${parser_pid:-} ${writer_pid:-}; do wait "$pid" 2>/dev/null || true; done
		rm -rf "$work"
	}
	trap cleanup EXIT
	trap 'exit 1' TERM INT
	if [ "$BACKEND" = dnsmasq ]; then collect_dnsmasq; exit $?; fi
	: >"$work/packets"
	count=0; bytes=0
	for file in "$dir"/adb_report.pcap*; do
		[ -f "$file" ] && [ ! -L "$file" ] && [ -s "$file" ] || continue
		size="$(wc -c <"$file" | tr -d ' ')"
		bytes=$((bytes+size))
		[ "$bytes" -le "$((budget*1048576))" ] || fail 'Capture ring exceeds max_snapshot_mb; increase the importer budget or reduce the native ring.'
		count=$((count+1))
		# Never write, rename, truncate, or generate reports in the native directory.
		dd if="$file" of="$work/$count.pcap" bs=4096 count="$(((size+4095)/4096))" 2>/dev/null || exit 1
		[ "$(wc -c <"$work/$count.pcap" | tr -d ' ')" = "$size" ] || fail 'Capture changed during snapshot; retrying next interval.'
		if ! tcpdump -nn -tt -T domain -r "$work/$count.pcap" >>"$work/packets" 2>"$work/decode.err"; then
			# The live file can end mid-packet while tcpdump's stdio buffer flushes.
			# Keep its decoded prefix; that tail will be retried on the next scan.
			[ "$size" -ge 24 ] && grep -q 'truncated dump file' "$work/decode.err" || { cat "$work/decode.err" >&2; exit 1; }
		fi
	done
	[ "$count" -gt 0 ] || fail 'No native DNS captures yet. Check the AdBlock capture service.'
	LC_ALL=C sort -S 1M -n -k1,1 "$work/packets" >"$work/sorted" || exit 1
	snapshot_identities
	# Start after legacy history on the first native import; don't double-count the migration window.
	watermark="$(sql "SELECT COALESCE((SELECT value FROM metadata WHERE key='capture_watermark'),(SELECT CAST(max(timestamp)+1 AS TEXT) FROM events),'0');")" || exit 1
	# A backward clock correction must not prevent future imports indefinitely.
	case "$watermark" in ''|*[!0-9.]*) watermark=0;; esac
	if awk -v mark="$watermark" -v now="$now" 'BEGIN{exit !(mark>now+300)}'; then watermark=0; fi
	mkfifo "$work/sql" || exit 1
	"$SQLITE" -batch -bail "$DB" <"$work/sql" >/dev/null & writer_pid=$!
	awk -v identities="$work/identities" -v now="$now" -v watermark="$watermark" -v interval="$interval" -v retention_hours="$hours" -v retention_rows="$rows" -f "$PARSER" "$work/sorted" >"$work/sql" & parser_pid=$!
	wait "$parser_pid" || exit 1
	wait "$writer_pid" || exit 1
	parser_pid=''; writer_pid=''
)
run() {
	trap 'for child in ${collect_pid:-} ${sleep_pid:-}; do kill "$child" 2>/dev/null || true; wait "$child" 2>/dev/null || true; done; exit 0' TERM INT
	while :; do
		collect & collect_pid=$!
		wait "$collect_pid" || echo 'DNS import failed; retrying at the next interval.' >&2
		collect_pid=''
		poll_interval
		sleep "$interval" & sleep_pid=$!
		wait "$sleep_pid" || true
		sleep_pid=''
	done
}
query() {
	backend
	search=''; before=9223372036854775807; limit=201; backend_info=0
	while [ "$#" -gt 0 ]; do
		[ "$#" -ge 2 ] || fail 'Missing query argument'
		case "$1" in --search) search="$2";; --before) before="$2";; --limit) limit="$2";; --backend-info) backend_info="$2";; *) fail 'Unknown query argument';; esac
		shift 2
	done
	number "$before" && number "$limit" && [ "$limit" -le 501 ] || fail 'Invalid query bounds'
	case "$backend_info" in 0|1) ;; *) fail 'Invalid backend-info flag';; esac
	[ "${#search}" -le 256 ] || fail 'Search is too long'
	[ -f "$DB" ] || fail 'No report database. Enable Reports after updating AdBlock in Router Setup.'
	escaped="$(printf '%s' "$search" | sed "s/'/''/g")"
	filter="instr(lower(domain||' '||client_ip||' '||client_mac||' '||device_name),lower('$escaped'))>0"
	# Older router helpers/databases can still be read while an update is pending.
	outcome="'blocked'"
	if sql 'PRAGMA table_info(events);' | grep -q '|outcome|'; then outcome=outcome; fi
	sql "BEGIN;
	SELECT 'S',count(*),(SELECT count(*) FROM events WHERE $filter),COALESCE(min(timestamp),0),COALESCE(max(timestamp),0),COALESCE((SELECT value FROM metadata WHERE key='heartbeat'),0),COALESCE(sum($outcome='allowed'),0),COALESCE(sum($outcome='blocked'),0) FROM events;
	SELECT 'P',COALESCE((SELECT value FROM metadata WHERE key='interval_seconds'),'60');
	SELECT 'B','$BACKEND' WHERE $backend_info=1;
	SELECT 'H',(timestamp/3600)*3600,sum($outcome='allowed'),sum($outcome='blocked') FROM events WHERE timestamp>=CAST(strftime('%s','now') AS INTEGER)-86400 GROUP BY timestamp/3600 ORDER BY timestamp/3600;
	SELECT 'R',id,timestamp,client_ip,client_mac,replace(replace(replace(device_name,'|',' '),char(10),' '),char(13),' '),domain,qtype,matched_rule,$outcome FROM events WHERE id<$before AND $filter ORDER BY id DESC LIMIT $limit;
	COMMIT;"
}
case "${1:-}" in
	init-db) init_db;;
	check) check;;
	configure) configure "${2:-}";;
	set-backend) configure "$(get openwalla.adblock_reports.enabled)" "${2:-}";;
	run) run;;
	collect) collect;;
	query) shift; query "$@";;
	*) fail 'Usage: openwalla-adblock-reports {check|init-db|configure 0|1|set-backend tcpdump|dnsmasq|collect|run|query [--search text] [--before id] [--limit count] [--backend-info 0|1]}';;
esac
