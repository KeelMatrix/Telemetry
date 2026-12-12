$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../build/Invoke-NestedPwsh.ps1')

$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$validateDependencies = Join-Path $repositoryRoot 'scripts/Validate-PackageDependencies.ps1'
$groups = @'
<dependencies xmlns="http://schemas.microsoft.com/packaging/2013/05/nuspec.xsd">
  <group targetFramework="net8.0" />
  <group targetFramework=".NETStandard2.0">
    <dependency id="System.Text.Json" version="10.0.16" exclude="Build,Analyzers" />
  </group>
</dependencies>
'@
& $validateDependencies -Dependencies ([xml]$groups).DocumentElement
& $validateDependencies -Dependencies ([xml]$groups.Replace('10.0.16', '11.0.1')).DocumentElement
foreach ($invalid in @(
    $groups.Replace('10.0.16', '10.0.12')
    $groups.Replace('10.0.16', '10.0.15')
    $groups.Replace('10.0.16', '11.0.0')
    $groups.Replace('10.0.16', '[10.0.16]')
    $groups.Replace('System.Text.Json', 'Other')
    $groups.Replace('  </group>', '    <dependency id="Other" version="1.0.0" /></group>')
    $groups.Replace('<group targetFramework="net8.0" />', '')
    $groups.Replace('net8.0', '.NETStandard2.0')
    $groups.Replace('net8.0" />', 'net8.0"><dependency id="System.Text.Json" version="10.0.16" /></group>')
)) {
    try {
        & $validateDependencies -Dependencies ([xml]$invalid).DocumentElement
    }
    catch {
        if ($_.Exception.Message -notlike 'Invalid package dependencies*') { throw }
        continue
    }
    throw "Accepted unexpected dependencies $invalid"
}
Write-Output 'Package dependency regressions passed.'

$packageDirectory = Join-Path ([IO.Path]::GetTempPath()) "keelmatrix-release-validation-$([Guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Path $packageDirectory | Out-Null

try {
    New-Item -ItemType File -Path (Join-Path $packageDirectory 'KeelMatrix.Telemetry.0.1.1.nupkg') | Out-Null
    New-Item -ItemType File -Path (Join-Path $packageDirectory 'KeelMatrix.Telemetry.0.1.1.snupkg') | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $packageDirectory 'unexpected') | Out-Null
    Set-Content -LiteralPath (Join-Path $packageDirectory 'unexpected/nested.txt') -Value 'unexpected'

    $output = Invoke-NestedPwsh -NoProfile -File (Join-Path $repositoryRoot 'scripts/Validate-Release.ps1') `
        -Version '0.1.1' `
        -RepositoryRoot $repositoryRoot `
        -PackageDirectory $packageDirectory 2>&1 | Out-String

    if ($LASTEXITCODE -eq 0) {
        throw 'Validate-Release.ps1 accepted an unexpected nested package-directory entry.'
    }

    if ($LASTEXITCODE -ne 1 -or $output -notmatch 'Unexpected files or directories') {
        throw "Validate-Release.ps1 failed unexpectedly (exit $LASTEXITCODE). $output"
    }

    # The expected child failure must not become the PowerShell step's exit code.
    $global:LASTEXITCODE = 0
    Write-Output 'Validate-Release nested-entry regression passed.'
}
finally {
    if (Test-Path -LiteralPath $packageDirectory) {
        Remove-Item -LiteralPath $packageDirectory -Recurse -Force -ErrorAction SilentlyContinue
    }
}
