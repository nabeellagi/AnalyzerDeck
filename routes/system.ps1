@{
    "GET /api/thermal"  = { New-Result (Get-Cached thermal 10 { Get-Thermal }) }
    "GET /api/battery"  = { New-Result (Get-Cached battery 300 { Get-BatteryHealth }) }
}