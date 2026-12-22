@{
    "GET /api/crashes" = {
        param($req)
        $days = 0
        [void][int]::TryParse($req.QueryString["days"], [ref]$days)
        if ($days -lt 1) { $days = 30 }
        $days = [math]::Min($days, 90)
        New-Result (Get-Cached "crashes$days" 60 { Get-CrashReport $days })
    }
}