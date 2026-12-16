# Load and Merge Routes
$routes = @{}
$routeFiles = Get-ChildItem -Path "$PSScriptRoot\routes\*.ps1" -ErrorAction SilentlyContinue

foreach ($file in $routeFiles) {
    $moduleRoutes = & $file.FullName
    foreach ($key in $moduleRoutes.Keys) {
        $routes[$key] = $moduleRoutes[$key]
    }
    Write-Host "Loaded routes from $($file.Name)" -ForegroundColor DarkMagenta
}

$port = 8080
$listener = $null
$started = $false

# Try 8080 
while(-not $started){
    try{
        $listener = [System.Net.HttpListener]::new()
        $listener.Prefixes.Add("http://localhost:$port/")
        $listener.Start()
        $started = $true
    }
    catch [System.Net.HttpListenerException] {
        Write-Host "Port $port is busy! Trying a new random port..." -ForegroundColor Green
        if ($listener) { $listener.Close() }
        $port = Get-Random -Minimum 1024 -Maximum 65535
    } 
}

Write-Host "Server is running at http://localhost:$port/ (Press Ctrl+C to stop)" -ForegroundColor Cyan

# MAIN LOOP
try {
    while ($listener.IsListening) {
        $task = $listener.GetContextAsync()
        while (-not $task.Wait(200)) {
            # Wait so Powershell can process
        }
        $context    = $task.GetAwaiter().GetResult()
        $request    = $context.Request
        $response   = $context.Response 

        $routeKey = "$($request.HttpMethod) $($request.Url.AbsolutePath)"
        Write-Host $routeKey -ForegroundColor Gray

        try {
            if($routes.ContainsKey($routeKey)){
                $result = & $routes[$routeKey] $request $response
            }else {
                $result = @{
                    StatusCode  = 404
                    ContentType = "text/plain; charset=utf-8"
                    Body        = "404 - Route '$routeKey' not found."
                } 
            }
        }
        catch {
            $result = @{
                StatusCode  = 500
                ContentType = "text/plain; charset=utf-8"
                Body = "500 - Server Error: $($_.Exception.Message)"
            }
        }

        # Send Response ig
        $buffer = [System.Text.Encoding]::UTF8.GetBytes($result.Body)
        $response.StatusCode        = $result.StatusCode
        $response.ContentType       = $result.ContentType
        $response.ContentLength64   = $buffer.Length
        $response.OutputStream.Write($buffer, 0, $buffer.Length)
        $response.Close()
    }
}
finally {
    $listener.Stop()
    $listener.Close()
    Write-Host "`nServer Stopped!" -ForegroundColor Yellow
}