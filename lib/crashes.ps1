$script:BugChecks = @{
    '0xa'   = 'IRQL_NOT_LESS_OR_EQUAL', 'driver', 'A driver touched memory it shouldn''t. Usually a driver, sometimes bad RAM.'
    '0x1a'  = 'MEMORY_MANAGEMENT', 'hardware', 'Windows found a memory problem. Often faulty RAM, sometimes a driver.'
    '0x1e'  = 'KMODE_EXCEPTION_NOT_HANDLED', 'driver', 'A driver crashed in a way Windows could not recover from.'
    '0x3b'  = 'SYSTEM_SERVICE_EXCEPTION', 'driver', 'A driver or system service crashed. Often a graphics or antivirus driver.'
    '0x50'  = 'PAGE_FAULT_IN_NONPAGED_AREA', 'hardware', 'Windows asked for memory that was not there. Bad RAM, a driver, or a damaged disk.'
    '0x7a'  = 'KERNEL_DATA_INPAGE_ERROR', 'disk', 'Windows could not read data from the drive. Check the drive health and its cable.'
    '0x7e'  = 'SYSTEM_THREAD_EXCEPTION_NOT_HANDLED', 'driver', 'A driver crashed. Update or roll back recently changed drivers.'
    '0x9f'  = 'DRIVER_POWER_STATE_FAILURE', 'driver', 'A driver did not respond while the PC slept or woke. Often a USB, Wi-Fi or graphics driver.'
    '0xc2'  = 'BAD_POOL_CALLER', 'driver', 'A driver made an invalid memory request.'
    '0xc5'  = 'DRIVER_CORRUPTED_EXPOOL', 'driver', 'A driver damaged system memory.'
    '0xd1'  = 'DRIVER_IRQL_NOT_LESS_OR_EQUAL', 'driver', 'A driver used memory incorrectly. Often network or graphics drivers.'
    '0xf4'  = 'CRITICAL_OBJECT_TERMINATION', 'disk', 'A process Windows needs to run was stopped. Often a failing drive.'
    '0x116' = 'VIDEO_TDR_FAILURE', 'driver', 'The graphics driver stopped responding. Update it, and check GPU temperature.'
    '0x124' = 'WHEA_UNCORRECTABLE_ERROR', 'hardware', 'The hardware reported a fatal error. Think failing CPU or RAM, overheating, or bad overclock.'
    '0x133' = 'DPC_WATCHDOG_VIOLATION', 'driver', 'A driver took too long. Often storage drivers or old SSD firmware.'
    '0x139' = 'KERNEL_SECURITY_CHECK_FAILURE', 'driver', 'Windows found corrupted data. Drivers or RAM.'
    '0x154' = 'UNEXPECTED_STORE_EXCEPTION', 'disk', 'The storage system failed. Check the SSD health.'
}

function Get-BugcheckInfo($Code) {
    if (-not $Code) {
        return @{ code = $null; name = 'POWER_LOSS_OR_FORCED_RESTART'; category = 'power'
                  meaning = 'No crash code. Power was cut, the power button was held, or the PC shut down from overheating or a failing power supply.' }
    }
    $row = $script:BugChecks['0x{0:x}' -f [long]$Code]
    if (-not $row) { $row = 'UNKNOWN', 'unknown', 'Not in our list. Search the code online with the word "bugcheck".' }
    @{ code = '0x{0:X8}' -f [long]$Code; name = $row[0]; category = $row[1]; meaning = $row[2] }
}

function Get-Events($Filter) { @(Get-WinEvent -FilterHashtable $Filter -ErrorAction SilentlyContinue) }

function Get-CrashReport([int]$Days = 30) {
    $since = (Get-Date).AddDays(-$Days)
    $iso = 'yyyy-MM-ddTHH:mm:ss'

    # Collect the raw events that mean "the PC went down badly"
    $raw = @()
    foreach ($e in (Get-Events @{ LogName='System'; ProviderName='Microsoft-Windows-Kernel-Power'; Id=41; StartTime=$since })) {
        $raw += @{ time = $e.TimeCreated; id = 41; code = [long]$e.Properties[0].Value }
    }
    foreach ($e in (Get-Events @{ LogName='System'; ProviderName='Microsoft-Windows-WER-SystemErrorReporting'; Id=1001; StartTime=$since })) {
        $m = [regex]::Match($e.Message, '0x[0-9a-fA-F]+')
        $raw += @{ time = $e.TimeCreated; id = 1001; code = $(if ($m.Success) { [Convert]::ToInt64($m.Value.Substring(2), 16) }) }
    }
    foreach ($e in (Get-Events @{ LogName='System'; Id=6008; StartTime=$since })) {
        $raw += @{ time = $e.TimeCreated; id = 6008; code = $null }
    }

    # One crash writes 2-4 events. Merge events less than 10 minutes apart
    $groups = [Collections.ArrayList]::new()
    foreach ($r in ($raw | Sort-Object { $_.time })) {
        $last = if ($groups.Count) { $groups[$groups.Count - 1] }
        if ($last -and ($r.time - $last.end).TotalMinutes -lt 10) {
            $last.end = $r.time; $last.ids += $r.id
            if ($r.code) { $last.code = $r.code } elseif ($null -eq $last.code) { $last.code = $r.code }
        } else {
            [void]$groups.Add(@{ start = $r.time; end = $r.time; ids = @($r.id); code = $r.code })
        }
    }
    $incidents = @($groups | Sort-Object { $_.start } -Descending | ForEach-Object {
        $info = Get-BugcheckInfo $_.code
        $info.time = $_.start.ToString($iso)
        $info.kind = $(if ($_.code) { 'blue screen' } else { 'unexpected shutdown' })
        $info.events = @($_.ids | Sort-Object -Unique)
        $info
    })

    # Hardware error reports (WHEA)
    $whea = Get-Events @{ LogName='System'; ProviderName='Microsoft-Windows-WHEA-Logger'; StartTime=$since }

    # Apps that crash (1000) or freeze (1002) the most
    $appEvents = (Get-Events @{ LogName='Application'; ProviderName='Application Error'; Id=1000; StartTime=$since }) +
                 (Get-Events @{ LogName='Application'; ProviderName='Application Hang';  Id=1002; StartTime=$since })
    $apps = @($appEvents | Group-Object { $_.Properties[0].Value } | Sort-Object Count -Descending |
        Select-Object -First 5 | ForEach-Object {
            $module = $_.Group | Where-Object Id -eq 1000 | ForEach-Object { $_.Properties[3].Value } |
                      Group-Object | Sort-Object Count -Descending | Select-Object -First 1
            @{ app = $_.Name; count = $_.Count
               last = ($_.Group | Sort-Object TimeCreated -Descending)[0].TimeCreated.ToString($iso)
               topModule = $module.Name }
        })

    # Dump files
    $dumpFiles = @(Get-ChildItem "$env:SystemRoot\Minidump\*.dmp" -ErrorAction SilentlyContinue) +
                 @(Get-Item "$env:SystemRoot\MEMORY.DMP" -ErrorAction SilentlyContinue)
    $dumps = @($dumpFiles | Sort-Object LastWriteTime -Descending | Select-Object -First 10 | ForEach-Object {
        @{ name = $_.Name; sizeMB = [math]::Round($_.Length / 1MB, 1); time = $_.LastWriteTime.ToString($iso) } })

    # Plain-English findings
    $findings = @()
    if (-not $incidents.Count) { $findings += "No crashes or unexpected restarts in the last $Days days." }
    foreach ($g in ($incidents | Group-Object { $_.name } | Where-Object Count -ge 3)) {
        $findings += "$($g.Name) happened $($g.Count) times. Repeats of one code usually point to a single cause."
    }
    if ($whea.Count) { $findings += "$($whea.Count) hardware error reports (WHEA). Repeats can mean a failing CPU, RAM or drive, or overheating." }
    foreach ($a in ($apps | Where-Object { $_.count -ge 5 })) { $findings += "$($a.app) crashed or froze $($a.count) times. Update or reinstall it." }

    @{ days = $Days; incidents = $incidents; findings = $findings
       hardwareErrors = @{ count = $whea.Count; latest = $(if ($whea) { $whea[0].TimeCreated.ToString($iso) }) }
       appCrashes = $apps; dumps = $dumps }
}