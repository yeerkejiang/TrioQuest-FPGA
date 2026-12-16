<#
.SYNOPSIS
    Portable Vivado helper for TRIO QUEST V5.1 (Nexys A7-100T).
.EXAMPLE
    .\scripts\run_vivado.ps1 -Mode Sim
    .\scripts\run_vivado.ps1 -Mode Sim -Full
    .\scripts\run_vivado.ps1 -Mode Build -Variant game_top
    .\scripts\run_vivado.ps1 -Mode Build -Variant ethernet_preview
    .\scripts\run_vivado.ps1 -Mode Project
#>
param(
    [ValidateSet('Project', 'Sim', 'Build')]
    [string]$Mode = 'Sim',
    [string]$Test,
    [ValidateSet('game_top', 'vga_adkeyboard', 'ethernet_preview', 'ethernet_preview_adkeyboard', 'kbd_test_top')]
    [string]$Variant = 'game_top',
    [string]$VivadoBin,
    [switch]$Full
)

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

function Find-VivadoBin {
    param([string]$Hint)
    if ($Hint) {
        $cand = Join-Path $Hint 'vivado.bat'
        if (Test-Path -LiteralPath $cand) { return (Resolve-Path -LiteralPath $Hint).Path }
        throw "vivado.bat not found in -VivadoBin '$Hint'."
    }
    $onPath = Get-Command vivado.bat -ErrorAction SilentlyContinue
    if ($onPath) { return (Split-Path -Parent $onPath.Source) }
    $globs = @(
        'C:\Xilinx\Vivado\*\bin', 'D:\Xilinx\Vivado\*\bin',
        'C:\AMD\*\Vivado\bin',    'D:\AMD\*\Vivado\bin',
        'C:\AMD\Vivado\*\bin',    'D:\AMD\Vivado\*\bin'
    )
    foreach ($g in $globs) {
        $found = Get-ChildItem -Path $g -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | Select-Object -First 1
        if ($found -and (Test-Path -LiteralPath (Join-Path $found.FullName 'vivado.bat'))) {
            return $found.FullName
        }
    }
    throw 'Vivado was not found. Add Vivado bin to PATH or pass -VivadoBin <path-to-Vivado-bin>.'
}

$VivadoBin = Find-VivadoBin -Hint $VivadoBin
$vivado = Join-Path $VivadoBin 'vivado.bat'

# XSim on Windows requires an ASCII-only working path. Stage automatically if needed.
if ($repoRoot -match '[^\x00-\x7F]') {
    $workRoot = Join-Path $env:LOCALAPPDATA 'TrioQuest_FPGA'
    if ($workRoot -match '[^\x00-\x7F]') {
        throw 'Vivado XSim requires an ASCII work directory. Clone this repo into an ASCII path (e.g. D:\TrioQuest-FPGA).'
    }
    New-Item -Path $workRoot -ItemType Directory -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $repoRoot 'rtl'), (Join-Path $repoRoot 'sim'), (Join-Path $repoRoot 'vivado') -Destination $workRoot -Recurse -Force
} else {
    $workRoot = $repoRoot
}

Push-Location -LiteralPath $workRoot
try {
    if ($Mode -eq 'Project') {
        & $vivado -mode gui -source vivado/create_project.tcl
        if ($LASTEXITCODE -ne 0) { throw 'Vivado could not open the project.' }
        return
    }

    if ($Mode -eq 'Build') {
        & $vivado -mode batch -source vivado/build_game.tcl -tclargs $Variant
        if ($LASTEXITCODE -ne 0) { throw "Vivado build failed: $Variant" }
        Write-Host "Bitstream generated: $(Join-Path $workRoot "build\$Variant\$Variant.bit")"
        return
    }

    $compile   = Join-Path $VivadoBin 'xvlog.bat'
    $elaborate = Join-Path $VivadoBin 'xelab.bat'
    $simulate  = Join-Path $VivadoBin 'xsim.bat'
    $glbl      = Join-Path (Split-Path -Parent $VivadoBin) 'data\verilog\src\glbl.v'

    $tests = @(
        'tb_pixel_clock_reset', 'tb_ps2_rx', 'tb_input', 'tb_player_move', 'tb_level_map',
        'tb_game_hazard_track', 'tb_game_rules', 'tb_game_core', 'tb_game_draw',
        'tb_vga_timing', 'tb_seven_seg', 'tb_pwm_audio', 'tb_adkeyboard', 'tb_game_top'
    )
    if ($Test) {
        if ($Test -notin ($tests + 'tb_game_top_full')) { throw "Unknown test: $Test" }
        $tests = @($Test)
    } elseif ($Full) {
        $tests += 'tb_game_top_full'
    }

    $runRoot = Join-Path $workRoot ('build\xsim_' + (Get-Date -Format 'yyyyMMdd_HHmmss'))
    New-Item -Path $runRoot -ItemType Directory -Force | Out-Null
    Write-Host "Simulation logs: $runRoot"
    Push-Location -LiteralPath $runRoot
    try {
        $rtlDir  = Join-Path $workRoot 'rtl'
        $simDir  = Join-Path $workRoot 'sim'
        $sources = @((Get-ChildItem -LiteralPath $rtlDir -Filter '*.v' -File).FullName)
        $benches = @($tests | ForEach-Object { Join-Path $simDir "$_.v" })
        & $compile -i $rtlDir @sources @benches $glbl -log compile.log
        if ($LASTEXITCODE -ne 0) { throw "Compile failed. See $runRoot\compile.log" }

        $failed = @()
        foreach ($name in $tests) {
            Write-Host "Running $name..."
            & $elaborate -L unisims_ver -debug typical $name glbl -s $name -log "$name.elab.log"
            if ($LASTEXITCODE -ne 0) {
                $failed += $name
                continue
            }
            & $simulate $name -runall -log "$name.xsim.log"
            $simCode = $LASTEXITCODE
            $simLog  = Get-Content -Raw -LiteralPath "$name.xsim.log"
            if ($simCode -ne 0 -or $simLog -match '(?m)^FAIL:' -or $simLog -notmatch "(?m)^PASS: $name\b") {
                $failed += $name
            }
        }
        if ($failed) { throw "Simulation failed: $($failed -join ', ')" }
        Write-Host ("PASS: {0} Vivado XSim testbenches." -f $tests.Count)
    } finally {
        Pop-Location
    }
} finally {
    Pop-Location
}
