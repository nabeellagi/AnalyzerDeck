$script:Scans = @{}
$script:Rank  = @{ good = 0; warn = 1; bad = 2 }

function Get-DriveHealth {
    foreach ($d in Get-PhysicalDisk) {
        $r = $d | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue
        $type = $(if ("$($d.MediaType)" -in 'SSD', 'HDD') { "$($d.MediaType)" } else { 'Unknown' })
        $temp = $(if ($r.Temperature) { [int]$r.Temperature })

        $issues = @()   # each: level + message
        if ("$($d.HealthStatus)" -ne 'Healthy') {
            $issues += @{ level = 'bad'; msg = "Windows reports this drive as $($d.HealthStatus). Back up your files now." } }
        if ($r.ReadErrorsUncorrected -or $r.WriteErrorsUncorrected) {
            $issues += @{ level = 'bad'; msg = "The drive has errors it could not correct. Back up your files now." } }
        elseif ($r.ReadErrorsTotal -or $r.WriteErrorsTotal) {
            $issues += @{ level = 'warn'; msg = "The drive has logged read or write errors. Keep an eye on it." } }
        if ($r.Wear -ge 80) { $issues += @{ level = 'warn'; msg = "The SSD has used $($r.Wear)% of its rated life." } }
        if ($temp -ge $(if ($type -eq 'HDD') { 55 } else { 70 })) {
            $issues += @{ level = 'warn'; msg = "Running hot at $temp C. Check airflow." } }

        $verdict = 'good'
        foreach ($i in $issues) { if ($script:Rank[$i.level] -gt $script:Rank[$verdict]) { $verdict = $i.level } }

        @{ name = $d.FriendlyName; type = $type; bus = "$($d.BusType)"; sizeGB = [math]::Round($d.Size / 1GB)
           health = "$($d.HealthStatus)"; temperatureC = $temp; wearPercent = $r.Wear
           powerOnHours = $r.PowerOnHours; readErrors = $r.ReadErrorsTotal; writeErrors = $r.WriteErrorsTotal
           verdict = $verdict
           message = $(if ($issues) { ($issues | ForEach-Object { $_.msg }) -join ' ' }
                       else { 'No problems found. Drives can still fail without warning, so keep backups.' }) }
    }
}

function Get-VolumeHealth {
    foreach ($v in Get-Volume | Where-Object { $_.DriveLetter -and $_.DriveType -eq 'Fixed' -and $_.Size -gt 0 }) {
        $freePct = 100 * $v.SizeRemaining / $v.Size
        $verdict = $(if ($freePct -lt 5) { 'bad' } elseif ($freePct -lt 10) { 'warn' } else { 'good' })
        $scan = Get-ScanStatus "$($v.DriveLetter)"
        @{ letter = "$($v.DriveLetter)"; label = $v.FileSystemLabel
           totalGB = [math]::Round($v.Size / 1GB, 1); freeGB = [math]::Round($v.SizeRemaining / 1GB, 1)
           usedPercent = [math]::Round(100 - $freePct, 1); verdict = $verdict
           message = $(switch ($verdict) {
               'bad'  { 'Almost full. Windows may fail to install updates and will slow down.' }
               'warn' { 'Less than 10% free. Windows slows down when the drive is this full.' }
               default { '' } })
           scan = $scan }
    }
}

function Start-FolderScan([string]$Letter, [switch]$Force) {
    if ($Letter -notmatch '^[A-Za-z]$' -or -not (Test-Path "${Letter}:\")) { throw "Unknown drive '$Letter'" }
    $Letter = $Letter.ToUpper()
    $s = $script:Scans[$Letter]
    if ($s -and $s.Job) { return }
    if ($s -and -not $Force -and ((Get-Date) - $s.Finished).TotalMinutes -lt 10) { return }

    $job = Start-Job -ArgumentList "${Letter}:\" -ScriptBlock {
        param($root)
        function Measure-Tree($path) {
            $sum = 0L; $stack = [Collections.Generic.Stack[string]]::new(); $stack.Push($path)
            while ($stack.Count) {
                try {
                    $dir = [IO.DirectoryInfo]$stack.Pop()
                    foreach ($f in $dir.EnumerateFiles()) { $sum += $f.Length }
                    foreach ($sub in $dir.EnumerateDirectories()) {
                        if (-not ($sub.Attributes -band [IO.FileAttributes]::ReparsePoint)) { $stack.Push($sub.FullName) }
                    }
                } catch { }
            }
            $sum
        }
        $top = @(Get-ChildItem -LiteralPath $root -Directory -Force -ErrorAction SilentlyContinue |
                 Where-Object { -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) })
        [pscustomobject]@{ kind = 'total'; path = $null; bytes = $top.Count + 1 }

        $rootBytes = 0L
        try { foreach ($f in ([IO.DirectoryInfo]$root).EnumerateFiles()) { $rootBytes += $f.Length } } catch { }
        [pscustomobject]@{ kind = 'folder'; path = "${root}(files in the root, includes pagefile.sys)"; bytes = $rootBytes }
        foreach ($d in $top) { [pscustomobject]@{ kind = 'folder'; path = $d.FullName; bytes = (Measure-Tree $d.FullName) } }
    }
    $script:Scans[$Letter] = @{ Job = $job; Finished = $null; Total = 0; Folders = @(); Count = 0; Failed = $false }
}

function Get-ScanStatus([string]$Letter) {
    $s = $script:Scans[$Letter.ToUpper()]
    if (-not $s) { return @{ state = 'idle'; progress = 0; folders = @() } }
    if ($s.Job) {
        $state = $s.Job.State                                   # read the state BEFORE the output
        $items = @(Receive-Job $s.Job -Keep -ErrorAction SilentlyContinue)
        $folders = @($items | Where-Object kind -eq 'folder')
        $s.Count = $folders.Count
        $s.Total = [int](($items | Where-Object kind -eq 'total' | Select-Object -First 1).bytes)
        $s.Folders = @($folders | Sort-Object bytes -Descending | Select-Object -First 10 |
                       ForEach-Object { @{ path = $_.path; sizeGB = [math]::Round($_.bytes / 1GB, 2) } })
        if ($state -ne 'Running') {
            $s.Failed = ($state -eq 'Failed')
            Remove-Job $s.Job -Force
            $s.Job = $null; $s.Finished = Get-Date
        }
    }
    @{ state = $(if ($s.Job) { 'running' } elseif ($s.Failed) { 'failed' } else { 'done' })
       progress = $(if ($s.Total) { [math]::Min(100, [int](100 * $s.Count / $s.Total)) } else { 0 })
       scannedAt = $(if ($s.Finished) { $s.Finished.ToString('yyyy-MM-ddTHH:mm:ss') })
       folders = $s.Folders }
}