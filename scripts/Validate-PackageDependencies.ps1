param([Parameter(Mandatory)][System.Xml.XmlElement]$Dependencies)

$ErrorActionPreference = 'Stop'
$net8 = $Dependencies.SelectNodes("*[local-name()='group' and @targetFramework='net8.0']")
$standard = $Dependencies.SelectNodes("*[local-name()='group' and @targetFramework='.NETStandard2.0']")
if ($Dependencies.SelectNodes('*').Count -ne 2 -or $net8.Count -ne 1 -or $standard.Count -ne 1) {
    throw 'Invalid package dependencies. Expected one group each for net8.0 and .NET Standard 2.0.'
}
if ($net8[0].SelectNodes('*').Count -ne 0) {
    throw 'Invalid package dependencies. The net8.0 group must be empty.'
}

$items = $standard[0].SelectNodes('*')
if ($items.Count -ne 1 -or $items[0].LocalName -ne 'dependency' -or $items[0].GetAttribute('id') -ne 'System.Text.Json') {
    throw 'Invalid package dependencies. .NET Standard 2.0 must depend only on System.Text.Json.'
}

# The SDK emits a bare version for an inclusive minimum with no upper bound.
$minimum = $items[0].GetAttribute('version')
if ($minimum -notmatch '^[0-9]+\.[0-9]+\.[0-9]+$' -or
    [version]$minimum -lt [version]'10.0.16' -or [version]$minimum -eq [version]'11.0.0') {
    throw "Invalid package dependencies. Unexpected System.Text.Json minimum '$minimum'."
}
