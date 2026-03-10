#!/usr/bin/env python3
"""
System Health Check Tool
Cross-platform system health monitoring script for IT support engineers.
Checks CPU, memory, disk, network, and system info, then outputs a clean report.

Usage:
    python health_check.py
    python health_check.py --json
    python health_check.py --output report.txt
"""

import platform
import psutil
import socket
import datetime
import argparse
import json
import sys
import shutil


# ── Thresholds ────────────────────────────────────────────────────────────────
THRESHOLDS = {
    "cpu_percent": 85,
    "memory_percent": 85,
    "disk_percent": 90,
    "swap_percent": 80,
}


# ── Helpers ───────────────────────────────────────────────────────────────────
def bytes_to_human(n):
    """Convert bytes to a human-readable string."""
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if abs(n) < 1024:
            return f"{n:.2f} {unit}"
        n /= 1024
    return f"{n:.2f} PB"


def status_icon(value, threshold):
    """Return a status indicator based on threshold comparison."""
    if value >= threshold:
        return "[WARN]"
    elif value >= threshold * 0.75:
        return "[OK  ]"
    else:
        return "[GOOD]"


def seconds_to_uptime(seconds):
    """Convert seconds to a human-readable uptime string."""
    days = int(seconds // 86400)
    hours = int((seconds % 86400) // 3600)
    minutes = int((seconds % 3600) // 60)
    parts = []
    if days > 0:
        parts.append(f"{days}d")
    if hours > 0:
        parts.append(f"{hours}h")
    parts.append(f"{minutes}m")
    return " ".join(parts)


# ── Data Collection ───────────────────────────────────────────────────────────
def get_system_info():
    """Collect general system information."""
    boot_time = datetime.datetime.fromtimestamp(psutil.boot_time())
    uptime_seconds = (datetime.datetime.now() - boot_time).total_seconds()

    return {
        "hostname": socket.gethostname(),
        "os": f"{platform.system()} {platform.release()}",
        "os_version": platform.version(),
        "architecture": platform.machine(),
        "processor": platform.processor() or "N/A",
        "python_version": platform.python_version(),
        "boot_time": boot_time.strftime("%Y-%m-%d %H:%M:%S"),
        "uptime": seconds_to_uptime(uptime_seconds),
    }


def get_cpu_info():
    """Collect CPU usage information."""
    cpu_percent = psutil.cpu_percent(interval=1)
    per_cpu = psutil.cpu_percent(interval=0.5, percpu=True)
    freq = psutil.cpu_freq()

    return {
        "physical_cores": psutil.cpu_count(logical=False) or "N/A",
        "logical_cores": psutil.cpu_count(logical=True),
        "current_frequency_mhz": round(freq.current, 2) if freq else "N/A",
        "max_frequency_mhz": round(freq.max, 2) if freq and freq.max else "N/A",
        "total_usage_percent": cpu_percent,
        "per_core_percent": per_cpu,
        "status": status_icon(cpu_percent, THRESHOLDS["cpu_percent"]),
    }


def get_memory_info():
    """Collect memory and swap usage information."""
    mem = psutil.virtual_memory()
    swap = psutil.swap_memory()

    return {
        "total": bytes_to_human(mem.total),
        "available": bytes_to_human(mem.available),
        "used": bytes_to_human(mem.used),
        "percent": mem.percent,
        "status": status_icon(mem.percent, THRESHOLDS["memory_percent"]),
        "swap_total": bytes_to_human(swap.total),
        "swap_used": bytes_to_human(swap.used),
        "swap_percent": swap.percent,
        "swap_status": status_icon(swap.percent, THRESHOLDS["swap_percent"]),
    }


def get_disk_info():
    """Collect disk usage information for all mounted partitions."""
    disks = []
    for partition in psutil.disk_partitions(all=False):
        try:
            usage = psutil.disk_usage(partition.mountpoint)
            disks.append({
                "device": partition.device,
                "mountpoint": partition.mountpoint,
                "filesystem": partition.fstype,
                "total": bytes_to_human(usage.total),
                "used": bytes_to_human(usage.used),
                "free": bytes_to_human(usage.free),
                "percent": usage.percent,
                "status": status_icon(usage.percent, THRESHOLDS["disk_percent"]),
            })
        except (PermissionError, OSError):
            continue
    return disks


def get_network_info():
    """Collect network interface information."""
    interfaces = []
    addrs = psutil.net_if_addrs()
    stats = psutil.net_if_stats()

    for iface, addr_list in addrs.items():
        iface_info = {
            "name": iface,
            "is_up": stats[iface].isup if iface in stats else False,
            "speed_mbps": stats[iface].speed if iface in stats else 0,
            "ipv4": None,
            "ipv6": None,
            "mac": None,
        }
        for addr in addr_list:
            if addr.family == socket.AF_INET:
                iface_info["ipv4"] = addr.address
            elif addr.family == socket.AF_INET6:
                iface_info["ipv6"] = addr.address
            elif addr.family == psutil.AF_LINK:
                iface_info["mac"] = addr.address
        interfaces.append(iface_info)

    return interfaces


def get_top_processes(count=5):
    """Get the top processes by CPU and memory usage."""
    procs = []
    for p in psutil.process_iter(["pid", "name", "cpu_percent", "memory_percent"]):
        try:
            info = p.info
            procs.append(info)
        except (psutil.NoSuchProcess, psutil.AccessDenied):
            continue

    by_cpu = sorted(procs, key=lambda x: x.get("cpu_percent", 0) or 0, reverse=True)[:count]
    by_mem = sorted(procs, key=lambda x: x.get("memory_percent", 0) or 0, reverse=True)[:count]

    return {"by_cpu": by_cpu, "by_mem": by_mem}


# ── Report Formatting ─────────────────────────────────────────────────────────
def build_report(data):
    """Build a formatted plain-text report from collected data."""
    width = 70
    lines = []

    def section(title):
        lines.append("")
        lines.append(f"{'─' * width}")
        lines.append(f"  {title}")
        lines.append(f"{'─' * width}")

    def row(label, value, indent=4):
        lines.append(f"{' ' * indent}{label:<28} {value}")

    # Header
    lines.append("=" * width)
    lines.append(f"{'SYSTEM HEALTH CHECK REPORT':^{width}}")
    lines.append(f"{'Generated: ' + datetime.datetime.now().strftime('%Y-%m-%d %H:%M:%S'):^{width}}")
    lines.append("=" * width)

    # System Info
    section("SYSTEM INFORMATION")
    sys_info = data["system"]
    row("Hostname:", sys_info["hostname"])
    row("OS:", sys_info["os"])
    row("Architecture:", sys_info["architecture"])
    row("Processor:", sys_info["processor"])
    row("Uptime:", sys_info["uptime"])
    row("Boot Time:", sys_info["boot_time"])

    # CPU
    section("CPU")
    cpu = data["cpu"]
    row("Physical Cores:", str(cpu["physical_cores"]))
    row("Logical Cores:", str(cpu["logical_cores"]))
    row("Frequency:", f"{cpu['current_frequency_mhz']} MHz")
    row("Total Usage:", f"{cpu['total_usage_percent']}%  {cpu['status']}")
    if len(cpu["per_core_percent"]) <= 16:
        core_str = "  ".join(f"{p}%" for p in cpu["per_core_percent"])
        row("Per-Core Usage:", core_str)

    # Memory
    section("MEMORY")
    mem = data["memory"]
    row("Total:", mem["total"])
    row("Used:", f"{mem['used']}  ({mem['percent']}%)  {mem['status']}")
    row("Available:", mem["available"])
    row("Swap Total:", mem["swap_total"])
    row("Swap Used:", f"{mem['swap_used']}  ({mem['swap_percent']}%)  {mem['swap_status']}")

    # Disk
    section("DISK USAGE")
    for d in data["disks"]:
        row("Device:", f"{d['device']}  →  {d['mountpoint']}")
        row("  Filesystem:", d["filesystem"])
        row("  Size:", f"{d['total']}  |  Used: {d['used']}  |  Free: {d['free']}")
        row("  Usage:", f"{d['percent']}%  {d['status']}")
        lines.append("")

    # Network
    section("NETWORK INTERFACES")
    for iface in data["network"]:
        state = "UP" if iface["is_up"] else "DOWN"
        row("Interface:", f"{iface['name']}  [{state}]")
        if iface["ipv4"]:
            row("  IPv4:", iface["ipv4"])
        if iface["mac"]:
            row("  MAC:", iface["mac"])
        if iface["speed_mbps"]:
            row("  Speed:", f"{iface['speed_mbps']} Mbps")
        lines.append("")

    # Top Processes
    section("TOP PROCESSES (by CPU)")
    for p in data["processes"]["by_cpu"]:
        cpu_val = p.get("cpu_percent", 0) or 0
        row(f"PID {p['pid']}:", f"{p['name']:<25} CPU: {cpu_val:.1f}%")

    lines.append("")
    lines.append(f"{'─' * width}")
    lines.append("  TOP PROCESSES (by Memory)")
    lines.append(f"{'─' * width}")
    for p in data["processes"]["by_mem"]:
        mem_val = p.get("memory_percent", 0) or 0
        row(f"PID {p['pid']}:", f"{p['name']:<25} MEM: {mem_val:.1f}%")

    # Warnings summary
    warnings = []
    if data["cpu"]["total_usage_percent"] >= THRESHOLDS["cpu_percent"]:
        warnings.append(f"CPU usage is at {data['cpu']['total_usage_percent']}% (threshold: {THRESHOLDS['cpu_percent']}%)")
    if data["memory"]["percent"] >= THRESHOLDS["memory_percent"]:
        warnings.append(f"Memory usage is at {data['memory']['percent']}% (threshold: {THRESHOLDS['memory_percent']}%)")
    for d in data["disks"]:
        if d["percent"] >= THRESHOLDS["disk_percent"]:
            warnings.append(f"Disk {d['mountpoint']} is at {d['percent']}% (threshold: {THRESHOLDS['disk_percent']}%)")

    section("SUMMARY")
    if warnings:
        for w in warnings:
            row("[!] WARNING:", w)
    else:
        row("Status:", "All systems within normal thresholds.")

    lines.append("")
    lines.append("=" * width)
    lines.append(f"{'End of Report':^{width}}")
    lines.append("=" * width)

    return "\n".join(lines)


# ── Main ──────────────────────────────────────────────────────────────────────
def main():
    parser = argparse.ArgumentParser(description="System Health Check Tool")
    parser.add_argument("--json", action="store_true", help="Output results as JSON")
    parser.add_argument("--output", "-o", type=str, help="Save report to a file")
    parser.add_argument("--no-color", action="store_true", help="Disable status icons")
    args = parser.parse_args()

    # Collect all data
    data = {
        "timestamp": datetime.datetime.now().isoformat(),
        "system": get_system_info(),
        "cpu": get_cpu_info(),
        "memory": get_memory_info(),
        "disks": get_disk_info(),
        "network": get_network_info(),
        "processes": get_top_processes(),
    }

    # Output
    if args.json:
        output = json.dumps(data, indent=2, default=str)
    else:
        output = build_report(data)

    if args.output:
        with open(args.output, "w") as f:
            f.write(output)
        print(f"Report saved to: {args.output}")
    else:
        print(output)


if __name__ == "__main__":
    main()
