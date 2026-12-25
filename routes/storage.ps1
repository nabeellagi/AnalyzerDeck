@{
    "GET /api/storage" = {
        $drives = @(Get-Cached drives 30 { @(Get-DriveHealth) })   # slow part, so cached
        New-Result @{ drives = $drives; volumes = @(Get-VolumeHealth) }
    }

    "GET /api/storage/scan" = {
        param($req)
        $letter = $req.QueryString["drive"]
        if (-not $letter) { return New-Result @{ error = "Add ?drive=C" } 400 }
        New-Result (Get-ScanStatus $letter)
    }

    "POST /api/storage/scan" = {
        param($req)
        $body = Read-JsonBody $req
        if (-not $body.drive) { return New-Result @{ error = 'Send {"drive":"C"}' } 400 }
        Start-FolderScan $body.drive -Force:([bool]$body.force)
        New-Result (Get-ScanStatus $body.drive) 202
    }
}