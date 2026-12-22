. "$PSScriptRoot\admin-access.ps1"
if (-not (Assert-Admin $PSCommandPath)) { exit }   # the unelevated copy stops here

$mutex = [Threading.Mutex]::new($false, 'Global\AnalyzerDeckServer')
try { $owned = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $owned = $true }
if (-not $owned) {
    Write-Host "AnalyzerDeck is already running. Close that window first." -ForegroundColor Red
    exit
}

Get-ChildItem "$PSScriptRoot\lib\*.ps1" | ForEach-Object { . $_.FullName }

$AppToken = [guid]::NewGuid().ToString('N')

$routes = @{}
foreach ($file in Get-ChildItem "$PSScriptRoot\routes\*.ps1") {
    $module = & $file.FullName
    foreach ($key in $module.Keys) { $routes[$key] = $module[$key] }
    Write-Host "Loaded routes from $($file.Name)" -ForegroundColor DarkMagenta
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
        Write-Host "Port $port is busy, trying another..." -ForegroundColor Green
        $port = Get-Random -Minimum 1024 -Maximum 65535
    }
}
Write-Host "Server is running at http://localhost:$port/ (Ctrl+C to stop)" -ForegroundColor Cyan
Write-Host "API token: $AppToken" -ForegroundColor Cyan
Show-QrCode "http://localhost:$port/"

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
    Write-Host "`nServer stopped!" -ForegroundColor Yellow
}