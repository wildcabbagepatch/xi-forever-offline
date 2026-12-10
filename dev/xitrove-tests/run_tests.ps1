# XITrove addon tests (no game, no server): syntax of every addon file, then the protocol, client, view and window tests,
# each under LuaJIT (what Ashita runs) and Lua 5.4. Exit code = number of failed runs.
#   powershell -ExecutionPolicy Bypass -File dev\xitrove-tests\run_tests.ps1
param(
    [string]$LuaJit = (Join-Path $env:LOCALAPPDATA 'Programs\LuaJIT\bin\luajit.exe'),
    [string]$Lua54  = (Join-Path $env:LOCALAPPDATA 'Programs\Lua\bin\lua.exe'),
    [string]$AddonDir   # another copy of the add-on to test (a package's files); default: this checkout's addons-src\XITrove
)

$here  = Split-Path -Parent $MyInvocation.MyCommand.Path
$addon = if ($AddonDir) { (Resolve-Path -LiteralPath $AddonDir).Path } else { Join-Path $here '..\..\addons-src\XITrove' | Resolve-Path | Select-Object -ExpandProperty Path }
Write-Host "add-on under test: $addon"
$env:XITROVE_ADDON_DIR = $addon -replace '\\', '/'
$failed = 0

$interpreters = @()
if (Test-Path $LuaJit) { $interpreters += ,@('luajit', $LuaJit) } else { Write-Host "LuaJIT not found at $LuaJit" }
if (Test-Path $Lua54)  { $interpreters += ,@('lua5.4', $Lua54) }  else { Write-Host "Lua 5.4 not found at $Lua54" }
if ($interpreters.Count -eq 0) { Write-Host 'No Lua interpreter found.'; exit 99 }

$check = Join-Path $here 'syntax_check.lua'
foreach ($i in $interpreters) {
    Write-Host "---- syntax ($($i[0]))"
    & $i[1] $check $env:XITROVE_ADDON_DIR
    if ($LASTEXITCODE -ne 0) { $failed++ }
    foreach ($t in 'test_protocol.lua', 'test_client.lua', 'test_bags.lua', 'test_sources.lua', 'test_view.lua', 'test_ui.lua') {
        Write-Host "---- $t ($($i[0]))"
        & $i[1] (Join-Path $here $t)
        if ($LASTEXITCODE -ne 0) { $failed++ }
    }
}

Write-Host "XITrove addon tests: $failed failed run(s)"
exit $failed
