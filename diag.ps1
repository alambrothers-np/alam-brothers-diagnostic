 # ==============================================================================
#  ALAM BROTHERS - REAL-TIME LAPTOP HARDWARE DIAGNOSTIC TOOL v2.0
#  Mobile & Laptop Repair | Nehru Place, New Delhi
# ==============================================================================

$GitHubLogoUrl = "https://raw.githubusercontent.com/alambrothers-np/alam-brothers-diagnostic/main/logo.jpg"

$ErrorActionPreference = "SilentlyContinue"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

Write-Host ""
Write-Host "  ======================================================" -ForegroundColor Yellow
Write-Host "    ALAM BROTHERS - REAL-TIME HARDWARE DIAGNOSTIC TOOL" -ForegroundColor Green
Write-Host "    G-6, Manjusha Building No 57, Nehru Place, Delhi" -ForegroundColor Gray
Write-Host "  ======================================================" -ForegroundColor Yellow
Write-Host ""

# --- Admin Check ---
$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
$IsAdmin = $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $IsAdmin) {
    Write-Host "  [!] Tip: Best results (SMART wear, serials, sensor) ke liye PowerShell 'Run as Administrator' kholein." -ForegroundColor Yellow
}

# --- Helper Functions ---
function HtmlEnc([object]$v) {
    if ($null -eq $v) { return "" }
    return [System.Net.WebUtility]::HtmlEncode([string]$v)
}

function Clean-Serial([object]$val) {
    if ($null -eq $val) { return "" }
    $s = ([string]$val).Trim()
    if ([string]::IsNullOrWhiteSpace($s)) { return "" }
    $bad = '^(?i)(not available|none|n/?a|unknown|default string|to be filled.*|system serial number|0+|123456\d*|invalid|chassis serial.*|base\s*board serial.*|asset tag.*|unspecified|\.+|-+)$'
    if ($s -match $bad) { return "" }
    return $s
}

function First-Valid([object[]]$arr) {
    foreach ($x in $arr) {
        $c = Clean-Serial $x
        if ($c -ne "") { return $c }
    }
    return ""
}

function Get-LogoDataSrc {
    $scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
    foreach ($fname in @("logo.jpg", "logo.jpeg", "logo.png", "logo.webp")) {
        $p = Join-Path $scriptDir $fname
        if (Test-Path $p) {
            try {
                $ext = [System.IO.Path]::GetExtension($p).TrimStart('.').ToLower()
                if ($ext -eq 'jpg') { $ext = 'jpeg' }
                $b64 = [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($p))
                return "data:image/$ext;base64,$b64"
            } catch {}
        }
    }
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $wc = New-Object System.Net.WebClient
        $bytes = $wc.DownloadData($GitHubLogoUrl)
        if ($bytes -and $bytes.Length -gt 500) {
            $b64 = [Convert]::ToBase64String($bytes)
            $ext = if ($GitHubLogoUrl -match '\.png(\?|$)') { 'png' } elseif ($GitHubLogoUrl -match '\.webp(\?|$)') { 'webp' } else { 'jpeg' }
            return "data:image/$ext;base64,$b64"
        }
    } catch {}
    return $GitHubLogoUrl
}

$Issues = New-Object System.Collections.Generic.List[hashtable]
function Add-Issue([string]$sev, [string]$title, [string]$detail) {
    $Issues.Add(@{ Severity = $sev; Title = $title; Detail = $detail }) | Out-Null
}

if (-not $IsAdmin) {
    Add-Issue "info" "Limited Scan Mode (Non-Admin)" "Kuch hardware readings (SSD wear %, temp, deep serials) ke liye Administrator mode recommended hai."
}

# --- 1. SYSTEM & SERIAL NUMBERS ---
Write-Host "  [1/9] Reading System, BIOS & Serial Numbers..." -ForegroundColor Cyan
$cs      = Get-CimInstance Win32_ComputerSystem
$bios    = Get-CimInstance Win32_BIOS
$csp     = Get-CimInstance Win32_ComputerSystemProduct
$bb      = Get-CimInstance Win32_BaseBoard
$enc     = Get-CimInstance Win32_SystemEnclosure | Select-Object -First 1
$os      = Get-CimInstance Win32_OperatingSystem
$regBios = Get-ItemProperty "HKLM:\HARDWARE\DESCRIPTION\System\BIOS"

$Manufacturer = First-Valid @($cs.Manufacturer, $regBios.SystemManufacturer, $bios.Manufacturer)
if ($Manufacturer -eq "") { $Manufacturer = "Unknown" }

$Model = First-Valid @($cs.Model, $csp.Name, $regBios.SystemProductName, $csp.Version, $regBios.SystemFamily)
if ($Model -eq "") { $Model = "Not Reported by BIOS" }

$SysSerial = First-Valid @($bios.SerialNumber, $csp.IdentifyingNumber, $enc.SerialNumber, $regBios.SystemSerialNumber)
if ($SysSerial -eq "") {
    $SysSerialDisplay = "Blank / Not Programmed in BIOS"
    Add-Issue "warn" "BIOS Serial Number Missing" "BIOS/DMI se valid Serial Number nahi mila. Bottom sticker check karein (ya possible motherboard replacement / BIOS re-flash)."
} else {
    $SysSerialDisplay = $SysSerial
}

$MoboProduct = First-Valid @("$($bb.Manufacturer) $($bb.Product)".Trim(), $regBios.BaseBoardProduct)
if ($MoboProduct -eq "") { $MoboProduct = "Unknown" }

$MoboSerial = First-Valid @($bb.SerialNumber, $regBios.BaseBoardSerialNumber)
if ($MoboSerial -eq "") { $MoboSerial = "Not Programmed in BIOS" }

$BiosVer = First-Valid @($bios.SMBIOSBIOSVersion, $bios.Version)
if ($BiosVer -eq "") { $BiosVer = "Unknown" }
$BiosDate = if ($bios.ReleaseDate) { $bios.ReleaseDate.ToString("dd MMM yyyy") } else { "Unknown" }

$SystemUUID = if ($csp.UUID -and $csp.UUID -notmatch '^0+-0+|^F+-F+') { $csp.UUID } else { "Not Available" }

# --- 2. OS & WINDOWS ACTIVATION ---
Write-Host "  [2/9] Checking OS & Windows License..." -ForegroundColor Cyan
$OsName = if ($os.Caption) { $os.Caption.Trim() } else { "Windows" }
$OsBuild = if ($os.BuildNumber) { "Build $($os.BuildNumber)" } else { "" }
$OsArch  = if ($os.OSArchitecture) { $os.OSArchitecture } else { "" }

$licStatus = "Unknown"
$licChannel = "Unknown"
$licOk = $false
$lics = @(Get-CimInstance SoftwareLicensingProduct -Filter "ApplicationId='55c92734-d682-4d71-983e-d6ec3f16059f' AND PartialProductKey IS NOT NULL")
$activeLic = $lics | Where-Object { $_.LicenseStatus -eq 1 } | Select-Object -First 1
if (-not $activeLic) { $activeLic = $lics | Select-Object -First 1 }
if ($activeLic) {
    switch ([int]$activeLic.LicenseStatus) {
        1 { $licStatus = "Activated"; $licOk = $true }
        0 { $licStatus = "Unlicensed" }
        2 { $licStatus = "Grace Period" }
        5 { $licStatus = "Notification (Not Activated)" }
        default { $licStatus = "Not Activated (Code $($activeLic.LicenseStatus))" }
    }
    $desc = [string]$activeLic.Description
    if ($desc -match 'OEM') { $licChannel = "OEM" }
    elseif ($desc -match 'VOLUME_KMS') { $licChannel = "Volume (KMS)" }
    elseif ($desc -match 'VOLUME_MAK') { $licChannel = "Volume (MAK)" }
    elseif ($desc -match 'RETAIL') { $licChannel = "Retail / Digital" }
    else { $licChannel = "Standard" }
} else {
    $licStatus = "Not Activated"
}
if (-not $licOk) {
    Add-Issue "warn" "Windows Not Activated" "License status: $licStatus. Genuine activation check karein."
}

# --- 3. CPU, BENCHMARK & HONEST TEMP CHECK ---
Write-Host "  [3/9] Testing CPU & Thermal Sensor..." -ForegroundColor Cyan
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
$CpuName = if ($cpu.Name) { ($cpu.Name -replace '\s+', ' ').Trim() } else { "Unknown CPU" }
$CpuCores = [int]$cpu.NumberOfCores
$CpuThreads = [int]$cpu.NumberOfLogicalProcessors
$CpuClock = if ($cpu.MaxClockSpeed) { "$([math]::Round($cpu.MaxClockSpeed / 1000, 2)) GHz" } else { "Unknown" }
$CpuLoad = if ($null -ne $cpu.LoadPercentage) { "$($cpu.LoadPercentage)%" } else { "N/A" }
$CpuId = if ($cpu.ProcessorId) { $cpu.ProcessorId } else { "N/A" }
$CpuL2 = if ($cpu.L2CacheSize -ge 1024) { "$([math]::Round($cpu.L2CacheSize / 1024, 1)) MB" } elseif ($cpu.L2CacheSize) { "$($cpu.L2CacheSize) KB" } else { "N/A" }
$CpuL3 = if ($cpu.L3CacheSize -ge 1024) { "$([math]::Round($cpu.L3CacheSize / 1024, 1)) MB" } elseif ($cpu.L3CacheSize) { "$($cpu.L3CacheSize) KB" } else { "N/A" }
$VirtEnabled = if ($cpu.VirtualizationFirmwareEnabled -or $cs.HypervisorPresent) { "Enabled" } else { "Disabled / Unknown" }
$CpuSocket = if ($cpu.SocketDesignation) { $cpu.SocketDesignation } else { "N/A" }

function Read-AcpiTemp {
    try {
        $tz = Get-CimInstance -Namespace "root\wmi" -ClassName MSAcpi_ThermalZoneTemperature | Select-Object -First 1
        if ($tz -and $tz.CurrentTemperature) {
            $c = [math]::Round(([double]$tz.CurrentTemperature / 10.0) - 273.15, 1)
            if ($c -gt 5 -and $c -lt 125) { return $c }
        }
    } catch {}
    return $null
}

$TempBefore = Read-AcpiTemp
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$ops = 0
$jobs = @()
$stressWorkers = [math]::Min([math]::Max($CpuThreads - 1, 1), 4)
1..$stressWorkers | ForEach-Object {
    $jobs += Start-Job -ScriptBlock {
        $end = (Get-Date).AddSeconds(6)
        $x = 1.0001
        while ((Get-Date) -lt $end) { $x = [math]::Sqrt($x * 1.00023 + 0.5) }
    }
}
while ($sw.ElapsedMilliseconds -lt 1500) {
    $null = [math]::Sqrt($ops + 12345.67) * [math]::Sin($ops * 0.01)
    $ops++
}
$BenchOps = [math]::Round($ops / ($sw.ElapsedMilliseconds / 1000.0))
if ($jobs.Count -gt 0) {
    Wait-Job -Job $jobs -Timeout 8 | Out-Null
    Remove-Job -Job $jobs -Force | Out-Null
}
$TempAfter = Read-AcpiTemp

$TempNote = "Not Supported / Blocked"
$TempStatusColor = "#91ad60"
$TempBeforeStr = "N/A"
$TempAfterStr  = "N/A"
$TempDeltaStr  = "N/A"
$TempSensorStatic = $false
$TempHigh = $false

if ($null -ne $TempBefore -and $null -ne $TempAfter) {
    $TempBeforeStr = "$TempBefore °C"
    $TempAfterStr  = "$TempAfter °C"
    $delta = [math]::Round($TempAfter - $TempBefore, 1)
    $TempDeltaStr  = if ($delta -ge 0) { "+$delta °C" } else { "$delta °C" }
    if ($delta -eq 0 -and $TempBefore -eq $TempAfter) {
        $TempSensorStatic = $true
        $TempNote = "Sensor Static / Locked by OEM BIOS"
        $TempStatusColor = "#f4f79b"
    } elseif ($TempAfter -ge 92) {
        $TempHigh = $true
        $TempNote = "Overheating Alert! Fan/Paste check karein"
        $TempStatusColor = "#ef4444"
        Add-Issue "critical" "High CPU Temperature ($TempAfter °C)" "Load ke dauran CPU 92°C+ gaya. Cooling fan saaf karein aur thermal paste replace karein."
    } elseif ($TempAfter -ge 80) {
        $TempNote = "Warm Under Load (Monitor)"
        $TempStatusColor = "#f59e0b"
    } else {
        $TempNote = "Normal Cooling"
        $TempStatusColor = "#91ad60"
    }
} else {
    Add-Issue "info" "CPU Temp Sensor Unavailable" "Windows ACPI sensor read nahi hua (normal on many locked BIOSes). Exact temps ke liye HWInfo/LibreHardwareMonitor use karein."
}

$CpuPerf = 50
if ($CpuCores -ge 12) { $CpuPerf = 92 }
elseif ($CpuCores -ge 10) { $CpuPerf = 85 }
elseif ($CpuCores -ge 8) { $CpuPerf = 78 }
elseif ($CpuCores -ge 6) { $CpuPerf = 68 }
elseif ($CpuCores -ge 4) { $CpuPerf = 58 }
else { $CpuPerf = 35 }
if ($CpuName -match 'Ultra [79]|i[79]-1[234]\d{2}|Ryzen [79] [6789]') { $CpuPerf = [math]::Min(98, $CpuPerf + 10) }
elseif ($CpuName -match 'i5-1[1234]\d{2}|Ryzen 5 [5678]') { $CpuPerf = [math]::Min(88, $CpuPerf + 6) }
elseif ($CpuName -match 'i[357]-[234567]\d{2}') { $CpuPerf = [math]::Max(28, $CpuPerf - 14) }
elseif ($CpuName -match 'Celeron|Pentium|Athlon') { $CpuPerf = [math]::Min(32, $CpuPerf) }
$CpuTier = if ($CpuPerf -ge 82) { "High-End" } elseif ($CpuPerf -ge 60) { "Mainstream" } elseif ($CpuPerf -ge 42) { "Basic Office" } else { "Entry / Aged" }

# --- 4. MEMORY (RAM) ---
Write-Host "  [4/9] Scanning RAM Slots & Modules..." -ForegroundColor Cyan
$memArray = Get-CimInstance Win32_PhysicalMemoryArray | Where-Object { $_.Use -eq 3 } | Select-Object -First 1
if (-not $memArray) { $memArray = Get-CimInstance Win32_PhysicalMemoryArray | Select-Object -First 1 }
$memMods = @(Get-CimInstance Win32_PhysicalMemory | Where-Object { $_.Capacity -gt 0 })

$TotalRamBytes = ($memMods | Measure-Object -Property Capacity -Sum).Sum
if (-not $TotalRamBytes -or $TotalRamBytes -le 0) { $TotalRamBytes = [double]$cs.TotalPhysicalMemory }
$TotalRamGB = [math]::Round($TotalRamBytes / 1GB, 0)
$UsedSlots = $memMods.Count
$TotalSlots = if ($memArray -and $memArray.MemoryDevices -ge $UsedSlots) { [int]$memArray.MemoryDevices } else { $UsedSlots }

$MemTypeMap = @{ 20='DDR'; 21='DDR2'; 22='DDR2 FB-DIMM'; 24='DDR3'; 26='DDR4'; 27='LPDDR'; 28='LPDDR2'; 29='LPDDR3'; 30='LPDDR4'; 34='DDR5'; 35='LPDDR5' }
$RamType = "Unknown"
$RamSpeeds = @()
$RamModulesHtml = ""

foreach ($m in $memMods) {
    $gb = [math]::Round([double]$m.Capacity / 1GB, 1)
    $spd = if ($m.ConfiguredClockSpeed -gt 0) { $m.ConfiguredClockSpeed } elseif ($m.Speed -gt 0) { $m.Speed } else { 0 }
    if ($spd -gt 0) { $RamSpeeds += $spd }
    $tcode = if ($m.SMBIOSMemoryType -gt 0) { [int]$m.SMBIOSMemoryType } else { [int]$m.MemoryType }
    $tname = if ($MemTypeMap.ContainsKey($tcode)) { $MemTypeMap[$tcode] } else { "RAM" }
    if ($RamType -eq "Unknown") { $RamType = $tname }
    $mfg = if ($m.Manufacturer -and $m.Manufacturer.Trim() -ne "") { $m.Manufacturer.Trim() } else { "Generic" }
    $pn  = First-Valid @($m.PartNumber); if ($pn -eq "") { $pn = "N/A" }
    $sn  = First-Valid @($m.SerialNumber); if ($sn -eq "") { $sn = "N/A" }
    $loc = if ($m.DeviceLocator) { $m.DeviceLocator.Trim() } else { "Slot" }
    $spdTxt = if ($spd -gt 0) { "$spd MHz" } else { "Speed N/A" }
    $RamModulesHtml += "<div class='module-detail-row'><div class='mod-header'>$(HtmlEnc $loc)</div><div class='mod-specs'>$(HtmlEnc $mfg) &middot; $gb GB $tname &middot; $spdTxt</div><div class='mod-serial'><span class='serial-label'>Part</span> <span class='serial-value'>$(HtmlEnc $pn)</span> <span class='serial-label'>S/N</span> <span class='serial-value'>$(HtmlEnc $sn)</span></div></div>"
}
if ($RamModulesHtml -eq "") { $RamModulesHtml = "<div class='card-row'><span class='label'>Modules</span><span class='value'>Not Reported</span></div>" }
$RamSpeedDisplay = if ($RamSpeeds.Count -gt 0) { "$(($RamSpeeds | Measure-Object -Minimum).Minimum) MHz" } else { "N/A" }
$ChannelMode = if ($UsedSlots -ge 2) { "Dual / Multi-Channel" } elseif ($UsedSlots -eq 1 -and $TotalSlots -ge 2) { "Single-Channel (Slot Free)" } elseif ($UsedSlots -eq 1) { "Single-Channel / Soldered" } else { "Unknown" }

$RamPerf = if ($TotalRamGB -ge 32) { 95 } elseif ($TotalRamGB -ge 16) { 80 } elseif ($TotalRamGB -ge 12) { 66 } elseif ($TotalRamGB -ge 8) { 50 } else { 25 }
$RamTier = if ($TotalRamGB -ge 32) { "Enthusiast" } elseif ($TotalRamGB -ge 16) { "2026 Standard" } elseif ($TotalRamGB -ge 8) { "Entry Level" } else { "Low" }
if ($TotalRamGB -le 4) {
    Add-Issue "critical" "Critically Low RAM (${TotalRamGB} GB)" "Modern Windows 10/11 multitasking ke liye minimum 8–16 GB RAM zaroori hai."
} elseif ($TotalRamGB -le 8) {
    Add-Issue "warn" "RAM Below 2026 Standard (${TotalRamGB} GB)" "Heavy browsing / Windows 11 smooth chalane ke liye 16 GB upgrade strongly recommended hai."
}

# --- 5. STORAGE ---
Write-Host "  [5/9] Scanning Drives, Boot Disk & SMART Health..." -ForegroundColor Cyan
$bootDiskNum = $null
try {
    $sysLetter = $env:SystemDrive.TrimEnd(':')
    $bootDiskObj = Get-Partition -DriveLetter $sysLetter | Get-Disk | Select-Object -First 1
    if ($bootDiskObj) { $bootDiskNum = [int]$bootDiskObj.Number }
} catch {}

$physDisks = @(Get-PhysicalDisk | Where-Object {
    $_.Size -gt 1073741824 -and $_.BusType -notin @('USB','File Backed Virtual','Virtual','Spaces','SD')
})

$StorageCount = 0; $NvmeCount = 0; $SataSsdCount = 0; $HddCount = 0
$TotalStorageBytes = [double]0
$StorageHtml = ""
$BootDriveName = "Unknown"; $BootDriveSize = "N/A"; $BootDriveSN = "N/A"; $BootDriveType = "Unknown"; $BootHealth = "Unknown"
$StorageHealthScore = 100

if ($physDisks.Count -gt 0) {
    foreach ($pd in $physDisks) {
        $StorageCount++
        $bytes = [double]$pd.Size
        $TotalStorageBytes += $bytes
        $gb = [math]::Round($bytes / 1GB, 1)
        $bus = [string]$pd.BusType
        $mtype = [string]$pd.MediaType
        $dtype = if ($bus -eq 'NVMe') { $NvmeCount++; "NVMe SSD" }
                 elseif ($mtype -eq 'SSD') { $SataSsdCount++; "SATA SSD" }
                 elseif ($mtype -eq 'HDD') { $HddCount++; "HDD" }
                 else { if ($pd.FriendlyName -match 'NVMe') { $NvmeCount++; "NVMe SSD" } elseif ($pd.FriendlyName -match 'SSD') { $SataSsdCount++; "SATA SSD" } else { $HddCount++; "Drive" } }

        $isBoot = ($null -ne $bootDiskNum -and [string]$pd.DeviceId -eq [string]$bootDiskNum)
        $sn = First-Valid @($pd.SerialNumber); if ($sn -eq "") { $sn = "N/A" }
        $hlth = if ($pd.HealthStatus) { [string]$pd.HealthStatus } else { "Unknown" }

        $smartInfo = ""
        $wear = $null
        try {
            $rc = Get-StorageReliabilityCounter -PhysicalDisk $pd
            if ($rc) {
                $parts = @()
                if ($null -ne $rc.Wear) { $wear = [int]$rc.Wear; $parts += "Wear: ${wear}%" }
                if ($null -ne $rc.Temperature -and $rc.Temperature -gt 0) { $parts += "Temp: $($rc.Temperature)°C" }
                if ($null -ne $rc.PowerOnHours -and $rc.PowerOnHours -gt 0) { $parts += "Hours: $($rc.PowerOnHours)" }
                if ($null -ne $rc.ReadErrorsUncorrected -and $rc.ReadErrorsUncorrected -gt 0) {
                    $parts += "Read Err: $($rc.ReadErrorsUncorrected)"
                    Add-Issue "critical" "Disk Read Errors ($($pd.FriendlyName))" "$($rc.ReadErrorsUncorrected) uncorrected read errors detected!"
                }
                if ($parts.Count -gt 0) { $smartInfo = ($parts -join " &middot; ") }
            }
        } catch {}

        if ($hlth -notin @('Healthy','OK','Unknown')) {
            $StorageHealthScore = 30
            Add-Issue "critical" "Storage Health Alert ($($pd.FriendlyName))" "Status: $hlth. Data backup lekar drive replace karein."
        }
        if ($null -ne $wear -and $wear -ge 80) {
            $StorageHealthScore = [math]::Min($StorageHealthScore, 40)
            Add-Issue "critical" "High SSD Wear ($wear%)" "$($pd.FriendlyName) apni life limit ke kareeb hai."
        } elseif ($null -ne $wear -and $wear -ge 45) {
            $StorageHealthScore = [math]::Min($StorageHealthScore, 75)
            Add-Issue "warn" "Moderate SSD Wear ($wear%)" "$($pd.FriendlyName) noticeable wear dikha raha hai."
        }

        if ($isBoot -or $StorageCount -eq 1) {
            $BootDriveName = "$($pd.FriendlyName) ($dtype)"
            $BootDriveSize = "$gb GB"
            $BootDriveSN = $sn
            $BootDriveType = $dtype
            $BootHealth = $hlth
        }

        $badge = if ($isBoot) { " [BOOT]" } else { "" }
        $hlthClr = if ($hlth -eq 'Healthy') { '#91ad60' } elseif ($hlth -eq 'Warning') { '#f59e0b' } elseif ($hlth -eq 'Unknown') { '#b7bcab' } else { '#ef4444' }
        $StorageHtml += "<div class='module-detail-row'><div class='mod-header'>$(HtmlEnc $dtype) &middot; $(HtmlEnc $pd.FriendlyName)$badge</div><div class='mod-specs'>$gb GB &middot; Health: <strong style='color:$hlthClr;'>$(HtmlEnc $hlth)</strong>$(if($smartInfo){' &middot; '+$smartInfo})</div><div class='mod-serial'><span class='serial-label'>S/N</span> <span class='serial-value'>$(HtmlEnc $sn)</span></div></div>"
    }
} else {
    $wmiDisks = @(Get-CimInstance Win32_DiskDrive | Where-Object { $_.Size -gt 1073741824 -and $_.InterfaceType -ne 'USB' })
    foreach ($d in $wmiDisks) {
        $StorageCount++
        $TotalStorageBytes += [double]$d.Size
        $gb = [math]::Round([double]$d.Size / 1GB, 1)
        $sn = First-Valid @($d.SerialNumber); if ($sn -eq "") { $sn = "N/A" }
        $dtype = if ($d.Model -match 'NVMe') { $NvmeCount++; "NVMe SSD" } elseif ($d.Model -match 'SSD') { $SataSsdCount++; "SATA SSD" } else { $HddCount++; "Disk" }
        if ($StorageCount -eq 1) { $BootDriveName = "$($d.Model) ($dtype)"; $BootDriveSize = "$gb GB"; $BootDriveSN = $sn; $BootDriveType = $dtype; $BootHealth = $d.Status }
        $StorageHtml += "<div class='module-detail-row'><div class='mod-header'>$(HtmlEnc $dtype) &middot; $(HtmlEnc $d.Model)</div><div class='mod-specs'>$gb GB &middot; Status: $(HtmlEnc $d.Status)</div><div class='mod-serial'><span class='serial-label'>S/N</span> <span class='serial-value'>$(HtmlEnc $sn)</span></div></div>"
    }
}
$TotalStorageGB = [math]::Round($TotalStorageBytes / 1GB, 1)

$cFreeTxt = "N/A"
$cDrive = Get-PSDrive -Name ($env:SystemDrive.TrimEnd(':'))
if ($cDrive -and ($cDrive.Used + $cDrive.Free) -gt 0) {
    $cFreeGB = [math]::Round($cDrive.Free / 1GB, 1)
    $cTotalGB = [math]::Round(($cDrive.Used + $cDrive.Free) / 1GB, 1)
    $cFreePct = [math]::Round(($cDrive.Free / ($cDrive.Used + $cDrive.Free)) * 100, 1)
    $cFreeTxt = "$cFreeGB GB / $cTotalGB GB ($cFreePct% free)"
    if ($cFreePct -lt 10) {
        Add-Issue "warn" "C: Drive Almost Full ($cFreePct% free)" "Sirf $cFreeGB GB khali hai — system slow ho sakta hai."
    }
}

$WriteSpeedTxt = "Skipped"; $ReadSpeedTxt = "Skipped"
if ($cDrive -and $cDrive.Free -gt 500MB) {
    $tmpBench = Join-Path $env:TEMP ("ab_bench_" + [guid]::NewGuid().ToString("N") + ".tmp")
    try {
        $chunkSize = 1MB; $chunks = 64
        $buf = New-Object byte[] $chunkSize
        (New-Object Random).NextBytes($buf)
        $swW = [System.Diagnostics.Stopwatch]::StartNew()
        $fs = New-Object System.IO.FileStream($tmpBench, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None, 1MB, [System.IO.FileOptions]::WriteThrough)
        for ($i = 0; $i -lt $chunks; $i++) { $fs.Write($buf, 0, $chunkSize) }
        $fs.Flush($true); $fs.Close(); $swW.Stop()
        $wSpeed = [math]::Round($chunks / [math]::Max(0.05, $swW.Elapsed.TotalSeconds), 1)
        $WriteSpeedTxt = "$wSpeed MB/s"

        $swR = [System.Diagnostics.Stopwatch]::StartNew()
        $fsR = New-Object System.IO.FileStream($tmpBench, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::None, 1MB)
        $rbuf = New-Object byte[] $chunkSize
        while ($fsR.Read($rbuf, 0, $chunkSize) -gt 0) {}
        $fsR.Close(); $swR.Stop()
        $rSpeed = [math]::Round($chunks / [math]::Max(0.05, $swR.Elapsed.TotalSeconds), 1)
        if ($BootDriveType -eq "SATA SSD" -and $rSpeed -gt 620) {
            $ReadSpeedTxt = "$rSpeed MB/s (incl. OS cache)"
        } else {
            $ReadSpeedTxt = "$rSpeed MB/s"
        }
    } catch {} finally {
        if (Test-Path $tmpBench) { Remove-Item $tmpBench -Force }
    }
}

$StoragePerf = if ($NvmeCount -gt 0) { 82 } elseif ($SataSsdCount -gt 0) { 62 } else { 25 }
$StorageTier = if ($NvmeCount -gt 0) { "NVMe Fast" } elseif ($SataSsdCount -gt 0) { "Standard SSD" } else { "Slow HDD" }
if ($NvmeCount -eq 0 -and $SataSsdCount -eq 0 -and $HddCount -gt 0) {
    Add-Issue "warn" "Boot Drive is HDD (Slow)" "Windows SSD par upgrade karne se speed kafi tez hogi."
}

# --- 6. GPU & DISPLAY ---
Write-Host "  [6/9] Reading GPU & Display..." -ForegroundColor Cyan
$gpus = @(Get-CimInstance Win32_VideoController)
$GpuHtml = ""; $GpuPrimaryName = "Unknown"; $GpuPerf = 30; $GpuTier = "Basic"
$ResW = 0; $ResH = 0; $Refresh = 0
foreach ($g in $gpus) {
    $gName = if ($g.Name) { $g.Name } else { "Display Adapter" }
    $isDed = ($gName -match 'NVIDIA|GeForce|RTX|GTX|Quadro|Radeon RX|Radeon Pro|Arc A')
    $gType = if ($isDed) { "Dedicated" } else { "Integrated" }
    if ($GpuPrimaryName -eq "Unknown" -or $isDed) { $GpuPrimaryName = $gName }
    if ($isDed) { $GpuPerf = 75; $GpuTier = "Dedicated GPU" }
    elseif ($gName -match 'Iris|Arc|Radeon 6|Radeon 7|Radeon 8') { if ($GpuPerf -lt 45) { $GpuPerf = 45; $GpuTier = "Integrated Plus" } }

    $vramMB = if ($g.AdapterRAM -gt 0 -and $g.AdapterRAM -lt 4290000000) { [math]::Round($g.AdapterRAM / 1MB, 0) } else { $null }
    $vramTxt = if ($null -ne $vramMB) { if ($vramMB -ge 1024) { "$([math]::Round($vramMB/1024,1)) GB" } else { "$vramMB MB" } } elseif ($g.AdapterRAM -ge 4290000000) { "4 GB+ (see Task Mgr)" } else { "Shared / N/A" }
    if ($g.CurrentHorizontalResolution -gt 0 -and $ResW -eq 0) {
        $ResW = $g.CurrentHorizontalResolution; $ResH = $g.CurrentVerticalResolution; $Refresh = $g.CurrentRefreshRate
    }
    $GpuHtml += "<div class='module-detail-row'><div class='mod-header'>$(HtmlEnc $gName) ($gType)</div><div class='mod-specs'>VRAM: $vramTxt &middot; Driver: $(HtmlEnc $g.DriverVersion)</div><div class='mod-serial'><span class='serial-label'>ID</span> <span class='serial-value'>$(HtmlEnc $g.PNPDeviceID)</span></div></div>"
}
if ($GpuHtml -eq "") { $GpuHtml = "<div class='card-row'><span class='label'>GPU</span><span class='value'>Not Detected</span></div>" }
$ResolutionStr = if ($ResW -gt 0) { "${ResW}x${ResH}" } else { "Unknown" }
$RefreshStr = if ($Refresh -gt 0) { "$Refresh Hz" } else { "N/A" }

$ScreenSizeStr = "Unknown"
try {
    $mon = Get-CimInstance -Namespace "root\wmi" -ClassName WmiMonitorBasicDisplayParams | Where-Object { $_.Active -eq $true } | Select-Object -First 1
    if ($mon -and $mon.MaxHorizontalImageSize -gt 0 -and $mon.MaxVerticalImageSize -gt 0) {
        $diagCm = [math]::Sqrt([math]::Pow($mon.MaxHorizontalImageSize,2) + [math]::Pow($mon.MaxVerticalImageSize,2))
        $ScreenSizeStr = "$([math]::Round($diagCm / 2.54, 1)) inches"
    }
} catch {}

$touchDev = Get-PnpDevice -Class HIDClass -Status OK | Where-Object { $_.FriendlyName -match 'touch screen|touchscreen' }
$TouchscreenStr = if ($touchDev) { "Yes" } else { "No" }

# --- 7. BATTERY (powercfg XML + live WMI) ---
Write-Host "  [7/9] Generating Battery Report (XML)..." -ForegroundColor Cyan
$HasBattery = $false
$BatDesign = 0; $BatFull = 0; $BatHealthPct = 0; $BatWearPct = 0; $BatCycles = "N/A"
$BatChem = "Unknown"; $BatMfg = "N/A"; $BatPct = "N/A"; $BatStatus = "Not Detected"; $BatVolt = "N/A"; $BatRate = "N/A"
$BatRating = "N/A"; $BatColor = "#91ad60"; $AcOnline = $false
$AdapterStabilityHtml = ""

$xmlPath = Join-Path $env:TEMP ("ab_bat_" + [guid]::NewGuid().ToString("N") + ".xml")
try {
    & powercfg /batteryreport /xml /output "$xmlPath" 2>$null | Out-Null
    if (Test-Path $xmlPath) {
        [xml]$bxml = Get-Content $xmlPath -Raw
        $batNodes = @($bxml.BatteryReport.Batteries.Battery)
        if ($batNodes.Count -gt 0 -and $batNodes[0] -and $batNodes[0].DesignCapacity) {
            $HasBattery = $true
            $cSum = 0; $hasC = $false
            foreach ($bn in $batNodes) {
                $BatDesign += [double]$bn.DesignCapacity
                $BatFull   += [double]$bn.FullChargeCapacity
                if ($bn.CycleCount -and [int]$bn.CycleCount -gt 0) { $cSum += [int]$bn.CycleCount; $hasC = $true }
                if ($bn.Chemistry -and $BatChem -eq "Unknown") { $BatChem = [string]$bn.Chemistry }
                if ($bn.Manufacturer -and $BatMfg -eq "N/A") { $BatMfg = [string]$bn.Manufacturer }
            }
            if ($hasC) { $BatCycles = "$cSum" }
        }
    }
} catch {} finally {
    if (Test-Path $xmlPath) { Remove-Item $xmlPath -Force }
}

$winBat = Get-CimInstance Win32_Battery | Select-Object -First 1
if ($winBat) {
    $HasBattery = $true
    if ($null -ne $winBat.EstimatedChargeRemaining) { $BatPct = "$($winBat.EstimatedChargeRemaining)%" }
    switch ([int]$winBat.BatteryStatus) {
        1 { $BatStatus = "Discharging" }
        2 { $BatStatus = "AC Connected / Charging" }
        3 { $BatStatus = "Fully Charged" }
        6 { $BatStatus = "Charging" }
        7 { $BatStatus = "Charging (High)" }
        8 { $BatStatus = "Charging (Low)" }
        9 { $BatStatus = "Charging (Critical)" }
        default { $BatStatus = "Present" }
    }
}

$bs = Get-CimInstance -Namespace "root\wmi" -ClassName BatteryStatus | Select-Object -First 1
if ($bs) {
    $AcOnline = [bool]$bs.PowerOnline
    if ($bs.Voltage -gt 0) { $BatVolt = "$([math]::Round($bs.Voltage / 1000.0, 2)) V" }
    if ($bs.Charging -and $bs.ChargeRate -gt 0) { $BatRate = "+$([math]::Round($bs.ChargeRate / 1000.0, 2)) W (Charging)" }
    elseif ($bs.Discharging -and $bs.DischargeRate -gt 0) { $BatRate = "-$([math]::Round($bs.DischargeRate / 1000.0, 2)) W (Drain)" }
}

if ($HasBattery -and $BatDesign -gt 0) {
    $BatHealthPct = [math]::Round(($BatFull / $BatDesign) * 100, 1)
    if ($BatHealthPct -gt 100) { $BatHealthPct = 100 }
    $BatWearPct = [math]::Round(100 - $BatHealthPct, 1)
    if ($BatHealthPct -ge 85) { $BatRating = "Excellent"; $BatColor = "#91ad60" }
    elseif ($BatHealthPct -ge 75) { $BatRating = "Good"; $BatColor = "#a8c76c" }
    elseif ($BatHealthPct -ge 60) {
        $BatRating = "Fair (Worn - Replace Soon)"; $BatColor = "#f4f79b"
        Add-Issue "warn" "Battery Wear Detected (${BatWearPct}%)" "Battery health ${BatHealthPct}% bachi hai (Cycles: $BatCycles). Replacement plan karein."
    } else {
        $BatRating = "Poor (Replace Battery)"; $BatColor = "#ef4444"
        Add-Issue "critical" "Battery Critically Worn (${BatHealthPct}%)" "Health 60% se neeche hai (Wear: ${BatWearPct}%, Cycles: $BatCycles). Nayi battery recommended hai."
    }
    if ($BatCycles -ne "N/A" -and [int]$BatCycles -ge 700) {
        Add-Issue "info" "High Battery Cycle Count ($BatCycles)" "Li-ion batteries typically 500–800 cycles ke baad degrade hoti hain."
    }
} elseif (-not $HasBattery) {
    $BatRating = "Not Present"
    $BatColor = "#b7bcab"
}

if ($AcOnline) {
    $volts = @(); $rates = @()
    for ($i = 0; $i -lt 5; $i++) {
        $bsS = Get-CimInstance -Namespace "root\wmi" -ClassName BatteryStatus | Select-Object -First 1
        if ($bsS) {
            if ($bsS.Voltage -gt 0) { $volts += [math]::Round($bsS.Voltage / 1000.0, 2) }
            if ($bsS.ChargeRate -gt 0) { $rates += [math]::Round($bsS.ChargeRate / 1000.0, 2) }
        }
        Start-Sleep -Seconds 1
    }
    $vMin = if ($volts.Count) { ($volts | Measure-Object -Minimum).Minimum } else { 0 }
    $vMax = if ($volts.Count) { ($volts | Measure-Object -Maximum).Maximum } else { 0 }
    $vDiff = [math]::Round($vMax - $vMin, 2)
    $rAvg = if ($rates.Count) { [math]::Round(($rates | Measure-Object -Average).Average, 2) } else { 0 }
    $stabMsg = if ($vDiff -le 0.4) { "Stable" } else { "Fluctuating ($vDiff V swing) — charger/DC jack check karein" }
    if ($vDiff -gt 0.4) { Add-Issue "warn" "Voltage Fluctuation on AC ($vDiff V)" "Charger adapter ya DC jack check karein." }
    $AdapterStabilityHtml = "<div class='card' style='border-left-color:#91ad60;'><h3>AC Adapter Connected — Live 5s Check</h3><div class='card-row'><span class='label'>Power Status</span><span class='value' style='color:#91ad60;'>Online</span></div><div class='card-row'><span class='label'>Voltage Range</span><span class='value'>$vMin V – $vMax V</span></div><div class='card-row'><span class='label'>Stability</span><span class='value'>$stabMsg</span></div><div class='card-row'><span class='label'>Avg Charge Rate</span><span class='value'>$rAvg W</span></div></div>"
} else {
    $AdapterStabilityHtml = "<div class='card' style='border-left-color:#f4f79b;'><h3>AC Adapter Not Connected</h3><p style='color:#c7ccb9; margin-top:8px; font-size:14px; line-height:1.6;'>Charger voltage &amp; stability test karne ke liye AC adapter lagakar script dobara run karein.</p></div>"
}

# --- 8. NETWORK, WEBCAM, AUDIO & DEVICE MANAGER ERRORS ---
Write-Host "  [8/9] Checking Network, Audio, Webcam & Driver Errors..." -ForegroundColor Cyan
$wifiAdapter = Get-NetAdapter | Where-Object { $_.PhysicalMediaType -match '802\.11|Wireless' -or $_.Name -match 'Wi-Fi|WiFi|Wireless' } | Select-Object -First 1
$WifiName = if ($wifiAdapter) { $wifiAdapter.InterfaceDescription } else { "Not Detected" }
$WifiLink = if ($wifiAdapter -and $wifiAdapter.LinkSpeed) { $wifiAdapter.LinkSpeed } else { "N/A" }
$WifiState = if ($wifiAdapter) { $wifiAdapter.Status } else { "Missing" }
$WifiSig = "N/A"
try {
    $wlanOut = netsh wlan show interfaces 2>$null
    $sigLine = $wlanOut | Select-String 'Signal\s*:\s*(\d+%)' | Select-Object -First 1
    if ($sigLine) { $WifiSig = $sigLine.Matches[0].Groups[1].Value }
} catch {}
$btOk = Get-PnpDevice -Class Bluetooth -Status OK
$BtStatus = if ($btOk) { "Detected" } else { "Not Found / Disabled" }
$ethAdapter = Get-NetAdapter | Where-Object { $_.PhysicalMediaType -eq '802.3' -and $_.InterfaceDescription -notmatch 'Virtual|Hyper-V|TAP|VPN' } | Select-Object -First 1
$EthStatus = if ($ethAdapter) { "Yes ($($ethAdapter.Status))" } else { "No" }

$audioDevs = @(Get-PnpDevice -Class AudioEndpoint, MEDIA -Status OK | Where-Object { $_.FriendlyName -notmatch 'Proxy|Enumerator' } | Select-Object -ExpandProperty FriendlyName -Unique)
$AudioHtml = ""
foreach ($ad in $audioDevs) {
    $AudioHtml += "<div class='card-row'><span class='label'>$(HtmlEnc $ad)</span><span class='value' style='color:#91ad60;'>OK</span></div>"
}
if ($AudioHtml -eq "") {
    $AudioHtml = "<div class='card-row'><span class='label'>Audio Devices</span><span class='value' style='color:#ef4444;'>None Found</span></div>"
    Add-Issue "critical" "No Audio Devices Found" "Audio driver ya sound IC check karein."
}

$camDevs = @(Get-PnpDevice -Class Camera, Image | Where-Object { $_.FriendlyName -notmatch 'Fax|Scanner' })
$CamStatus = "Not Found"; $CamColor = "#ef4444"; $CamDetail = "None"
if ($camDevs.Count -gt 0) {
    $okCam = $camDevs | Where-Object { $_.Status -eq 'OK' } | Select-Object -First 1
    if ($okCam) { $CamStatus = "Detected"; $CamColor = "#91ad60"; $CamDetail = $okCam.FriendlyName }
    else {
        $CamStatus = "Disabled / Error ($($camDevs[0].Status))"; $CamColor = "#f4f79b"; $CamDetail = $camDevs[0].FriendlyName
        Add-Issue "warn" "Webcam Issue ($($camDevs[0].FriendlyName))" "Device status: $($camDevs[0].Status). Driver, privacy switch ya cable check karein."
    }
} else {
    Add-Issue "warn" "Webcam Not Detected" "No camera device found in Windows. Hardware privacy slider, cable ya USB camera driver check karein."
}

$pnpErrors = @(Get-CimInstance Win32_PnPEntity | Where-Object { $_.ConfigManagerErrorCode -ne 0 -and $_.ConfigManagerErrorCode -ne 22 })
$PnpErrorHtml = ""
if ($pnpErrors.Count -gt 0) {
    foreach ($pe in $pnpErrors) {
        $peName = if ($pe.Name) { $pe.Name } else { $pe.DeviceID }
        Add-Issue "critical" "Driver / Hardware Error: $peName" "Device Manager Error Code: $($pe.ConfigManagerErrorCode)"
        $PnpErrorHtml += "<div class='card-row'><span class='label'>$(HtmlEnc $peName)</span><span class='value' style='color:#ef4444;'>Code $($pe.ConfigManagerErrorCode)</span></div>"
    }
} else {
    $PnpErrorHtml = "<div class='card-row'><span class='label'>Device Manager Check</span><span class='value' style='color:#91ad60;'>0 Errors Found</span></div>"
}

$kbdCount = @(Get-CimInstance Win32_Keyboard).Count
$ptrCount = @(Get-CimInstance Win32_PointingDevice).Count

# --- 9. HONEST SCORING ---
Write-Host "  [9/9] Building Alam Brothers HTML Report..." -ForegroundColor Cyan
$Earned = 0; $Possible = 0

$Possible += 10
if ($SysSerial -ne "") { $Earned += 5 }
if ($licOk) { $Earned += 5 }

$Possible += 15
$Earned += 10
if (-not $TempHigh) { $Earned += 5 }

$Possible += 10
if ($TotalRamGB -ge 16) { $Earned += 10 } elseif ($TotalRamGB -ge 8) { $Earned += 8 } else { $Earned += 4 }

$Possible += 20
$Earned += [math]::Round(20 * ($StorageHealthScore / 100.0))

if ($HasBattery -and $BatDesign -gt 0) {
    $Possible += 20
    if ($BatHealthPct -ge 85) { $Earned += 20 }
    elseif ($BatHealthPct -ge 75) { $Earned += 16 }
    elseif ($BatHealthPct -ge 60) { $Earned += 10 }
    else { $Earned += 4 }
}

$Possible += 25
if ($audioDevs.Count -gt 0) { $Earned += 5 }
if ($CamStatus -eq "Detected") { $Earned += 5 }
if ($pnpErrors.Count -eq 0) { $Earned += 15 }
elseif ($pnpErrors.Count -le 2) { $Earned += 7 }

$HealthScore = [math]::Round(($Earned / [math]::Max(1, $Possible)) * 100)
$HealthLabel = if ($HealthScore -ge 85) { "Excellent" } elseif ($HealthScore -ge 70) { "Good" } elseif ($HealthScore -ge 50) { "Fair" } else { "Needs Attention" }

$PerfScore = [math]::Round(($CpuPerf * 0.35) + ($RamPerf * 0.25) + ($StoragePerf * 0.20) + ($GpuPerf * 0.20))
$PerfLabel = if ($PerfScore -ge 80) { "High Performance" } elseif ($PerfScore -ge 60) { "Mainstream" } elseif ($PerfScore -ge 42) { "Everyday Basic" } else { "Entry / Dated" }

$IssuesHtml = ""
if ($Issues.Count -eq 0) {
    $IssuesHtml = "<div class='issue-box ok'><strong>No Major Hardware Issues Detected.</strong> System clean hai — phir bhi neeche tabs se Keyboard, Touchpad, Display, Audio, Mic &amp; Webcam manually test zaroor karein.</div>"
} else {
    $items = ""
    foreach ($it in $Issues) {
        $cls = if ($it.Severity -eq 'critical') { 'sev-crit' } elseif ($it.Severity -eq 'warn') { 'sev-warn' } else { 'sev-info' }
        $tag = if ($it.Severity -eq 'critical') { 'CRITICAL' } elseif ($it.Severity -eq 'warn') { 'WARNING' } else { 'NOTE' }
        $items += "<li class='$cls'><span class='sev-tag'>$tag</span><div><strong>$(HtmlEnc $it.Title)</strong><br><span>$(HtmlEnc $it.Detail)</span></div></li>"
    }
    $IssuesHtml = "<div class='issue-box'><h3 style='color:#f4f79b; margin-bottom:12px;'>Honest Findings &amp; Alerts ($($Issues.Count))</h3><ul class='issue-list'>$items</ul></div>"
}

$LogoSrc = Get-LogoDataSrc
$LogoHtml = if ($LogoSrc -ne "") {
    "<img src='$LogoSrc' alt='Alam Brothers'>"
} else {
    "<div style='color:#1c1d1a; font-weight:800; font-size:15px; line-height:1.1; text-align:center;'>ALAM<br><span style='font-size:11px; color:#567c3a;'>BROTHERS</span></div>"
}

$Timestamp = (Get-Date).ToString("dd MMM yyyy, hh:mm tt")
$SafeSerialFile = if ($SysSerial -ne "") { ($SysSerial -replace '[^a-zA-Z0-9_-]', '') } else { "NoSerial" }
$ReportPath = Join-Path ([Environment]::GetFolderPath("Desktop")) ("AlamBrothers_Report_${SafeSerialFile}_" + (Get-Date -Format "yyyyMMdd_HHmm") + ".html")

$HtmlTemplate = @'
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Alam Brothers - Hardware Diagnostic Report</title>
<style>
  :root {
    --bg-dark: #141512;
    --bg-page: #1c1d1a;
    --card-bg: #252721;
    --card-alt: #20221d;
    --border: #3a4032;
    --yellow: #f4f79b;
    --olive: #91ad60;
    --moss: #567c3a;
    --deep-green: #33622c;
    --text: #eef0e6;
    --muted: #b0b5a4;
    --danger: #ef4444;
    --warn: #f59e0b;
  }
  * { margin: 0; padding: 0; box-sizing: border-box; }
  body {
    font-family: 'Segoe UI', system-ui, sans-serif;
    background: radial-gradient(circle at top right, rgba(86,124,58,0.18), transparent 45%), var(--bg-dark);
    color: var(--text);
    padding: 24px;
    min-height: 100vh;
  }
  .container {
    max-width: 1320px;
    margin: 0 auto;
    background: var(--bg-page);
    border-radius: 22px;
    overflow: hidden;
    border: 1px solid var(--border);
    box-shadow: 0 20px 60px rgba(0,0,0,0.45);
  }
  .header {
    background: linear-gradient(160deg, #252920 0%, #1c1d1a 70%, #24331d 100%);
    padding: 40px 30px 32px;
    text-align: center;
    border-bottom: 4px solid var(--olive);
  }
  .logo-pill {
    display: inline-flex;
    align-items: center;
    justify-content: center;
    background: #ffffff;
    border-radius: 18px;
    padding: 10px 22px;
    margin-bottom: 18px;
    box-shadow: 0 6px 24px rgba(0,0,0,0.35);
    min-height: 74px;
    max-width: 290px;
  }
  .logo-pill img { max-height: 62px; max-width: 240px; object-fit: contain; display: block; }
  .header h1 { font-size: 32px; color: var(--yellow); letter-spacing: -0.4px; margin-bottom: 6px; }
  .header .brand-sub { color: var(--text); font-weight: 600; font-size: 16px; margin-bottom: 6px; }
  .header .meta { color: var(--muted); font-size: 14px; margin: 3px 0; }
  .serial-badge {
    display: inline-block;
    margin-top: 14px;
    padding: 8px 20px;
    border-radius: 999px;
    background: var(--deep-green);
    border: 1px solid var(--olive);
    color: var(--yellow);
    font-family: Consolas, monospace;
    font-size: 14px;
    font-weight: 700;
  }
  .header-actions { margin-top: 18px; display: flex; flex-wrap: wrap; justify-content: center; gap: 10px; }
  .pill-btn {
    display: inline-flex; align-items: center; gap: 6px;
    padding: 9px 20px; border-radius: 999px; border: none; cursor: pointer;
    font-weight: 700; font-size: 13px; text-decoration: none; transition: 0.2s;
  }
  .pill-btn.yellow { background: var(--yellow); color: #1c1d1a; }
  .pill-btn.yellow:hover { filter: brightness(0.92); transform: translateY(-1px); }
  .pill-btn.outline { background: transparent; color: var(--text); border: 1px solid var(--olive); }
  .pill-btn.outline:hover { background: var(--deep-green); }

  .issue-wrap { padding: 20px 30px 0; }
  .issue-box { background: var(--card-bg); border: 1px solid var(--border); border-left: 5px solid var(--yellow); border-radius: 14px; padding: 18px 20px; }
  .issue-box.ok { border-left-color: var(--olive); color: var(--olive); }
  .issue-list { list-style: none; display: grid; gap: 10px; }
  .issue-list li { display: flex; gap: 12px; align-items: flex-start; background: var(--card-alt); padding: 10px 12px; border-radius: 10px; font-size: 13px; line-height: 1.45; }
  .sev-tag { font-size: 10px; font-weight: 800; padding: 3px 8px; border-radius: 6px; white-space: nowrap; margin-top: 2px; }
  .sev-crit .sev-tag { background: rgba(239,68,68,0.2); color: #fca5a5; border: 1px solid #ef4444; }
  .sev-warn .sev-tag { background: rgba(244,247,155,0.16); color: var(--yellow); border: 1px solid var(--yellow); }
  .sev-info .sev-tag { background: rgba(145,173,96,0.2); color: var(--olive); border: 1px solid var(--olive); }
  .issue-list span { color: var(--muted); }

  .dual-rating { display: grid; grid-template-columns: 1fr 1fr; gap: 22px; padding: 24px 30px; }
  @media (max-width: 768px) { .dual-rating { grid-template-columns: 1fr; padding: 18px; } }
  .rating-card {
    background: var(--card-bg); border: 1px solid var(--border); border-top: 4px solid var(--yellow);
    border-radius: 18px; padding: 26px;
  }
  .rating-card.perf { border-top-color: var(--olive); }
  .rating-card h2 { font-size: 20px; color: var(--text); }
  .subtitle { color: var(--muted); font-size: 13px; margin: 4px 0 14px; }
  .score-display { font-size: 56px; font-weight: 800; color: var(--yellow); letter-spacing: -2px; line-height: 1; }
  .rating-card.perf .score-display { color: var(--olive); }
  .rating-label { font-size: 20px; font-weight: 700; margin: 8px 0 14px; color: var(--text); }
  .progress-bar { width: 100%; height: 11px; background: #141512; border-radius: 99px; overflow: hidden; }
  .progress-fill { height: 100%; background: linear-gradient(90deg, var(--deep-green), var(--olive), var(--yellow)); border-radius: 99px; }
  .component-breakdown { display: grid; grid-template-columns: 130px 1fr 64px; gap: 10px; margin-top: 18px; font-size: 13px; align-items: center; }
  .component-bar { height: 7px; background: #141512; border-radius: 4px; overflow: hidden; }
  .component-bar-fill { height: 100%; background: var(--olive); border-radius: 4px; }
  .component-score { text-align: right; color: var(--yellow); font-weight: 700; }

  .tabs { display: flex; flex-wrap: wrap; gap: 6px; justify-content: center; background: #161814; padding: 10px; border-top: 1px solid var(--border); border-bottom: 1px solid var(--border); }
  .tab-button {
    background: transparent; color: var(--muted); border: 1px solid transparent;
    padding: 9px 15px; border-radius: 8px; cursor: pointer; font-weight: 600; font-size: 13px; transition: 0.2s;
  }
  .tab-button:hover { color: var(--text); background: rgba(145,173,96,0.12); }
  .tab-button.active { background: var(--deep-green); color: var(--yellow); border-color: var(--olive); }

  .tab-content { display: none; padding: 28px 30px; }
  .tab-content.active { display: block; animation: fade 0.25s ease; }
  @keyframes fade { from { opacity: 0; transform: translateY(8px); } to { opacity: 1; transform: translateY(0); } }
  .tab-content h2 { color: var(--yellow); margin-bottom: 18px; font-size: 22px; }

  .cards { display: grid; grid-template-columns: repeat(auto-fit, minmax(310px, 1fr)); gap: 18px; }
  .card { background: var(--card-bg); border: 1px solid var(--border); border-left: 4px solid var(--olive); border-radius: 14px; padding: 20px; }
  .card h3 { color: var(--yellow); font-size: 16px; margin-bottom: 12px; }
  .card-row { display: flex; justify-content: space-between; align-items: flex-start; gap: 10px; padding: 8px 0; border-bottom: 1px solid rgba(255,255,255,0.06); font-size: 13.5px; }
  .card-row:last-child { border-bottom: none; }
  .label { color: var(--muted); }
  .value { color: var(--text); font-weight: 600; text-align: right; word-break: break-word; max-width: 62%; }

  .module-detail-row { padding: 10px 12px; margin: 8px 0; background: var(--card-alt); border-radius: 8px; border-left: 3px solid var(--moss); }
  .mod-header { font-weight: 700; font-size: 13.5px; color: var(--text); margin-bottom: 3px; }
  .mod-specs { font-size: 12px; color: var(--muted); margin-bottom: 5px; }
  .serial-label { font-size: 9px; text-transform: uppercase; letter-spacing: 0.8px; color: var(--olive); margin-right: 3px; }
  .serial-value { font-family: Consolas, monospace; font-size: 11px; background: #141512; border: 1px solid var(--border); padding: 2px 6px; border-radius: 4px; color: var(--yellow); word-break: break-all; }

  .test-section { background: var(--card-bg); border: 1px solid var(--border); border-radius: 14px; padding: 22px; margin-bottom: 20px; }
  .test-section h3 { color: var(--yellow); margin-bottom: 10px; font-size: 16px; }
  .test-button { background: var(--moss); color: #fff; border: 1px solid var(--olive); padding: 10px 18px; border-radius: 8px; cursor: pointer; font-weight: 600; font-size: 13px; margin: 4px 4px 4px 0; }
  .test-button:hover { background: var(--deep-green); color: var(--yellow); }

  .kbd-mockup { background: #10120e; padding: 14px; border-radius: 12px; display: flex; flex-direction: column; gap: 6px; max-width: 820px; margin: 14px 0; border: 1px solid var(--border); }
  .kbd-row { display: flex; gap: 4px; }
  .kbd-key { flex: 1; background: #23261f; border: 1px solid #3c4234; color: var(--text); border-radius: 5px; display: flex; align-items: center; justify-content: center; font: 600 11px 'Segoe UI', sans-serif; height: 38px; user-select: none; }
  .kbd-key.tested { background: var(--moss); border-color: var(--yellow); color: #fff; }
  .kbd-key.pressed { background: var(--yellow); color: #1c1d1a; }

  .status-grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(130px, 1fr)); gap: 10px; margin: 14px 0; }
  .status-item { background: var(--card-alt); padding: 12px; border-radius: 8px; text-align: center; border: 1px solid var(--border); }
  .status-item .label { font-size: 11px; margin-bottom: 4px; display: block; }
  .status-item .value { max-width: 100%; text-align: center; font-size: 14px; }
  .touchpad-test { width: 100%; max-width: 820px; height: 340px; background: #f8f9f5; border: 2px solid var(--olive); border-radius: 10px; cursor: crosshair; display: block; }

  .mic-select { width: 100%; padding: 10px; border-radius: 8px; border: 1px solid var(--border); background: #141512; color: var(--text); }
  .mic-level-container { width: 100%; height: 34px; background: #141512; border-radius: 8px; overflow: hidden; border: 1px solid var(--border); }
  .mic-level-bar { height: 100%; width: 0%; background: linear-gradient(90deg, var(--deep-green), var(--olive), var(--yellow)); transition: width 0.08s; }

  .bat-hero { text-align: center; padding: 26px; background: var(--card-alt); border: 2px solid {{BAT_COLOR}}; border-radius: 14px; margin-bottom: 20px; }
  .bat-hero .big { font-size: 62px; font-weight: 800; color: {{BAT_COLOR}}; line-height: 1; }

  .footer { background: #141512; border-top: 2px solid var(--moss); padding: 28px 30px; display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center; gap: 20px; }
  .footer-left { display: flex; align-items: center; gap: 14px; }
  .footer-logo { background: #fff; padding: 6px 12px; border-radius: 10px; display: inline-flex; align-items: center; }
  .footer-logo img { max-height: 40px; max-width: 140px; object-fit: contain; }
  .footer-details { font-size: 13px; color: var(--muted); line-height: 1.6; }
  .footer-details strong { color: var(--yellow); }
  .footer-right { text-align: right; font-size: 13px; color: var(--muted); line-height: 1.6; }
  .footer-right strong { color: var(--text); }

  @media print {
    body { background: #fff; color: #000; padding: 0; }
    .container { box-shadow: none; border: none; }
    .tabs, .header-actions { display: none !important; }
    .tab-content { display: block !important; page-break-inside: avoid; }
    #keyboard, #touchpad, #display, #audio, #microphone, #webcam { display: none !important; }
  }
  @media (max-width: 768px) {
    body { padding: 10px; }
    .tab-content, .issue-wrap { padding: 16px; }
    .footer-right { text-align: left; }
  }
  :root {
    --bg-dark: #141512;
    --bg-page: #1c1d1a;
    --card-bg: #252721;
    --card-alt: #20221d;
    --border: #3a4032;
    --yellow: #f4f79b;
    --olive: #91ad60;
    --moss: #567c3a;
    --deep-green: #33622c;
    --text: #eef0e6;
    --muted: #b0b5a4;
    --danger: #ef4444;
    --warn: #f59e0b;
    --shadow-sm: 0 6px 16px rgba(0, 0, 0, 0.38);
    --shadow-md: 0 12px 28px rgba(0, 0, 0, 0.50);
    --shadow-lg: 0 20px 44px rgba(0, 0, 0, 0.65);
    --glow-yellow: 0 0 22px rgba(244, 247, 155, 0.22);
    --glow-olive: 0 0 22px rgba(145, 173, 96, 0.25);
    --inner-light: inset 0 1px 0 rgba(255, 255, 255, 0.06);
    --pop-ease: cubic-bezier(0.175, 0.885, 0.32, 1.275);
  }
  * { margin: 0; padding: 0; box-sizing: border-box; }
  body {
    font-family: 'Segoe UI', system-ui, sans-serif;
    background: radial-gradient(circle at top right, rgba(86,124,58,0.20), transparent 45%),
                radial-gradient(circle at bottom left, rgba(244,247,155,0.06), transparent 40%),
                var(--bg-dark);
    color: var(--text);
    padding: 24px;
    min-height: 100vh;
  }
  .container {
    max-width: 1320px;
    margin: 0 auto;
    background: var(--bg-page);
    border-radius: 22px;
    overflow: hidden;
    border: 1px solid var(--border);
    box-shadow: 0 28px 80px rgba(0, 0, 0, 0.68), 0 0 0 1px rgba(145, 173, 96, 0.14);
  }
  .header {
    background: linear-gradient(160deg, #272b22 0%, #1c1d1a 70%, #24331d 100%);
    padding: 40px 30px 32px;
    text-align: center;
    border-bottom: 4px solid var(--olive);
    box-shadow: 0 10px 30px rgba(0, 0, 0, 0.45);
    position: relative;
  }
  .logo-pill {
    display: inline-flex;
    align-items: center;
    justify-content: center;
    background: #ffffff;
    border-radius: 18px;
    padding: 10px 22px;
    margin-bottom: 18px;
    box-shadow: var(--shadow-md);
    min-height: 74px;
    max-width: 290px;
    transition: transform 0.28s var(--pop-ease), box-shadow 0.28s ease;
    cursor: pointer;
  }
  .logo-pill:hover {
    transform: translateY(-5px) scale(1.05);
    box-shadow: var(--shadow-lg), var(--glow-yellow);
  }
  .logo-pill img { max-height: 62px; max-width: 240px; object-fit: contain; display: block; }
  .header h1 {
    font-size: 32px;
    color: var(--yellow);
    letter-spacing: -0.4px;
    margin-bottom: 6px;
    text-shadow: 0 3px 14px rgba(0, 0, 0, 0.55);
  }
  .header .brand-sub { color: var(--text); font-weight: 600; font-size: 16px; margin-bottom: 6px; }
  .header .meta { color: var(--muted); font-size: 14px; margin: 3px 0; }
  .serial-badge {
    display: inline-block;
    margin-top: 14px;
    padding: 8px 20px;
    border-radius: 999px;
    background: var(--deep-green);
    border: 1px solid var(--olive);
    color: var(--yellow);
    font-family: Consolas, monospace;
    font-size: 14px;
    font-weight: 700;
    box-shadow: var(--shadow-sm), var(--inner-light);
    transition: transform 0.25s var(--pop-ease), box-shadow 0.25s ease;
  }
  .serial-badge:hover {
    transform: translateY(-3px) scale(1.04);
    box-shadow: var(--shadow-md), var(--glow-olive);
  }
  .header-actions { margin-top: 18px; display: flex; flex-wrap: wrap; justify-content: center; gap: 10px; }
  .pill-btn {
    display: inline-flex; align-items: center; gap: 6px;
    padding: 9px 20px; border-radius: 999px; border: none; cursor: pointer;
    font-weight: 700; font-size: 13px; text-decoration: none;
    box-shadow: var(--shadow-sm);
    transition: transform 0.25s var(--pop-ease), box-shadow 0.25s ease, background 0.2s ease;
  }
  .pill-btn:hover { transform: translateY(-3px) scale(1.05); }
  .pill-btn:active { transform: translateY(0) scale(0.98); }
  .pill-btn.yellow { background: var(--yellow); color: #1c1d1a; }
  .pill-btn.yellow:hover { box-shadow: var(--shadow-md), var(--glow-yellow); }
  .pill-btn.outline { background: rgba(255,255,255,0.03); color: var(--text); border: 1px solid var(--olive); }
  .pill-btn.outline:hover { background: var(--deep-green); box-shadow: var(--shadow-md), var(--glow-olive); }

  .issue-wrap { padding: 22px 30px 0; }
  .issue-box {
    background: var(--card-bg);
    border: 1px solid var(--border);
    border-left: 5px solid var(--yellow);
    border-radius: 14px;
    padding: 18px 20px;
    box-shadow: var(--shadow-md), var(--inner-light);
    transition: transform 0.28s var(--pop-ease), box-shadow 0.28s ease;
  }
  .issue-box:hover { transform: translateY(-3px); box-shadow: var(--shadow-lg), var(--glow-yellow); }
  .issue-box.ok { border-left-color: var(--olive); color: var(--olive); }
  .issue-box.ok:hover { box-shadow: var(--shadow-lg), var(--glow-olive); }
  .issue-list { list-style: none; display: grid; gap: 10px; }
  .issue-list li {
    display: flex; gap: 12px; align-items: flex-start;
    background: var(--card-alt); padding: 10px 12px; border-radius: 10px;
    font-size: 13px; line-height: 1.45;
    box-shadow: var(--shadow-sm);
    border: 1px solid rgba(255,255,255,0.04);
    transition: transform 0.22s var(--pop-ease), box-shadow 0.22s ease, border-color 0.2s ease;
  }
  .issue-list li:hover {
    transform: translateY(-3px) scale(1.008);
    box-shadow: var(--shadow-md);
    border-color: rgba(145, 173, 96, 0.35);
  }
  .sev-tag {
    font-size: 10px; font-weight: 800; padding: 3px 8px; border-radius: 6px;
    white-space: nowrap; margin-top: 2px;
    transition: transform 0.2s var(--pop-ease);
  }
  .sev-tag:hover { transform: scale(1.08); }
  .sev-crit .sev-tag { background: rgba(239,68,68,0.2); color: #fca5a5; border: 1px solid #ef4444; }
  .sev-warn .sev-tag { background: rgba(244,247,155,0.16); color: var(--yellow); border: 1px solid var(--yellow); }
  .sev-info .sev-tag { background: rgba(145,173,96,0.2); color: var(--olive); border: 1px solid var(--olive); }
  .issue-list span { color: var(--muted); }

  .dual-rating { display: grid; grid-template-columns: 1fr 1fr; gap: 24px; padding: 26px 30px; }
  @media (max-width: 768px) { .dual-rating { grid-template-columns: 1fr; padding: 18px; } }
  .rating-card {
    background: linear-gradient(180deg, #292c25 0%, var(--card-bg) 100%);
    border: 1px solid var(--border);
    border-top: 4px solid var(--yellow);
    border-radius: 18px;
    padding: 26px;
    box-shadow: var(--shadow-md), var(--inner-light);
    transition: transform 0.32s var(--pop-ease), box-shadow 0.32s ease, border-color 0.25s ease;
  }
  .rating-card:hover {
    transform: translateY(-8px) scale(1.015);
    box-shadow: var(--shadow-lg), var(--glow-yellow);
    border-color: rgba(244, 247, 155, 0.45);
  }
  .rating-card.perf { border-top-color: var(--olive); }
  .rating-card.perf:hover {
    box-shadow: var(--shadow-lg), var(--glow-olive);
    border-color: rgba(145, 173, 96, 0.50);
  }
  .rating-card h2 { font-size: 20px; color: var(--text); }
  .subtitle { color: var(--muted); font-size: 13px; margin: 4px 0 14px; }
  .score-display {
    font-size: 56px; font-weight: 800; color: var(--yellow);
    letter-spacing: -2px; line-height: 1;
    text-shadow: 0 4px 18px rgba(244, 247, 155, 0.24);
  }
  .rating-card.perf .score-display {
    color: var(--olive);
    text-shadow: 0 4px 18px rgba(145, 173, 96, 0.28);
  }
  .rating-label { font-size: 20px; font-weight: 700; margin: 8px 0 14px; color: var(--text); }
  .progress-bar {
    width: 100%; height: 11px; background: #141512; border-radius: 99px; overflow: hidden;
    box-shadow: inset 0 2px 6px rgba(0, 0, 0, 0.65);
  }
  .progress-fill {
    height: 100%;
    background: linear-gradient(90deg, var(--deep-green), var(--olive), var(--yellow));
    border-radius: 99px;
    box-shadow: 0 0 12px rgba(145, 173, 96, 0.45);
  }
  .component-breakdown { display: grid; grid-template-columns: 130px 1fr 64px; gap: 10px; margin-top: 18px; font-size: 13px; align-items: center; }
  .component-bar {
    height: 7px; background: #141512; border-radius: 4px; overflow: hidden;
    box-shadow: inset 0 1px 4px rgba(0, 0, 0, 0.65);
  }
  .component-bar-fill { height: 100%; background: var(--olive); border-radius: 4px; box-shadow: 0 0 8px rgba(145, 173, 96, 0.35); }
  .component-score { text-align: right; color: var(--yellow); font-weight: 700; }

  .tabs {
    display: flex; flex-wrap: wrap; gap: 8px; justify-content: center;
    background: #161814; padding: 12px 10px;
    border-top: 1px solid var(--border); border-bottom: 1px solid var(--border);
    box-shadow: inset 0 4px 14px rgba(0, 0, 0, 0.45);
  }
  .tab-button {
    background: rgba(255,255,255,0.03); color: var(--muted);
    border: 1px solid rgba(255,255,255,0.05);
    padding: 9px 15px; border-radius: 8px; cursor: pointer;
    font-weight: 600; font-size: 13px;
    box-shadow: 0 3px 8px rgba(0, 0, 0, 0.35);
    transition: transform 0.22s var(--pop-ease), box-shadow 0.22s ease, background 0.2s ease, color 0.2s ease;
  }
  .tab-button:hover {
    color: var(--text);
    background: rgba(145,173,96,0.16);
    border-color: rgba(145,173,96,0.4);
    transform: translateY(-3px) scale(1.04);
    box-shadow: var(--shadow-sm), var(--glow-olive);
  }
  .tab-button:active { transform: translateY(0) scale(0.98); }
  .tab-button.active {
    background: var(--deep-green); color: var(--yellow); border-color: var(--olive);
    box-shadow: var(--shadow-sm), var(--glow-olive);
  }
  .tab-button.active:hover { transform: translateY(-3px) scale(1.04); }

  .tab-content { display: none; padding: 28px 30px; }
  .tab-content.active { display: block; animation: fade 0.28s ease; }
  @keyframes fade { from { opacity: 0; transform: translateY(10px); } to { opacity: 1; transform: translateY(0); } }
  .tab-content h2 { color: var(--yellow); margin-bottom: 18px; font-size: 22px; text-shadow: 0 2px 10px rgba(0,0,0,0.45); }

  .cards { display: grid; grid-template-columns: repeat(auto-fit, minmax(310px, 1fr)); gap: 20px; }
  .card {
    background: linear-gradient(180deg, #282b24 0%, var(--card-bg) 100%);
    border: 1px solid var(--border); border-left: 4px solid var(--olive);
    border-radius: 14px; padding: 20px;
    box-shadow: var(--shadow-md), var(--inner-light);
    transition: transform 0.28s var(--pop-ease), box-shadow 0.28s ease, border-color 0.22s ease;
  }
  .card:hover {
    transform: translateY(-6px) scale(1.012);
    box-shadow: var(--shadow-lg), var(--glow-olive);
    border-color: rgba(145, 173, 96, 0.45);
  }
  .card h3 { color: var(--yellow); font-size: 16px; margin-bottom: 12px; }
  .card-row {
    display: flex; justify-content: space-between; align-items: flex-start; gap: 10px;
    padding: 8px 6px; margin: 0 -6px; border-radius: 6px;
    border-bottom: 1px solid rgba(255,255,255,0.06); font-size: 13.5px;
    transition: background 0.18s ease, transform 0.18s ease;
  }
  .card-row:hover { background: rgba(145, 173, 96, 0.08); transform: translateX(3px); }
  .card-row:last-child { border-bottom: none; }
  .label { color: var(--muted); }
  .value { color: var(--text); font-weight: 600; text-align: right; word-break: break-word; max-width: 62%; }

  .module-detail-row {
    padding: 10px 12px; margin: 8px 0; background: var(--card-alt);
    border-radius: 8px; border-left: 3px solid var(--moss);
    box-shadow: var(--shadow-sm);
    transition: transform 0.22s var(--pop-ease), box-shadow 0.22s ease, border-left-color 0.2s ease;
  }
  .module-detail-row:hover {
    transform: translateY(-3px) scale(1.015);
    box-shadow: var(--shadow-md);
    border-left-color: var(--yellow);
  }
  .mod-header { font-weight: 700; font-size: 13.5px; color: var(--text); margin-bottom: 3px; }
  .mod-specs { font-size: 12px; color: var(--muted); margin-bottom: 5px; }
  .serial-label { font-size: 9px; text-transform: uppercase; letter-spacing: 0.8px; color: var(--olive); margin-right: 3px; }
  .serial-value {
    display: inline-block;
    font-family: Consolas, monospace; font-size: 11px;
    background: #141512; border: 1px solid var(--border);
    padding: 2px 6px; border-radius: 4px; color: var(--yellow); word-break: break-all;
    transition: transform 0.2s var(--pop-ease), box-shadow 0.2s ease;
  }
  .serial-value:hover { transform: scale(1.05); box-shadow: 0 4px 12px rgba(0,0,0,0.45); }

  .test-section {
    background: linear-gradient(180deg, #282b24 0%, var(--card-bg) 100%);
    border: 1px solid var(--border); border-radius: 14px; padding: 22px; margin-bottom: 20px;
    box-shadow: var(--shadow-md), var(--inner-light);
    transition: transform 0.28s var(--pop-ease), box-shadow 0.28s ease;
  }
  .test-section:hover { transform: translateY(-4px); box-shadow: var(--shadow-lg); }
  .test-section h3 { color: var(--yellow); margin-bottom: 10px; font-size: 16px; }
  .test-button {
    background: var(--moss); color: #fff; border: 1px solid var(--olive);
    padding: 10px 18px; border-radius: 8px; cursor: pointer;
    font-weight: 600; font-size: 13px; margin: 4px 6px 4px 0;
    box-shadow: var(--shadow-sm), var(--inner-light);
    transition: transform 0.22s var(--pop-ease), box-shadow 0.22s ease, background 0.2s ease;
  }
  .test-button:hover {
    background: var(--deep-green); color: var(--yellow);
    transform: translateY(-3px) scale(1.05);
    box-shadow: var(--shadow-md), var(--glow-olive);
  }
  .test-button:active { transform: translateY(0) scale(0.97); }

  .kbd-mockup {
    background: #10120e; padding: 14px; border-radius: 12px;
    display: flex; flex-direction: column; gap: 6px; max-width: 820px; margin: 14px 0;
    border: 1px solid var(--border);
    box-shadow: var(--shadow-md), inset 0 2px 10px rgba(0, 0, 0, 0.7);
  }
  .kbd-row { display: flex; gap: 4px; }
  .kbd-key {
    flex: 1; background: #23261f; border: 1px solid #3c4234; color: var(--text);
    border-radius: 5px; display: flex; align-items: center; justify-content: center;
    font: 600 11px 'Segoe UI', sans-serif; height: 38px; user-select: none;
    box-shadow: 0 3px 0 #141512;
    transition: transform 0.16s var(--pop-ease), box-shadow 0.16s ease, background 0.15s ease;
  }
  .kbd-key:hover { transform: translateY(-3px) scale(1.08); box-shadow: 0 6px 14px rgba(0,0,0,0.55); }
  .kbd-key.tested { background: var(--moss); border-color: var(--yellow); color: #fff; box-shadow: 0 3px 0 #263f1b; }
  .kbd-key.pressed { background: var(--yellow); color: #1c1d1a; transform: translateY(1px) scale(0.96); box-shadow: var(--glow-yellow); }

  .status-grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(130px, 1fr)); gap: 12px; margin: 14px 0; }
  .status-item {
    background: var(--card-alt); padding: 12px; border-radius: 10px;
    text-align: center; border: 1px solid var(--border);
    box-shadow: var(--shadow-sm);
    transition: transform 0.22s var(--pop-ease), box-shadow 0.22s ease;
  }
  .status-item:hover { transform: translateY(-4px) scale(1.04); box-shadow: var(--shadow-md), var(--glow-olive); }
  .status-item .label { font-size: 11px; margin-bottom: 4px; display: block; }
  .status-item .value { max-width: 100%; text-align: center; font-size: 14px; }
  .touchpad-test {
    width: 100%; max-width: 820px; height: 340px;
    background: #f8f9f5; border: 2px solid var(--olive); border-radius: 10px;
    cursor: crosshair; display: block;
    box-shadow: var(--shadow-md), inset 0 2px 10px rgba(0, 0, 0, 0.25);
  }

  .mic-select {
    width: 100%; padding: 10px; border-radius: 8px;
    border: 1px solid var(--border); background: #141512; color: var(--text);
    box-shadow: var(--shadow-sm);
    transition: border-color 0.2s ease, box-shadow 0.2s ease;
  }
  .mic-select:hover, .mic-select:focus { border-color: var(--olive); outline: none; box-shadow: var(--shadow-md), var(--glow-olive); }
  .mic-level-container {
    width: 100%; height: 34px; background: #141512; border-radius: 8px;
    overflow: hidden; border: 1px solid var(--border);
    box-shadow: inset 0 2px 8px rgba(0, 0, 0, 0.7);
  }
  .mic-level-bar { height: 100%; width: 0%; background: linear-gradient(90deg, var(--deep-green), var(--olive), var(--yellow)); transition: width 0.08s; }

  .bat-hero {
    text-align: center; padding: 26px; background: var(--card-alt);
    border: 2px solid {{BAT_COLOR}}; border-radius: 16px; margin-bottom: 20px;
    box-shadow: var(--shadow-md), var(--inner-light);
    transition: transform 0.3s var(--pop-ease), box-shadow 0.3s ease;
  }
  .bat-hero:hover { transform: translateY(-6px) scale(1.015); box-shadow: var(--shadow-lg), var(--glow-olive); }
  .bat-hero .big { font-size: 62px; font-weight: 800; color: {{BAT_COLOR}}; line-height: 1; text-shadow: 0 4px 18px rgba(0, 0, 0, 0.45); }

  .footer {
    background: #141512; border-top: 2px solid var(--moss); padding: 28px 30px;
    display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center; gap: 20px;
    box-shadow: inset 0 8px 24px rgba(0, 0, 0, 0.45);
  }
  .footer-left { display: flex; align-items: center; gap: 14px; }
  .footer-logo {
    background: #fff; padding: 6px 12px; border-radius: 10px;
    display: inline-flex; align-items: center;
    box-shadow: var(--shadow-sm);
    transition: transform 0.25s var(--pop-ease), box-shadow 0.25s ease;
  }
  .footer-logo:hover { transform: translateY(-4px) scale(1.06); box-shadow: var(--shadow-md), var(--glow-yellow); }
  .footer-logo img { max-height: 40px; max-width: 140px; object-fit: contain; }
  .footer-details { font-size: 13px; color: var(--muted); line-height: 1.6; }
  .footer-details strong { color: var(--yellow); }
  .footer-right { text-align: right; font-size: 13px; color: var(--muted); line-height: 1.6; }
  .footer-right strong { color: var(--text); }

  @media print {
    body { background: #fff; color: #000; padding: 0; }
    .container, .card, .rating-card, .issue-box, .test-section, .bat-hero { box-shadow: none !important; transform: none !important; }
    .tabs, .header-actions { display: none !important; }
    .tab-content { display: block !important; page-break-inside: avoid; }
    #keyboard, #touchpad, #display, #audio, #microphone, #webcam { display: none !important; }
  }
  @media (max-width: 768px) {
    body { padding: 10px; }
    .tab-content, .issue-wrap { padding: 16px; }
    .footer-right { text-align: left; }
  }
</style>
</head>
<body>
<div class="container">
  <div class="header">
    <div class="logo-pill">{{LOGO_HTML}}</div>
    <h1>Hardware Diagnostic Report</h1>
    <div class="brand-sub">Alam Brothers &mdash; Mobile &amp; Laptop Repair</div>
    <p class="meta">Complete System Analysis &bull; Generated: {{TIMESTAMP}} &bull; System: {{MANUFACTURER}} {{MODEL}}</p>
    <div class="serial-badge">Serial Number: {{SYS_SERIAL}}</div>
    <div class="header-actions">
      <a class="pill-btn yellow" href="https://wa.me/919716604586?text=Hi%20Alam%20Brothers%2C%20my%20laptop%20serial%20is%20{{SYS_SERIAL_URL}}" target="_blank">WhatsApp / Contact Us</a>
      <a class="pill-btn outline" href="tel:+919716604586">Call Alam: 9716604586</a>
      <a class="pill-btn outline" href="tel:+917827355571">Call Imran: 7827355571</a>
      <button class="pill-btn outline" onclick="window.print()">Print / Save PDF</button>
    </div>
  </div>

  <div class="issue-wrap">{{ISSUES_HTML}}</div>

  <div class="dual-rating">
    <div class="rating-card">
      <h2>Health Score</h2>
      <p class="subtitle">Current hardware condition &amp; actual faults found</p>
      <div class="score-display">{{HEALTH_SCORE}}/100</div>
      <div class="rating-label">{{HEALTH_LABEL}}</div>
      <div class="progress-bar"><div class="progress-fill" style="width:{{HEALTH_SCORE}}%;"></div></div>
      <p class="subtitle" style="margin-top:12px;">Points Earned: {{EARNED_PTS}} / {{POSSIBLE_PTS}} (Battery counted only when present)</p>
    </div>
    <div class="rating-card perf">
      <h2>Performance Score</h2>
      <p class="subtitle">Estimated relative to 2026 laptop standards</p>
      <div class="score-display">{{PERF_SCORE}}/100</div>
      <div class="rating-label">{{PERF_LABEL}}</div>
      <div class="progress-bar"><div class="progress-fill" style="width:{{PERF_SCORE}}%;"></div></div>
      <div class="component-breakdown">
        <span>CPU ({{CPU_TIER}})</span><div class="component-bar"><div class="component-bar-fill" style="width:{{CPU_PERF}}%;"></div></div><span class="component-score">{{CPU_PERF}}/100</span>
        <span>RAM ({{RAM_TIER}})</span><div class="component-bar"><div class="component-bar-fill" style="width:{{RAM_PERF}}%;"></div></div><span class="component-score">{{RAM_PERF}}/100</span>
        <span>Storage ({{STORAGE_TIER}})</span><div class="component-bar"><div class="component-bar-fill" style="width:{{STORAGE_PERF}}%;"></div></div><span class="component-score">{{STORAGE_PERF}}/100</span>
        <span>GPU ({{GPU_TIER}})</span><div class="component-bar"><div class="component-bar-fill" style="width:{{GPU_PERF}}%;"></div></div><span class="component-score">{{GPU_PERF}}/100</span>
      </div>
    </div>
  </div>

  <div class="tabs">
    <button class="tab-button active" onclick="openTab('overview', event)">Overview</button>
    <button class="tab-button" onclick="openTab('battery', event)">Battery</button>
    <button class="tab-button" onclick="openTab('adapter', event)">Adapter</button>
    <button class="tab-button" onclick="openTab('hardware', event)">Hardware &amp; Errors</button>
    <button class="tab-button" onclick="openTab('keyboard', event)">Keyboard</button>
    <button class="tab-button" onclick="openTab('touchpad', event)">Touchpad</button>
    <button class="tab-button" onclick="openTab('display', event)">Display</button>
    <button class="tab-button" onclick="openTab('audio', event)">Audio</button>
    <button class="tab-button" onclick="openTab('microphone', event)">Microphone</button>
    <button class="tab-button" onclick="openTab('webcam', event)">Webcam</button>
  </div>

  <div id="overview" class="tab-content active">
    <h2>System Overview</h2>
    <div class="cards">
      <div class="card">
        <h3>System Information</h3>
        <div class="card-row"><span class="label">Manufacturer</span><span class="value">{{MANUFACTURER}}</span></div>
        <div class="card-row"><span class="label">Model</span><span class="value">{{MODEL}}</span></div>
        <div class="card-row"><span class="label">Serial Number</span><span class="value"><span class="serial-value">{{SYS_SERIAL}}</span></span></div>
        <div class="card-row"><span class="label">Motherboard</span><span class="value">{{MOBO_PROD}}</span></div>
        <div class="card-row"><span class="label">Motherboard S/N</span><span class="value"><span class="serial-value">{{MOBO_SN}}</span></span></div>
        <div class="card-row"><span class="label">System UUID</span><span class="value"><span class="serial-value">{{SYS_UUID}}</span></span></div>
        <div class="card-row"><span class="label">BIOS Version</span><span class="value">{{BIOS_VER}} ({{BIOS_DATE}})</span></div>
        <div class="card-row"><span class="label">OS</span><span class="value">{{OS_NAME}} {{OS_BUILD}} ({{OS_ARCH}})</span></div>
        <div class="card-row"><span class="label">Activation</span><span class="value" style="color:{{LIC_COLOR}};">{{LIC_STATUS}} ({{LIC_CHANNEL}})</span></div>
      </div>

      <div class="card">
        <h3>Processor (CPU)</h3>
        <div class="card-row"><span class="label">Model</span><span class="value">{{CPU_NAME}}</span></div>
        <div class="card-row"><span class="label">Cores / Threads</span><span class="value">{{CPU_CORES}} / {{CPU_THREADS}}</span></div>
        <div class="card-row"><span class="label">Max Clock</span><span class="value">{{CPU_CLOCK}}</span></div>
        <div class="card-row"><span class="label">L2 / L3 Cache</span><span class="value">{{CPU_L2}} / {{CPU_L3}}</span></div>
        <div class="card-row"><span class="label">Virtualization</span><span class="value">{{VIRT_ENABLED}}</span></div>
        <div class="card-row"><span class="label">Math Benchmark</span><span class="value">{{BENCH_OPS}} ops/sec</span></div>
        <div class="card-row"><span class="label">CPU ID</span><span class="value"><span class="serial-value">{{CPU_ID}}</span></span></div>
      </div>

      <div class="card">
        <h3>Memory (RAM)</h3>
        <div class="card-row"><span class="label">Total RAM</span><span class="value">{{TOTAL_RAM}} GB {{RAM_TYPE}}</span></div>
        <div class="card-row"><span class="label">Speed</span><span class="value">{{RAM_SPEED}}</span></div>
        <div class="card-row"><span class="label">Slots Used / Total</span><span class="value">{{RAM_SLOTS_USED}} / {{RAM_SLOTS_TOTAL}}</span></div>
        <div class="card-row"><span class="label">Channel Mode</span><span class="value">{{RAM_CHANNEL}}</span></div>
        {{RAM_MODULES_HTML}}
      </div>

      <div class="card">
        <h3>Storage ({{STORAGE_COUNT}} Physical Drive(s))</h3>
        <div class="card-row"><span class="label">Total Capacity</span><span class="value">{{TOTAL_STORAGE_GB}} GB</span></div>
        <div class="card-row"><span class="label">NVMe / SATA SSD / HDD</span><span class="value">{{NVME_CNT}} / {{SATA_CNT}} / {{HDD_CNT}}</span></div>
        <div class="card-row"><span class="label">Boot Drive</span><span class="value">{{BOOT_NAME}}</span></div>
        <div class="card-row"><span class="label">C: Free Space</span><span class="value">{{C_FREE}}</span></div>
        <div class="card-row"><span class="label">Write Speed (64MB WT)</span><span class="value">{{WRITE_SPD}}</span></div>
        <div class="card-row"><span class="label">Read Speed (64MB)</span><span class="value">{{READ_SPD}}</span></div>
        {{STORAGE_HTML}}
      </div>

      <div class="card">
        <h3>Graphics &amp; Display</h3>
        <div class="card-row"><span class="label">Resolution</span><span class="value">{{RES_STR}} @ {{REF_STR}}</span></div>
        <div class="card-row"><span class="label">Screen Size (est.)</span><span class="value">{{SCREEN_SIZE}}</span></div>
        <div class="card-row"><span class="label">Touchscreen</span><span class="value">{{TOUCH_STR}}</span></div>
        {{GPU_HTML}}
      </div>

      <div class="card">
        <h3>Network &amp; Connectivity</h3>
        <div class="card-row"><span class="label">Wi-Fi Adapter</span><span class="value">{{WIFI_NAME}}</span></div>
        <div class="card-row"><span class="label">Status / Link Speed</span><span class="value">{{WIFI_STATE}} / {{WIFI_LINK}}</span></div>
        <div class="card-row"><span class="label">Signal Strength</span><span class="value">{{WIFI_SIG}}</span></div>
        <div class="card-row"><span class="label">Bluetooth</span><span class="value">{{BT_STATUS}}</span></div>
        <div class="card-row"><span class="label">Ethernet</span><span class="value">{{ETH_STATUS}}</span></div>
        <div class="card-row"><span class="label">Webcam</span><span class="value" style="color:{{CAM_COLOR}};">{{CAM_STATUS}}</span></div>
      </div>
    </div>
  </div>

  <div id="battery" class="tab-content">
    <h2>Battery Analysis</h2>
    <div class="bat-hero">
      <div class="big">{{BAT_HERO_PCT}}</div>
      <div style="font-size:20px; font-weight:700; margin-top:8px;">{{BAT_RATING}}</div>
      <div style="font-size:13px; color:var(--muted); margin-top:6px;">Wear: {{BAT_WEAR}}% &bull; Cycle Count: {{BAT_CYCLES}} &bull; Design: {{BAT_DESIGN}} mWh &bull; Full Charge: {{BAT_FULL}} mWh</div>
    </div>
    <div class="cards">
      <div class="card">
        <h3>Capacity &amp; Health</h3>
        <div class="card-row"><span class="label">Design Capacity</span><span class="value">{{BAT_DESIGN}} mWh</span></div>
        <div class="card-row"><span class="label">Full Charge Capacity</span><span class="value">{{BAT_FULL}} mWh</span></div>
        <div class="card-row"><span class="label">Current Charge</span><span class="value">{{BAT_PCT}}</span></div>
        <div class="card-row"><span class="label">Health %</span><span class="value" style="color:{{BAT_COLOR}};">{{BAT_HERO_PCT}}</span></div>
      </div>
      <div class="card">
        <h3>Electrical Details</h3>
        <div class="card-row"><span class="label">Status</span><span class="value">{{BAT_STATUS}}</span></div>
        <div class="card-row"><span class="label">Cycle Count</span><span class="value">{{BAT_CYCLES}}</span></div>
        <div class="card-row"><span class="label">Chemistry</span><span class="value">{{BAT_CHEM}}</span></div>
        <div class="card-row"><span class="label">Manufacturer</span><span class="value">{{BAT_MFG}}</span></div>
        <div class="card-row"><span class="label">Voltage</span><span class="value">{{BAT_VOLT}}</span></div>
        <div class="card-row"><span class="label">Live Rate</span><span class="value">{{BAT_RATE}}</span></div>
      </div>
    </div>
  </div>

  <div id="adapter" class="tab-content">
    <h2>AC Adapter / Charger Check</h2>
    {{ADAPTER_HTML}}
  </div>

  <div id="hardware" class="tab-content">
    <h2>Temperature, Peripherals &amp; Device Manager Errors</h2>
    <div class="cards">
      <div class="card">
        <h3>Thermal Stress Check (6s)</h3>
        <div class="card-row"><span class="label">Temp Before</span><span class="value">{{TEMP_BEFORE}}</span></div>
        <div class="card-row"><span class="label">Temp After</span><span class="value">{{TEMP_AFTER}}</span></div>
        <div class="card-row"><span class="label">Delta</span><span class="value">{{TEMP_DELTA}}</span></div>
        <div class="card-row"><span class="label">Assessment</span><span class="value" style="color:{{TEMP_COLOR}};">{{TEMP_NOTE}}</span></div>
      </div>
      <div class="card">
        <h3>Device Manager Errors</h3>
        {{PNP_ERRORS_HTML}}
      </div>
      <div class="card">
        <h3>Audio &amp; Input</h3>
        {{AUDIO_HTML}}
        <div class="card-row"><span class="label">Keyboards Detected</span><span class="value">{{KBD_CNT}}</span></div>
        <div class="card-row"><span class="label">Pointing Devices</span><span class="value">{{PTR_CNT}}</span></div>
        <div class="card-row"><span class="label">Webcam Device</span><span class="value" style="color:{{CAM_COLOR}};">{{CAM_DETAIL}}</span></div>
      </div>
    </div>
  </div>

  <div id="keyboard" class="tab-content">
    <h2>Keyboard Test</h2>
    <div class="test-section">
      <p style="color:var(--muted); margin-bottom:10px;">Har key ek baar dabao — kaam karne wali key <strong style="color:var(--olive);">green</strong> ho jayegi. Jo key green na ho woh faulty hai.</p>
      <div id="kbdProgress" style="font-weight:700; color:var(--yellow); margin-bottom:8px;">0 / 0 keys confirmed</div>
      <div id="keyboard-display"></div>
      <button class="test-button" onclick="resetKeyboard()">Reset Test</button>
    </div>
  </div>

  <div id="touchpad" class="tab-content">
    <h2>Touchpad / Mouse Test</h2>
    <div class="test-section">
      <div class="status-grid">
        <div class="status-item"><span class="label">Left Click</span><span class="value" id="leftClickStatus" style="color:var(--danger);">Not Tested</span></div>
        <div class="status-item"><span class="label">Right Click</span><span class="value" id="rightClickStatus" style="color:var(--danger);">Not Tested</span></div>
        <div class="status-item"><span class="label">Movement</span><span class="value" id="moveStatus" style="color:var(--danger);">Not Tested</span></div>
        <div class="status-item"><span class="label">Drag</span><span class="value" id="dragStatus" style="color:var(--danger);">Not Tested</span></div>
      </div>
      <canvas id="touchpad-canvas" class="touchpad-test" width="820" height="340"></canvas>
      <div style="margin-top:12px;">
        <button class="test-button" onclick="clearCanvas()">Clear</button>
        <button class="test-button" onclick="drawColor='#1c1d1a'">Black</button>
        <button class="test-button" onclick="drawColor='#ef4444'">Red</button>
        <button class="test-button" onclick="drawColor='#33622c'">Green</button>
      </div>
    </div>
  </div>

  <div id="display" class="tab-content">
    <h2>Display Dead-Pixel Test</h2>
    <div class="test-section">
      <p style="color:var(--muted); margin-bottom:14px;">Color click karke fullscreen dead/stuck pixels ya white spots check karein. Exit ke liye ESC ya click karein.</p>
      <button class="test-button" style="background:#000;" onclick="testColorFullscreen('black')">Black</button>
      <button class="test-button" style="background:#fff; color:#000;" onclick="testColorFullscreen('white')">White</button>
      <button class="test-button" style="background:#e11d48;" onclick="testColorFullscreen('red')">Red</button>
      <button class="test-button" style="background:#16a34a;" onclick="testColorFullscreen('lime')">Green</button>
      <button class="test-button" style="background:#2563eb;" onclick="testColorFullscreen('blue')">Blue</button>
    </div>
  </div>

  <div id="audio" class="tab-content">
    <h2>Speaker Audio Test</h2>
    <div class="test-section">
      <button class="test-button" onclick="playTone(-1)">Test Left Speaker</button>
      <button class="test-button" onclick="playTone(1)">Test Right Speaker</button>
      <button class="test-button" onclick="playTone(0)">Test Both Speakers</button>
      <button class="test-button" onclick="playSweep()">200Hz–2kHz Sweep</button>
    </div>
  </div>

  <div id="microphone" class="tab-content">
    <h2>Microphone Test</h2>
    <div class="test-section">
      <select id="micSelect" class="mic-select" style="margin-bottom:12px;"><option value="">Select microphone...</option></select>
      <button class="test-button" id="micStartBtn" onclick="startMicTest()">Start Test</button>
      <button class="test-button" id="micStopBtn" onclick="stopMicTest()" style="display:none; background:#b91c1c;">Stop</button>
      <div class="mic-level-container" style="margin-top:14px;"><div class="mic-level-bar" id="micLevelBar"></div></div>
      <div id="micStatus" style="margin-top:8px; color:var(--muted);">Not tested</div>
    </div>
  </div>

  <div id="webcam" class="tab-content">
    <h2>Webcam Test</h2>
    <div class="test-section">
      <button class="test-button" id="camStartBtn" onclick="startCamTest()">Start Camera</button>
      <button class="test-button" id="camStopBtn" onclick="stopCamTest()" style="display:none; background:#b91c1c;">Stop Camera</button>
      <button class="test-button" id="camPhotoBtn" onclick="takePhoto()" style="display:none;">Take Photo</button>
      <div id="camStatus" style="margin:10px 0; color:var(--muted);">Not started</div>
      <div style="display:flex; gap:16px; flex-wrap:wrap;">
      <video id="camPreview" autoplay playsinline style="flex:1; min-width:280px; max-height:360px; background:#000; border-radius:8px; display:none;"></video>
        <canvas id="camCanvas" style="flex:1; min-width:280px; max-height:360px; background:#141512; border-radius:8px;"></canvas>
      </div>
    </div>
  </div>

  <div class="footer">
    <div class="footer-left">
      <div class="footer-logo">{{LOGO_HTML}}</div>
      <div class="footer-details">
        <strong>ALAM BROTHERS &mdash; MOBILE &amp; LAPTOP REPAIR</strong><br>
        All Mobile, Tab &amp; Laptop Sale, Purchase &amp; Accessories<br>
        G-6, Ground Floor, Manjusha Building No 57, Nehru Place, New Delhi 110019
      </div>
    </div>
    <div class="footer-right">
      Alam: <strong>9716604586</strong> &bull; Imran: <strong>7827355571</strong><br>
      Deals in: Dell &bull; HP &bull; Apple &bull; Lenovo<br>
      Generated: {{TIMESTAMP}}
    </div>
  </div>
</div>

<script>
let drawColor = '#1c1d1a';
function openTab(tabName, evt) {
  document.querySelectorAll('.tab-content').forEach(el => el.classList.remove('active'));
  document.querySelectorAll('.tab-button').forEach(el => el.classList.remove('active'));
  const t = document.getElementById(tabName);
  if (t) t.classList.add('active');
  if (evt && evt.currentTarget) evt.currentTarget.classList.add('active');
  if (tabName === 'keyboard') initKeyboard();
  if (tabName === 'touchpad') initCanvas();
}

const KBD_ROWS = [
  [['Escape','Esc'],['F1','F1'],['F2','F2'],['F3','F3'],['F4','F4'],['F5','F5'],['F6','F6'],['F7','F7'],['F8','F8'],['F9','F9'],['F10','F10'],['F11','F11'],['F12','F12']],
  [['Backquote','`'],['Digit1','1'],['Digit2','2'],['Digit3','3'],['Digit4','4'],['Digit5','5'],['Digit6','6'],['Digit7','7'],['Digit8','8'],['Digit9','9'],['Digit0','0'],['Minus','-'],['Equal','='],['Backspace','Bksp',2]],
  [['Tab','Tab',1.5],['KeyQ','Q'],['KeyW','W'],['KeyE','E'],['KeyR','R'],['KeyT','T'],['KeyY','Y'],['KeyU','U'],['KeyI','I'],['KeyO','O'],['KeyP','P'],['BracketLeft','['],['BracketRight',']'],['Backslash','\\',1.5]],
  [['CapsLock','Caps',1.7],['KeyA','A'],['KeyS','S'],['KeyD','D'],['KeyF','F'],['KeyG','G'],['KeyH','H'],['KeyJ','J'],['KeyK','K'],['KeyL','L'],['Semicolon',';'],['Quote',"'"],['Enter','Enter',1.8]],
  [['ShiftLeft','Shift',2.2],['KeyZ','Z'],['KeyX','X'],['KeyC','C'],['KeyV','V'],['KeyB','B'],['KeyN','N'],['KeyM','M'],['Comma',','],['Period','.'],['Slash','/'],['ShiftRight','Shift',2.2]],
  [['ControlLeft','Ctrl',1.4],['MetaLeft','Win'],['AltLeft','Alt'],['Space','Space',4.5],['AltRight','Alt'],['ControlRight','Ctrl',1.4],['ArrowLeft','\u2190'],['ArrowUp','\u2191'],['ArrowDown','\u2193'],['ArrowRight','\u2192']]
];
let kbdReady = false;
function initKeyboard() {
  if (kbdReady) { updateKbdProgress(); return; }
  const host = document.getElementById('keyboard-display');
  const box = document.createElement('div'); box.className = 'kbd-mockup';
  KBD_ROWS.forEach(r => {
    const rd = document.createElement('div'); rd.className = 'kbd-row';
    r.forEach(k => {
      const kd = document.createElement('div'); kd.className = 'kbd-key'; kd.id = 'key-' + k[0];
      kd.textContent = k[1]; kd.style.flexGrow = k[2] || 1;
      rd.appendChild(kd);
    });
    box.appendChild(rd);
  });
  host.innerHTML = ''; host.appendChild(box);
  document.addEventListener('keydown', e => {
    if (!document.getElementById('keyboard').classList.contains('active')) return;
    e.preventDefault();
    const el = document.getElementById('key-' + e.code);
    if (el) { el.classList.add('pressed','tested'); updateKbdProgress(); }
  });
  document.addEventListener('keyup', e => {
    const el = document.getElementById('key-' + e.code);
    if (el) el.classList.remove('pressed');
  });
  kbdReady = true; updateKbdProgress();
}
function updateKbdProgress() {
  const t = document.querySelectorAll('.kbd-key.tested').length;
  const a = document.querySelectorAll('.kbd-key').length;
  document.getElementById('kbdProgress').textContent = t + ' / ' + a + ' keys confirmed' + (a > 0 && t === a ? ' \u2014 All keys working!' : '');
}
function resetKeyboard() {
  document.querySelectorAll('.kbd-key').forEach(k => k.classList.remove('tested','pressed'));
  updateKbdProgress();
}

let padReady = false;
function initCanvas() {
  if (padReady) return;
  const c = document.getElementById('touchpad-canvas');
  const ctx = c.getContext('2d');
  let drawing = false, lx = 0, ly = 0;
  function pos(e) {
    const r = c.getBoundingClientRect();
    const cx = e.touches ? e.touches[0].clientX : e.clientX;
    const cy = e.touches ? e.touches[0].clientY : e.clientY;
    return { x: (cx - r.left) * (c.width / r.width), y: (cy - r.top) * (c.height / r.height) };
  }
  function setOk(id) { const el = document.getElementById(id); el.textContent = 'Working'; el.style.color = '#91ad60'; }
  c.addEventListener('mousedown', e => { drawing = true; const p = pos(e); lx = p.x; ly = p.y; setOk(e.button === 2 ? 'rightClickStatus' : 'leftClickStatus'); });
  c.addEventListener('mousemove', e => {
    setOk('moveStatus'); if (!drawing) return;
    const p = pos(e); ctx.strokeStyle = drawColor; ctx.lineWidth = 3; ctx.lineCap = 'round';
    ctx.beginPath(); ctx.moveTo(lx, ly); ctx.lineTo(p.x, p.y); ctx.stroke(); lx = p.x; ly = p.y; setOk('dragStatus');
  });
  window.addEventListener('mouseup', () => drawing = false);
  c.addEventListener('contextmenu', e => { e.preventDefault(); setOk('rightClickStatus'); });
  padReady = true;
}
function clearCanvas() { const c = document.getElementById('touchpad-canvas'); c.getContext('2d').clearRect(0,0,c.width,c.height); }

function testColorFullscreen(color) {
  const ov = document.createElement('div');
  ov.style.cssText = 'position:fixed;inset:0;background:' + color + ';z-index:99999;cursor:none;';
  document.body.appendChild(ov);
  if (ov.requestFullscreen) ov.requestFullscreen().catch(() => {});
  const close = () => {
    if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
    ov.remove(); document.removeEventListener('keydown', onEsc);
  };
  const onEsc = e => { if (e.key === 'Escape') close(); };
  ov.addEventListener('click', close); document.addEventListener('keydown', onEsc);
}

let actx = null;
function getCtx() { if (!actx) actx = new (window.AudioContext || window.webkitAudioContext)(); return actx; }
function playTone(pan) {
  const ctx = getCtx(), osc = ctx.createOscillator(), gn = ctx.createGain(), pn = ctx.createStereoPanner();
  osc.frequency.value = 440; pn.pan.value = pan;
  osc.connect(gn); gn.connect(pn); pn.connect(ctx.destination);
  osc.start(); setTimeout(() => osc.stop(), 900);
}
function playSweep() {
  const ctx = getCtx(), osc = ctx.createOscillator(), gn = ctx.createGain();
  osc.frequency.setValueAtTime(200, ctx.currentTime);
  osc.frequency.exponentialRampToValueAtTime(2000, ctx.currentTime + 2);
  osc.connect(gn); gn.connect(ctx.destination);
  osc.start(); setTimeout(() => osc.stop(), 2000);
}

let micStream = null, micAnim = null;
async function startMicTest() {
  try {
    micStream = await navigator.mediaDevices.getUserMedia({ audio: true });
    const ctx = getCtx(), src = ctx.createMediaStreamSource(micStream), an = ctx.createAnalyser();
    an.fftSize = 256; src.connect(an);
    document.getElementById('micStartBtn').style.display = 'none';
    document.getElementById('micStopBtn').style.display = 'inline-block';
    document.getElementById('micStatus').textContent = 'Listening...';
    const arr = new Uint8Array(an.frequencyBinCount);
    const tick = () => {
      an.getByteFrequencyData(arr);
      const pct = Math.min(100, Math.round((arr.reduce((a,b)=>a+b,0)/arr.length)/128*100));
      document.getElementById('micLevelBar').style.width = pct + '%';
      if (pct > 10) document.getElementById('micStatus').textContent = 'Working \u2014 Audio detected (' + pct + '%)';
      micAnim = requestAnimationFrame(tick);
    }; tick();
    const devs = (await navigator.mediaDevices.enumerateDevices()).filter(d => d.kind === 'audioinput');
    const sel = document.getElementById('micSelect');
    sel.innerHTML = devs.map((d,i)=>'<option>'+(d.label||'Mic '+(i+1))+'</option>').join('');
  } catch (e) { document.getElementById('micStatus').textContent = 'Error: ' + e.message; }
}
function stopMicTest() {
  if (micStream) { micStream.getTracks().forEach(t=>t.stop()); micStream = null; }
  if (micAnim) cancelAnimationFrame(micAnim);
  document.getElementById('micStartBtn').style.display = 'inline-block';
  document.getElementById('micStopBtn').style.display = 'none';
  document.getElementById('micLevelBar').style.width = '0%';
}

let camStream = null;
async function startCamTest() {
  try {
    camStream = await navigator.mediaDevices.getUserMedia({ video: true });
    const v = document.getElementById('camPreview'); v.srcObject = camStream; v.style.display = 'block';
    document.getElementById('camStartBtn').style.display = 'none';
    document.getElementById('camStopBtn').style.display = 'inline-block';
    document.getElementById('camPhotoBtn').style.display = 'inline-block';
    v.onloadedmetadata = () => document.getElementById('camStatus').textContent = 'Working (' + v.videoWidth + 'x' + v.videoHeight + ')';
  } catch (e) { document.getElementById('camStatus').textContent = 'Error: ' + e.message; }
}
function stopCamTest() {
  if (camStream) { camStream.getTracks().forEach(t=>t.stop()); camStream = null; }
  document.getElementById('camPreview').style.display = 'none';
  document.getElementById('camStartBtn').style.display = 'inline-block';
  document.getElementById('camStopBtn').style.display = 'none';
  document.getElementById('camPhotoBtn').style.display = 'none';
  document.getElementById('camStatus').textContent = 'Stopped';
}
function takePhoto() {
  const v = document.getElementById('camPreview'), c = document.getElementById('camCanvas');
  c.width = v.videoWidth; c.height = v.videoHeight; c.getContext('2d').drawImage(v, 0, 0);
}
</script>
</body>
</html>
'@

$licColor = if ($licOk) { '#91ad60' } else { '#ef4444' }
$batHeroPct = if ($HasBattery -and $BatDesign -gt 0) { "$BatHealthPct%" } else { "N/A" }

$Replacements = @{
    '{{LOGO_HTML}}'        = $LogoHtml
    '{{TIMESTAMP}}'        = HtmlEnc $Timestamp
    '{{MANUFACTURER}}'     = HtmlEnc $Manufacturer
    '{{MODEL}}'            = HtmlEnc $Model
    '{{SYS_SERIAL}}'       = HtmlEnc $SysSerialDisplay
    '{{SYS_SERIAL_URL}}'   = [Uri]::EscapeDataString($SysSerialDisplay)
    '{{ISSUES_HTML}}'      = $IssuesHtml
    '{{HEALTH_SCORE}}'     = "$HealthScore"
    '{{HEALTH_LABEL}}'     = HtmlEnc $HealthLabel
    '{{EARNED_PTS}}'       = "$Earned"
    '{{POSSIBLE_PTS}}'     = "$Possible"
    '{{PERF_SCORE}}'       = "$PerfScore"
    '{{PERF_LABEL}}'       = HtmlEnc $PerfLabel
    '{{CPU_TIER}}'         = HtmlEnc $CpuTier
    '{{CPU_PERF}}'         = "$CpuPerf"
    '{{RAM_TIER}}'         = HtmlEnc $RamTier
    '{{RAM_PERF}}'         = "$RamPerf"
    '{{STORAGE_TIER}}'     = HtmlEnc $StorageTier
    '{{STORAGE_PERF}}'     = "$StoragePerf"
    '{{GPU_TIER}}'         = HtmlEnc $GpuTier
    '{{GPU_PERF}}'         = "$GpuPerf"
    '{{MOBO_PROD}}'        = HtmlEnc $MoboProduct
    '{{MOBO_SN}}'          = HtmlEnc $MoboSerial
    '{{SYS_UUID}}'         = HtmlEnc $SystemUUID
    '{{BIOS_VER}}'         = HtmlEnc $BiosVer
    '{{BIOS_DATE}}'        = HtmlEnc $BiosDate
    '{{OS_NAME}}'          = HtmlEnc $OsName
    '{{OS_BUILD}}'         = HtmlEnc $OsBuild
    '{{OS_ARCH}}'          = HtmlEnc $OsArch
    '{{LIC_STATUS}}'       = HtmlEnc $licStatus
    '{{LIC_CHANNEL}}'      = HtmlEnc $licChannel
    '{{LIC_COLOR}}'        = $licColor
    '{{CPU_NAME}}'         = HtmlEnc $CpuName
    '{{CPU_CORES}}'        = "$CpuCores"
    '{{CPU_THREADS}}'      = "$CpuThreads"
    '{{CPU_CLOCK}}'        = HtmlEnc $CpuClock
    '{{CPU_L2}}'           = HtmlEnc $CpuL2
    '{{CPU_L3}}'           = HtmlEnc $CpuL3
    '{{VIRT_ENABLED}}'     = HtmlEnc $VirtEnabled
    '{{BENCH_OPS}}'        = "$BenchOps"
    '{{CPU_ID}}'           = HtmlEnc $CpuId
    '{{TOTAL_RAM}}'        = "$TotalRamGB"
    '{{RAM_TYPE}}'         = HtmlEnc $RamType
    '{{RAM_SPEED}}'        = HtmlEnc $RamSpeedDisplay
    '{{RAM_SLOTS_USED}}'   = "$UsedSlots"
    '{{RAM_SLOTS_TOTAL}}'  = "$TotalSlots"
    '{{RAM_CHANNEL}}'      = HtmlEnc $ChannelMode
    '{{RAM_MODULES_HTML}}' = $RamModulesHtml
    '{{STORAGE_COUNT}}'    = "$StorageCount"
    '{{TOTAL_STORAGE_GB}}' = "$TotalStorageGB"
    '{{NVME_CNT}}'         = "$NvmeCount"
    '{{SATA_CNT}}'         = "$SataSsdCount"
    '{{HDD_CNT}}'          = "$HddCount"
    '{{BOOT_NAME}}'        = HtmlEnc $BootDriveName
    '{{C_FREE}}'           = HtmlEnc $cFreeTxt
    '{{WRITE_SPD}}'        = HtmlEnc $WriteSpeedTxt
    '{{READ_SPD}}'         = HtmlEnc $ReadSpeedTxt
    '{{STORAGE_HTML}}'     = $StorageHtml
    '{{RES_STR}}'          = HtmlEnc $ResolutionStr
    '{{REF_STR}}'          = HtmlEnc $RefreshStr
    '{{SCREEN_SIZE}}'      = HtmlEnc $ScreenSizeStr
    '{{TOUCH_STR}}'        = HtmlEnc $TouchscreenStr
    '{{GPU_HTML}}'         = $GpuHtml
    '{{WIFI_NAME}}'        = HtmlEnc $WifiName
    '{{WIFI_STATE}}'       = HtmlEnc $WifiState
    '{{WIFI_LINK}}'        = HtmlEnc $WifiLink
    '{{WIFI_SIG}}'         = HtmlEnc $WifiSig
    '{{BT_STATUS}}'        = HtmlEnc $BtStatus
    '{{ETH_STATUS}}'       = HtmlEnc $EthStatus
    '{{CAM_STATUS}}'       = HtmlEnc $CamStatus
    '{{CAM_COLOR}}'        = $CamColor
    '{{CAM_DETAIL}}'       = HtmlEnc $CamDetail
    '{{BAT_COLOR}}'        = $BatColor
    '{{BAT_HERO_PCT}}'     = HtmlEnc $batHeroPct
    '{{BAT_RATING}}'       = HtmlEnc $BatRating
    '{{BAT_WEAR}}'         = "$BatWearPct"
    '{{BAT_CYCLES}}'       = HtmlEnc $BatCycles
    '{{BAT_DESIGN}}'       = "$([math]::Round($BatDesign))"
    '{{BAT_FULL}}'         = "$([math]::Round($BatFull))"
    '{{BAT_PCT}}'          = HtmlEnc $BatPct
    '{{BAT_STATUS}}'       = HtmlEnc $BatStatus
    '{{BAT_CHEM}}'         = HtmlEnc $BatChem
    '{{BAT_MFG}}'          = HtmlEnc $BatMfg
    '{{BAT_VOLT}}'         = HtmlEnc $BatVolt
    '{{BAT_RATE}}'         = HtmlEnc $BatRate
    '{{ADAPTER_HTML}}'     = $AdapterStabilityHtml
    '{{TEMP_BEFORE}}'      = HtmlEnc $TempBeforeStr
    '{{TEMP_AFTER}}'       = HtmlEnc $TempAfterStr
    '{{TEMP_DELTA}}'       = HtmlEnc $TempDeltaStr
    '{{TEMP_NOTE}}'        = HtmlEnc $TempNote
    '{{TEMP_COLOR}}'       = $TempStatusColor
    '{{PNP_ERRORS_HTML}}'  = $PnpErrorHtml
    '{{AUDIO_HTML}}'       = $AudioHtml
    '{{KBD_CNT}}'          = "$kbdCount"
    '{{PTR_CNT}}'          = "$ptrCount"
}

$FinalHtml = $HtmlTemplate
foreach ($k in $Replacements.Keys) {
    $FinalHtml = $FinalHtml.Replace($k, $Replacements[$k])
}

[System.IO.File]::WriteAllText($ReportPath, $FinalHtml, [System.Text.Encoding]::UTF8)
Write-Host ""
Write-Host "  [DONE] Report Saved: $ReportPath" -ForegroundColor Green
Start-Process $ReportPath
