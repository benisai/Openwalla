# SPDX-License-Identifier: GPL-3.0-or-later
# DNS text interpretation follows OpenWrt AdBlock f_report(), Dirk Brenken, 2015-2026:
# https://github.com/openwrt/packages/blob/master/net/adblock/files/adblock.sh
# tcpdump decodes DNS; correlate endpoints/IDs across chronologically sorted captures.
function quote(s) { gsub(/'/,"''",s); return "'" s "'" }
function ip_ok(s) { return s ~ /^[0-9a-fA-F:.]+$/ && s ~ /[.:]/ }
function forget(k) { if(k in requested) count--; delete requested[k]; delete types[k]; delete clients[k]; delete times[k] }
function metadata(k,v) { print "INSERT OR REPLACE INTO metadata VALUES(" quote(k) "," quote(v) ");" }
BEGIN {
    latest=watermark+0; count=0; sweep=0
    print ".timeout 5000\nPRAGMA synchronous=NORMAL; PRAGMA cache_size=-1024; BEGIN IMMEDIATE;"
    print "DELETE FROM identities;"
    while((getline line < identities)>0) {
        split(line,a,"|")
        if(ip_ok(a[1]) && a[2] ~ /^[0-9a-f:]+$/)
            print "INSERT OR REPLACE INTO identities VALUES(" quote(a[1]) "," quote(a[2]) "," quote(a[3]) "," now ");"
    }
    close(identities)
}
{
    if($1 !~ /^[0-9]+\.[0-9]+$/ || $1+0>now+300) next
    if(int($1)!=sweep) {
        for(k in requested) if($1-times[k]>30) forget(k)
        sweep=int($1)
    }
    # Ethernet/cooked/IP headers vary, but tcpdump's endpoint separator is stable.
    for(i=2;i<NF;i++) if($i==">" && $(i+1) ~ /:$/) break
    if(i>=NF) next
    src=$(i-1); dst=$(i+1); sub(/:$/,"",dst)
    q=0
    for(j=i+3;j<NF;j++) if($j=="A?" || $j=="AAAA?") {q=j;break}
    id=""
    if(q) {
        for(j=q-1;j>i+1;j--) if($j ~ /^[0-9]+[+*%$-]+$/) {id=$j;break}
    } else {
        for(j=i+2;j<NF;j++) if($j ~ /^[0-9]+[*%$-]*$/ && ($(j+1) ~ /^[0-9]+\/[0-9]+\/[0-9]+$/ || $(j+1)=="NXDomain" || $(j+1)=="ServFail")) {id=$j;break}
    }
    if(id=="") next
    gsub(/[^0-9]/,"",id)
    if(q) {
        domain=tolower($(q+1)); sub(/[,\.]+$/,"",domain)
        if(length(domain)>253 || domain !~ /^[a-z0-9_][a-z0-9_.-]*\.[a-z0-9_-]+$/ || domain ~ /\.lan$/ || domain ~ /\.in-addr\.arpa$/ || domain ~ /\.ip6\.arpa$/) next
        key=src "|" dst "|" id
        if(!(key in requested) && count>=4096) {dropped++;next}
        if(!(key in requested)) count++
        requested[key]=domain; types[key]=substr($q,1,length($q)-1); times[key]=$1
        client=src; sub(/\.[0-9]+$/,"",client); clients[key]=tolower(client)
        next
    }
    key=dst "|" src "|" id
    if(!(key in requested)) next
    # Match upstream report semantics: NXDOMAIN is blocked, positive A/AAAA/CNAME is OK.
    if($0 ~ / NXDomain([[:space:]]|$)/) outcome="blocked"
    else if($0 ~ / ServFail([[:space:]]|$)/) {forget(key);next}
    else if($0 ~ / (A|AAAA|CNAME) /) outcome="allowed"
    else {forget(key);next}
    if($1+0>latest) latest=$1+0
    if($1+0<=watermark || times[key]<now-retention_hours*3600 || !ip_ok(clients[key])) {forget(key);next}
    # Fractional packet time plus transaction endpoints avoids second-level collisions.
    event="pcap:" times[key] ":" key ":" requested[key] ":" types[key]
    print "INSERT OR IGNORE INTO events(timestamp,client_ip,client_mac,device_name,domain,qtype,matched_rule,event_key,outcome) SELECT " int(times[key]) "," quote(clients[key]) ",COALESCE(i.mac,''),COALESCE(i.name,'')," quote(requested[key]) "," quote(types[key]) ",''," quote(event) "," quote(outcome) " FROM (SELECT 1) LEFT JOIN identities i ON i.ip=" quote(clients[key]) ";"
    forget(key)
}
END {
    print "DELETE FROM events WHERE timestamp<" now-retention_hours*3600 ";"
    print "DELETE FROM events WHERE id<COALESCE((SELECT id FROM events ORDER BY id DESC LIMIT 1 OFFSET " retention_rows-1 "),0);"
    metadata("capture_watermark",sprintf("%.6f",latest)); metadata("source","adblock-pcap")
    metadata("heartbeat",now); metadata("interval_seconds",interval)
    print "COMMIT; PRAGMA wal_checkpoint(PASSIVE);"
    if(dropped) print "AdBlock importer pending-query limit reached: " dropped > "/dev/stderr"
}
