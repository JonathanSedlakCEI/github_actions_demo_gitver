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
Assert-Equal '10.0.3-prerelease-01' (Resolve-PackageVersion '10.0.0' $null $true '10.0.2' $false $null) 'first prerelease'
Assert-Equal '10.0.3-prerelease-10' (Resolve-PackageVersion '10.0.0' $null $true '10.0.2' $false '10.0.3-prerelease-09') 'prerelease counter'
Assert-Equal '10.0.3' (Resolve-PackageVersion '10.0.0' $null $false '10.0.2' $false '10.0.3-prerelease-09') 'stable after prerelease'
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
Assert-True (Get-PrereleaseMode $false $false '10.0.2' '10.0.3-prerelease-02') 'prerelease mode persists above stable version'
Assert-True (Test-PublishedPrereleaseMode '10.0.2' '10.0.3-prerelease-02') 'published prerelease is active above stable version'
Assert-True (-not (Get-PrereleaseMode $false $true '10.0.2' '10.0.3-prerelease-02')) 'stable transition ends prerelease'
Assert-True (-not (Get-PrereleaseMode $false $false '10.0.3' '10.0.3-prerelease-02')) 'stable mode persists after promotion'
Assert-True (ConvertTo-BooleanArgument 'true' 'test') 'true workflow argument'
Assert-True (-not (ConvertTo-BooleanArgument 'false' 'test')) 'false workflow argument'
Assert-Throws { ConvertTo-BooleanArgument 'yes' 'test' } 'invalid workflow boolean'

function Resolve-FromHistory {
    param([object[]]$History, [string[]]$Labels, [string[]]$Tags)

    $controls = Get-ProjectLabelControls 'prj1' $Labels $Tags
    $stable = Get-LatestStableVersion $History
    $latestPre = Get-LatestPrereleaseVersion $History
    $wasPrerelease = Test-PublishedPrereleaseMode $stable $latestPre
    $mode = Get-PrereleaseMode $controls.Prerelease $controls.Stable $stable $latestPre
    if (-not $wasPrerelease) {
        $latestPre = $null
    }
    return Resolve-PackageVersion '10.0.0' $null $mode $stable $controls.BreakingChange $latestPre
}

$history = @([pscustomobject]@{ name = '10.0.0' })
$steps = @(
    @{ Labels = @('prerelease_prj1'); Tags = @(); Expected = '10.0.1-prerelease-01' }
    @{ Labels = @(); Tags = @(); Expected = '10.0.1-prerelease-02' }
    @{ Labels = @(); Tags = @(); Expected = '10.0.1-prerelease-03' }
    @{ Labels = @(); Tags = @('stable_prj1'); Expected = '10.0.1' }
    @{ Labels = @(); Tags = @(); Expected = '10.0.2' }
    @{ Labels = @('breaking-change_prj1'); Tags = @(); Expected = '10.1.0' }
    @{ Labels = @(); Tags = @(); Expected = '10.1.1' }
    @{ Labels = @(); Tags = @('prerelease_prj1'); Expected = '10.1.2-prerelease-01' }
)
foreach ($step in $steps) {
    $next = Resolve-FromHistory $history $step.Labels $step.Tags
    Assert-Equal $step.Expected $next "release sequence after $($history[-1].name)"
    $history += [pscustomobject]@{ name = $next }
}
Assert-Equal '10.1.2-prerelease-02' (Resolve-FromHistory $history @() @()) `
    'prerelease continues across PRs'
Assert-Equal '10.1.2' (Resolve-FromHistory $history @('stable_prj1', 'prerelease_prj1') @()) `
    'stable control wins over prerelease'
Assert-Equal '10.2.0-prerelease-01' `
    (Resolve-FromHistory $history @('breaking-change_prj1') @()) `
    'breaking change during prerelease advances minor'
Assert-Equal '10.2.0' `
    (Resolve-FromHistory $history @('breaking-change_prj1', 'stable_prj1') @()) `
    'breaking stable transition advances minor from prerelease'
Assert-Equal '10.0.1' `
    (Resolve-PackageVersion '10.0.0' '10.0.1' $false '10.0.1' $false $null) `
    'stable transition PR rerun'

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
    [pscustomobject]@{ name = '10.1.1' }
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

$tagTestDirectory = Join-Path ([IO.Path]::GetTempPath()) ("gitver-tags-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tagTestDirectory | Out-Null
try {
    Push-Location $tagTestDirectory
    git init --quiet
    if ($LASTEXITCODE -ne 0) { throw 'Could not initialize tag test repository.' }
    git -c user.name=Test -c user.email=test@example.invalid commit --quiet --allow-empty -m first
    if ($LASTEXITCODE -ne 0) { throw 'Could not create tag test commit.' }
    $taggedCommit = git rev-parse HEAD
    git tag prerelease_prj1 $taggedCommit
    if ($LASTEXITCODE -ne 0) { throw 'Could not create project control tag.' }
    git -c user.name=Test -c user.email=test@example.invalid commit --quiet --allow-empty -m second
    if ($LASTEXITCODE -ne 0) { throw 'Could not create second tag test commit.' }
    $otherCommit = git rev-parse HEAD
    $projectScript = Join-Path $scriptsDirectory 'project_config.ps1'
    $tagControls = & $projectScript -ProjectName 'prj1' -CommitSha $taggedCommit | ConvertFrom-Json
    Assert-True $tagControls.Prerelease 'exact direct commit tag selects prerelease'
    $tagControls = & $projectScript -ProjectName 'prj1' -CommitSha $otherCommit | ConvertFrom-Json
    Assert-True (-not $tagControls.Prerelease) 'tag on another commit is ignored'
    $tagControls = & $projectScript -ProjectName 'prj1' -CommitSha $otherCommit `
        -PullRequestHeadSha $taggedCommit | ConvertFrom-Json
    Assert-True $tagControls.Prerelease 'exact PR head tag selects prerelease'
    $tagControls = & $projectScript -ProjectName 'prj2' -CommitSha $taggedCommit | ConvertFrom-Json
    Assert-True (-not $tagControls.Prerelease) 'tag for another project is ignored'
}
finally {
    Pop-Location
    Remove-Item -LiteralPath $tagTestDirectory -Recurse -Force
}

$originalAzureDevopsToken = $env:AZURE_DEVOPS_TOKEN
try {
    $env:AZURE_DEVOPS_TOKEN = 'test-token'
    $FeedUrl = $feedUrl
    $PackageId = 'GitVersionNuGetDemo'
    $BaseVersion = '10.0.0'
    $PrNumber = 0
    function Get-PackageBaseAddress { return 'https://example.test/flat2/' }
    function Get-PackageVersions { return $script:mockHistory }
    function Get-LatestVersionForPr { return $script:mockPrVersion }

    $script:mockHistory = @([pscustomobject]@{ name = '10.0.0' })
    $script:mockPrVersion = $null
    foreach ($step in $steps) {
        $controls = Get-ProjectLabelControls 'prj1' $step.Labels $step.Tags
        $Prerelease = $controls.Prerelease.ToString()
        $Stable = $controls.Stable.ToString()
        $BreakingChange = $controls.BreakingChange.ToString()
        $next = Invoke-Resolver
        Assert-Equal $step.Expected $next "resolver integration sequence after $($script:mockHistory[-1].name)"
        $script:mockHistory += [pscustomobject]@{ name = $next }
    }

    $Prerelease = 'false'
    $Stable = 'true'
    $BreakingChange = 'false'
    Assert-Equal '10.1.2' (Invoke-Resolver) 'resolver promotes active prerelease'
    $script:mockHistory += [pscustomobject]@{ name = '10.1.2' }
    $script:mockPrVersion = '10.1.2'
    Assert-Equal '10.1.2' (Invoke-Resolver) 'resolver stable PR rerun'
    $script:mockPrVersion = $null
    $Stable = 'false'
    Assert-Equal '10.1.3' (Invoke-Resolver) 'resolver advances after promotion'
}
finally {
    $env:AZURE_DEVOPS_TOKEN = $originalAzureDevopsToken
}

Write-Output 'All package version resolver tests passed.'
