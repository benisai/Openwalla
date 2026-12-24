#!/bin/sh

# Standalone installer for Openwalla AdBlock support.
# Installs OpenWrt adblock packages and enables the app feature/config entries.

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" 2>/dev/null && pwd)"
. "$SCRIPT_DIR/lib/openwalla-standalone-common.sh"

log "Installing Openwrt AdBlock support"

require_file "$FILES_DIR/openwalla.config"
require_file "$RPCD_ACL"
require_file "$FILES_DIR/Openwalla-5min-run.sh"
require_file "$FILES_DIR/Openwalla-1min-run.sh"
require_file "$FILES_DIR/openwalla-adblock-reports.sh"
require_file "$FILES_DIR/openwalla-adblock-reports.awk"
require_file "$FILES_DIR/openwalla-adblock-dnsmasq.sh"
require_file "$FILES_DIR/openwalla-adblock-dnsmasq.awk"
require_file "$FILES_DIR/openwalla-adblock-reports.init"

update_package_feeds
install_pkg_if_available "adblock"
install_pkg_if_available "luci-app-adblock"
install_adblock_capture_package || exit 1
install_first_available_pkg "SQLite CLI" sqlite3-cli sqlite3 || exit 1

report_enabled="$(uci -q get openwalla.adblock_reports.enabled || echo 1)"
case "$report_enabled" in 0|1) ;; *) report_enabled=1;; esac
ensure_openwalla_config
ensure_uci_section features ui
ensure_uci_section adblock_reports adblock_reports
set_uci openwalla.adblock_reports.enabled "$report_enabled"
set_uci_default openwalla.adblock_reports.db_path /tmp/openwalla/openwalla-adblock.sqlite
set_uci_default openwalla.adblock_reports.retention_hours 24
set_uci_default openwalla.adblock_reports.retention_rows 10000
set_uci_default openwalla.adblock_reports.interval_seconds 60
set_uci_default openwalla.adblock_reports.backend tcpdump
set_uci_default openwalla.adblock_reports.max_snapshot_mb 16
install_rpcd_acl
if [ -x /etc/init.d/openwalla-adblock-reports ]; then
	/etc/init.d/openwalla-adblock-reports stop || exit 1
fi
install_file "$FILES_DIR/openwalla-adblock-reports.sh" /usr/bin/openwalla-adblock-reports 0755
install_file "$FILES_DIR/openwalla-adblock-reports.awk" /usr/libexec/openwalla-adblock-reports.awk 0644
install_file "$FILES_DIR/openwalla-adblock-dnsmasq.sh" /usr/libexec/openwalla-adblock-dnsmasq.sh 0644
install_file "$FILES_DIR/openwalla-adblock-dnsmasq.awk" /usr/libexec/openwalla-adblock-dnsmasq.awk 0644
install_file "$FILES_DIR/openwalla-adblock-reports.init" /etc/init.d/openwalla-adblock-reports 0755
install_file "$FILES_DIR/Openwalla-5min-run.sh" /usr/bin/Openwalla-5min-run.sh 0755
install_file "$FILES_DIR/Openwalla-1min-run.sh" /usr/bin/Openwalla-1min-run.sh 0755
/usr/bin/Openwalla-5min-run.sh install-cron || exit 1
/usr/bin/Openwalla-1min-run.sh install-cron || exit 1

uci -q get adblock.global >/dev/null 2>&1 || uci set adblock.global="adblock"
set_uci openwalla.features.adblock "1"
set_uci adblock.global.adb_enabled "1"
set_uci adblock.global.adb_trigger "wan"
if [ "$report_enabled" = 1 ] && [ "$(uci -q get openwalla.adblock_reports.backend)" = tcpdump ]; then set_uci adblock.global.adb_report "1"; fi
uci commit openwalla
uci commit adblock

enable_restart_service adblock
/usr/bin/openwalla-adblock-reports init-db || exit 1
/usr/bin/openwalla-adblock-reports configure "$(uci -q get openwalla.adblock_reports.enabled)" || exit 1
# Capture paths belong to AdBlock, including user-configured directories under /tmp/openwalla.

log "AdBlock support installed."
