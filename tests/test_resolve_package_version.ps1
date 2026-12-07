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
Assert-True ($workflowText -match 'secrets\.AZURE_DEVOPS_TOKEN') 'PAT secret is wired into workflow'
Assert-True ($workflowText -match 'VSS_NUGET_EXTERNAL_FEED_ENDPOINTS') `
    'PAT is passed through Azure Artifacts Credential Provider'
Assert-True ($workflowText -notmatch 'id-token:\s*write') 'workflow does not request OIDC permission'
Assert-True ($workflowText -notmatch 'azure/login|az account get-access-token') `
    'workflow does not use OIDC or Azure CLI token exchange'
Assert-True ($workflowText -match 'Missing required GitHub Actions secret AZURE_DEVOPS_TOKEN') `
    'workflow fails explicitly when PAT secret is missing'
Assert-True ($workflowText -match 'dotnet nuget push') 'Azure Artifacts publishing command'
Assert-True ($workflowText -notmatch 'GITHUB_ENV') 'PAT is not persisted to later workflow steps'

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
    Authorization = Get-PatAuthorizationHeader 'test-token'
    Accept = 'application/octet-stream'
}
$decodedPat = [Text.Encoding]::UTF8.GetString(
    [Convert]::FromBase64String(($headers.Authorization -replace '^Basic ', ''))
)
Assert-Equal ':test-token' $decodedPat 'Azure DevOps PAT Basic auth encoding'
$sameOriginHeaders = Get-HeadersForRedirect $headers `
    ([uri]'https://pkgs.dev.azure.com/Orrick/project/package.nupkg') `
    ([uri]'https://pkgs.dev.azure.com/Orrick/project/redirected.nupkg')
Assert-Equal $headers.Authorization $sameOriginHeaders.Authorization 'same-origin auth redirect'
$crossOriginHeaders = Get-HeadersForRedirect $headers `
    ([uri]'https://pkgs.dev.azure.com/Orrick/project/package.nupkg') `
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
    public string ServiceIndexUri;
    public int ServiceStatusCode = 200;
    public string ServiceBody = "{\"resources\":[{\"@id\":\"https://pkgs.dev.azure.com/Orrick/38e62495-9b14-4209-a730-b99b507b1768/_packaging/PackageVersioningPOC/nuget/v3/flat2/\",\"@type\":\"PackageBaseAddress/3.0.0\"}]}";
    public int VersionStatusCode = 200;
    public string VersionBody = "{\"versions\":[\"10.0.2-prerelease-02\",\"10.0.1\",\"10.0.2-prerelease-01\",\"10.0.10\"]}";
    public int PackageStatusCode = 200;
    public byte[] PackageContent;
    public byte[] UntaggedPackageContent;
    public string TaggedPackagePathSuffix;
    public readonly List<string> AuthorizationValues = new List<string>();
    public readonly List<string> RequestedUris = new List<string>();

    protected override Task<HttpResponseMessage> SendAsync(
        HttpRequestMessage request,
        CancellationToken cancellationToken)
    {
        RequestedUris.Add(request.RequestUri.ToString());
        AuthorizationValues.Add(request.Headers.Authorization == null
            ? null
            : request.Headers.Authorization.ToString());

        var uri = request.RequestUri.ToString();
        HttpResponseMessage response;
        if (uri == ServiceIndexUri)
        {
            response = new HttpResponseMessage((HttpStatusCode)ServiceStatusCode);
            response.Content = new StringContent(ServiceBody);
        }
        else if (uri.EndsWith("/index.json", System.StringComparison.Ordinal))
        {
            response = new HttpResponseMessage((HttpStatusCode)VersionStatusCode);
            response.Content = new StringContent(VersionBody);
        }
        else
        {
            response = new HttpResponseMessage((HttpStatusCode)PackageStatusCode);
            var packageContent = PackageContent;
            if (!string.IsNullOrEmpty(TaggedPackagePathSuffix) &&
                !request.RequestUri.AbsolutePath.EndsWith(
                    TaggedPackagePathSuffix,
                    System.StringComparison.OrdinalIgnoreCase))
            {
                packageContent = UntaggedPackageContent;
            }
            response.Content = new ByteArrayContent(packageContent ?? new byte[0]);
        }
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
$testAuthorization = Get-PatAuthorizationHeader 'test-token'
$sameOriginResponse = Invoke-HttpGet `
    -Uri ([uri]'https://pkgs.dev.azure.com/Orrick/project/start-same') `
    -Headers @{ Authorization = $testAuthorization } `
    -HttpHandler $sameOriginHandler
$sameOriginAuth = [Text.Encoding]::UTF8.GetString($sameOriginResponse.Content)
Assert-Equal ':test-token' ([Text.Encoding]::UTF8.GetString(
    [Convert]::FromBase64String(($sameOriginAuth -replace '^Basic ', ''))
)) 'same-origin redirect request'
Assert-Equal $testAuthorization $sameOriginHandler.AuthorizationValues[1] `
    'same-origin redirect authorization'

$crossOriginHandler = New-Object RedirectTestHandler
$crossOriginResponse = Invoke-HttpGet `
    -Uri ([uri]'https://pkgs.dev.azure.com/Orrick/project/start-cross') `
    -Headers @{ Authorization = $testAuthorization } `
    -HttpHandler $crossOriginHandler
Assert-Equal 'no-authorization' ([Text.Encoding]::UTF8.GetString($crossOriginResponse.Content)) 'cross-origin redirect request'
Assert-True ($null -eq $crossOriginHandler.AuthorizationValues[1]) 'cross-origin redirect authorization'

$feedUrl = 'https://pkgs.dev.azure.com/Orrick/38e62495-9b14-4209-a730-b99b507b1768/_packaging/PackageVersioningPOC/nuget/v3/index.json'
$originalAzureDevopsToken = $env:AZURE_DEVOPS_TOKEN
$env:AZURE_DEVOPS_TOKEN = ''
$FeedUrl = $feedUrl
$PackageId = 'GitVersionNuGetDemo'
$BaseVersion = '10.0.0'
$Prerelease = 'false'
$Stable = 'false'
$BreakingChange = 'false'
$missingTokenMessage = ''
try {
    Invoke-Resolver
}
catch {
    $missingTokenMessage = $_.Exception.Message
}
finally {
    $env:AZURE_DEVOPS_TOKEN = $originalAzureDevopsToken
}
Assert-True ($missingTokenMessage -match 'AZURE_DEVOPS_TOKEN') `
    'resolver fails explicitly when PAT secret is missing'

$packageIndexHandler = New-Object PackageIndexTestHandler
$packageIndexHandler.ServiceIndexUri = $feedUrl
$baseAddress = Get-PackageBaseAddress -FeedUrl $feedUrl -Token test-token `
    -HttpHandler $packageIndexHandler
Assert-Equal 'https://pkgs.dev.azure.com/Orrick/38e62495-9b14-4209-a730-b99b507b1768/_packaging/PackageVersioningPOC/nuget/v3/flat2/' `
    $baseAddress 'Azure Artifacts package base address'
Assert-Equal $feedUrl $packageIndexHandler.RequestedUris[0] 'Azure Artifacts service index endpoint'
Assert-Equal (Get-PatAuthorizationHeader 'test-token') $packageIndexHandler.AuthorizationValues[0] `
    'Azure Artifacts service index PAT authentication'
$feedVersions = @(
    Get-PackageVersions `
        -BaseAddress $baseAddress `
        -PackageId GitVersionNuGetDemo `
        -Token test-token `
        -HttpHandler $packageIndexHandler
)
Assert-Equal ($baseAddress + 'gitversionnugetdemo/index.json') `
    $packageIndexHandler.RequestedUris[1] 'Azure Artifacts NuGet version index endpoint'
Assert-Equal (Get-PatAuthorizationHeader 'test-token') $packageIndexHandler.AuthorizationValues[1] `
    'Azure Artifacts package version PAT authentication'
Assert-Equal '10.0.10' $feedVersions[0].name 'NuGet feed versions sorted numerically'
Assert-Equal '10.0.2-prerelease-02' $feedVersions[1].name 'NuGet feed prerelease ordering'

$packageStream = [IO.MemoryStream]::new()
$packageArchive = [IO.Compression.ZipArchive]::new(
    $packageStream,
    [IO.Compression.ZipArchiveMode]::Create,
    $true
)
$nuspecEntry = $packageArchive.CreateEntry('sample.nuspec')
$nuspecStream = $nuspecEntry.Open()
$nuspecWriter = New-Object IO.StreamWriter($nuspecStream)
$nuspecWriter.Write('<package><metadata><tags>github-actions-demo pr-42 prerelease_prj1</tags></metadata></package>')
$nuspecWriter.Dispose()
$nuspecStream.Dispose()
$packageArchive.Dispose()
$packageIndexHandler.PackageContent = $packageStream.ToArray()
$packageIndexHandler.TaggedPackagePathSuffix = '/gitversionnugetdemo/10.0.2-prerelease-02/gitversionnugetdemo.10.0.2-prerelease-02.nupkg'
$packageTags = @(
    Get-PackageTags -BaseAddress $baseAddress -PackageId GitVersionNuGetDemo `
        -Version '10.0.2-prerelease-02' -Token test-token -HttpHandler $packageIndexHandler
)
$packageStream.Dispose()
Assert-True ($packageTags -contains 'pr-42') 'Azure Artifacts package provenance tag'
Assert-True ($packageTags -contains 'prerelease_prj1') 'Azure Artifacts package control tag'

$untaggedPackageStream = [IO.MemoryStream]::new()
$untaggedPackageArchive = [IO.Compression.ZipArchive]::new(
    $untaggedPackageStream,
    [IO.Compression.ZipArchiveMode]::Create,
    $true
)
$untaggedNuspecEntry = $untaggedPackageArchive.CreateEntry('sample.nuspec')
$untaggedNuspecStream = $untaggedNuspecEntry.Open()
$untaggedNuspecWriter = New-Object IO.StreamWriter($untaggedNuspecStream)
$untaggedNuspecWriter.Write('<package><metadata><tags>github-actions-demo</tags></metadata></package>')
$untaggedNuspecWriter.Dispose()
$untaggedNuspecStream.Dispose()
$untaggedPackageArchive.Dispose()
$packageIndexHandler.UntaggedPackageContent = $untaggedPackageStream.ToArray()
$untaggedPackageStream.Dispose()
Assert-Equal ($baseAddress + 'gitversionnugetdemo/10.0.2-prerelease-02/gitversionnugetdemo.10.0.2-prerelease-02.nupkg') `
    $packageIndexHandler.RequestedUris[2] 'Azure Artifacts package download endpoint'
Assert-Equal (Get-PatAuthorizationHeader 'test-token') $packageIndexHandler.AuthorizationValues[2] `
    'Azure Artifacts package download PAT authentication'
$latestForPr = Get-LatestVersionForPr -Versions $feedVersions -BaseAddress $baseAddress `
    -PackageId GitVersionNuGetDemo -Token test-token -PrNumber 42 -HttpHandler $packageIndexHandler
Assert-Equal '10.0.2-prerelease-02' $latestForPr `
    'Azure Artifacts PR provenance matches only the tagged package version'

$missingPackageHandler = New-Object PackageIndexTestHandler
$missingPackageHandler.ServiceIndexUri = $feedUrl
$missingPackageHandler.VersionStatusCode = 404
Assert-Equal 0 @(
    Get-PackageVersions -BaseAddress $baseAddress -PackageId 'Missing.Package' `
        -Token test-token -HttpHandler $missingPackageHandler
).Count 'missing Azure Artifacts package has empty history'

$forbiddenHandler = New-Object PackageIndexTestHandler
$forbiddenHandler.VersionStatusCode = 403
$sensitivePat = 'never-log-this-token'
$encodedSensitivePat = [Convert]::ToBase64String(
    [Text.Encoding]::UTF8.GetBytes(":$sensitivePat")
)
$forbiddenHandler.VersionBody = '{"message":"Feed permission denied: ' +
    $sensitivePat + ' ' + $encodedSensitivePat + '"}'
$forbiddenMessage = ''
try {
    Get-PackageVersions `
        -BaseAddress $baseAddress `
        -PackageId GitVersionNuGetDemo `
        -Token $sensitivePat `
        -HttpHandler $forbiddenHandler
}
catch {
    $forbiddenMessage = $_.Exception.Message
}
Assert-True ($forbiddenMessage -match 'HTTP 403') '403 status diagnostic'
Assert-True ($forbiddenMessage -match 'Azure Artifacts') '403 provider diagnostic'
Assert-True ($forbiddenMessage -match 'Packaging read permission') '403 PAT scope guidance'
Assert-True ($forbiddenMessage -match 'Feed Publisher') '403 feed publish permission guidance'
Assert-True ($forbiddenMessage -match 'Feed permission denied') '403 server detail'
Assert-True ($forbiddenMessage -notmatch [regex]::Escape($sensitivePat)) '403 diagnostic excludes raw PAT'
Assert-True ($forbiddenMessage -notmatch [regex]::Escape($encodedSensitivePat)) `
    '403 diagnostic excludes base64 PAT credential'
Assert-True ($forbiddenMessage -match 'gitversionnugetdemo/index\.json') '403 endpoint diagnostic'

$unauthorizedHandler = New-Object PackageIndexTestHandler
$unauthorizedHandler.ServiceIndexUri = $feedUrl
$unauthorizedHandler.ServiceStatusCode = 401
$unauthorizedMessage = ''
try {
    Get-PackageBaseAddress -FeedUrl $feedUrl -Token never-log-this-token `
        -HttpHandler $unauthorizedHandler
}
catch {
    $unauthorizedMessage = $_.Exception.Message
}
Assert-True ($unauthorizedMessage -match 'HTTP 401') '401 PAT authentication diagnostic'
Assert-True ($unauthorizedMessage -match 'PAT is valid') '401 PAT remediation guidance'
Assert-True ($unauthorizedMessage -notmatch 'never-log-this-token') '401 diagnostic excludes PAT'

Assert-Throws {
    Get-PackageBaseAddress -FeedUrl 'https://nuget.pkg.github.com/owner/index.json' `
        -Token test-token -HttpHandler $packageIndexHandler
} 'reject non-Azure package feed'

Write-Output 'All package version resolver tests passed.'
