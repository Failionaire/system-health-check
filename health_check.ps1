<#
.SYNOPSIS
    System Health Check — PowerShell Edition
.DESCRIPTION
    Windows system health monitoring script for IT support engineers.
    Checks CPU, memory, disk, network, services, and outputs a clean report.
.USAGE
    .\health_check.ps1
    .\health_check.ps1 -OutputFile "report.txt"
    .\health_check.ps1 -JsonOutput
#>

param(
    [string]$OutputFile = "",
    [switch]$JsonOutput
)

# ── Thresholds ──────────────────────────────────────────────────────────────
$Thresholds = @{
    CpuPercent    = 85
    MemoryPercent = 85
    DiskPercent   = 90
}

$Width = 70

# ── Helpers ─────────────────────────────────────────────────────────────────
function Get-StatusIcon {
    param([int]$Value, [int]$Threshold)
    if ($Value -ge $Threshold) { return "[WARN]" }
    elseif ($Value -ge ($Threshold * 0.75)) { return "[OK  ]" }
    else { return "[GOOD]" }
}

function Format-Bytes {
    param([long]$Bytes)
    if ($Bytes -ge 1TB) { return "{0:N2} TB" -f ($Bytes / 1TB) }
    if ($Bytes -ge 1GB) { return "{0:N2} GB" -f ($Bytes / 1GB) }
    if ($Bytes -ge 1MB) { return "{0:N2} MB" -f ($Bytes / 1MB) }
    if ($Bytes -ge 1KB) { return "{0:N2} KB" -f ($Bytes / 1KB) }
    return "$Bytes B"
}

function Write-Section {
    param([string]$Title)
    ""
    "─" * $Width
    "  $Title"
    "─" * $Width
}

function Write-Row {
    param([string]$Label, [string]$Value)
    "    {0,-28} {1}" -f $Label, $Value
}

# ── Data Collection ─────────────────────────────────────────────────────────
function Get-SystemData {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem
    $bios = Get-CimInstance -ClassName Win32_BIOS

    $uptime = (Get-Date) - $os.LastBootUpTime
    $uptimeStr = "{0}d {1}h {2}m" -f $uptime.Days, $uptime.Hours, $uptime.Minutes

    return @{
        Hostname     = $env:COMPUTERNAME
        OS           = "$($os.Caption) $($os.Version)"
        Architecture = $os.OSArchitecture
        Manufacturer = $cs.Manufacturer
        Model        = $cs.Model
        Serial       = $bios.SerialNumber
        BootTime     = $os.LastBootUpTime.ToString("yyyy-MM-dd HH:mm:ss")
        Uptime       = $uptimeStr
        Domain       = $cs.Domain
    }
}

function Get-CpuData {
    $cpu = Get-CimInstance -ClassName Win32_Processor | Select-Object -First 1
    $usage = [math]::Round((Get-CimInstance -ClassName Win32_Processor |
        Measure-Object -Property LoadPercentage -Average).Average, 0)

    return @{
        Name          = $cpu.Name.Trim()
        Cores         = $cpu.NumberOfCores
        LogicalCores  = $cpu.NumberOfLogicalProcessors
        MaxClockMHz   = $cpu.MaxClockSpeed
        UsagePercent  = $usage
        Status        = Get-StatusIcon -Value $usage -Threshold $Thresholds.CpuPercent
    }
}

function Get-MemoryData {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    $totalBytes = $os.TotalVisibleMemorySize * 1KB
    $freeBytes = $os.FreePhysicalMemory * 1KB
    $usedBytes = $totalBytes - $freeBytes
    $usedPct = [math]::Round(($usedBytes / $totalBytes) * 100, 0)

    # Page file (swap equivalent)
    $pageTotal = $os.SizeStoredInPagingFiles * 1KB
    $pageFree = $os.FreeSpaceInPagingFiles * 1KB
    $pageUsed = $pageTotal - $pageFree
    $pagePct = if ($pageTotal -gt 0) { [math]::Round(($pageUsed / $pageTotal) * 100, 0) } else { 0 }

    return @{
        Total       = Format-Bytes $totalBytes
        Used        = Format-Bytes $usedBytes
        Available   = Format-Bytes $freeBytes
        Percent     = $usedPct
        Status      = Get-StatusIcon -Value $usedPct -Threshold $Thresholds.MemoryPercent
        PageTotal   = Format-Bytes $pageTotal
        PageUsed    = Format-Bytes $pageUsed
        PagePercent = $pagePct
    }
}

function Get-DiskData {
    $disks = @()
    Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DriveType=3" | ForEach-Object {
        $usedBytes = $_.Size - $_.FreeSpace
        $pct = if ($_.Size -gt 0) { [math]::Round(($usedBytes / $_.Size) * 100, 0) } else { 0 }
        $disks += @{
            Drive   = $_.DeviceID
            Label   = $_.VolumeName
            FSType  = $_.FileSystem
            Total   = Format-Bytes $_.Size
            Used    = Format-Bytes $usedBytes
            Free    = Format-Bytes $_.FreeSpace
            Percent = $pct
            Status  = Get-StatusIcon -Value $pct -Threshold $Thresholds.DiskPercent
        }
    }
    return $disks
}

function Get-NetworkData {
    $interfaces = @()
    Get-NetAdapter -ErrorAction SilentlyContinue | ForEach-Object {
        $ip = (Get-NetIPAddress -InterfaceIndex $_.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Select-Object -First 1).IPAddress

        $interfaces += @{
            Name      = $_.Name
            Status    = $_.Status
            Speed     = if ($_.LinkSpeed) { $_.LinkSpeed } else { "N/A" }
            MAC       = $_.MacAddress
            IPv4      = if ($ip) { $ip } else { "N/A" }
        }
    }
    return $interfaces
}

function Get-TopProcesses {
    $byCpu = Get-Process | Sort-Object CPU -Descending |
        Select-Object -First 5 Id, ProcessName, @{N='CPU_Sec';E={[math]::Round($_.CPU, 1)}},
        @{N='Mem_MB';E={[math]::Round($_.WorkingSet64/1MB, 1)}}

    $byMem = Get-Process | Sort-Object WorkingSet64 -Descending |
        Select-Object -First 5 Id, ProcessName, @{N='CPU_Sec';E={[math]::Round($_.CPU, 1)}},
        @{N='Mem_MB';E={[math]::Round($_.WorkingSet64/1MB, 1)}}

    return @{ ByCpu = $byCpu; ByMem = $byMem }
}

function Get-ServiceStatus {
    $critical = @("wuauserv", "WinDefend", "Spooler", "Dnscache", "Dhcp", "EventLog", "RpcSs")
    $services = @()
    foreach ($svc in $critical) {
        $s = Get-Service -Name $svc -ErrorAction SilentlyContinue
        if ($s) {
            $services += @{
                Name        = $s.DisplayName
                ServiceName = $s.Name
                Status      = $s.Status.ToString()
            }
        }
    }
    return $services
}

function Get-PendingUpdates {
    try {
        $session = New-Object -ComObject Microsoft.Update.Session
        $searcher = $session.CreateUpdateSearcher()
        $results = $searcher.Search("IsInstalled=0")
        return $results.Updates.Count
    } catch {
        return "N/A"
    }
}

# ── Report Building ─────────────────────────────────────────────────────────
function Build-Report {
    $lines = @()
    $warnings = @()
    $now = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

    # Collect data
    $sysData = Get-SystemData
    $cpuData = Get-CpuData
    $memData = Get-MemoryData
    $diskData = Get-DiskData
    $netData = Get-NetworkData
    $procData = Get-TopProcesses
    $svcData = Get-ServiceStatus

    if ($JsonOutput) {
        $allData = @{
            Timestamp = $now
            System    = $sysData
            CPU       = $cpuData
            Memory    = $memData
            Disks     = $diskData
            Network   = $netData
            Processes = $procData
            Services  = $svcData
        }
        return ($allData | ConvertTo-Json -Depth 5)
    }

    # Header
    $lines += "=" * $Width
    $lines += "{0}" -f "SYSTEM HEALTH CHECK REPORT".PadLeft(($Width + 26) / 2).PadRight($Width)
    $lines += "{0}" -f "Generated: $now".PadLeft(($Width + 11 + $now.Length) / 2).PadRight($Width)
    $lines += "=" * $Width

    # System Info
    $lines += Write-Section "SYSTEM INFORMATION"
    $lines += Write-Row "Hostname:" $sysData.Hostname
    $lines += Write-Row "OS:" $sysData.OS
    $lines += Write-Row "Architecture:" $sysData.Architecture
    $lines += Write-Row "Manufacturer:" "$($sysData.Manufacturer) $($sysData.Model)"
    $lines += Write-Row "Domain:" $sysData.Domain
    $lines += Write-Row "Uptime:" $sysData.Uptime
    $lines += Write-Row "Boot Time:" $sysData.BootTime

    # CPU
    $lines += Write-Section "CPU"
    $lines += Write-Row "Processor:" $cpuData.Name
    $lines += Write-Row "Cores:" "$($cpuData.Cores) physical / $($cpuData.LogicalCores) logical"
    $lines += Write-Row "Max Frequency:" "$($cpuData.MaxClockMHz) MHz"
    $lines += Write-Row "Usage:" "$($cpuData.UsagePercent)%  $($cpuData.Status)"
    if ($cpuData.UsagePercent -ge $Thresholds.CpuPercent) {
        $warnings += "CPU usage is at $($cpuData.UsagePercent)% (threshold: $($Thresholds.CpuPercent)%)"
    }

    # Memory
    $lines += Write-Section "MEMORY"
    $lines += Write-Row "Total:" $memData.Total
    $lines += Write-Row "Used:" "$($memData.Used)  ($($memData.Percent)%)  $($memData.Status)"
    $lines += Write-Row "Available:" $memData.Available
    $lines += Write-Row "Page File Total:" $memData.PageTotal
    $lines += Write-Row "Page File Used:" "$($memData.PageUsed)  ($($memData.PagePercent)%)"
    if ($memData.Percent -ge $Thresholds.MemoryPercent) {
        $warnings += "Memory usage is at $($memData.Percent)% (threshold: $($Thresholds.MemoryPercent)%)"
    }

    # Disks
    $lines += Write-Section "DISK USAGE"
    foreach ($d in $diskData) {
        $label = if ($d.Label) { " ($($d.Label))" } else { "" }
        $lines += Write-Row "Drive:" "$($d.Drive)$label  [$($d.FSType)]"
        $lines += Write-Row "  Size:" "$($d.Total)  |  Used: $($d.Used)  |  Free: $($d.Free)"
        $lines += Write-Row "  Usage:" "$($d.Percent)%  $($d.Status)"
        $lines += ""
        if ($d.Percent -ge $Thresholds.DiskPercent) {
            $warnings += "Disk $($d.Drive) is at $($d.Percent)% (threshold: $($Thresholds.DiskPercent)%)"
        }
    }

    # Network
    $lines += Write-Section "NETWORK INTERFACES"
    foreach ($n in $netData) {
        $lines += Write-Row "Interface:" "$($n.Name)  [$($n.Status)]"
        $lines += Write-Row "  IPv4:" $n.IPv4
        $lines += Write-Row "  MAC:" $n.MAC
        $lines += Write-Row "  Speed:" $n.Speed
        $lines += ""
    }

    # Critical Services
    $lines += Write-Section "CRITICAL SERVICES"
    foreach ($s in $svcData) {
        $icon = if ($s.Status -eq "Running") { "[GOOD]" } else { "[WARN]" }
        $lines += Write-Row "$($s.Name):" "$($s.Status)  $icon"
        if ($s.Status -ne "Running") {
            $warnings += "Service '$($s.DisplayName)' is $($s.Status)"
        }
    }

    # Top Processes
    $lines += Write-Section "TOP 5 PROCESSES (by CPU Time)"
    foreach ($p in $procData.ByCpu) {
        $lines += Write-Row "PID $($p.Id):" "$($p.ProcessName.PadRight(25)) CPU: $($p.CPU_Sec)s"
    }
    $lines += ""
    $lines += "─" * $Width
    $lines += "  TOP 5 PROCESSES (by Memory)"
    $lines += "─" * $Width
    foreach ($p in $procData.ByMem) {
        $lines += Write-Row "PID $($p.Id):" "$($p.ProcessName.PadRight(25)) MEM: $($p.Mem_MB) MB"
    }

    # Summary
    $lines += Write-Section "SUMMARY"
    if ($warnings.Count -gt 0) {
        foreach ($w in $warnings) {
            $lines += Write-Row "[!] WARNING:" $w
        }
    } else {
        $lines += Write-Row "Status:" "All systems within normal thresholds."
    }

    $lines += ""
    $lines += "=" * $Width
    $lines += "End of Report".PadLeft(($Width + 13) / 2).PadRight($Width)
    $lines += "=" * $Width

    return ($lines -join "`n")
}

# ── Main ────────────────────────────────────────────────────────────────────
$report = Build-Report

if ($OutputFile) {
    $report | Out-File -FilePath $OutputFile -Encoding UTF8
    Write-Host "Report saved to: $OutputFile"
} else {
    Write-Output $report
}
