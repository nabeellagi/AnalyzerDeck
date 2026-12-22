$script:Scans = @{}
$script:Rank  = @{ good = 0; warn = 1; bad = 2 }

function Get-DriveHealth {
    foreach ($d in Get-PhysicalDisk) {
        $r = $d | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue
        $type = $(if ("$($d.MediaType)" -in 'SSD', 'HDD') { "$($d.MediaType)" } else { 'Unknown' })
        $temp = $(if ($r.Temperature) { [int]$r.Temperature })

        $issues = @() # level + message
        
    }
}

