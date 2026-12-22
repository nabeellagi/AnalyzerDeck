$script:QrExe = Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts\out\qrgen.exe'

function Get-QrLines([string]$Text) {
    if (-not (Test-Path -LiteralPath $script:QrExe)) { return $null }
    $old = [Console]::OutputEncoding
    try {
        [Console]::OutputEncoding = [Text.Encoding]::UTF8
        $lines = & $script:QrExe "--url=$Text" 2>$null
        if ($LASTEXITCODE -ne 0) { return $null }
        return @($lines)
    } catch { return $null }
    finally { [Console]::OutputEncoding = $old }
}

function Show-QrCode([string]$Text) {
    $lines = Get-QrLines $Text
    if (-not $lines) {
        Write-Host "(QR code unavailable: scripts\out\qrgen.exe is missing or failed)" -ForegroundColor DarkGray
        return
    }
    $lines | ForEach-Object { Write-Host $_ }
}