
function Get-Thermal {
    $zones = @(Get-CimInstance Win32_PerfFormattedData_Counters_ThermalZoneInformation -ErrorAction SilentlyContinue)
    $throttle = $null
    if ($zones) { $throttle = [bool]($zones | Where-Object { $_.PercentPassiveLimit -lt 100 -or $_.ThrottleReasons -ne 0 }) }
 
    # Best source for real CPU temperature: LibreHardwareMonitor web server (optional)
    $cpu = @()
    try {
        $queue = [Collections.Queue]::new()
        $queue.Enqueue((Invoke-RestMethod "http://127.0.0.1:8085/data.json" -TimeoutSec 1))
        while ($queue.Count) {
            $node = $queue.Dequeue()
            foreach ($child in $node.Children) { $queue.Enqueue($child) }
            if ($node.SensorId -match 'cpu.*/temperature/' -and $node.Text -notmatch 'TjMax') {
                $number = ($node.Value -replace ',', '.') -replace '[^\d.\-]'
                if ($number) { $cpu += @{ name = $node.Text; c = [double]$number } }
            }
        }
    } catch { }
    $source = "LibreHardwareMonitor"
    if (-not $cpu) {
        $source = "Windows thermal zone (approximate, may not be the CPU)"
        $cpu = @($zones | Where-Object HighPrecisionTemperature -gt 2732 | ForEach-Object {
            @{ name = $_.Name; c = [math]::Round($_.HighPrecisionTemperature / 10 - 273.15, 1) } })
    }
    $drives = @(Get-PhysicalDisk | ForEach-Object {
        $r = $_ | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue
        @{ name = $_.FriendlyName; c = $(if ($r.Temperature) { $r.Temperature }); wear = $r.Wear }
    })
    @{ cpu = @($cpu); source = $source; throttling = $throttle; drives = $drives }
}

function Get-BatteryHealth {
    $live = @(Get-CimInstance Win32_Battery)
    if (-not $live) { return @{ present = $false; message = "No battery detected. You might be using a PC!" } }
    $file = Join-Path $env:TEMP "battery-$PID.xml"
    try {
        $null = & powercfg.exe /batteryreport /xml /output $file
        [xml]$xml = Get-Content $file -Raw
        $b = @($xml.BatteryReport.Batteries.Battery)
        $design = ($b | Measure-Object DesignCapacity -Sum).Sum
        $full = ($b | Measure-Object FullChargeCapacity -Sum).Sum
        if (-not $design -or -not $full) { throw "no capacity data" }
        @{
            present = $true;
            charge = $live[0].EstimatedChargeRemaining;
            designmWh = $design;
            fullmWh = $full
            wear = [math]::Max(0, [math]::Round(100 - 100 * $full / $design, 1));
            cycles = $b[0].CycleCount
        }
    }
    catch {
         @{ present = $true; charge = $live[0].EstimatedChargeRemaining; message = "Battery found, but it does not report its health." }
    }
    finally {
        Remove-Item $file -ErrorAction SilentlyContinue
    }
}

