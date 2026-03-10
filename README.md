# System Health Check

A cross-platform system health monitoring toolkit for IT support engineers. Run quick diagnostics on any machine using Python, Bash, or PowerShell — no agents or installs required.

## What It Checks

| Category | Details |
|----------|---------|
| **System** | Hostname, OS, architecture, uptime, boot time |
| **CPU** | Core count, frequency, usage percentage |
| **Memory** | Total/used/available RAM, swap/page file usage |
| **Disk** | Per-partition usage, filesystem type, free space |
| **Network** | Interface status, IPv4/IPv6 addresses, link speed |
| **Processes** | Top 5 by CPU and memory consumption |
| **Services** | Critical Windows service status *(PowerShell only)* |

Each metric is compared against configurable thresholds and flagged as `[GOOD]`, `[OK]`, or `[WARN]`.

## Quick Start

### Python (Linux, macOS, Windows)

```bash
pip install psutil
python scripts/health_check.py
```

### Bash (Linux, macOS)

```bash
chmod +x scripts/health_check.sh
./scripts/health_check.sh
```

### PowerShell (Windows)

```powershell
.\scripts\health_check.ps1
```

## Usage Options

### Python

```bash
# Standard report
python scripts/health_check.py

# JSON output (for automation / piping)
python scripts/health_check.py --json

# Save to file
python scripts/health_check.py --output report.txt

# JSON to file
python scripts/health_check.py --json --output report.json
```

### Bash

```bash
# Standard report
./scripts/health_check.sh

# Save to file
./scripts/health_check.sh --output report.txt
```

### PowerShell

```powershell
# Standard report
.\scripts\health_check.ps1

# JSON output
.\scripts\health_check.ps1 -JsonOutput

# Save to file
.\scripts\health_check.ps1 -OutputFile "report.txt"
```

## Sample Output

```
======================================================================
               SYSTEM HEALTH CHECK REPORT
             Generated: 2025-03-15 14:32:07
======================================================================

──────────────────────────────────────────────────────────────────────
  SYSTEM INFORMATION
──────────────────────────────────────────────────────────────────────
    Hostname:                    WORKSTATION-042
    OS:                          Windows 10 10.0.19045
    Architecture:                64-bit
    Uptime:                      3d 7h 22m

──────────────────────────────────────────────────────────────────────
  CPU
──────────────────────────────────────────────────────────────────────
    Logical Cores:               8
    Total Usage:                 23%  [GOOD]

──────────────────────────────────────────────────────────────────────
  MEMORY
──────────────────────────────────────────────────────────────────────
    Total:                       16.00 GB
    Used:                        9.41 GB  (59%)  [OK  ]
    Available:                   6.59 GB

──────────────────────────────────────────────────────────────────────
  DISK USAGE
──────────────────────────────────────────────────────────────────────
    Drive:                       C: (System) [NTFS]
      Size:                      476.94 GB  |  Used: 203.11 GB  |  Free: 273.83 GB
      Usage:                     43%  [GOOD]

──────────────────────────────────────────────────────────────────────
  SUMMARY
──────────────────────────────────────────────────────────────────────
    Status:                      All systems within normal thresholds.
======================================================================
```

## Customizing Thresholds

Each script has configurable thresholds at the top of the file:

| Metric | Default | Description |
|--------|---------|-------------|
| CPU | 85% | Total CPU usage warning level |
| Memory | 85% | RAM usage warning level |
| Disk | 90% | Per-partition disk usage warning |
| Swap | 80% | Swap/page file usage *(Python & Bash)* |

Edit the threshold values in whichever script you use to match your environment's needs.

## Project Structure

```
system-health-check/
├── scripts/
│   ├── health_check.py       # Python — cross-platform
│   ├── health_check.sh       # Bash — Linux / macOS
│   └── health_check.ps1      # PowerShell — Windows
├── samples/
│   └── sample_output.txt     # Example report output
├── LICENSE
└── README.md
```

## Requirements

| Script | Requirements |
|--------|-------------|
| Python | Python 3.6+, `psutil` (`pip install psutil`) |
| Bash | Bash 4+, standard Unix utilities (`df`, `awk`, `ps`, `top`) |
| PowerShell | PowerShell 5.1+ / PowerShell Core 7+, WMI/CIM access |

## Use Cases

- **Quick triage** — Run on a user's machine during a support call to get an instant snapshot
- **Scheduled monitoring** — Cron/Task Scheduler for regular health reports
- **Onboarding audits** — Verify new machines meet baseline specs
- **Documentation** — Save reports to track system state over time
- **Automation** — Use `--json` output to feed into dashboards or alerting tools

## Contributing

This is a personal portfolio project, but suggestions and improvements are welcome! Feel free to open an issue or submit a PR.

## License

MIT License — see [LICENSE](LICENSE) for details.
