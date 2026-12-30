[CmdletBinding()]
param(
    [string]$Bitstream,
    [string]$Image,
    [ValidateRange(0, 1)]
    [int]$Channel = 0,
    [string]$ProgrammerCli = 'C:\Gowin\Gowin_V1.9.11.03_Education_x64\Programmer\bin\programmer_cli.exe',
    [string]$Ftd2xx = 'C:\Gowin\Gowin_V1.9.11.03_Education_x64\Programmer\bin\ftd2xx.dll',
    [string]$Python = 'python',
    [ValidateSet('ver1','ver2')]
    [string]$Config,
    [int]$User1ScanWidth
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
if (!$PSBoundParameters.ContainsKey('Bitstream')) {
    $version = (Get-Content -LiteralPath (Join-Path $repoRoot 'VERSION') -Raw).Trim()
    $Bitstream = "release/v$version/project.fs"
}
$bitstreamPath = if ([IO.Path]::IsPathRooted($Bitstream)) {
    [IO.Path]::GetFullPath($Bitstream)
} else {
    [IO.Path]::GetFullPath((Join-Path $repoRoot $Bitstream))
}
foreach ($path in @($bitstreamPath, $ProgrammerCli, $Ftd2xx)) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Required file not found: $path"
    }
}

# Read the release manifest, or the build manifest above impl/pnr.
$imageDir = Split-Path -Parent $bitstreamPath
$manifest = Join-Path $imageDir 'build_config.json'
if (!(Test-Path -LiteralPath $manifest) -and $imageDir -match '[\\/]impl[\\/]pnr$') {
    $manifest = Join-Path (Split-Path -Parent (Split-Path -Parent $imageDir)) 'build_config.json'
}
if (Test-Path -LiteralPath $manifest -PathType Leaf) {
    $params = (Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json).Parameters
    $protocol = if ($null -eq $params.JtagUser1Protocol) { 1 } else { $params.JtagUser1Protocol }
    $width = if ($null -eq $params.JtagUser1ScanWidth) { 33 } else { $params.JtagUser1ScanWidth }
    if (($Config -and $Config -ne "ver$protocol") -or
        ($PSBoundParameters.ContainsKey('User1ScanWidth') -and $User1ScanWidth -ne $width)) {
        throw "USER1 settings disagree with $manifest"
    }
    $Config = "ver$protocol"
    $User1ScanWidth = $width
} else {
    if (!$Config) { $Config = 'ver2' }
    if (!$PSBoundParameters.ContainsKey('User1ScanWidth')) { $User1ScanWidth = 33 }
}
if ($User1ScanWidth -lt 33 -or ($Config -eq 'ver1' -and $User1ScanWidth -ne 33)) {
    throw 'Invalid USER1 scan length'
}
$scanArgs = @('--config', $Config.ToLowerInvariant(), '--user1-scan-width', "$User1ScanWidth")
Write-Host "USER1 $Config, $User1ScanWidth bits"

$logDir = Join-Path $repoRoot 'build\jtag_word_loader_cli_logs'
New-Item -ItemType Directory -Path $logDir -Force | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
if (-not $Image) {
    $Image = Join-Path $logDir "board-test-16k-$stamp.bin"
    $bytes = New-Object byte[] 16384
    for ($i = 0; $i -lt $bytes.Length; $i++) {
        $bytes[$i] = [byte](($i * 73 + ($i -shr 3) * 19 + 0x5A) -band 0xFF)
    }
    [IO.File]::WriteAllBytes($Image, $bytes)
} else {
    $Image = if ([IO.Path]::IsPathRooted($Image)) {
        [IO.Path]::GetFullPath($Image)
    } else {
        [IO.Path]::GetFullPath((Join-Path $repoRoot $Image))
    }
    if (-not (Test-Path -LiteralPath $Image -PathType Leaf)) {
        throw "Input image not found: $Image"
    }
}

$programLog = Join-Path $logDir "board-program-$stamp.log"
$loaderLog = Join-Path $logDir "board-load-$stamp.log"
$programArgs = @(
    '--device', 'GW1NSR-4C',
    '--operation_index', '4',
    '--fsFile', $bitstreamPath,
    '--frequency', '2.5MHz',
    '--channel', "$Channel",
    '--cable', 'Gowin USB Cable(FT2CH)'
)
$programOutput = & $ProgrammerCli @programArgs 2>&1
$programExit = $LASTEXITCODE
$programText = ($programOutput | ForEach-Object { "$_" }) -join [Environment]::NewLine
[IO.File]::WriteAllText($programLog, $programText + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
Write-Host $programText
if ($programExit -ne 0 -or $programText -notmatch '(?im)\bVerify\s+success\b') {
    throw "SRAM programming/verify failed. See $programLog"
}

$smoke = Join-Path $PSScriptRoot 'test_tangnano4k_jtag_word_loader_smoke.py'
$smokeLog = Join-Path $logDir "board-smoke-$stamp.log"
& $Python $smoke --ftd2xx $Ftd2xx --channel "$Channel" --log $smokeLog @scanArgs
if ($LASTEXITCODE -ne 0) {
    throw "JTAG loader smoke test failed. See $smokeLog"
}

$loader = Join-Path $PSScriptRoot 'tangnano4k_jtag_word_loader.py'
$loaderArgs = @($loader, $Image, '--ftd2xx', $Ftd2xx, '--channel', "$Channel", '--log', $loaderLog)
& $Python @loaderArgs @scanArgs
if ($LASTEXITCODE -ne 0) {
    throw "JTAG RAM load/readback failed. See $loaderLog"
}

Write-Host "BOARD TEST: PASS"
Write-Host "Image: $Image"
Write-Host "Programmer log: $programLog"
Write-Host "Smoke log: $smokeLog"
Write-Host "Loader log: $loaderLog"
