#!/usr/bin/env bash
# ============================================================================
#  System Health Check — Bash Edition
#  Cross-platform (Linux / macOS) system health monitoring script.
#
#  Usage:
#      chmod +x health_check.sh
#      ./health_check.sh
#      ./health_check.sh --output report.txt
# ============================================================================

set -euo pipefail

# ── Thresholds ──────────────────────────────────────────────────────────────
CPU_THRESHOLD=85
MEM_THRESHOLD=85
DISK_THRESHOLD=90
SWAP_THRESHOLD=80

# ── Config ──────────────────────────────────────────────────────────────────
OUTPUT_FILE=""
WIDTH=70

while [[ $# -gt 0 ]]; do
    case "$1" in
        --output|-o) OUTPUT_FILE="$2"; shift 2 ;;
        --help|-h)
            echo "Usage: $0 [--output FILE]"
            exit 0
            ;;
        *) echo "Unknown option: $1"; exit 1 ;;
    esac
done

# ── Helpers ─────────────────────────────────────────────────────────────────
separator() {
    printf '%*s\n' "$WIDTH" '' | tr ' ' '─'
}

header() {
    echo ""
    separator
    printf "  %s\n" "$1"
    separator
}

row() {
    printf "    %-28s %s\n" "$1" "$2"
}

status_icon() {
    local value=$1
    local threshold=$2
    local warn_at=$(( threshold * 75 / 100 ))
    if (( value >= threshold )); then
        echo "[WARN]"
    elif (( value >= warn_at )); then
        echo "[OK  ]"
    else
        echo "[GOOD]"
    fi
}

bytes_to_human() {
    local bytes=$1
    if (( bytes >= 1099511627776 )); then
        echo "$(awk "BEGIN {printf \"%.2f TB\", $bytes/1099511627776}")"
    elif (( bytes >= 1073741824 )); then
        echo "$(awk "BEGIN {printf \"%.2f GB\", $bytes/1073741824}")"
    elif (( bytes >= 1048576 )); then
        echo "$(awk "BEGIN {printf \"%.2f MB\", $bytes/1048576}")"
    elif (( bytes >= 1024 )); then
        echo "$(awk "BEGIN {printf \"%.2f KB\", $bytes/1024}")"
    else
        echo "${bytes} B"
    fi
}

detect_os() {
    case "$(uname -s)" in
        Linux*)  echo "Linux" ;;
        Darwin*) echo "macOS" ;;
        *)       echo "Unknown" ;;
    esac
}

WARNINGS=()

# ── Report Generation ───────────────────────────────────────────────────────
generate_report() {
    local OS
    OS=$(detect_os)
    local NOW
    NOW=$(date '+%Y-%m-%d %H:%M:%S')

    printf '%*s\n' "$WIDTH" '' | tr ' ' '='
    printf "%*s\n" $(( (WIDTH + 26) / 2 )) "SYSTEM HEALTH CHECK REPORT"
    printf "%*s\n" $(( (WIDTH + ${#NOW} + 11) / 2 )) "Generated: $NOW"
    printf '%*s\n' "$WIDTH" '' | tr ' ' '='

    # ── System Info ─────────────────────────────────────────────────────
    header "SYSTEM INFORMATION"
    row "Hostname:" "$(hostname)"
    row "OS:" "$(uname -s) $(uname -r)"
    row "Architecture:" "$(uname -m)"

    if [[ "$OS" == "Linux" ]]; then
        if command -v lscpu &>/dev/null; then
            row "Processor:" "$(lscpu | awk -F: '/Model name/ {gsub(/^[ \t]+/, "", $2); print $2; exit}')"
        fi
        local boot_time
        boot_time=$(uptime -s 2>/dev/null || echo "N/A")
        row "Boot Time:" "$boot_time"
    elif [[ "$OS" == "macOS" ]]; then
        row "Processor:" "$(sysctl -n machdep.cpu.brand_string 2>/dev/null || echo 'N/A')"
        local boot_epoch
        boot_epoch=$(sysctl -n kern.boottime 2>/dev/null | awk '{print $4}' | tr -d ',')
        if [[ -n "$boot_epoch" ]]; then
            row "Boot Time:" "$(date -r "$boot_epoch" '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo 'N/A')"
        fi
    fi
    row "Uptime:" "$(uptime | sed 's/.*up //' | sed 's/,.*load.*//' | xargs)"

    # ── CPU ─────────────────────────────────────────────────────────────
    header "CPU"
    if [[ "$OS" == "Linux" ]]; then
        local cores
        cores=$(nproc 2>/dev/null || echo "N/A")
        row "Logical Cores:" "$cores"

        # Get CPU usage from /proc/stat (1-second sample)
        local cpu1 cpu2 idle1 idle2 total1 total2
        read -r _ cpu1 _ _ idle1 _ < <(head -1 /proc/stat)
        sleep 1
        read -r _ cpu2 _ _ idle2 _ < <(head -1 /proc/stat)
        total1=$((cpu1 + idle1))
        total2=$((cpu2 + idle2))
        local cpu_pct=0
        if (( total2 - total1 > 0 )); then
            cpu_pct=$(( 100 * ( (cpu2 - cpu1) - (idle2 - idle1) ) * 100 / ( (total2 - total1) * 100 ) ))
        fi
        # Simpler fallback using top
        if (( cpu_pct == 0 )); then
            cpu_pct=$(top -bn1 | awk '/Cpu\(s\)/ {print int(100 - $8)}' 2>/dev/null || echo "0")
        fi
        local cpu_status
        cpu_status=$(status_icon "$cpu_pct" "$CPU_THRESHOLD")
        row "Total Usage:" "${cpu_pct}%  ${cpu_status}"

    elif [[ "$OS" == "macOS" ]]; then
        local cores
        cores=$(sysctl -n hw.logicalcpu 2>/dev/null || echo "N/A")
        row "Logical Cores:" "$cores"
        local cpu_pct
        cpu_pct=$(ps -A -o %cpu | awk '{s+=$1} END {printf "%.0f", s/'"$cores"'}' 2>/dev/null || echo "0")
        local cpu_status
        cpu_status=$(status_icon "$cpu_pct" "$CPU_THRESHOLD")
        row "Total Usage:" "${cpu_pct}%  ${cpu_status}"
    fi

    # ── Memory ──────────────────────────────────────────────────────────
    header "MEMORY"
    if [[ "$OS" == "Linux" ]]; then
        local mem_total mem_avail mem_used mem_pct
        mem_total=$(awk '/MemTotal/ {print $2 * 1024}' /proc/meminfo)
        mem_avail=$(awk '/MemAvailable/ {print $2 * 1024}' /proc/meminfo)
        mem_used=$((mem_total - mem_avail))
        mem_pct=$((mem_used * 100 / mem_total))

        local mem_status
        mem_status=$(status_icon "$mem_pct" "$MEM_THRESHOLD")
        row "Total:" "$(bytes_to_human "$mem_total")"
        row "Used:" "$(bytes_to_human "$mem_used")  (${mem_pct}%)  ${mem_status}"
        row "Available:" "$(bytes_to_human "$mem_avail")"

        if (( mem_pct >= MEM_THRESHOLD )); then
            WARNINGS+=("Memory usage is at ${mem_pct}% (threshold: ${MEM_THRESHOLD}%)")
        fi

        # Swap
        local swap_total swap_used swap_pct
        swap_total=$(awk '/SwapTotal/ {print $2 * 1024}' /proc/meminfo)
        swap_used=$(awk '/SwapFree/ {print $2 * 1024}' /proc/meminfo)
        swap_used=$((swap_total - swap_used))
        swap_pct=0
        if (( swap_total > 0 )); then
            swap_pct=$((swap_used * 100 / swap_total))
        fi
        local swap_status
        swap_status=$(status_icon "$swap_pct" "$SWAP_THRESHOLD")
        row "Swap Total:" "$(bytes_to_human "$swap_total")"
        row "Swap Used:" "$(bytes_to_human "$swap_used")  (${swap_pct}%)  ${swap_status}"

    elif [[ "$OS" == "macOS" ]]; then
        local mem_total
        mem_total=$(sysctl -n hw.memsize 2>/dev/null)
        row "Total:" "$(bytes_to_human "$mem_total")"
        # macOS memory details via vm_stat
        local page_size free_pages
        page_size=$(vm_stat | awk '/page size/ {print $8}' | tr -d '.')
        free_pages=$(vm_stat | awk '/Pages free/ {print $3}' | tr -d '.')
        local mem_free=$((free_pages * page_size))
        local mem_used=$((mem_total - mem_free))
        local mem_pct=$((mem_used * 100 / mem_total))
        local mem_status
        mem_status=$(status_icon "$mem_pct" "$MEM_THRESHOLD")
        row "Used:" "$(bytes_to_human "$mem_used")  (${mem_pct}%)  ${mem_status}"
        row "Free:" "$(bytes_to_human "$mem_free")"
    fi

    # ── Disk ────────────────────────────────────────────────────────────
    header "DISK USAGE"
    while IFS= read -r line; do
        local fs mount size used avail pct_raw pct_num
        fs=$(echo "$line" | awk '{print $1}')
        size=$(echo "$line" | awk '{print $2}')
        used=$(echo "$line" | awk '{print $3}')
        avail=$(echo "$line" | awk '{print $4}')
        pct_raw=$(echo "$line" | awk '{print $5}')
        mount=$(echo "$line" | awk '{print $6}')
        pct_num=${pct_raw%\%}

        local disk_status
        disk_status=$(status_icon "$pct_num" "$DISK_THRESHOLD")
        row "Mount:" "$mount  ($fs)"
        row "  Size:" "${size}  |  Used: ${used}  |  Free: ${avail}"
        row "  Usage:" "${pct_raw}  ${disk_status}"
        echo ""

        if (( pct_num >= DISK_THRESHOLD )); then
            WARNINGS+=("Disk ${mount} is at ${pct_raw} (threshold: ${DISK_THRESHOLD}%)")
        fi
    done < <(df -h 2>/dev/null | awk 'NR>1 && $1 !~ /^(tmpfs|devtmpfs|overlay|shm)/ {print $1, $2, $3, $4, $5, $6}')

    # ── Network ─────────────────────────────────────────────────────────
    header "NETWORK INTERFACES"
    if [[ "$OS" == "Linux" ]]; then
        for iface in /sys/class/net/*; do
            local name state ip_addr
            name=$(basename "$iface")
            state=$(cat "$iface/operstate" 2>/dev/null || echo "unknown")
            ip_addr=$(ip -4 addr show "$name" 2>/dev/null | awk '/inet / {print $2}' | head -1)
            row "Interface:" "${name}  [${state^^}]"
            if [[ -n "$ip_addr" ]]; then
                row "  IPv4:" "$ip_addr"
            fi
        done
    elif [[ "$OS" == "macOS" ]]; then
        for iface in $(ifconfig -l 2>/dev/null); do
            local ip_addr
            ip_addr=$(ifconfig "$iface" 2>/dev/null | awk '/inet / {print $2}' | head -1)
            local state="UP"
            if ! ifconfig "$iface" 2>/dev/null | grep -q "status: active"; then
                state="DOWN"
            fi
            row "Interface:" "${iface}  [${state}]"
            if [[ -n "$ip_addr" ]]; then
                row "  IPv4:" "$ip_addr"
            fi
        done
    fi

    # ── Top Processes ───────────────────────────────────────────────────
    header "TOP 5 PROCESSES (by CPU)"
    ps aux --sort=-%cpu 2>/dev/null | head -6 | tail -5 | awk '{printf "    PID %-8s %-25s CPU: %s%%\n", $2, $11, $3}' 2>/dev/null || \
    ps aux -r 2>/dev/null | head -6 | tail -5 | awk '{printf "    PID %-8s %-25s CPU: %s%%\n", $2, $11, $3}'

    echo ""
    separator
    echo "  TOP 5 PROCESSES (by Memory)"
    separator
    ps aux --sort=-%mem 2>/dev/null | head -6 | tail -5 | awk '{printf "    PID %-8s %-25s MEM: %s%%\n", $2, $11, $4}' 2>/dev/null || \
    ps aux -m 2>/dev/null | head -6 | tail -5 | awk '{printf "    PID %-8s %-25s MEM: %s%%\n", $2, $11, $4}'

    # ── Summary ─────────────────────────────────────────────────────────
    header "SUMMARY"
    if (( ${#WARNINGS[@]} > 0 )); then
        for w in "${WARNINGS[@]}"; do
            row "[!] WARNING:" "$w"
        done
    else
        row "Status:" "All systems within normal thresholds."
    fi

    echo ""
    printf '%*s\n' "$WIDTH" '' | tr ' ' '='
    printf "%*s\n" $(( (WIDTH + 13) / 2 )) "End of Report"
    printf '%*s\n' "$WIDTH" '' | tr ' ' '='
}

# ── Main ────────────────────────────────────────────────────────────────────
if [[ -n "$OUTPUT_FILE" ]]; then
    generate_report > "$OUTPUT_FILE"
    echo "Report saved to: $OUTPUT_FILE"
else
    generate_report
fi
