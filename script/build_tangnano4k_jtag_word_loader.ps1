[CmdletBinding()]
param(
    [string]$SourceWorkDir = 'build\serv_gw_jtag_word_loader_stage3_resource\tangnano4k',
    [string]$OutputDir = 'build\serv_gw_jtag_word_loader_stage6_latched_dual\tangnano4k',
    [ValidateSet(0, 1)]
    [int]$WithCSR = 0,
    [ValidateSet(1, 4, 8, 16, 32)]
    [int]$ServWidth = 4,
    [ValidateSet(0, 1)]
    [int]$ServCompress = 0,
    [ValidateRange(0, 32)]
    [int]$JtagTckDelayStages = 8,
    [ValidateSet(0, 1)]
    [int]$JtagTckSync = 0,
    [ValidateSet(0, 1)]
    [int]$JtagDebugTrace = 0,
    [ValidateSet(27, 54)]
    [int]$SysClockMHz = 54,
    [string]$GowinRoot = 'C:\Gowin\Gowin_V1.9.11.03_Education_x64'
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$sourcePath = [IO.Path]::GetFullPath((Join-Path $repoRoot $SourceWorkDir))
$outputPath = [IO.Path]::GetFullPath((Join-Path $repoRoot $OutputDir))
if (-not (Test-Path -LiteralPath $sourcePath -PathType Container)) {
    # Recreate the template from tracked FuseSoC sources when an ignored
    # historical build directory is unavailable (for example, after cleanup).
    $fusesoc = Get-Command 'fusesoc.exe' -ErrorAction SilentlyContinue
    if (-not $fusesoc) { $fusesoc = Get-Command 'fusesoc' -ErrorAction SilentlyContinue }
    if (-not $fusesoc) {
        $candidates = @()
        if ($env:APPDATA) {
            $candidates += Get-ChildItem -Path (Join-Path $env:APPDATA 'Python') -Filter 'fusesoc.exe' -File -Recurse -ErrorAction SilentlyContinue |
                Select-Object -ExpandProperty FullName
        }
        if ($env:LOCALAPPDATA) {
            $candidates += Get-ChildItem -Path (Join-Path $env:LOCALAPPDATA 'Programs\Python') -Filter 'fusesoc.exe' -File -Recurse -ErrorAction SilentlyContinue |
                Select-Object -ExpandProperty FullName
        }
        $fusesocPath = $candidates | Select-Object -First 1
    } else {
        $fusesocPath = $fusesoc.Source
    }
    if (-not $fusesocPath) { throw "Missing Gowin project template and FuseSoC is unavailable: $sourcePath" }
    Push-Location $repoRoot
    try {
        & $fusesocPath run --setup --target=tangnano4k servant
        if ($LASTEXITCODE -ne 0) { throw "FuseSoC setup failed with exit code $LASTEXITCODE" }
    } finally { Pop-Location }
    $generated = Get-ChildItem -Path (Join-Path $repoRoot 'build') -Directory -Filter 'award-winning_serv_servant_*' |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $generated) { throw 'FuseSoC setup completed without generating a servant build directory' }
    $sourcePath = Join-Path $generated.FullName 'tangnano4k'
    if (-not (Test-Path -LiteralPath $sourcePath -PathType Container)) { throw "Missing generated target directory: $sourcePath" }
}
if (Test-Path -LiteralPath $outputPath) { throw "Refusing to overwrite existing build: $outputPath" }

$gwSh = Join-Path $GowinRoot 'IDE\bin\gw_sh.exe'
$gwJtagSource = Join-Path $GowinRoot 'IDE\data\ipcores\gw_jtag.v'
foreach ($path in @($gwSh, $gwJtagSource)) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing Gowin dependency: $path" }
}

New-Item -ItemType Directory -Path (Split-Path $outputPath -Parent) -Force | Out-Null
Copy-Item -LiteralPath $sourcePath -Destination $outputPath -Recurse
$sourceRoot = Join-Path $outputPath 'src\award-winning_serv_servant_1.4.0\servant'
foreach ($name in @(
    'servant_tangnano4k_word_loader.v',
    'servant_jtag_ram_system.v',
    'jtag_user1_word_loader_core.v',
    'jtag_user1_word_loader_ram.v',
    'jtag_user1_word_loader_ip.v',
    'jtag_user1_word_loader_sync_ip.v',
    'gw_jtag_user1_word_loader.v'
)) {
    Copy-Item -LiteralPath (Join-Path $repoRoot "servant\$name") -Destination (Join-Path $sourceRoot $name) -Force
}

# Keep the editable Gowin IDE project in sync with servant.v dependencies.
# FuseSoC/Edalize uses the Tcl project below, but users often open the .gprj
# directly; without this entry Gowin reports servant_debug_mailbox as unknown.
$gprjPath = Join-Path $outputPath 'gowin_ide\servant_tangnano4k\servant_tangnano4k.gprj'
if (Test-Path -LiteralPath $gprjPath -PathType Leaf) {
    $gprjText = [IO.File]::ReadAllText($gprjPath)
    $mailboxEntry = '<File path="../../src/award-winning_serv_servant_1.4.0/servant/servant_debug_mailbox.v" type="file.verilog" enable="1"/>'
    if (-not $gprjText.Contains($mailboxEntry)) {
        $anchor = '<File path="../../src/award-winning_serv_servant_1.4.0/servant/servant_ram.v" type="file.verilog" enable="1"/>'
        if (-not $gprjText.Contains($anchor)) { throw 'Could not find servant_ram entry in Gowin IDE project' }
        $gprjText = $gprjText.Replace($anchor, "$mailboxEntry`r`n        $anchor")
        [IO.File]::WriteAllText($gprjPath, $gprjText, [Text.UTF8Encoding]::new($false))
    }
}

$topPath = Join-Path $sourceRoot 'servant_tangnano4k_word_loader.v'
$topText = [IO.File]::ReadAllText($topPath)
$topText = $topText -replace 'parameter WITH_CSR\s*=\s*[01]', "parameter WITH_CSR = $WithCSR"
if ($topText -notmatch "parameter WITH_CSR = $WithCSR([,\r\n])") {
    throw 'Could not apply the requested SERV CSR parameter to the build top.'
}
$topText = $topText -replace 'parameter SERV_WIDTH\s*=\s*(1|4|8|16|32)', "parameter SERV_WIDTH = $ServWidth"
if ($topText -notmatch "parameter SERV_WIDTH = $ServWidth([,\r\n])") {
    throw 'Could not apply the requested SERV width to the build top.'
}
$topText = $topText -replace 'parameter SERV_COMPRESS\s*=\s*[01]', "parameter SERV_COMPRESS = $ServCompress"
if ($topText -notmatch "parameter SERV_COMPRESS = $ServCompress([,\r\n])") {
    throw 'Could not apply the requested SERV compressed-instruction setting to the build top.'
}
$topText = $topText -replace 'parameter JTAG_TCK_DELAY_STAGES\s*=\s*\d+', "parameter JTAG_TCK_DELAY_STAGES = $JtagTckDelayStages"
if ($topText -notmatch "parameter JTAG_TCK_DELAY_STAGES = $JtagTckDelayStages([,\r\n])") {
    throw 'Could not apply the requested JTAG TCK delay-stage setting to the build top.'
}
$topText = $topText -replace 'parameter JTAG_TCK_SYNC\s*=\s*[01]', "parameter JTAG_TCK_SYNC = $JtagTckSync"
if ($topText -notmatch "parameter JTAG_TCK_SYNC = $JtagTckSync([,\r\n])") {
    throw 'Could not apply the requested JTAG TCK synchronous-sampling setting to the build top.'
}
$topText = $topText -replace 'parameter JTAG_DEBUG_TRACE\s*=\s*[01]', "parameter JTAG_DEBUG_TRACE = $JtagDebugTrace"
if ($topText -notmatch "parameter JTAG_DEBUG_TRACE = $JtagDebugTrace([,\r\n])") {
    throw 'Could not apply the requested JTAG USER1 diagnostic setting to the build top.'
}
if ($SysClockMHz -eq 27) {
    $pll54 = '.FCLKIN("27.0"), .IDIV_SEL(0), .FBDIV_SEL(1), .ODIV_SEL(16)'
    $pll27 = '.FCLKIN("27.0"), .IDIV_SEL(1), .FBDIV_SEL(1), .ODIV_SEL(32)'
    if (-not $topText.Contains($pll54)) { throw 'Could not find 54 MHz PLL configuration to change' }
    $topText = $topText.Replace($pll54, $pll27)
    $sdcPath = Join-Path $outputPath 'src\award-winning_serv_servant_1.4.0\data\tangnano4k.sdc'
    $sdcText = [IO.File]::ReadAllText($sdcPath)
    if (-not $sdcText.Contains('-multiply_by 2')) { throw 'Could not find 54 MHz PLL constraint to change' }
    $sdcText = $sdcText.Replace('-multiply_by 2', '-multiply_by 1')
    [IO.File]::WriteAllText($sdcPath, $sdcText, [Text.UTF8Encoding]::new($false))
}
[IO.File]::WriteAllText($topPath, $topText, [Text.UTF8Encoding]::new($false))
foreach ($required in @('.o_wb_adr(loader_adr)', '.o_wb_cyc(loader_cyc)', '.o_serv_hold(cpu_hold)', '.o_status(loader_status)')) {
    if (-not $topText.Contains($required)) { throw "Current loader top is missing $required" }
}
$tclPath = Join-Path $outputPath 'edalize_gowin_template.tcl'
$tclText = [IO.File]::ReadAllText($tclPath).Replace([string][char]92, '/')
if ($tclText -notmatch '(?m)^set_option -top_module servant_tangnano4k_word_loader\r?$') {
    throw 'Gowin project is not set to servant_tangnano4k_word_loader'
}
if ($tclText -notmatch '(?m)^set_option -use_jtag_as_gpio 0$') {
    $anchor = 'set_option -top_module servant_tangnano4k_word_loader'
    if (-not $tclText.Contains($anchor)) { throw 'Could not find JTAG GPIO option insertion point' }
    $tclText = $tclText.Replace($anchor, "$anchor`nset_option -use_jtag_as_gpio 0")
}
$vendorSource = 'add_file -type verilog "src/award-winning_serv_servant_1.4.0/servant/gw_jtag.v"'
if (-not $tclText.Contains($vendorSource)) {
    $anchor = 'add_file -type verilog "src/award-winning_serv_servant_1.4.0/servant/gw_jtag_user1_word_loader.v"'
    if (-not $tclText.Contains($anchor)) { throw 'Could not find the USER1 wrapper source in Gowin Tcl' }
    $tclText = $tclText.Replace($anchor, "$anchor`n$vendorSource")
}
$genericIpSource = 'add_file -type verilog "src/award-winning_serv_servant_1.4.0/servant/jtag_user1_word_loader_ip.v"'
if (-not $tclText.Contains($genericIpSource)) {
    $anchor = 'add_file -type verilog "src/award-winning_serv_servant_1.4.0/servant/jtag_user1_word_loader_ram.v"'
    if (-not $tclText.Contains($anchor)) { throw 'Could not find the USER1 RAM controller source in Gowin Tcl' }
    $tclText = $tclText.Replace($anchor, "$anchor`n$genericIpSource")
}
$syncIpSource = 'add_file -type verilog "src/award-winning_serv_servant_1.4.0/servant/jtag_user1_word_loader_sync_ip.v"'
if (-not $tclText.Contains($syncIpSource)) {
    $anchor = $genericIpSource
    if (-not $tclText.Contains($anchor)) { throw 'Could not find the generic USER1 IP source insertion point' }
    $tclText = $tclText.Replace($anchor, "$anchor`n$syncIpSource")
}
[IO.File]::WriteAllText($tclPath, $tclText, [Text.UTF8Encoding]::new($false))
Copy-Item -LiteralPath $gwJtagSource -Destination (Join-Path $sourceRoot 'gw_jtag.v')

$env:Path = (Split-Path -Parent $gwSh) + ';' + $env:Path
Push-Location $outputPath
try {
    & make -B
    if ($LASTEXITCODE -ne 0) { throw "Gowin synthesis/P&R failed with exit code $LASTEXITCODE" }
} finally { Pop-Location }

$bitstream = Join-Path $outputPath 'impl\pnr\project.fs'
if (-not (Test-Path -LiteralPath $bitstream -PathType Leaf)) { throw "Missing bitstream: $bitstream" }
Get-FileHash -LiteralPath $bitstream -Algorithm SHA256 | Format-List
Get-Item -LiteralPath $bitstream | Select-Object FullName, Length, LastWriteTime
