# Loads repository project configuration and determines which projects are affected by changed files.
# Writes project, change, and pull request details to GitHub Actions outputs.
[CmdletBinding()]
param(
    [string]$BaseSha,
    [string]$HeadSha,
    [string]$ProjectName,
    [string]$LabelsBase64 = 'W10=',
    [string]$PullRequestHeadSha = '',
    [string]$CommitSha = ''
)

# Loads and validates the repository's independently versioned project list.
function Get-ProjectConfiguration {
    $configPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'projects.json'
    $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
    if ($null -eq $config.projects -or @($config.projects).Count -ne 3) {
        throw 'Project configuration must define exactly three projects.'
    }

    $names = @{}
    foreach ($project in $config.projects) {
        foreach ($property in @('name', 'directory', 'projectFile', 'solutionFile', 'packageId')) {
            if ([string]::IsNullOrWhiteSpace([string]$project.$property)) {
                throw "Project configuration is missing '$property'."
            }
        }
        if ($names.ContainsKey([string]$project.name)) {
            throw "Duplicate project name '$($project.name)'."
        }
        $names[[string]$project.name] = $true
    }

    return @($config.projects)
}

# Returns configured projects whose source directories contain changed paths.
function Get-AffectedProjects {
    param(
        [Parameter(Mandatory = $true)][object[]]$Projects,
        [AllowEmptyCollection()][string[]]$ChangedPaths
    )

    $normalizedPaths = @(
        foreach ($path in $ChangedPaths) {
            $normalizedPath = ([string]$path).Replace('\', '/')
            if ($normalizedPath.StartsWith('./', [StringComparison]::Ordinal)) {
                $normalizedPath = $normalizedPath.Substring(2)
            }
            $normalizedPath
        }
    )
    foreach ($project in $Projects) {
        $directory = ([string]$project.directory).Replace('\', '/').TrimEnd('/')
        if (@($normalizedPaths | Where-Object {
            $_ -eq $directory -or $_.StartsWith("$directory/", [StringComparison]::Ordinal)
        }).Count -gt 0) {
            $project
        }
    }
}

# Selects this project's release controls from its labels and exact-commit tags.
function Get-ProjectLabelControls {
    param(
        [Parameter(Mandatory = $true)][string]$ProjectName,
        [AllowEmptyCollection()][string[]]$Labels,
        [AllowEmptyCollection()][string[]]$Tags
    )

    [pscustomobject]@{
        Prerelease = ($Labels -contains "prerelease_$ProjectName") -or
            ($Tags -contains "prerelease_$ProjectName")
        Stable = ($Labels -contains "stable_$ProjectName") -or
            ($Tags -contains "stable_$ProjectName")
        BreakingChange = ($Labels -contains "breaking-change_$ProjectName") -or
            ($Tags -contains "breaking-change_$ProjectName")
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    if (-not [string]::IsNullOrWhiteSpace($ProjectName)) {
        $labelsJson = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($LabelsBase64))
        $labels = @((ConvertFrom-Json -InputObject $labelsJson))
        $tags = @()
        foreach ($commit in @($PullRequestHeadSha, $CommitSha)) {
            if (-not [string]::IsNullOrWhiteSpace($commit)) {
                $tags += @(git tag --points-at $commit)
                if ($LASTEXITCODE -ne 0) {
                    throw "Could not read tags for commit '$commit'."
                }
            }
        }
        Get-ProjectLabelControls -ProjectName $ProjectName -Labels $labels -Tags $tags |
            ConvertTo-Json -Compress
    }
    elseif ([string]::IsNullOrWhiteSpace($BaseSha) -or [string]::IsNullOrWhiteSpace($HeadSha)) {
        throw 'BaseSha and HeadSha are required unless ProjectName is supplied.'
    }
    elseif ($BaseSha -match '^0+$') {
        ConvertTo-Json -InputObject (Get-ProjectConfiguration) -Compress -Depth 4
    }
    else {
        $changedPaths = @(git diff --name-only $BaseSha $HeadSha)
        if ($LASTEXITCODE -ne 0) {
            throw "Could not compare pull request commits '$BaseSha' and '$HeadSha'."
        }
        $affected = @(Get-AffectedProjects -Projects (Get-ProjectConfiguration) -ChangedPaths $changedPaths)
        ConvertTo-Json -InputObject $affected -Compress -Depth 4
    }
}
