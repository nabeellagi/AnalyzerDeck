. "$PSScriptRoot\admin-access.ps1"
if (-not (Assert-Admin $PSCommandPath)) { exit }

Get-ChildItem "$PSScriptRoot\lib\*.ps1" | ForEach-Object { . $_.FullName }
Initialize-Ui

$mutex = [Threading.Mutex]::new($false, 'Global\AnalyzerDeckServer')
try { $owned = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $owned = $true }
if (-not $owned) {
    Write-Fail "AnalyzerDeck is already running. Close that window first. (>_<)"
    exit
}

Write-Banner
$AppToken = [guid]::NewGuid().ToString('N')

$routes = @{}
foreach ($file in Get-ChildItem "$PSScriptRoot\routes\*.ps1") {
    $module = & $file.FullName
    foreach ($key in $module.Keys) { $routes[$key] = $module[$key] }
    Write-Ok "Loaded $($module.Count) routes from $($file.Name)"
}

$port = 8080
while ($true) {
    try {
        $listener = [System.Net.HttpListener]::new()
        $listener.Prefixes.Add("http://localhost:$port/")
        $listener.Start()
        break
    } catch [System.Net.HttpListenerException] {
        $listener.Close()
        Write-Warn "Port $port is busy, trying another..."
        $port = Get-Random -Minimum 1024 -Maximum 65535
    }
}
Show-Spinner "Listening on port $port"
Write-Host ""

Write-Panel "(^o^)/ Ready to analyze!" @(
    @('URL',    "http://localhost:$port/"),
    @('Token',  $AppToken, 'yellow'),
    @('Routes', $routes.Count),
    @('PID',    $PID)
)
Show-QrCode "http://localhost:$port/"
Write-Host ("`n  " + (Paint "Press Ctrl+C to stop" $script:C.dim) + "`n")
Write-LogHeader

try {
    while ($listener.IsListening) {
        $task = $listener.GetContextAsync()
        while (-not $task.Wait(200)) { }
        Invoke-Route $task.GetAwaiter().GetResult() $routes
    }
} finally {
    Get-Job -ErrorAction SilentlyContinue | Remove-Job -Force
    $listener.Close()
    $mutex.ReleaseMutex()
    Write-Bye
}