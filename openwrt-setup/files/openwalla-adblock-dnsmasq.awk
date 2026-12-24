# Incremental extended dnsmasq query log -> existing SQLite reports.
function quote(s) {gsub(/'/,"''",s);return "'" s "'"}
function meta(k,v) {print "INSERT OR REPLACE INTO metadata VALUES(" quote(k) "," quote(v) ");"}
function forget(k) {if(k in domains)count--;delete domains[k];delete clients[k];delete stamps[k];delete types[k]}
function match_rule(d) {
    while(d ~ /\./) {if(d in ruleset)return ruleset[d]=="allow" ? "" : d;sub(/^[^.]*\./,"",d)}
    return ""
}
function timestamp(month,day,time,    key,cmd,t,y) {
    if(!(month in months) || day !~ /^[0-9]+$/ || time !~ /^[0-9][0-9]:[0-9][0-9]:[0-9][0-9]$/)return 0
    key=month " " day " " time
    if(key in dates)return dates[key]
    y=year
    cmd="date -d '" y "-" months[month] "-" day " " time "' +%s"
    cmd | getline t; close(cmd)
    if(t>now+300) {
        cmd="date -d '" y-1 "-" months[month] "-" day " " time "' +%s"
        cmd | getline t; close(cmd)
    }
    dates[key]=t+0;return dates[key]
}
BEGIN {
    split("Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec",m," ");for(i=1;i<=12;i++)months[m[i]]=i
    print ".timeout 5000\nPRAGMA synchronous=NORMAL; BEGIN IMMEDIATE; DELETE FROM identities;"
    while((getline line < identities)>0) {
        split(line,a,"|")
        print "INSERT OR REPLACE INTO identities VALUES(" quote(a[1]) "," quote(a[2]) "," quote(a[3]) "," now ");"
    } close(identities)
    while((getline line < pending)>0) {
        split(line,a,"|");domains[a[1]]=a[4];clients[a[1]]=a[3];stamps[a[1]]=a[2];types[a[1]]=a[5];count++
    } close(pending)
    while((getline line < rules)>0) {split(line,a,"|");ruleset[a[1]]=a[2]} close(rules)
}
{
    if($4 !~ /^dnsmasq\[[0-9]+\]:$/ || $5 !~ /^[0-9]+$/ || $6 !~ /^[0-9a-fA-F:.]+\/[0-9]+$/)next
    pid=$4;gsub(/[^0-9]/,"",pid)
    client=$6;sub(/\/[0-9]+$/,"",client);client=tolower(client)
    key=pid ":" $5 ":" client
    if($7=="query[A]" || $7=="query[AAAA]") {
        domain=tolower($8);sub(/\.$/,"",domain)
        if(domain !~ /^[a-z0-9_][a-z0-9_.-]*\.[a-z0-9_-]+$/ || length(domain)>253 || domain ~ /\.(lan|in-addr\.arpa|ip6\.arpa)$/)next
        stamp=timestamp($1,$2,$3)
        if(stamp<now-interval-120 || stamp>now+300)next
        forget(key)
        if(count>=4096) {dropped++;next}
        domains[key]=domain;clients[key]=client;stamps[key]=stamp
        types[key]=$7=="query[A]" ? "A" : "AAAA";count++;next
    }
    if(!(key in domains) || $9!="is")next
    source=$7;answer=$10
    if(source!="reply" && source!="config" && source!="cached" && source!="cached-stale" && source !~ /^\/.*\/$/)next
    rule=match_rule(tolower($8))
    if((source=="config" || source=="cached" || source=="cached-stale") && rule!="" && (answer=="NXDOMAIN" || answer=="0.0.0.0" || answer=="::"))outcome="blocked"
    else if((source=="reply" || source=="cached" || source=="cached-stale" || source=="config" || source ~ /^\/.*\/$/) && answer ~ /^[0-9a-fA-F:.]+$/ && answer ~ /[.:]/ && answer!="0.0.0.0" && answer!="::") {outcome="allowed";rule=""}
    else if(answer=="<CNAME>")next
    else {forget(key);next}
    event="dnsmasq:" boot ":" stamps[key] ":" key ":" domains[key] ":" types[key]
    print "INSERT OR IGNORE INTO events(timestamp,client_ip,client_mac,device_name,domain,qtype,matched_rule,event_key,outcome) SELECT " stamps[key] "," quote(client) ",COALESCE(i.mac,''),COALESCE(i.name,'')," quote(domains[key]) "," quote(types[key]) "," quote(rule) "," quote(event) "," quote(outcome) " FROM (SELECT 1) LEFT JOIN identities i ON i.ip=" quote(client) ";"
    forget(key)
}
END {
    print "DELETE FROM dnsmasq_pending;"
    for(k in domains)if(stamps[k]>=now-120)print "INSERT INTO dnsmasq_pending VALUES(" quote(k) "," stamps[k] "," quote(clients[k]) "," quote(domains[k]) "," quote(types[k]) ");"
    print "DELETE FROM events WHERE timestamp<" now-retention_hours*3600 ";"
    print "DELETE FROM events WHERE id<COALESCE((SELECT id FROM events ORDER BY id DESC LIMIT 1 OFFSET " retention_rows-1 "),0);"
    print "DELETE FROM metadata WHERE key LIKE 'dnsmasq_offset_%';"
    while((getline line < cursors)>0) {split(line,a,"|");meta(a[1],a[2])} close(cursors)
    meta("source","dnsmasq-log");meta("heartbeat",now);meta("interval_seconds",interval)
    meta("dnsmasq_boot",boot)
    print "COMMIT; PRAGMA wal_checkpoint(PASSIVE);"
    if(dropped)print "dnsmasq pending-query limit reached: " dropped > "/dev/stderr"
}
