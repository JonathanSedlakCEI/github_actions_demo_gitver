$ErrorActionPreference = 'Stop'
$repositoryRoot = Split-Path -Parent $PSScriptRoot
$scriptsDirectory = Join-Path (Join-Path $repositoryRoot '.github') 'scripts'
. (Join-Path $scriptsDirectory 'resolve_package_version.ps1')
. (Join-Path $scriptsDirectory 'project_config.ps1')

function Assert-Equal {
    param($Expected, $Actual, [string]$Name)

    if ($Expected -cne $Actual) {
        throw "$Name failed. Expected '$Expected', got '$Actual'."
    }
}

function Assert-True {
    param([bool]$Condition, [string]$Name)

    if (-not $Condition) {
        throw "$Name failed."
    }
}

function Assert-Throws {
    param([scriptblock]$Action, [string]$Name)

    try {
        & $Action
    }
    catch {
        return
    }

    throw "$Name failed: expected an exception."
}

Assert-Equal '10.0.1' (Resolve-PackageVersion '10.0.1' $null $false $null $false $null) 'initial baseline'
Assert-Equal '10.0.2' (Resolve-PackageVersion '10.0.0' $null $false '10.0.1' $false $null) 'ordinary stable patch'
Assert-Equal '10.0.2-prerelease-01' (Resolve-PackageVersion '10.0.0' $null $true '10.0.2' $false $null) 'first prerelease'
Assert-Equal '10.0.2-prerelease-10' (Resolve-PackageVersion '10.0.0' $null $true '10.0.2' $false '10.0.2-prerelease-09') 'prerelease counter'
Assert-Equal '10.0.3' (Resolve-PackageVersion '10.0.0' $null $false '10.0.2' $false $null) 'stable after prerelease'
Assert-Equal '10.0.3' (Resolve-PackageVersion '10.0.0' '10.0.3' $false '10.0.2' $false $null) 'stable PR rerun'
Assert-Equal $null (Get-LatestVersionForPr `
    -Versions @([pscustomobject]@{ name = '10.0.2' }) `
    -BaseAddress '' -PackageId '' -Owner '' -Token '' -PrNumber 0) `
    'direct main commit skips PR package lookup'
Assert-Equal '10.1.0' (Resolve-PackageVersion '10.0.0' $null $false '10.0.4' $true $null) 'breaking stable bump'
Assert-Equal '10.1.0-prerelease-01' (Resolve-PackageVersion '10.0.0' $null $true '10.0.2' $true '10.0.2-prerelease-03') 'breaking prerelease bump'
Assert-Equal '11.0.0-prerelease-01' (Resolve-PackageVersion '11.0.0' $null $true '10.4.2' $false $null) 'target framework major'
Assert-Throws { Resolve-PackageVersion 'not-a-version' $null $false $null $false $null } 'invalid version'

$history = @(
    [pscustomobject]@{ name = '10.0.2-prerelease-02' }
    [pscustomobject]@{ name = '10.0.2-prerelease-01' }
    [pscustomobject]@{ name = '10.0.1' }
    [pscustomobject]@{ name = '10.0.0' }
)
Assert-Equal '10.0.1' (Get-LatestStableVersion $history) 'latest stable version'
Assert-Equal '10.0.2-prerelease-02' (Get-LatestPrereleaseVersion $history) 'latest prerelease version'
Assert-Equal '10.0.10' (Get-LatestStableVersion @(
    [pscustomobject]@{ name = '10.0.9' }
    [pscustomobject]@{ name = '10.0.10' }
)) 'numeric latest stable version'
Assert-True (Get-PrereleaseMode $true $false '10.0.1' $null) 'prerelease transition starts'
Assert-True (Get-PrereleaseMode $false $false '10.0.2' '10.0.2-prerelease-02') 'prerelease mode persists at stable base version'
Assert-True (Test-PublishedPrereleaseMode '10.0.2' '10.0.2-prerelease-02') 'published prerelease is active at stable base version'
Assert-True (-not (Get-PrereleaseMode $false $true '10.0.2' '10.0.2-prerelease-02')) 'stable transition ends prerelease'
Assert-True (-not (Get-PrereleaseMode $false $false '10.0.3' '10.0.2-prerelease-02')) 'stable mode persists after patch advance'
Assert-True (ConvertTo-BooleanArgument 'true' 'test') 'true workflow argument'
Assert-True (-not (ConvertTo-BooleanArgument 'false' 'test')) 'false workflow argument'
Assert-Throws { ConvertTo-BooleanArgument 'yes' 'test' } 'invalid workflow boolean'

$sequence = @()
$stableVersion = '10.0.1'
$ordinary = Resolve-PackageVersion '10.0.0' $null $false $stableVersion $false $null
$sequence += $ordinary
$stableVersion = $ordinary

$prereleaseMode = Get-PrereleaseMode $true $false $stableVersion $null
$prereleaseOne = Resolve-PackageVersion '10.0.0' $null $prereleaseMode $stableVersion $false $null
$sequence += $prereleaseOne
$latestPre = Get-LatestPrereleaseVersion @(
    [pscustomobject]@{ name = $prereleaseOne }
    [pscustomobject]@{ name = $stableVersion }
)
$prereleaseMode = Get-PrereleaseMode $false $false $stableVersion $latestPre
$prereleaseTwo = Resolve-PackageVersion '10.0.0' $null $prereleaseMode $stableVersion $false $latestPre
$sequence += $prereleaseTwo

$stableMode = Get-PrereleaseMode $false $true $stableVersion $latestPre
$stableRelease = Resolve-PackageVersion '10.0.0' $null $stableMode $stableVersion $false $null
$sequence += $stableRelease
$stableVersion = $stableRelease
$ordinaryAfterStable = Resolve-PackageVersion '10.0.0' $null `
    (Get-PrereleaseMode $false $false $stableVersion $latestPre) $stableVersion $false $null
$sequence += $ordinaryAfterStable
$breakingRelease = Resolve-PackageVersion '10.0.0' $null $false `
    $ordinaryAfterStable $true $null
$sequence += $breakingRelease

$expectedSequence = @(
    '10.0.2',
    '10.0.2-prerelease-01',
    '10.0.2-prerelease-02',
    '10.0.3',
    '10.0.4',
    '10.1.0'
)
if (Compare-Object $expectedSequence $sequence) {
    throw "Release sequence mismatch. Expected '$($expectedSequence -join ', ')', got '$($sequence -join ', ')'."
}

$crossPrHistory = @(
    [pscustomobject]@{ name = '10.1.2' }
    [pscustomobject]@{ name = '10.1.2-prerelease-01' }
)
$crossPrStable = Get-LatestStableVersion $crossPrHistory
$crossPrLatestPre = Get-LatestPrereleaseVersion $crossPrHistory
$crossPrMode = Get-PrereleaseMode $false $false $crossPrStable $crossPrLatestPre
Assert-True $crossPrMode 'cross-PR prerelease mode survives stable version sorting first'
$crossPrNext = Resolve-PackageVersion '10.1.0' $null $crossPrMode `
    $crossPrStable $false $crossPrLatestPre
Assert-Equal '10.1.2-prerelease-02' $crossPrNext 'cross-PR prerelease counter'

$crossPrHistory = @(
    [pscustomobject]@{ name = $crossPrNext }
    [pscustomobject]@{ name = '10.1.2' }
    [pscustomobject]@{ name = '10.1.2-prerelease-01' }
)
$crossPrLatestPre = Get-LatestPrereleaseVersion $crossPrHistory
$crossPrContinuedMode = Get-PrereleaseMode $false $false $crossPrStable $crossPrLatestPre
Assert-True $crossPrContinuedMode 'prerelease mode persists across another PR'
$crossPrContinued = Resolve-PackageVersion '10.1.0' $null $crossPrContinuedMode `
    $crossPrStable $false $crossPrLatestPre
Assert-Equal '10.1.2-prerelease-03' $crossPrContinued 'cross-PR prerelease increments globally'

$crossPrStableMode = Get-PrereleaseMode $false $true $crossPrStable $crossPrLatestPre
$crossPrStableNext = Resolve-PackageVersion '10.1.0' $null $crossPrStableMode `
    $crossPrStable $false $null
Assert-Equal '10.1.3' $crossPrStableNext 'stable exits prerelease to next patch'
$afterExitMode = Get-PrereleaseMode $false $false $crossPrStableNext $crossPrLatestPre
Assert-True (-not $afterExitMode) 'prerelease mode remains off after stable exit'
Assert-Equal '10.1.4' `
    (Resolve-PackageVersion '10.1.0' $null $afterExitMode $crossPrStableNext $false $null) `
    'post-exit ordinary stable patch'
$newPreAfterExit = Resolve-PackageVersion '10.1.0' $null $true `
    $crossPrStableNext $false $null
Assert-Equal '10.1.3-prerelease-01' $newPreAfterExit 'new prerelease starts at latest stable after exit'

$projects = Get-ProjectConfiguration
Assert-Equal 3 $projects.Count 'configured project count'
Assert-Equal 'GitVersionNuGetDemo' $projects[0].packageId 'prj1 keeps existing package ID'
Assert-Equal 'GitVersionNuGetDemo.Prj2' $projects[1].packageId 'prj2 package ID'
Assert-Equal 'GitVersionNuGetDemo.Prj3' $projects[2].packageId 'prj3 package ID'
foreach ($project in $projects) {
    foreach ($path in @(
        "$($project.directory)/.gitignore",
        "$($project.directory)/README.md",
        $project.projectFile,
        $project.solutionFile
    )) {
        Assert-True (Test-Path -LiteralPath (Join-Path $repositoryRoot $path)) `
            "$($project.name) project structure contains $path"
    }
}
$affectedProjects = @(
    Get-AffectedProjects -Projects $projects -ChangedPaths @(
        'prj2/Greeting.cs',
        'prj3/Prj3.csproj',
        'prj20/NotAProject.cs',
        'README.md'
    )
)
Assert-Equal 'prj2,prj3' (($affectedProjects | ForEach-Object { $_.name }) -join ',') `
    'affected-project filtering'
$project1Controls = Get-ProjectLabelControls 'prj1' @(
    'prerelease_prj1',
    'stable_prj2',
    'breaking-change_prj3'
) @()
$project2Controls = Get-ProjectLabelControls 'prj2' @(
    'prerelease_prj1',
    'stable_prj2',
    'breaking-change_prj3'
) @()
$project3Controls = Get-ProjectLabelControls 'prj3' @(
    'prerelease_prj1',
    'stable_prj2',
    'breaking-change_prj3'
) @()
Assert-True $project1Controls.Prerelease 'prj1 prerelease label selection'
Assert-True (-not $project1Controls.Stable) 'prj1 ignores prj2 stable label'
Assert-True $project2Controls.Stable 'prj2 stable label selection'
Assert-True (-not $project2Controls.Prerelease) 'prj2 ignores prj1 prerelease label'
Assert-True $project3Controls.BreakingChange 'prj3 breaking-change label selection'
Assert-True (-not $project3Controls.Stable) 'prj3 ignores prj2 stable label'
$directCommitControls = Get-ProjectLabelControls 'prj1' @() @('prerelease_prj1')
$mergedPrControls = Get-ProjectLabelControls 'prj1' @('stable_prj1') @()
$commitTagControls = Get-ProjectLabelControls 'prj2' @() @('breaking-change_prj2')
Assert-True $directCommitControls.Prerelease 'direct commit project tag selects control'
Assert-True $mergedPrControls.Stable 'merged PR project label selects control'
Assert-True $commitTagControls.BreakingChange 'direct commit breaking tag selects control'

$workflowText = Get-Content -LiteralPath (Join-Path $repositoryRoot '.github\workflows\publish-nuget.yml') -Raw
Assert-True ($workflowText -match '(?m)^  push:\s*$') 'main publishing has a push trigger'
Assert-True ($workflowText -notmatch '(?m)^  pull_request:') 'single push trigger avoids duplicate PR-merge publishing'
Assert-True ($workflowText -match '(?m)^\s+branches:\s*\[main\]') 'publishing push is restricted to main'
Assert-True ($workflowText -match 'pull-requests:\s*read') 'PR label lookup has read permission'

$prj1History = @(
    [pscustomobject]@{ name = '10.1.2' }
    [pscustomobject]@{ name = '10.1.2-prerelease-01' }
)
$prj2History = @(
    [pscustomobject]@{ name = '10.0.4' }
)
$prj1Stable = Get-LatestStableVersion $prj1History
$prj1LatestPre = Get-LatestPrereleaseVersion $prj1History
$prj1Mode = Get-PrereleaseMode $false $false $prj1Stable $prj1LatestPre
$prj1Next = Resolve-PackageVersion '10.0.0' $null $prj1Mode $prj1Stable $false $prj1LatestPre
$prj2Stable = Get-LatestStableVersion $prj2History
$prj2LatestPre = Get-LatestPrereleaseVersion $prj2History
$prj2Mode = Get-PrereleaseMode $false $false $prj2Stable $prj2LatestPre
$prj2Next = Resolve-PackageVersion '10.0.0' $null $prj2Mode $prj2Stable $false $prj2LatestPre
Assert-Equal '10.1.2-prerelease-02' $prj1Next 'prj1 independent prerelease history'
Assert-Equal '10.0.5' $prj2Next 'prj2 independent stable history'
Assert-True (-not $prj2Mode) 'prj1 prerelease state does not affect prj2'

$packageStream = [IO.MemoryStream]::new()
$packageArchive = [IO.Compression.ZipArchive]::new(
    $packageStream,
    [IO.Compression.ZipArchiveMode]::Create,
    $true
)
$nuspecEntry = $packageArchive.CreateEntry('sample.nuspec')
$nuspecStream = $nuspecEntry.Open()
$nuspecWriter = New-Object IO.StreamWriter($nuspecStream)
$nuspecWriter.Write('<package><metadata><tags>github-actions-demo pr-42 prerelease</tags></metadata></package>')
$nuspecWriter.Dispose()
$nuspecStream.Dispose()
$packageArchive.Dispose()
$packageTags = Read-NuGetPackageTags -PackageContent $packageStream.ToArray()
$packageStream.Dispose()
Assert-True ($packageTags -contains 'pr-42') 'NuGet package PR tags'
Assert-True ($packageTags -contains 'prerelease') 'NuGet package release tags'

$headers = @{
    Authorization = 'Bearer test-token'
    Accept = 'application/octet-stream'
}
$sameOriginHeaders = Get-HeadersForRedirect $headers `
    ([uri]'https://nuget.pkg.github.com/owner/package.nupkg') `
    ([uri]'https://nuget.pkg.github.com/owner/redirected.nupkg')
Assert-Equal 'Bearer test-token' $sameOriginHeaders.Authorization 'same-origin auth redirect'
$crossOriginHeaders = Get-HeadersForRedirect $headers `
    ([uri]'https://nuget.pkg.github.com/owner/package.nupkg') `
    ([uri]'https://packagesstorage.blob.core.windows.net/package.nupkg')
Assert-True (-not $crossOriginHeaders.ContainsKey('Authorization')) 'cross-origin auth removal'
Assert-Equal 'application/octet-stream' $crossOriginHeaders.Accept 'cross-origin other headers'

$redirectHandlerSource = @'
using System.Collections.Generic;
using System.Net;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;

public sealed class RedirectTestHandler : HttpMessageHandler
{
    public readonly List<string> AuthorizationValues = new List<string>();

    protected override Task<HttpResponseMessage> SendAsync(
        HttpRequestMessage request,
        CancellationToken cancellationToken)
    {
        AuthorizationValues.Add(
            request.Headers.Authorization == null
                ? null
                : request.Headers.Authorization.ToString());

        var response = new HttpResponseMessage();
        if (request.RequestUri.AbsolutePath.EndsWith("/start-same"))
        {
            response.StatusCode = HttpStatusCode.Redirect;
            response.Headers.Location = new System.Uri("/capture", System.UriKind.Relative);
        }
        else if (request.RequestUri.AbsolutePath.EndsWith("/start-cross"))
        {
            response.StatusCode = HttpStatusCode.Redirect;
            response.Headers.Location = new System.Uri(
                "https://packagesstorage.example/capture");
        }
        else
        {
            response.StatusCode = HttpStatusCode.OK;
            response.Content = new StringContent(
                request.Headers.Authorization == null
                    ? "no-authorization"
                    : request.Headers.Authorization.ToString());
        }

        return Task.FromResult(response);
    }
}

public sealed class PackageIndexTestHandler : HttpMessageHandler
{
    public int StatusCode = 200;
    public string Body = "{\"versions\":[\"10.0.2-prerelease-02\",\"10.0.1\",\"10.0.2-prerelease-01\",\"10.0.10\"]}";
    public string AuthorizationValue;
    public string RequestedUri;

    protected override Task<HttpResponseMessage> SendAsync(
        HttpRequestMessage request,
        CancellationToken cancellationToken)
    {
        RequestedUri = request.RequestUri.ToString();
        AuthorizationValue = request.Headers.Authorization == null
            ? null
            : request.Headers.Authorization.ToString();
        var response = new HttpResponseMessage((HttpStatusCode)StatusCode);
        response.Content = new StringContent(Body);
        return Task.FromResult(response);
    }
}
'@
if ($PSVersionTable.PSEdition -eq 'Desktop') {
    Add-Type -TypeDefinition $redirectHandlerSource -ReferencedAssemblies 'System.Net.Http'
}
else {
    Add-Type -TypeDefinition $redirectHandlerSource
}

$sameOriginHandler = New-Object RedirectTestHandler
$sameOriginResponse = Invoke-HttpGet `
    -Uri ([uri]'https://nuget.pkg.github.com/owner/start-same') `
    -Headers @{ Authorization = 'Bearer test-token' } `
    -HttpHandler $sameOriginHandler
Assert-Equal 'Bearer test-token' ([Text.Encoding]::UTF8.GetString($sameOriginResponse.Content)) 'same-origin redirect request'
Assert-Equal 'Bearer test-token' $sameOriginHandler.AuthorizationValues[1] 'same-origin redirect authorization'

$crossOriginHandler = New-Object RedirectTestHandler
$crossOriginResponse = Invoke-HttpGet `
    -Uri ([uri]'https://nuget.pkg.github.com/owner/start-cross') `
    -Headers @{ Authorization = 'Bearer test-token' } `
    -HttpHandler $crossOriginHandler
Assert-Equal 'no-authorization' ([Text.Encoding]::UTF8.GetString($crossOriginResponse.Content)) 'cross-origin redirect request'
Assert-True ($null -eq $crossOriginHandler.AuthorizationValues[1]) 'cross-origin redirect authorization'

$packageIndexHandler = New-Object PackageIndexTestHandler
$feedVersions = @(
    Get-PackageVersions `
        -BaseAddress 'https://nuget.pkg.github.com/owner/download/' `
        -Owner owner `
        -PackageId GitVersionNuGetDemo `
        -Token test-token `
        -HttpHandler $packageIndexHandler
)
Assert-Equal 'https://nuget.pkg.github.com/owner/download/gitversionnugetdemo/index.json' `
    $packageIndexHandler.RequestedUri 'NuGet version index endpoint'
$expectedCredentials = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('owner:test-token'))
Assert-Equal "Basic $expectedCredentials" $packageIndexHandler.AuthorizationValue 'NuGet version index authentication'
Assert-Equal '10.0.10' $feedVersions[0].name 'NuGet feed versions sorted numerically'
Assert-Equal '10.0.2-prerelease-02' $feedVersions[1].name 'NuGet feed prerelease ordering'

$forbiddenHandler = New-Object PackageIndexTestHandler
$forbiddenHandler.StatusCode = 403
$forbiddenHandler.Body = '{"message":"Resource not accessible by integration: never-log-this-token"}'
$forbiddenMessage = ''
try {
    Get-PackageVersions `
        -BaseAddress 'https://nuget.pkg.github.com/owner/download/' `
        -Owner owner `
        -PackageId GitVersionNuGetDemo `
        -Token never-log-this-token `
        -HttpHandler $forbiddenHandler
}
catch {
    $forbiddenMessage = $_.Exception.Message
}
Assert-True ($forbiddenMessage -match 'HTTP 403') '403 status diagnostic'
Assert-True ($forbiddenMessage -match 'packages:write') '403 permission guidance'
Assert-True ($forbiddenMessage -match 'Manage Actions access') '403 package access guidance'
Assert-True ($forbiddenMessage -match 'Resource not accessible by integration') '403 server detail'
Assert-True ($forbiddenMessage -notmatch 'never-log-this-token') '403 diagnostic excludes token'
Assert-True ($forbiddenMessage -match 'gitversionnugetdemo/index\.json') '403 endpoint diagnostic'

Write-Output 'All package version resolver tests passed.'
