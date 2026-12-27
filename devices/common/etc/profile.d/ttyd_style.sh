#!/bin/sh

ESC=$(printf '\033')

g="${ESC}[38;5;252m"
v="${ESC}[38;5;220m"
dim="${ESC}[38;5;245m"
r="${ESC}[0m"

banner_ver="OpenWrt SNAPSHOT"
if [ -f /etc/openwrt_release ]; then
    . /etc/openwrt_release 2>/dev/null
    [ -n "$DISTRIB_DESCRIPTION" ] && banner_ver="$DISTRIB_DESCRIPTION"
fi

kernel_ver=$(uname -r)
banner_ver="${banner_ver}  内核 ${kernel_ver}"

top="${ESC}[38;5;196m┌${ESC}[38;5;196m-------${ESC}[38;5;208m-------${ESC}[38;5;226m-------${ESC}[38;5;46m-------${ESC}[38;5;51m-------${ESC}[38;5;33m-------${ESC}[38;5;129m------┐${ESC}[0m"
bot="${ESC}[38;5;196m└${ESC}[38;5;129m------${ESC}[38;5;33m-------${ESC}[38;5;51m-------${ESC}[38;5;46m-------${ESC}[38;5;226m-------${ESC}[38;5;208m-------${ESC}[38;5;196m-------${ESC}[38;5;129m┘${ESC}[0m"

vis_width() {
    s="$1"
    s_no_cjk=$(printf '%s' "$s" | sed 's/内核//g')
    n_cjk=$(printf '%s' "$s" | grep -o '内核' | wc -l)
    w=${#s_no_cjk}
    w=$((w + n_cjk * 4))
    printf '%d' "$w"
}

tlen=$(vis_width "$banner_ver")
if [ "$tlen" -gt 48 ]; then
    banner_ver=$(printf '%s' "$banner_ver" | sed 's/.\{1\}$//')
    tlen=$(vis_width "$banner_ver")
fi
pad_l=$(( (48 - tlen) / 2 ))
pad_r=$(( 48 - tlen - pad_l ))
left=$(printf '%*s' "$pad_l" '')
right=$(printf '%*s' "$pad_r" '')

printf '%s\n' "$top"
printf "${ESC}[38;5;196m│${ESC}[0m%s${ESC}[38;5;220m%s${ESC}[0m%s${ESC}[38;5;129m│${ESC}[0m\n" "$left" "$banner_ver" "$right"
printf '%s\n' "$bot"

load_raw=$(cat /proc/loadavg)
l1=$(echo "$load_raw" | awk '{print $1}')
l5=$(echo "$load_raw" | awk '{print $2}')
l15=$(echo "$load_raw" | awk '{print $3}')

up=$(awk '{print int($1)}' /proc/uptime)
d=$((up / 86400)); h=$((up % 86400 / 3600)); m=$((up % 3600 / 60))

mem_total_kb=$(awk '/MemTotal/{print $2}' /proc/meminfo)
mem_avail_kb=$(awk '/MemAvailable/{print $2}' /proc/meminfo)
mem_total_mb=$((mem_total_kb / 1024))
mem_pct=$(( (mem_total_kb - mem_avail_kb) * 100 / mem_total_kb ))

root_line=$(df / | awk 'NR==2')
root_pct=$(echo "$root_line" | awk '{print $5}')
root_pct_num=${root_pct%\%}
root_size_mb=$(( $(echo "$root_line" | awk '{print $2}') / 1024 ))

lan_ip=$(ip addr show br-lan 2>/dev/null | awk '/inet /{split($2,a,"/");print a[1];exit}')

cpu_model=$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2 | sed 's/^ *//')
cpu_cores=$(grep -c '^processor' /proc/cpuinfo)

pct_color() {
    n=$1
    if [ "$n" -gt 80 ]; then printf '%s' "${ESC}[38;5;196m"
    elif [ "$n" -ge 30 ]; then printf '%s' "${ESC}[38;5;220m"
    else printf '%s' "${ESC}[38;5;118m"
    fi
}

load_color() {
    awk -v l="$1" -v c="$cpu_cores" 'BEGIN {
        r = l / c
        if (r < 0.5)      print "\033[38;5;118m"
        else if (r < 0.8) print "\033[38;5;154m"
        else if (r < 1.0) print "\033[38;5;220m"
        else if (r < 1.5) print "\033[38;5;208m"
        else              print "\033[38;5;196m"
    }'
}

if [ "$d" -gt 0 ]; then
    up_fmt="${ESC}[38;5;202m${d}${dim} 天 ${ESC}[38;5;214m${h}${dim} 小时 ${ESC}[38;5;220m${m}${dim} 分钟"
else
    up_fmt="${ESC}[38;5;214m${h}${dim} 小时 ${ESC}[38;5;220m${m}${dim} 分钟"
fi

cpu_part="$cpu_model"; cpu_freq=""
case "$cpu_model" in
    *"@"*) cpu_part=${cpu_model%%@*}; cpu_freq="@${cpu_model#*@}" ;;
esac
cpu_fmt="${v}${cpu_part}${ESC}[38;5;208m${cpu_freq}${ESC}[38;5;209m x ${cpu_cores}${dim}C"

load_fmt="$(load_color "$l1")${l1}${r} $(load_color "$l5")${l5}${r} $(load_color "$l15")${l15}${r}"

pad() {
    s="$1"; n=${#s}; c=0
    while [ "$n" -lt 16 ]; do c=$((c + 1)); n=$((n + 1)); done
    printf '%*s' "$c" ''
}

mem_p="${mem_pct}%"
mem_rest=" of ${mem_total_mb}MB"
root_p="${root_pct}"
root_rest=" of ${root_size_mb}MB"

printf "${g}系统负载：%s%s${g}运行时间：%s${r}\n" \
    "$load_fmt" "$(pad "${l1} ${l5} ${l15}")" "$up_fmt"
printf "${g}内存已用：$(pct_color "$mem_pct")%s${dim}%s%s${g}IP  地址：${v}%s${r}\n" \
    "$mem_p" "$mem_rest" "$(pad "${mem_p}${mem_rest}")" "$lan_ip"
printf "${g}系统存储：$(pct_color "$root_pct_num")%s${dim}%s%s${g}CPU 信息：%s${r}\n\n" \
    "$root_p" "$root_rest" "$(pad "${root_p}${root_rest}")" "$cpu_fmt"

export PS1='\[\033[31m\]\u\[\033[33m\]@\[\033[38;5;118m\]\h\[\033[0m ~ \]# '