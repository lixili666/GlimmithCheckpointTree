# Build CheckpointTree-1.2.0-Setup.exe (self-contained Windows installer).
#
# Requirements:
#   - Windows PowerShell 5.1+
#   - .NET Framework 4.x csc.exe (ships with Windows)
#   - A local UE4SS 4.0.0 runtime directory that contains:
#       dwmapi.dll, ue4ss\UE4SS.dll, ue4ss\UE4SS-settings.ini, ue4ss\LICENSE
# Example:
#   powershell -ExecutionPolicy Bypass -File installer\build.ps1 -Ue4ssDir "C:\path\to\Win64-with-UE4SS"
param(
    [Parameter(Mandatory = $true)]
    [string]$Ue4ssDir,
    [string]$OutputDir = ""
)
$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$repo = Split-Path -Parent $here
$build = Join-Path $here "build"
$stage = Join-Path $build "stage"
$payload = Join-Path $stage "payload"
$zip = Join-Path $build "payload.zip"
if (-not $OutputDir) { $OutputDir = $here }
New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null

$dwmapi = Join-Path $Ue4ssDir "dwmapi.dll"
$ue4ss = Join-Path $Ue4ssDir "ue4ss"
$required = @(
    $dwmapi,
    (Join-Path $ue4ss "UE4SS.dll"),
    (Join-Path $ue4ss "UE4SS-settings.ini"),
    (Join-Path $ue4ss "LICENSE"),
    (Join-Path $repo "CheckpointTree\Scripts\main.lua"),
    (Join-Path $repo "CheckpointTree\Scripts\cp_native.dll")
)
foreach ($f in $required) {
    if (-not (Test-Path -LiteralPath $f)) { throw "Missing required file: $f" }
}

if (Test-Path -LiteralPath $build) { Remove-Item -LiteralPath $build -Recurse -Force }
New-Item -ItemType Directory -Force -Path "$payload\ue4ss", "$payload\mod\CheckpointTree\Scripts" | Out-Null
Copy-Item -LiteralPath $dwmapi -Destination "$payload\dwmapi.dll"
Copy-Item -LiteralPath (Join-Path $ue4ss "UE4SS.dll") -Destination "$payload\ue4ss\UE4SS.dll"
Copy-Item -LiteralPath (Join-Path $ue4ss "UE4SS-settings.ini") -Destination "$payload\ue4ss\UE4SS-settings.ini"
Copy-Item -LiteralPath (Join-Path $ue4ss "LICENSE") -Destination "$payload\ue4ss\LICENSE"
Copy-Item -LiteralPath (Join-Path $repo "CheckpointTree\Scripts\main.lua") -Destination "$payload\mod\CheckpointTree\Scripts\main.lua"
Copy-Item -LiteralPath (Join-Path $repo "CheckpointTree\Scripts\cp_native.dll") -Destination "$payload\mod\CheckpointTree\Scripts\cp_native.dll"

Add-Type -AssemblyName System.IO.Compression.FileSystem
if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
[System.IO.Compression.ZipFile]::CreateFromDirectory($stage, $zip, [System.IO.Compression.CompressionLevel]::Optimal, $false)

$csc = Join-Path $env:SystemRoot "Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if (-not (Test-Path -LiteralPath $csc)) {
    $csc = Join-Path $env:SystemRoot "Microsoft.NET\Framework\v4.0.30319\csc.exe"
}
if (-not (Test-Path -LiteralPath $csc)) { throw "csc.exe not found (need .NET Framework 4.x)." }
$out = Join-Path $OutputDir "CheckpointTree-1.2.0-Setup.exe"
if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Force }
& $csc /nologo /target:winexe /platform:anycpu /optimize+ /codepage:65001 "/out:$out" "/resource:$zip,payload.zip" /r:System.Windows.Forms.dll /r:System.Drawing.dll /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll /r:System.Core.dll (Join-Path $here "Setup.cs")
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $out)) { throw "csc failed with exit code $LASTEXITCODE" }
$hash = (Get-FileHash -LiteralPath $out -Algorithm SHA256).Hash
Set-Content -LiteralPath "$out.sha256" -Value ("{0}  {1}" -f $hash, (Split-Path -Leaf $out)) -Encoding ASCII
"Built: $out ($([math]::Round((Get-Item -LiteralPath $out).Length / 1MB, 2)) MB)"
"SHA256: $hash"
