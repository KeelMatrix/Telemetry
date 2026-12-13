$ErrorActionPreference = 'Stop'
$solution = 'KeelMatrix.Telemetry.slnx'

dotnet format whitespace $solution --no-restore --verify-no-changes
if ($LASTEXITCODE -ne 0) { throw "Whitespace verification failed (exit $LASTEXITCODE)." }

$output = dotnet list $solution package --vulnerable --include-transitive --no-restore --format json --output-version 1 2>&1
if ($LASTEXITCODE -ne 0) { throw "Dependency scan failed (exit $LASTEXITCODE). $output" }

# A clean v1 --vulnerable report has only a path for each project. Any
# framework data (direct or transitive), diagnostic or unknown shape fails.
$expected = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
foreach ($item in ([xml](Get-Content $solution -Raw)).SelectNodes('//Project')) {
    $path = (Resolve-Path -LiteralPath $item.Path).Path.Replace('\', '/')
    if (-not $expected.Add($path)) { throw "Duplicate solution project: $path" }
}
$count = $expected.Count
if ($count -eq 0) { throw 'The solution contains no projects.' }

$document = $null
try {
    $document = [System.Text.Json.JsonDocument]::Parse([string]($output -join "`n"))
    $root = $document.RootElement
    $sources = $root.GetProperty('sources')
    if (@($root.EnumerateObject()).Count -ne 4 -or
        $root.GetProperty('version').GetInt32() -ne 1 -or
        -not [string]::Equals($root.GetProperty('parameters').GetString(), '--vulnerable --include-transitive') -or
        $sources.GetArrayLength() -ne 1 -or
        -not [string]::Equals($sources[0].GetString(), 'https://api.nuget.org/v3/index.json')) {
        throw "Unexpected scan settings or diagnostics: $root"
    }

    foreach ($project in $root.GetProperty('projects').EnumerateArray()) {
        if (@($project.EnumerateObject()).Count -ne 1) {
            throw "Vulnerability or unexpected project data: $project"
        }
        $path = $project.GetProperty('path').GetString()
        if (-not $expected.Remove($path)) { throw "Duplicate or unexpected project: $path" }
    }
    if ($expected.Count) { throw "Missing projects: $($expected -join ', ')" }
}
catch {
    throw "Invalid dependency report: $($_.Exception.Message)"
}
finally {
    if ($null -ne $document) { $document.Dispose() }
}
Write-Output "No known vulnerabilities reported for direct or transitive dependencies in all $count projects."
