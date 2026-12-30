# Offline configuration checks. Exercise an extra profile in a private fixture.
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$fixture = Join-Path $root ("build/config-test-" + [guid]::NewGuid().ToString('N'))
$configDir = Join-Path $fixture 'script/config'
New-Item -ItemType Directory -Path $configDir | Out-Null
$builder = Join-Path $fixture 'script/build_tangnano4k_jtag_word_loader.ps1'
Copy-Item -LiteralPath (Join-Path $root 'VERSION') -Destination $fixture
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'build_tangnano4k_jtag_word_loader.ps1') -Destination $builder
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'config/ver1.psd1') -Destination $configDir
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'config/ver2.psd1') -Destination $configDir

function Assert-ConfigRejected([hashtable]$Options, [string]$Pattern) {
    try { & $builder @Options -ShowConfig | Out-Null }
    catch {
        if ($_.Exception.Message -notmatch $Pattern) { throw }
        return
    }
    throw "Expected rejection for $($Options | ConvertTo-Json -Compress)"
}

$default = & $builder -ShowConfig
if ($default -cne (& $builder -Config ver2 -ShowConfig)) { throw 'Default does not select ver2' }
$saved = & $builder -Config ver1 -ShowConfig | ConvertFrom-Json
$expected = @{
    WithCSR=0; ServWidth=4; ServCompress=0; JtagTckDelayStages=8; JtagTckSync=1
    JtagDebugTrace=0; JtagUser2ScanWidth=8; JtagWordAddrWidth=16
    SysClockMHz=27; JtagTckMHz=1.0; SecurityBit=0
    JtagUser1Protocol=1; JtagUser1ScanWidth=33
}
if ($saved.Config -ne 'ver1' -or $saved.Custom) { throw 'Unexpected ver1 profile' }
foreach ($key in $expected.Keys) {
    if ($saved.Parameters.$key -ne $expected[$key]) { throw "ver1 mismatch for $key" }
}
$custom = & $builder -Config ver1 -JtagTckSync 0 -JtagTckMHz 2.5 -ShowConfig | ConvertFrom-Json
if (!$custom.Custom -or $custom.Parameters.JtagTckSync -ne 0 -or
    $custom.Parameters.JtagTckMHz -ne 2.5 -or $custom.Parameters.ServWidth -ne 4) {
    throw 'Explicit overrides, including zero, must win over file settings'
}
if ((& $builder -ServWidth 4 -ShowConfig) -cne $default) { throw 'Equal values marked as custom' }
$ver2 = $default | ConvertFrom-Json
if ($ver2.Config -ne 'ver2' -or $ver2.Custom) { throw 'Unexpected default profile' }
$expected.JtagUser1Protocol = 2
foreach ($key in $expected.Keys) {
    if ($ver2.Parameters.$key -ne $expected[$key]) { throw "ver2 mismatch for $key" }
}
$wide = & $builder -JtagWordAddrWidth 22 -ShowConfig | ConvertFrom-Json
if (!$wide.Custom -or $wide.Parameters.JtagUser1Protocol -ne 2 -or
    $wide.Parameters.JtagWordAddrWidth -ne 22 -or (& $builder -ShowConfig) -cne $default) {
    throw '22-bit override must apply only to the current ver2 build'
}
$long = & $builder -Config ver2 -JtagUser1ScanWidth 40 -ShowConfig | ConvertFrom-Json
if (!$long.Custom -or $long.Parameters.JtagUser1ScanWidth -ne 40) { throw 'USER1 width ignored' }
Assert-ConfigRejected @{Config='ver1'; JtagUser1ScanWidth=40} 'requires a 33-bit scan'
Assert-ConfigRejected @{Config='ver2'; JtagUser1ScanWidth=32} 'JtagUser1ScanWidth'
Assert-ConfigRejected @{Config='ver2'; JtagTckSync=0} 'requires JtagTckSync=1'

$source = Get-Content -LiteralPath (Join-Path $configDir 'ver1.psd1') -Raw
$testFile = Join-Path $configDir 'fixture.psd1'
$source -replace 'SecurityBit\s*=\s*0', 'SecurityBit = 1' | Set-Content -LiteralPath $testFile
$extra = & $builder -Config fixture -ShowConfig | ConvertFrom-Json
if ($extra.Config -ne 'fixture' -or $extra.Custom -or $extra.Parameters.SecurityBit -ne 1) {
    throw 'Additional profile was not loaded'
}
Assert-ConfigRejected @{Config='missing'} 'Unknown build configuration'
Assert-ConfigRejected @{JtagDebugTrace=1} 'requires JtagUser2ScanWidth=33'
$source -replace 'ServWidth', 'WrongKey' | Set-Content -LiteralPath $testFile
Assert-ConfigRejected @{Config='fixture'} 'Unknown parameter'
$source -replace 'ServWidth\s*=\s*4', '' | Set-Content -LiteralPath $testFile
Assert-ConfigRejected @{Config='fixture'} 'Missing parameter'
$source -replace 'ServWidth\s*=\s*4', 'ServWidth = 3' | Set-Content -LiteralPath $testFile
Assert-ConfigRejected @{Config='fixture'} 'ServWidth'
if ((Test-Path (Join-Path $fixture 'release')) -or (Test-Path (Join-Path $fixture 'build'))) {
    throw 'Preview created output directories'
}
Write-Output 'PASS build configuration: ver1, ver2, overrides, additional profile, validation, preview'
