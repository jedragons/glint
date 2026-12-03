param(
    [Parameter(Mandatory = $true)]
    [string]$Compiler,
    [int]$ExpectedO0 = 0
)

$ErrorActionPreference = 'Stop'
$compilerPath = (Resolve-Path $Compiler).Path
$resultsDir = Join-Path $PWD 'repro-results'
New-Item -ItemType Directory -Path $resultsDir -Force | Out-Null

# An emulated x64 compiler would not exercise the reported native ARM64 crash.
$compilerBytes = [IO.File]::ReadAllBytes($compilerPath)
$peOffset = [BitConverter]::ToInt32($compilerBytes, 0x3c)
$machine = [BitConverter]::ToUInt16($compilerBytes, $peOffset + 4)
if ($machine -ne 0xaa64) { throw ('Expected an ARM64 compiler, got PE machine 0x{0:X4}' -f $machine) }

$version = & $compilerPath --version 2>&1
if ($LASTEXITCODE -ne 0) { throw 'c3c --version failed' }
$version | Tee-Object -FilePath (Join-Path $resultsDir 'version.txt') | Write-Host
Get-FileHash $compilerPath -Algorithm SHA256 | Format-List | Out-File (Join-Path $resultsDir 'compiler-sha256.txt')

@'
module repro;

struct Allocator
{
    void* data;
    void* ftable;
}

extern fn char* gfs_working_directory(Allocator alloc);

fn char* gvfs_get_working_directory(Allocator alloc) @export("gvfs_get_working_directory")
{
    return gfs_working_directory(alloc);
}
'@ | Set-Content -Path (Join-Path $resultsDir 'repro.c3') -NoNewline

$results = @()
$failed = $false
Push-Location $resultsDir
try {
    foreach ($optimization in @('O0', 'O2')) {
        New-Item -ItemType Directory -Path $optimization -Force | Out-Null
        $output = & $compilerPath compile-only --target windows-aarch64 "-$optimization" --obj-out $optimization --single-module=yes --no-entry --reloc=pic repro.c3 2>&1
        $code = $LASTEXITCODE
        $output | Out-File "$optimization/compiler.log"
        $output | Write-Host
        $hex = '0x{0:X8}' -f [BitConverter]::ToUInt32([BitConverter]::GetBytes([int]$code), 0)
        Write-Host "c3c -$optimization exited with $code ($hex)"
        $expected = if ($optimization -eq 'O0') { $ExpectedO0 } else { 0 }
        $objects = @(Get-ChildItem $optimization -File | Where-Object { $_.Extension -in @('.obj', '.o') })
        $arm64Objects = @($objects | Where-Object { [BitConverter]::ToUInt16([IO.File]::ReadAllBytes($_.FullName), 0) -eq 0xaa64 })
        $passed = ($code -eq $expected) -and (($expected -ne 0) -or (($objects.Count -gt 0) -and ($objects.Count -eq $arm64Objects.Count)))
        if (-not $passed) { $failed = $true }
        $results += [pscustomobject]@{
            optimization = $optimization
            exitCode = $code
            exitHex = $hex
            expectedExitCode = $expected
            objectCount = $objects.Count
            arm64ObjectCount = $arm64Objects.Count
            passed = $passed
        }
    }
    $results | ConvertTo-Json | Set-Content results.json
    $results | Format-Table | Out-String | Write-Host
    if ($env:GITHUB_STEP_SUMMARY) {
        "### $env:COMPILER_KIND" | Out-File $env:GITHUB_STEP_SUMMARY -Append
        $version | Out-File $env:GITHUB_STEP_SUMMARY -Append
        $results | Format-Table | Out-String | Out-File $env:GITHUB_STEP_SUMMARY -Append
    }
}
finally {
    Pop-Location
}

if ($failed) { exit 1 }
exit 0
