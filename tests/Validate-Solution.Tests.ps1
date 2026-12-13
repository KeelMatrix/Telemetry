$ErrorActionPreference = 'Stop'
$validate = Join-Path $PSScriptRoot '../scripts/Validate-Solution.ps1'
$solution = 'KeelMatrix.Telemetry.slnx'
$projects = @(([xml](Get-Content $solution -Raw)).SelectNodes('//Project') | ForEach-Object {
    @{ path = (Resolve-Path $_.Path).Path.Replace('\', '/') }
})
$clean = @{
    version = 1
    parameters = '--vulnerable --include-transitive'
    sources = @('https://api.nuget.org/v3/index.json')
    projects = $projects
} | ConvertTo-Json -Depth 6 -Compress

# Exercise the same entry point as CI, substituting only the two SDK processes.
function dotnet {
    switch ($args[0]) {
        'format' {
            if ($args -notcontains $solution -or $args -notcontains 'whitespace' -or $args -notcontains '--verify-no-changes') {
                throw "Unexpected formatter arguments: $args"
            }
            $global:LASTEXITCODE = $formatExit
        }
        'list' {
            if ($args -notcontains $solution -or $args -notcontains '--vulnerable' -or $args -notcontains '--include-transitive') {
                throw "Unexpected scan arguments: $args"
            }
            $global:LASTEXITCODE = $scanExit
            $report
        }
        default { throw "Unexpected command: dotnet $args" }
    }
}

function Assert-Rejected([string]$reason, [string]$report = $clean, [int]$formatExit = 0, [int]$scanExit = 0) {
    try { & $validate }
    catch {
        if (-not $_.Exception.Message.StartsWith($reason)) { throw }
        $global:LASTEXITCODE = 0
        return
    }
    throw "Expected rejection: $reason"
}

Assert-Rejected 'Whitespace verification failed (exit 2)' -formatExit 2
Assert-Rejected 'Dependency scan failed (exit 3)' -scanExit 3

foreach ($kind in 'topLevelPackages', 'transitivePackages') {
    $finding = $clean | ConvertFrom-Json -AsHashtable
    $finding.projects[-1].frameworks = @(@{
        framework = 'net8.0'
        $kind = @(@{ id = 'Example'; resolvedVersion = '1.0.0'; vulnerabilities = @(@{ severity = 'Low' }) })
    })
    Assert-Rejected 'Invalid dependency report: Vulnerability or unexpected project data' ($finding | ConvertTo-Json -Depth 10)
}

foreach ($invalid in @(
    ''
    '{'
    'null'
    '[]'
    '{}'
    "$clean{}"
    "warning`n$clean"
    $clean.Replace('"version":1', '"version":2')
    $clean.Replace('"version":1', '"version":2,"version":1')
    $clean.Replace('--vulnerable --include-transitive', '--vulnerable')
    $clean.Replace('https://api.nuget.org/v3/index.json', '')
    $clean.Replace('"version":1', '"version":1,"logs":[{"level":"Error"}]')
    $clean.Replace('"path":', '"frameworks":[],"path":')
    $clean.Replace('"path":', '"error":')
    $clean.Replace('"path":', '"path":null,"path":')
    $clean.Replace('"projects":', '"unrelated":')
    $clean.Replace('"sources":', '"unrelated":')
    $clean.Replace('index.json', 'index.json\u0000')
    $clean.Replace($projects[0].path, $projects[0].path.ToUpperInvariant())
    $clean.Replace($projects[0].path, $projects[1].path)
    $clean.Replace($projects[0].path, 'other.csproj')
)) {
    Assert-Rejected 'Invalid dependency report' $invalid
}

foreach ($subset in @($null, @(), $projects[0], $projects[1..($projects.Count - 1)], ($projects + $projects[0]))) {
    $partial = $clean | ConvertFrom-Json -AsHashtable
    $partial.projects = $subset
    Assert-Rejected 'Invalid dependency report' ($partial | ConvertTo-Json -Depth 6)
}

$formatExit = $scanExit = 0
$report = $clean
& $validate
Write-Output 'Solution validation regressions passed.'
