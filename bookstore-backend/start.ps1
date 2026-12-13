param(
    [string]$JavaHome = (Join-Path $env:USERPROFILE '.jdks\ms-17.0.17')
)

$ErrorActionPreference = 'Stop'
$javaExecutable = Join-Path $JavaHome 'bin\java.exe'
$jarPath = Join-Path $PSScriptRoot 'target\bookstore-backend-0.1.0.jar'

if (-not (Test-Path -LiteralPath $javaExecutable -PathType Leaf)) {
    throw "找不到 Java：$javaExecutable。请使用 -JavaHome 指定 JDK 17 或以上版本的目录。"
}
if (-not (Test-Path -LiteralPath $jarPath -PathType Leaf)) {
    throw '找不到后端 JAR，请先使用 JDK 17 或以上版本执行 mvn package。'
}

& $javaExecutable -jar $jarPath
exit $LASTEXITCODE
