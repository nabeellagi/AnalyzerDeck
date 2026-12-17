param(
    [string]$TargetScript = $MyInvocation.PSCommandPath
)

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin) {
    $shell = if (Get-Command pwsh -ErrorAction SilentlyContinue) {  "pwsh"  } else { "powershell" }
    Start-Process $shell -Verb RunAs -ArgumentList "-NoExit", "-ExecutionPolicy", "Bypass", "-File", "`"$TargetScript`""
    exit
}

Set-Location (Split-Path -Parent $TargetScript)
Write-Host "Running with Administrator privileges in: $PWD" -ForegroundColor Yellow