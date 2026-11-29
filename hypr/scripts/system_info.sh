#!/usr/bin/env bash

prev_file=/tmp/waybar-cpu-prev

read -r _ user nice system idle iowait irq softirq steal _ < /proc/stat

cpu=0
if [[ -f $prev_file ]]; then
    read -r puser pnice psystem pidle piowait pirq psoftirq psteal _ < "$prev_file"
    busy=$((user + nice + system + irq + softirq + steal))
    pbusy=$((puser + pnice + psystem + pirq + psoftirq + psteal))
    total=$((user + nice + system + idle + iowait + irq + softirq + steal))
    ptotal=$((puser + pnice + psystem + pidle + piowait + pirq + psoftirq + psteal))
    delta_total=$((total - ptotal))
    delta_busy=$((busy - pbusy))
    if (( delta_total > 0 )); then
        cpu=$((delta_busy * 100 / delta_total))
    fi
fi

printf '%s %s %s %s %s %s %s %s\n' "$user" "$nice" "$system" "$idle" "$iowait" "$irq" "$softirq" "$steal" > "$prev_file"

mem_total=$(awk '/MemTotal:/ {print $2}' /proc/meminfo)
mem_avail=$(awk '/MemAvailable:/ {print $2}' /proc/meminfo)
if [[ -z $mem_avail ]]; then
    mem_free=$(awk '/MemFree:/ {print $2}' /proc/meminfo)
    mem_buffers=$(awk '/Buffers:/ {print $2}' /proc/meminfo)
    mem_cached=$(awk '/Cached:/ {print $2}' /proc/meminfo)
    mem_avail=$((mem_free + mem_buffers + mem_cached))
fi
ram=$(((mem_total - mem_avail) * 100 / mem_total))

printf 'CPU %d%% | RAM %d%%\n' "$cpu" "$ram"
