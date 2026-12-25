$script:Cache = @{}

function Get-Cached([string]$Key, [int]$Seconds, [scriptblock]$Producer) {
    $hit = $script:Cache[$Key]
    if ($hit -and (Get-Date) -lt $hit.Until) { return $hit.Value }
    $value = & $Producer
    $script:Cache[$Key] = @{ Value = $value; Until = (Get-Date).AddSeconds($Seconds) }
    return $value
}

function New-Result($Body, [int]$Status = 200, [string]$Type = "application/json") {
    if ($Type -eq "application/json") { $Body = $Body | ConvertTo-Json -Depth 5 -Compress }
    @{ StatusCode = $Status; ContentType = "$Type; charset=utf-8"; Body = [string]$Body }
}

function Invoke-Route($Context, $Routes) {
    $req = $Context.Request; $res = $Context.Response
    $key = "$($req.HttpMethod) $($req.Url.AbsolutePath)"
    $clock = [Diagnostics.Stopwatch]::StartNew(); $err = $null
    try {
        if (-not $Routes.ContainsKey($key)) { $result = New-Result @{ error = "Route '$key' not found" } 404 }
        elseif ($req.HttpMethod -ne "GET" -and $req.Headers["X-Token"] -ne $AppToken) {
            $result = New-Result @{ error = "Bad or missing token" } 403
        }
        else { $result = & $Routes[$key] $req $res }
    } catch {
        $err = $_.Exception.Message
        $result = New-Result @{ error = $err } 500
    }
    Write-RequestLog $req.HttpMethod $req.Url.AbsolutePath $result.StatusCode $clock.ElapsedMilliseconds
    if ($err) { Write-Host ("  " + (Paint "         ^ $err" $script:C.red)) }
    try {
        $buffer = [Text.Encoding]::UTF8.GetBytes($result.Body)
        $res.StatusCode = $result.StatusCode
        $res.ContentType = $result.ContentType
        $res.ContentLength64 = $buffer.Length
        $res.OutputStream.Write($buffer, 0, $buffer.Length)
        $res.Close()
    } catch { $res.Abort() }
}

function Read-JsonBody($Request) {
    $text = [IO.StreamReader]::new($Request.InputStream, $Request.ContentEncoding).ReadToEnd()
    if ($text) { $text | ConvertFrom-Json }
}