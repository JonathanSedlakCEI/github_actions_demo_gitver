# Resolves NuGet package versions for pull requests and releases.
# Queries package feeds and selects stable or prerelease versions while preserving package version ordering.
[CmdletBinding()]
param(
    [string]$FeedUrl,
    [string]$PackageId,
    [int]$PrNumber,
    [string]$BaseVersion,
    [string]$Prerelease,
    [string]$Stable,
    [string]$BreakingChange
)

$ErrorActionPreference = 'Stop'
$script:VersionPattern = '^(?<major>0|[1-9]\d*)\.(?<minor>0|[1-9]\d*)\.(?<patch>0|[1-9]\d*)(?:-prerelease-(?<prerelease>\d+))?$'

Add-Type -AssemblyName System.Net.Http
Add-Type -AssemblyName System.IO.Compression

# Parses supported stable and prerelease package version strings.
function ConvertFrom-PackageVersion {
    param([AllowNull()][string]$Version)

    if ([string]::IsNullOrWhiteSpace($Version)) {
        return $null
    }

    $match = [regex]::Match($Version, $script:VersionPattern)
    if (-not $match.Success) {
        return $null
    }

    $prereleaseNumber = $null
    if ($match.Groups['prerelease'].Success) {
        $prereleaseNumber = [long]::Parse(
            $match.Groups['prerelease'].Value,
            [Globalization.CultureInfo]::InvariantCulture
        )
    }

    [pscustomobject]@{
        Major = [long]::Parse($match.Groups['major'].Value, [Globalization.CultureInfo]::InvariantCulture)
        Minor = [long]::Parse($match.Groups['minor'].Value, [Globalization.CultureInfo]::InvariantCulture)
        Patch = [long]::Parse($match.Groups['patch'].Value, [Globalization.CultureInfo]::InvariantCulture)
        Prerelease = $prereleaseNumber
        Name = $Version
    }
}

# Determines whether published package history is still in prerelease mode.
function Test-PublishedPrereleaseMode {
    param(
        [AllowNull()][string]$LatestStable,
        [AllowNull()][string]$LatestPrerelease
    )

    $stable = ConvertFrom-PackageVersion $LatestStable
    $prerelease = ConvertFrom-PackageVersion $LatestPrerelease
    if ($null -eq $prerelease) {
        return $false
    }
    if ($null -eq $stable) {
        return $true
    }

    if ($prerelease.Major -ne $stable.Major) {
        return $prerelease.Major -gt $stable.Major
    }
    if ($prerelease.Minor -ne $stable.Minor) {
        return $prerelease.Minor -gt $stable.Minor
    }

    return $prerelease.Patch -gt $stable.Patch
}

# Resolves prerelease mode, applying explicit start and stable-exit controls.
function Get-PrereleaseMode {
    param(
        [bool]$StartsPrerelease,
        [bool]$EndsPrerelease,
        [AllowNull()][string]$LatestStable,
        [AllowNull()][string]$LatestPrerelease
    )

    if ($EndsPrerelease) {
        return $false
    }

    return ($StartsPrerelease -or
        (Test-PublishedPrereleaseMode -LatestStable $LatestStable `
            -LatestPrerelease $LatestPrerelease))
}

# Validates and converts a workflow boolean string.
function ConvertTo-BooleanArgument {
    param([string]$Value, [string]$Name)

    if ($Value -notmatch '^(?i:true|false)$') {
        throw "$Name must be true or false."
    }

    return [bool]::Parse($Value)
}

# Selects the numerically highest stable version in package history.
function Get-LatestStableVersion {
    param([object[]]$Versions)

    $stableVersions = @(
        foreach ($version in $Versions) {
            $parsed = ConvertFrom-PackageVersion ([string]$version.name)
            if ($null -ne $parsed -and $null -eq $parsed.Prerelease) {
                $parsed
            }
        }
    )

    $latest = $stableVersions |
        Sort-Object Major, Minor, Patch -Descending |
        Select-Object -First 1
    if ($null -eq $latest) {
        return $null
    }

    return $latest.Name
}

# Selects the highest prerelease version, independent of stable index ordering.
function Get-LatestPrereleaseVersion {
    param([object[]]$Versions)

    $prereleaseVersions = @(
        foreach ($version in $Versions) {
            $parsed = ConvertFrom-PackageVersion ([string]$version.name)
            if ($null -ne $parsed -and $null -ne $parsed.Prerelease) {
                $parsed
            }
        }
    )

    $latest = $prereleaseVersions |
        Sort-Object Major, Minor, Patch, Prerelease -Descending |
        Select-Object -First 1
    if ($null -eq $latest) {
        return $null
    }

    return $latest.Name
}

# Resolves the next stable or prerelease version from package history and flags.
function Resolve-PackageVersion {
    param(
        [Parameter(Mandatory = $true)][string]$BaseVersion,
        [AllowNull()][string]$LatestForPr,
        [bool]$IsPrerelease,
        [AllowNull()][string]$LatestStable,
        [bool]$IsBreakingChange,
        [AllowNull()][string]$LatestPrerelease
    )

    $base = ConvertFrom-PackageVersion $BaseVersion
    if ($null -eq $base) {
        throw "GitVersion returned an unsupported version: $BaseVersion"
    }

    if (-not $IsPrerelease) {
        $previousPr = ConvertFrom-PackageVersion $LatestForPr
        if ($null -ne $previousPr -and $null -eq $previousPr.Prerelease) {
            return $LatestForPr
        }

        $latestPre = ConvertFrom-PackageVersion $LatestPrerelease
        if ($null -ne $latestPre -and $latestPre.Major -eq $base.Major) {
            if ($IsBreakingChange) {
                return '{0}.{1}.0' -f $base.Major, ($latestPre.Minor + 1)
            }

            return '{0}.{1}.{2}' -f $latestPre.Major, $latestPre.Minor, $latestPre.Patch
        }

        $stable = ConvertFrom-PackageVersion $LatestStable
        if ($null -ne $stable -and $stable.Major -eq $base.Major) {
            if ($IsBreakingChange) {
                return '{0}.{1}.0' -f $base.Major, ($stable.Minor + 1)
            }

            return '{0}.{1}.{2}' -f $base.Major, $stable.Minor, ($stable.Patch + 1)
        }

        if ($IsBreakingChange) {
            return '{0}.{1}.0' -f $base.Major, ($base.Minor + 1)
        }

        return '{0}.{1}.{2}' -f $base.Major, $base.Minor, $base.Patch
    }

    $latestPre = ConvertFrom-PackageVersion $LatestPrerelease
    if ($IsBreakingChange) {
        $previousMinor = $base.Minor
        if ($null -ne $latestPre -and $latestPre.Major -eq $base.Major) {
            $previousMinor = $latestPre.Minor
        }
        else {
            $stable = ConvertFrom-PackageVersion $LatestStable
            if ($null -ne $stable -and $stable.Major -eq $base.Major) {
                $previousMinor = $stable.Minor
            }
        }

        return '{0}.{1}.0-prerelease-01' -f $base.Major, ($previousMinor + 1)
    }

    if ($null -ne $latestPre -and $latestPre.Major -eq $base.Major) {
        return '{0}.{1}.{2}-prerelease-{3:D2}' -f `
            $latestPre.Major, $latestPre.Minor, $latestPre.Patch, ($latestPre.Prerelease + 1)
    }

    $stable = ConvertFrom-PackageVersion $LatestStable
    if ($null -ne $stable -and $stable.Major -eq $base.Major) {
        return '{0}.{1}.{2}-prerelease-01' -f $base.Major, $stable.Minor, ($stable.Patch + 1)
    }

    return '{0}.{1}.{2}-prerelease-01' -f $base.Major, $base.Minor, $base.Patch
}

# Builds a comparable origin string from a URI's scheme, host, and port.
function Get-UriOrigin {
    param([uri]$Uri)

    $port = $Uri.Port
    '{0}://{1}:{2}' -f $Uri.Scheme.ToLowerInvariant(), $Uri.Host.ToLowerInvariant(), $port
}

# Copies request headers and removes authorization when redirecting across origins.
function Get-HeadersForRedirect {
    param(
        [System.Collections.IDictionary]$Headers,
        [uri]$Source,
        [uri]$Destination
    )

    $redirectHeaders = @{}
    foreach ($name in $Headers.Keys) {
        $redirectHeaders[[string]$name] = $Headers[$name]
    }

    if ((Get-UriOrigin $Source) -cne (Get-UriOrigin $Destination)) {
        foreach ($name in @($redirectHeaders.Keys)) {
            if ([string]$name -ieq 'Authorization') {
                $redirectHeaders.Remove($name)
            }
        }
    }

    return ,$redirectHeaders
}

# Formats an Azure DevOps PAT as NuGet-compatible HTTP Basic authentication.
function Get-PatAuthorizationHeader {
    param([Parameter(Mandatory = $true)][string]$Token)

    $credentials = [Text.Encoding]::UTF8.GetBytes(":$Token")
    return 'Basic ' + [Convert]::ToBase64String($credentials)
}

# Sends a GET request while applying safe authorization rules to redirects.
function Invoke-HttpGet {
    param(
        [Parameter(Mandatory = $true)][uri]$Uri,
        [System.Collections.IDictionary]$Headers = @{},
        [System.Net.Http.HttpMessageHandler]$HttpHandler
    )

    $ownsHandler = $null -eq $HttpHandler
    if ($ownsHandler) {
        $HttpHandler = New-Object System.Net.Http.HttpClientHandler
        $HttpHandler.AllowAutoRedirect = $false
    }

    $client = New-Object System.Net.Http.HttpClient($HttpHandler, $ownsHandler)
    $currentUri = $Uri
    $currentHeaders = @{}
    foreach ($name in $Headers.Keys) {
        $currentHeaders[[string]$name] = $Headers[$name]
    }

    try {
        for ($redirectCount = 0; $redirectCount -le 10; $redirectCount++) {
            $request = New-Object System.Net.Http.HttpRequestMessage(
                [System.Net.Http.HttpMethod]::Get,
                $currentUri
            )
            $response = $null
            try {
                foreach ($name in $currentHeaders.Keys) {
                    if ([string]$name -ieq 'Authorization') {
                        $request.Headers.Authorization =
                            [System.Net.Http.Headers.AuthenticationHeaderValue]::Parse(
                                [string]$currentHeaders[$name]
                            )
                    }
                    else {
                        [void]$request.Headers.TryAddWithoutValidation(
                            [string]$name,
                            [string]$currentHeaders[$name]
                        )
                    }
                }

                $response = $client.SendAsync($request).GetAwaiter().GetResult()
                $statusCode = [int]$response.StatusCode
                $location = $response.Headers.Location
                if ($statusCode -in 301, 302, 303, 307, 308 -and $null -ne $location) {
                    if ($redirectCount -eq 10) {
                        throw 'HTTP request exceeded the maximum of 10 redirects.'
                    }

                    $nextUri = [uri]::new($currentUri, $location)
                    $currentHeaders = Get-HeadersForRedirect $currentHeaders $currentUri $nextUri
                    $currentUri = $nextUri
                    continue
                }

                $responseHeaders = @{}
                foreach ($header in $response.Headers) {
                    $responseHeaders[$header.Key] = $header.Value -join ', '
                }
                foreach ($header in $response.Content.Headers) {
                    $responseHeaders[$header.Key] = $header.Value -join ', '
                }

                $content = $response.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
                return [pscustomobject]@{
                    StatusCode = $statusCode
                    Headers = $responseHeaders
                    Content = $content
                    Uri = $currentUri
                }
            }
            finally {
                if ($null -ne $response) {
                    $response.Dispose()
                }
                $request.Dispose()
            }
        }
    }
    finally {
        $client.Dispose()
    }

    throw 'HTTP request redirect handling did not complete.'
}

# Sends a GET request and throws when the final response is not successful.
function Get-RequiredResponse {
    param(
        [uri]$Uri,
        [System.Collections.IDictionary]$Headers,
        [System.Net.Http.HttpMessageHandler]$HttpHandler,
        [string]$SensitiveValue
    )

    $response = Invoke-HttpGet -Uri $Uri -Headers $Headers -HttpHandler $HttpHandler
    if ($response.StatusCode -lt 200 -or $response.StatusCode -ge 300) {
        $detail = Get-HttpResponseMessage -Response $response -SensitiveValue $SensitiveValue
        if ($response.StatusCode -in 401, 403) {
            throw (Get-PackageAccessDeniedMessage -Uri $Uri -StatusCode $response.StatusCode -Detail $detail)
        }

        $safeUri = Get-SafeUriForLog $Uri
        throw "HTTP request to $safeUri failed with status $($response.StatusCode). $detail".Trim()
    }

    return $response
}

# Extracts a safe, concise message from a NuGet error response.
function Get-HttpResponseMessage {
    param(
        [Parameter(Mandatory = $true)]$Response,
        [string]$SensitiveValue
    )

    $body = [Text.Encoding]::UTF8.GetString([byte[]]$Response.Content)
    if ([string]::IsNullOrWhiteSpace($body)) {
        return ''
    }

    try {
        $payload = $body | ConvertFrom-Json
        if (-not [string]::IsNullOrWhiteSpace([string]$payload.message)) {
            $message = [string]$payload.message
            if (-not [string]::IsNullOrEmpty($SensitiveValue)) {
                $message = $message.Replace($SensitiveValue, '[REDACTED]')
                $encodedCredential = [Convert]::ToBase64String(
                    [Text.Encoding]::UTF8.GetBytes(":$SensitiveValue")
                )
                $message = $message.Replace($encodedCredential, '[REDACTED]')
            }
            return $message
        }
        if (-not [string]::IsNullOrWhiteSpace([string]$payload.error_description)) {
            $message = [string]$payload.error_description
            if (-not [string]::IsNullOrEmpty($SensitiveValue)) {
                $message = $message.Replace($SensitiveValue, '[REDACTED]')
                $encodedCredential = [Convert]::ToBase64String(
                    [Text.Encoding]::UTF8.GetBytes(":$SensitiveValue")
                )
                $message = $message.Replace($encodedCredential, '[REDACTED]')
            }
            return $message
        }
    }
    catch {
        # Do not echo arbitrary response bodies into workflow logs.
    }

    return ''
}

# Removes query strings and fragments before writing an endpoint to logs.
function Get-SafeUriForLog {
    param([uri]$Uri)

    return $Uri.GetLeftPart([System.UriPartial]::Path)
}

# Gives a non-secret remediation hint when Azure Artifacts denies feed access.
function Get-PackageAccessDeniedMessage {
    param([uri]$Uri, [int]$StatusCode, [string]$Detail)

    $safeUri = Get-SafeUriForLog $Uri
    $message = "Azure Artifacts request to $safeUri was denied (HTTP $StatusCode). For HTTP 401, verify the AZURE_DEVOPS_TOKEN PAT is valid, unexpired, and has Packaging read permission. For HTTP 403, confirm the PAT owner has Azure DevOps organization access and Feed Reader access for version lookup or Feed Publisher (Contributor) access for publishing."
    if (-not [string]::IsNullOrWhiteSpace($Detail)) {
        $message += " Server message: $Detail"
    }
    return $message
}

# Retrieves NuGet V3 version history for the package with an Azure DevOps access token.
function Get-PackageVersions {
    param(
        [string]$BaseAddress,
        [string]$PackageId,
        [string]$Token,
        [System.Net.Http.HttpMessageHandler]$HttpHandler
    )

    $package = $PackageId.ToLowerInvariant()
    $uri = [uri]::new([uri]$BaseAddress, "$package/index.json")
    $response = Invoke-HttpGet -Uri $uri -Headers @{
        Authorization = (Get-PatAuthorizationHeader $Token)
        Accept = 'application/json'
    } -HttpHandler $HttpHandler

    if ($response.StatusCode -eq 404) {
        return @()
    }
    if ($response.StatusCode -lt 200 -or $response.StatusCode -ge 300) {
        $detail = Get-HttpResponseMessage -Response $response -SensitiveValue $Token
        if ($response.StatusCode -in 401, 403) {
            throw (Get-PackageAccessDeniedMessage -Uri $uri -StatusCode $response.StatusCode -Detail $detail)
        }

        $safeUri = Get-SafeUriForLog $uri
        throw "Azure Artifacts NuGet version index request to $safeUri failed with status $($response.StatusCode). $detail".Trim()
    }

    $index = [Text.Encoding]::UTF8.GetString($response.Content) | ConvertFrom-Json
    $versions = @(
        foreach ($name in @($index.versions)) {
            $parsed = ConvertFrom-PackageVersion ([string]$name)
            if ($null -ne $parsed) {
                [pscustomobject]@{
                    name = [string]$name
                    Parsed = $parsed
                    StableOrder = if ($null -eq $parsed.Prerelease) { 1 } else { 0 }
                    PrereleaseOrder = if ($null -eq $parsed.Prerelease) { 0 } else { $parsed.Prerelease }
                }
            }
        }
    )

    return @($versions |
        Sort-Object `
            @{ Expression = { $_.Parsed.Major }; Descending = $true },
            @{ Expression = { $_.Parsed.Minor }; Descending = $true },
            @{ Expression = { $_.Parsed.Patch }; Descending = $true },
            @{ Expression = { $_.StableOrder }; Descending = $true },
            @{ Expression = { $_.PrereleaseOrder }; Descending = $true } |
        ForEach-Object { [pscustomobject]@{ name = $_.name } })
}

# Discovers the NuGet package base-address endpoint from an Azure Artifacts feed index.
function Get-PackageBaseAddress {
    param(
        [Parameter(Mandatory = $true)][string]$FeedUrl,
        [Parameter(Mandatory = $true)][string]$Token,
        [System.Net.Http.HttpMessageHandler]$HttpHandler
    )

    $uri = $null
    if (-not [uri]::TryCreate($FeedUrl, [UriKind]::Absolute, [ref]$uri) -or
        $uri.Scheme -ne 'https' -or
        $uri.Host -cne 'pkgs.dev.azure.com') {
        throw 'FeedUrl must be an HTTPS Azure Artifacts NuGet V3 feed URL on pkgs.dev.azure.com.'
    }

    $response = Get-RequiredResponse -Uri $uri -Headers @{
        Authorization = (Get-PatAuthorizationHeader $Token)
        Accept = 'application/json'
    } -SensitiveValue $Token -HttpHandler $HttpHandler
    $index = [Text.Encoding]::UTF8.GetString($response.Content) | ConvertFrom-Json
    foreach ($resource in $index.resources) {
        if (@($resource.'@type') -contains 'PackageBaseAddress/3.0.0') {
            return ([string]$resource.'@id').TrimEnd('/') + '/'
        }
        if ([string]$resource.'@type' -match 'PackageBaseAddress') {
            return ([string]$resource.'@id').TrimEnd('/') + '/'
        }
    }

    throw "Azure Artifacts NuGet feed at $(Get-SafeUriForLog $uri) has no PackageBaseAddress resource."
}

# Downloads a package and returns its NuGet tags.
function Get-PackageTags {
    param(
        [string]$BaseAddress,
        [string]$PackageId,
        [string]$Version,
        [string]$Token,
        [System.Net.Http.HttpMessageHandler]$HttpHandler
    )

    $package = $PackageId.ToLowerInvariant()
    $normalizedVersion = $Version.ToLowerInvariant()
    $relativePath = '{0}/{1}/{0}.{1}.nupkg' -f $package, $normalizedVersion
    $uri = [uri]::new([uri]$BaseAddress, $relativePath)
    $response = Get-RequiredResponse -Uri $uri -Headers @{
        Authorization = (Get-PatAuthorizationHeader $Token)
        Accept = 'application/octet-stream'
    } -SensitiveValue $Token -HttpHandler $HttpHandler

    return Read-NuGetPackageTags -PackageContent $response.Content
}

# Reads tags from the nuspec embedded in a NuGet package archive.
function Read-NuGetPackageTags {
    param([Parameter(Mandatory = $true)][byte[]]$PackageContent)

    $stream = [IO.MemoryStream]::new($PackageContent)
    $archive = [IO.Compression.ZipArchive]::new(
        $stream,
        [IO.Compression.ZipArchiveMode]::Read
    )
    try {
        $entry = $archive.Entries |
            Where-Object { $_.FullName.EndsWith('.nuspec', [StringComparison]::OrdinalIgnoreCase) } |
            Select-Object -First 1
        if ($null -eq $entry) {
            throw 'NuGet package archive does not contain a nuspec file.'
        }

        $entryStream = $entry.Open()
        $reader = New-Object IO.StreamReader($entryStream)
        try {
            $nuspecText = $reader.ReadToEnd()
        }
        finally {
            $reader.Dispose()
            $entryStream.Dispose()
        }

        $settings = New-Object System.Xml.XmlReaderSettings
        $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
        $settings.XmlResolver = $null
        $stringReader = [IO.StringReader]::new($nuspecText)
        $xmlReader = [System.Xml.XmlReader]::Create($stringReader, $settings)
        $document = New-Object System.Xml.XmlDocument
        $document.XmlResolver = $null
        try {
            $document.Load($xmlReader)
        }
        finally {
            $xmlReader.Dispose()
            $stringReader.Dispose()
        }

        $tagNode = $document.SelectSingleNode("//*[local-name()='tags']")
        if ($null -eq $tagNode -or [string]::IsNullOrWhiteSpace($tagNode.InnerText)) {
            return @()
        }
        return @($tagNode.InnerText -split '\s+' | Where-Object { $_ })
    }
    finally {
        $archive.Dispose()
        $stream.Dispose()
    }
}

# Finds the newest package version whose embedded tags identify the given PR.
function Get-LatestVersionForPr {
    param(
        [object[]]$Versions,
        [string]$BaseAddress,
        [string]$PackageId,
        [string]$Token,
        [int]$PrNumber,
        [System.Net.Http.HttpMessageHandler]$HttpHandler
    )

    if ($PrNumber -le 0 -or $Versions.Count -eq 0) {
        return $null
    }

    $prTag = "pr-$PrNumber"
    foreach ($version in $Versions) {
        $versionName = [string]$version.name
        if ((Get-PackageTags -BaseAddress $BaseAddress -PackageId $PackageId `
                -Version $versionName -Token $Token -HttpHandler $HttpHandler) -contains $prTag) {
            return $versionName
        }
    }

    return $null
}

# Loads package history, determines transition state, and prints the next version.
function Invoke-Resolver {
    $startsPrerelease = ConvertTo-BooleanArgument $Prerelease 'Prerelease'
    $endsPrerelease = ConvertTo-BooleanArgument $Stable 'Stable'
    $isBreakingChange = ConvertTo-BooleanArgument $BreakingChange 'BreakingChange'

    if ([string]::IsNullOrWhiteSpace($FeedUrl) -or
        [string]::IsNullOrWhiteSpace($PackageId) -or
        [string]::IsNullOrWhiteSpace($BaseVersion) -or
        [string]::IsNullOrWhiteSpace($env:AZURE_DEVOPS_TOKEN)) {
        throw 'Resolver requires FeedUrl, PackageId, BaseVersion, and the AZURE_DEVOPS_TOKEN GitHub Actions secret.'
    }

    $baseAddress = Get-PackageBaseAddress -FeedUrl $FeedUrl -Token $env:AZURE_DEVOPS_TOKEN
    $versions = @(Get-PackageVersions -BaseAddress $baseAddress `
        -PackageId $PackageId -Token $env:AZURE_DEVOPS_TOKEN)
    $latestForPr = Get-LatestVersionForPr -Versions $versions -BaseAddress $baseAddress `
        -PackageId $PackageId -Token $env:AZURE_DEVOPS_TOKEN -PrNumber $PrNumber
    $latestStable = Get-LatestStableVersion $versions
    $latestPrerelease = Get-LatestPrereleaseVersion $versions
    $wasPrereleaseMode = Test-PublishedPrereleaseMode -LatestStable $latestStable `
        -LatestPrerelease $latestPrerelease
    $isPrerelease = Get-PrereleaseMode -StartsPrerelease $startsPrerelease `
        -EndsPrerelease $endsPrerelease -LatestStable $latestStable `
        -LatestPrerelease $latestPrerelease
    if (-not $wasPrereleaseMode) {
        $latestPrerelease = $null
    }

    Resolve-PackageVersion -BaseVersion $BaseVersion -LatestForPr $latestForPr `
        -IsPrerelease $isPrerelease -LatestStable $latestStable `
        -IsBreakingChange $isBreakingChange -LatestPrerelease $latestPrerelease
}

if ($MyInvocation.InvocationName -ne '.') {
    Invoke-Resolver
}
