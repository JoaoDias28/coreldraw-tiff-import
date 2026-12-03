param(
    [switch]$PrepareMacro,
    [string]$GmsPath,
    [string]$IsccPath,
    [string]$SigningCommand
)

$ErrorActionPreference = 'Stop'

function Find-Iscc {
    $compiler = Get-Command ISCC.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($compiler) { return $compiler.Path }

    $roots = @($env:ProgramW6432, $env:ProgramFiles, ${env:ProgramFiles(x86)})
    if ($env:LOCALAPPDATA) {
        $roots += Join-Path $env:LOCALAPPDATA 'Programs'
    }
    $roots = $roots | Where-Object { $_ } | Select-Object -Unique
    foreach ($edition in @('Inno Setup 7', 'Inno Setup 6')) {
        foreach ($directory in $roots) {
            $candidate = Join-Path $directory "$edition\ISCC.exe"
            if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
        }
    }
}

$root = Split-Path -Parent $PSScriptRoot
$artifacts = Join-Path $root 'artifacts'
New-Item -ItemType Directory -Force -Path $artifacts | Out-Null

$macro = Join-Path $root 'src\Corel\TiffImport.bas'
$ansi = [Text.Encoding]::GetEncoding(1252, [Text.EncoderFallback]::ExceptionFallback, [Text.DecoderFallback]::ExceptionFallback)
$source = [IO.File]::ReadAllText($macro, [Text.Encoding]::UTF8) -replace '\r?\n', "`r`n"
[IO.File]::WriteAllText((Join-Path $artifacts 'TiffImport.bas'), $source, $ansi)

$helperProject = Join-Path $root 'src\Helper\ImportarTiff.Helper.csproj'
& dotnet build $helperProject -c Release
if ($LASTEXITCODE -ne 0) { throw 'A compilação do auxiliar falhou.' }
Copy-Item -LiteralPath (Join-Path $root 'src\Helper\bin\Release\net48\ImportarTiff.Helper.exe') -Destination $artifacts

if ($PrepareMacro) {
    Write-Output "Módulo VBA preparado em $artifacts\TiffImport.bas."
    return
}

$packageGms = Join-Path $artifacts 'ImportarTIFF.gms'
if ($GmsPath) {
    $provided = (Resolve-Path -LiteralPath $GmsPath).Path
    if ([IO.Path]::GetFullPath($provided) -ne [IO.Path]::GetFullPath($packageGms)) {
        Copy-Item -LiteralPath $provided -Destination $packageGms
    }
}
if (-not (Test-Path -LiteralPath $packageGms -PathType Leaf)) {
    throw 'Falta artifacts\ImportarTIFF.gms. Crie o projeto no CorelDRAW para Windows conforme o README.'
}
if (-not $IsccPath) {
    $IsccPath = Find-Iscc
    if (-not $IsccPath) {
        throw 'O compilador ISCC.exe não foi encontrado. Instale o Inno Setup em https://jrsoftware.org/inno-setup/downloads ou indique o caminho com -IsccPath.'
    }
}
if (-not (Test-Path -LiteralPath $IsccPath -PathType Leaf)) {
    throw "O caminho indicado em -IsccPath não existe. Verifique o ficheiro $IsccPath."
}
$IsccPath = (Resolve-Path -LiteralPath $IsccPath).Path

$script = Join-Path $PSScriptRoot 'ImportarTIFF.iss'
if ($SigningCommand) {
    & $IsccPath '/DReleaseSign' "/Srelease=$SigningCommand" $script
} else {
    & $IsccPath $script
}
if ($LASTEXITCODE -ne 0) { throw 'O Inno Setup não conseguiu criar o instalador.' }
Get-FileHash -LiteralPath (Join-Path $root 'dist\ImportarTIFF-Setup.exe') -Algorithm SHA256
