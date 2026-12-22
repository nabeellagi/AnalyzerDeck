function Assert-Admin([string]$TargetScript) {
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

    if ($isAdmin) {
        Set-Location (Split-Path -Parent $TargetScript)
        Write-Host "Running with Administrator privileges in: $PWD" -ForegroundColor Yellow
        return $true
    }

    $shell = if (Get-Command pwsh -ErrorAction SilentlyContinue) { "pwsh" } else { "powershell" }
    try {
        Start-Process $shell -Verb RunAs -ArgumentList "-NoExit", "-ExecutionPolicy", "Bypass", "-File", "`"$TargetScript`""
    } catch {
        Write-Host "Administrator access was declined, so the server did not start." -ForegroundColor Red
    }
    return $false
}