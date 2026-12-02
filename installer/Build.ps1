param(
    [switch]$PrepareMacro,
    [string]$GmsPath,
    [string]$IsccPath = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
    [string]$SigningCommand
)

$ErrorActionPreference = 'Stop'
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
if (-not (Test-Path -LiteralPath $IsccPath -PathType Leaf)) {
    throw 'O ISCC.exe não foi encontrado. Indique o caminho com -IsccPath.'
}

$script = Join-Path $PSScriptRoot 'ImportarTIFF.iss'
if ($SigningCommand) {
    & $IsccPath '/DReleaseSign' "/Srelease=$SigningCommand" $script
} else {
    & $IsccPath $script
}
if ($LASTEXITCODE -ne 0) { throw 'O Inno Setup não conseguiu criar o instalador.' }
Get-FileHash -LiteralPath (Join-Path $root 'dist\ImportarTIFF-Setup.exe') -Algorithm SHA256
