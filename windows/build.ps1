# Builds dist\CrewBar-Setup-<version>.exe: publishes the self-contained CrewBar.exe, runs its
# self-test, then packs it with Inno Setup. Paths to dotnet / ISCC can be overridden.
param(
    [string]$Dotnet = $(if (Test-Path 'D:\tools\dotnet\dotnet.exe') { 'D:\tools\dotnet\dotnet.exe' } else { 'dotnet' }),
    [string]$Iscc = $(@('D:\tools\InnoSetup\ISCC.exe', "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1)
)
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
[xml]$proj = Get-Content CrewBar.csproj
$env:CREWBAR_VERSION = $proj.Project.PropertyGroup.Version
$env:DOTNET_CLI_TELEMETRY_OPTOUT = '1'

& $Dotnet publish CrewBar.csproj -c Release -o publish --nologo
if ($LASTEXITCODE) { throw "dotnet publish failed" }
$p = Start-Process publish\CrewBar.exe -ArgumentList '--selftest' -Wait -PassThru -NoNewWindow
if ($p.ExitCode) { throw "selftest failed" }
Write-Host "selftest: ok"
& $Iscc /Q CrewBar.iss
if ($LASTEXITCODE) { throw "Inno Setup failed" }
Get-FileHash "dist\CrewBar-Setup-$env:CREWBAR_VERSION.exe" -Algorithm SHA256 | Format-List Path, Hash
