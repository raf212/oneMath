[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $AdaptiveCppPrefix,
    [Parameter(Mandatory)] [string] $CudaRoot,
    [Parameter(Mandatory)] [string] $OpenBlasRoot,
    [string] $AdaptiveCppDir,
    [string] $OpenBlasInclude,
    [string] $OpenBlasLibrary,
    [string] $BuildRoot,
    [ValidateRange(1, 256)] [int] $Jobs = 4
)

$ErrorActionPreference = 'Stop'

function Resolve-Directory([string] $Path) {
    if (!(Test-Path -LiteralPath $Path -PathType Container)) {
        throw "Directory not found: $Path"
    }
    return (Resolve-Path -LiteralPath $Path).ProviderPath
}

function Invoke-Checked([string] $Tool, [string[]] $Arguments) {
    Write-Host "Running $Tool $($Arguments[0])"
    & $Tool @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Tool $($Arguments[0]) failed with exit code $LASTEXITCODE."
    }
}

$AdaptiveCppPrefix = Resolve-Directory $AdaptiveCppPrefix
$CudaRoot = Resolve-Directory $CudaRoot
$OpenBlasRoot = Resolve-Directory $OpenBlasRoot
$clang = Join-Path $AdaptiveCppPrefix 'bin/clang++.exe'
if (!(Test-Path -LiteralPath $clang -PathType Leaf)) {
    throw "AdaptiveCpp's installed clang++.exe was not found at $clang."
}

if (!$AdaptiveCppDir) {
    $AdaptiveCppDir = Join-Path $AdaptiveCppPrefix 'lib/cmake/AdaptiveCpp'
}
$AdaptiveCppDir = Resolve-Directory $AdaptiveCppDir
if (!(Test-Path -LiteralPath (Join-Path $AdaptiveCppDir 'AdaptiveCppConfig.cmake')) -and
    !(Test-Path -LiteralPath (Join-Path $AdaptiveCppDir 'adaptivecpp-config.cmake'))) {
    throw "Set -AdaptiveCppDir to the directory that contains AdaptiveCpp's CMake config."
}
if (!$OpenBlasInclude) {
    $OpenBlasInclude = Join-Path $OpenBlasRoot 'include'
    if (!(Test-Path -LiteralPath (Join-Path $OpenBlasInclude 'cblas.h'))) {
        $OpenBlasInclude = Join-Path $OpenBlasInclude 'openblas'
    }
}
$OpenBlasInclude = Resolve-Directory $OpenBlasInclude
if (!$OpenBlasLibrary) {
    foreach ($name in @('openblas.lib', 'libopenblas.lib')) {
        $candidate = Join-Path $OpenBlasRoot "lib/$name"
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            $OpenBlasLibrary = $candidate
            break
        }
    }
}
if (!$OpenBlasLibrary -or !(Test-Path -LiteralPath $OpenBlasLibrary -PathType Leaf)) {
    throw "Set -OpenBlasLibrary to the OpenBLAS x64 import library (.lib)."
}
$OpenBlasLibrary = (Resolve-Path -LiteralPath $OpenBlasLibrary).ProviderPath

if (!$BuildRoot) {
    $BuildRoot = Join-Path $PSScriptRoot '../../../build-onemath-windows'
}
$BuildRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($BuildRoot)
$build = Join-Path $BuildRoot 'build'
$prefix = Join-Path $BuildRoot 'install'
$probe = Join-Path $BuildRoot 'probe'
$oldPath = $env:Path
$oldCudaPath = $env:CUDA_PATH
$oldCudaHome = $env:CUDA_HOME
$runtimePaths = @(
    (Join-Path $prefix 'bin')
    (Join-Path $AdaptiveCppPrefix 'bin')
    (Join-Path $AdaptiveCppPrefix 'bin/hipSYCL')
    (Join-Path $CudaRoot 'bin')
    (Join-Path $CudaRoot 'bin/x64')
    (Join-Path $OpenBlasRoot 'bin')
)

$common = @(
    '-G', 'Ninja'
    '-DCMAKE_BUILD_TYPE=Release'
    "-DCMAKE_CXX_COMPILER:FILEPATH=$clang"
    "-DACPP_CLANG:FILEPATH=$clang"
    '-DACPP_TARGETS=generic'
    "-DAdaptiveCpp_DIR:PATH=$AdaptiveCppDir"
    "-DSUPERNOVA_ADAPTIVECPP_PREFIX:PATH=$AdaptiveCppPrefix"
)

try {
    $env:Path = ($runtimePaths + $oldPath) -join ';'
    $env:CUDA_PATH = $CudaRoot
    $env:CUDA_HOME = $CudaRoot

    Invoke-Checked cmake (@('-S', $PSScriptRoot, '-B', $build) + $common + @(
        "-DCUDAToolkit_ROOT:PATH=$CudaRoot"
        "-DOPENBLAS_INCLUDE:PATH=$OpenBlasInclude"
        "-DOPENBLAS_LIBRARY:FILEPATH=$OpenBlasLibrary"
        '-DCMAKE_EXPORT_COMPILE_COMMANDS=ON'
    ))
    Invoke-Checked cmake @('--build', $build, '--parallel', "$Jobs")
    Invoke-Checked cmake @('--install', $build, '--prefix', $prefix)

    $package = Join-Path $prefix 'lib/cmake/oneMath'
    Invoke-Checked cmake (@('-S', (Join-Path $PSScriptRoot 'probe'), '-B', $probe) + $common + @(
        "-DoneMath_DIR:PATH=$package"
    ))
    Invoke-Checked cmake @('--build', $probe, '--parallel', "$Jobs")
    Invoke-Checked ctest @('--test-dir', $probe, '--output-on-failure', '--no-tests=error')
    Write-Host "Installed and verified the oneMath package at $package"
}
finally {
    $env:Path = $oldPath
    $env:CUDA_PATH = $oldCudaPath
    $env:CUDA_HOME = $oldCudaHome
}
