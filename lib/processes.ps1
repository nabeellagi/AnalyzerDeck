$script:Protected = 'System','Idle','Registry','Secure System','Memory Compression','smss','csrss','wininit','winlogon','services','lsass','svchost','dwm','explorer','fontdrvhost','MsMpEng'

$script:NoTarget = 'conhost','OpenConsole','WindowsTerminal'

function Get-AppName($Process) { $Process.Name -replace '\.exe' }

# Grouped by app name
function Get-TopApps([int]$Top = 10){
    $cores = [int]$env:NUMBER_OF_PROCESSORS
    $apps = Get-CimInstance Win32_PerfFormattedData_PerfProc_Process |
        Where-Object { $_.IDProcess -ne 0 -and $_.Name -ne '_Total' } |
        Group-Object { $_.Name -replace '#\d+$' } | ForEach-Object {
            [PSCustomObject]@{
                name = $_.Name
                count = $_.Count
                cpu = [math]::Round(($_.Group | Measure-Object PercentProcessorTime -Sum).Sum / $cores, 1)
                ramMB = [int](($_.Group | Measure-Object WorkingSetPrivate -Sum).Sum / 1MB)
                locked = ($script:Protected + $script:NoTarget) -contains $_.Name
            }
        }
    @{
        cpu = @($apps | Sort-Object cpu -Descending | Select-Object -First $Top)
        ram = @($apps | Sort-Object ramMB -Descending | Select-Object -First $Top)
    }
}

function Get-KillPlan([string[]]$Names, [int[]]$Ids) {
    $byId       = @{}
    $children   = @{}

    foreach ($p in Get-CimInstance Win32_Process) {
        $byId[[int]$p.ProcessId] = $p
        $children[[int]$p.ParentProcessId] += @($p)
    }

    $own = @{}; $id = $PID
    while ($id -and $byId[$id] -and -not $own[$id]) {
        $own[$id] = $true
        $id = [int]$byId[$id].ParentProcessId
    }

    $targets =  @($Name | Where-Object { $_ } | ForEach-Object { @{ label = $_; name = $_ } })
    $targets += @($Ids   | Where-Object { $_ } | ForEach-Object { @{ label = "PID $_"; id = $_ } })

    foreach ($t in $targets) {
        $roots = @(if ($t.id) { $byId[$t.id] }
                   else { $byId.Values | Where-Object { (Get-AppName $_) -eq $t.name } | Sort-Object CreationDate })
        $roots = @($roots | Where-Object { $_ })

        $tree = [Collections.ArrayList]@($roots)
        $seen = @{}
        foreach ($r in $roots) { $seen[[int]$r.ProcessId] = $true }
        for ($i = 0; $i -lt $tree.Count; $i++) {
            $parent = $tree[$i]
            foreach($c in $children[[int]$parent.ProcessId]) {
                if (-not $seen[[int]$c.ProcessId] -and $c.CreationDate -ge $parent.CreationDate -and
                    $script:Protected -notcontains (Get-AppName $c)) {
                    $seen[[int]$c.ProcessId] = $true
                    [void]$tree.Add($c)
                }
            }
        }

        $blocked = $null
        if (-not $roots) { $blocked = "not running" }
        elseif ($roots | Where-Object { ($script:Protected + $script:NoTarget) -contains (Get-AppName $_) }) { $blocked = "protected" }
        elseif ($tree | Where-Object { $own[[int]$_.ProcessId] }) { $blocked = "would stop this server" }

        @{
            target    = $t.label
            blocked   = $blocked
            processes = @($tree | ForEach-Object {
                @{ pid = [int]$_.ProcessId; parent = [int]$_.ParentProcessId
                   name = Get-AppName $_; ramMB = [int]($_.WorkingSetSize / 1MB) } })
        }
    }
}

function Stop-AppTree([string[]]$Names, [int[]]$Ids) {
    foreach ($plan in Get-KillPlan $Names $Ids) {
        if ($plan.blocked) {
            @{ target = $plan.target; status = $plan.blocked; killed = 0; failed = @() }
            continue
        }
        # Parents first, so they can't respawn their children
        foreach ($p in $plan.processes) { Stop-Process -Id $p.pid -Force -ErrorAction SilentlyContinue }
        Start-Sleep -Milliseconds 300
        $failed = @($plan.processes | ForEach-Object { $_.pid } |
                    Where-Object { Get-Process -Id $_ -ErrorAction SilentlyContinue })
        @{ target = $plan.target
           status = $(if ($failed) { "partial" } else { "killed" })
           killed = $plan.processes.Count - $failed.Count
           failed = $failed }
    }
}