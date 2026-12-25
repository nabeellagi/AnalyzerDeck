$script:Color = $false
$script:Animate = $true
$script:C = @{ cyan = 86,204,255; pink = 255,128,214; green = 97,214,141
               yellow = 255,196,76; red = 255,99,110; dim = 130,140,150 }

function Enable-Vt {
    try {
        Add-Type -Namespace Win32 -Name Con -ErrorAction Stop -MemberDefinition @'
[DllImport("kernel32.dll")] public static extern IntPtr GetStdHandle(int h);
[DllImport("kernel32.dll")] public static extern bool GetConsoleMode(IntPtr h, out uint m);
[DllImport("kernel32.dll")] public static extern bool SetConsoleMode(IntPtr h, uint m);
'@
        $h = [Win32.Con]::GetStdHandle(-11); $m = [uint32]0
        if (-not [Win32.Con]::GetConsoleMode($h, [ref]$m)) { return $false }
        return [Win32.Con]::SetConsoleMode($h, [uint32]($m -bor 4))
    } catch { return $false }
}

function Initialize-Ui {
    try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }
    $script:Color   = (-not $env:NO_COLOR) -and (Enable-Vt)
    $script:Animate = -not $env:ANALYZERDECK_FAST
}

function Paint([string]$Text, [int[]]$Rgb, [switch]$Bold) {
    if (-not $script:Color) { return $Text }
    $e = [char]27; $b = $(if ($Bold) { '1;' })
    "$e[${b}38;2;$($Rgb[0]);$($Rgb[1]);$($Rgb[2])m$Text$e[0m"
}

function Write-Gradient([string]$Text, [int[]]$From, [int[]]$To, [int]$Delay = 0) {
    $n = [math]::Max(1, $Text.Length - 1)
    for ($i = 0; $i -lt $Text.Length; $i++) {
        $f = $i / $n
        $rgb = 0..2 | ForEach-Object { [int]($From[$_] + ($To[$_] - $From[$_]) * $f) }
        Write-Host (Paint "$($Text[$i])" $rgb -Bold) -NoNewline
        if ($Delay -and $script:Animate) { Start-Sleep -Milliseconds $Delay }
    }
    Write-Host ""
}

function Write-Banner {
    Write-Host ""
    Write-Host "  " -NoNewline
    Write-Gradient "---- WELCOME TO ANALYZERDECK ----" $script:C.cyan $script:C.pink 12
    Write-Host ("  " + (Paint "  (^_^)/  your PC's friendly diagnostics deck" $script:C.dim))
    Write-Host ""
}

function Write-Ok([string]$Text)   { Write-Host ("  " + (Paint "[ OK ]" $script:C.green -Bold) + " $Text") }
function Write-Warn([string]$Text) { Write-Host ("  " + (Paint "[WARN]" $script:C.yellow -Bold) + " $Text") }
function Write-Fail([string]$Text) { Write-Host ("  " + (Paint "[FAIL]" $script:C.red -Bold) + " $Text") }

function Show-Spinner([string]$Text, [int]$Ms = 400) {
    if ($script:Animate -and $script:Color) {
        $frames = '|', '/', '-', '\'; $i = 0; $end = (Get-Date).AddMilliseconds($Ms)
        while ((Get-Date) -lt $end) {
            Write-Host ("`r  " + (Paint $frames[$i++ % 4] $script:C.pink -Bold) + " $Text") -NoNewline
            Start-Sleep -Milliseconds 70
        }
        Write-Host ("`r" + (' ' * ($Text.Length + 6)) + "`r") -NoNewline
    }
    Write-Ok $Text
}

# Rows: @( @('Label','value'), @('Label','value','yellow') )
function Write-Panel([string]$Title, $Rows) {
    $w = 50; $bar = "$([char]0x2500)" * $w
    $v = Paint "$([char]0x2502)" $script:C.dim
    Write-Host ("  " + (Paint "$([char]0x256D)$bar$([char]0x256E)" $script:C.dim))
    Write-Host ("  $v " + (Paint $Title $script:C.pink -Bold) + (' ' * ($w - 1 - $Title.Length)) + $v)
    foreach ($r in $Rows) {
        $val = "$($r[1])"; $col = $(if ($r[2]) { $script:C[$r[2]] } else { $script:C.cyan })
        Write-Host ("  $v  " + (Paint ([string]$r[0]).PadRight(8) $script:C.dim) + (Paint $val $col) +
                    (' ' * [math]::Max(0, $w - 10 - $val.Length)) + $v)
    }
    Write-Host ("  " + (Paint "$([char]0x2570)$bar$([char]0x256F)" $script:C.dim))
    Write-Host ""
}

function Write-LogHeader {
    $d = Paint "$([char]0x2502)" $script:C.dim; $x = "$([char]0x2500)"
    Write-Host ("  " + (Paint "TIME    " $script:C.dim) + " $d " + (Paint "METHOD" $script:C.dim) + " $d " +
                (Paint "PATH".PadRight(30) $script:C.dim) + " $d " + (Paint "CODE" $script:C.dim) + " $d " + (Paint "SPEED" $script:C.dim))
    Write-Host ("  " + (Paint (($x * 9) + "$([char]0x253C)" + ($x * 8) + "$([char]0x253C)" + ($x * 32) + "$([char]0x253C)" + ($x * 6) + "$([char]0x253C)" + ($x * 9)) $script:C.dim))
}

function Write-RequestLog([string]$Method, [string]$Path, [int]$Code, [long]$Ms) {
    $d = Paint "$([char]0x2502)" $script:C.dim
    $mc = $(switch ($Method) { 'GET' { $script:C.green } 'POST' { $script:C.yellow } default { $script:C.pink } })
    $sc = $(if ($Code -lt 300) { $script:C.green } elseif ($Code -lt 500) { $script:C.yellow } else { $script:C.red })
    $tc = $(if ($Ms -gt 1500) { $script:C.red } elseif ($Ms -gt 500) { $script:C.yellow } else { $script:C.dim })
    $face = $(switch ($Code) { 403 { '(-_-)' } 404 { '(o_O)' } 500 { '(x_x)' } default { $(if ($Code -lt 300) { '(^_^)' } else { '(>_<)' }) } })
    if ($Path.Length -gt 30) { $Path = $Path.Substring(0, 29) + '~' }
    Write-Host ("  " + (Paint (Get-Date -Format 'HH:mm:ss') $script:C.dim) + " $d " + (Paint $Method.PadRight(6) $mc -Bold) +
                " $d " + $Path.PadRight(30) + " $d " + (Paint "$Code" $sc -Bold) + " $d " +
                (Paint ("$Ms ms").PadRight(7) $tc) + " " + (Paint $face $sc))
}

function Write-Bye { Write-Host ("`n  " + (Paint "(^_^)/ Server stopped. Bye bye!" $script:C.pink -Bold) + "`n") }