# GitVersion NuGet demo

This repository contains three independently versioned .NET libraries and
publishes affected packages to Azure Artifacts when changes reach `main`,
whether through a merged pull request or a direct commit. Each package uses its own package history. The package major
version is derived from that project's target framework major version. In
stable mode, ordinary merged changes increment the patch from the latest stable
package. While prerelease mode is active, ordinary merges increment that
package's prerelease suffix until its stable control is applied. A project's
`breaking-change_<project>` control increments its minor and resets the patch
to `0`.

## Projects

| Project | Project folder | Package ID |
| --- | --- | --- |
| prj1 (existing project) | `prj1` | `GitVersionNuGetDemo` |
| prj2 | `prj2` | `GitVersionNuGetDemo.Prj2` |
| prj3 | `prj3` | `GitVersionNuGetDemo.Prj3` |

Each project folder contains its own `.gitignore`, README, solution, and .NET
project. Shared release configuration and workflow code remain at the
repository root. The project list is maintained in `.github/projects.json`.
The workflow compares the `main` push's before and after commits and versions,
packs, and publishes only project directories with changed files. For example,
a `prerelease_prj1` label starts prerelease mode for prj1 only; a change to
prj2 still resolves against prj2's own Azure Artifacts package history.

## Version flow
 
Publishing is triggered by a push to `main`, whether that update comes from a
merged pull request or a direct commit. The workflow uses this single trigger
so a PR merge cannot start a second publish run from a separate PR-closed
event. A version is never advanced by pushing a tag or label alone.

For PR merges, the workflow looks up the merged PR associated with the pushed
commit and applies its project-specific labels; exact-head project tags work
as well. Direct commits have no PR labels, so use a project-specific Git tag
pointing to the exact pushed commit for a transition. A direct commit without
such a tag follows the package's normal current mode: stable increments remain
stable, and an already-active prerelease continues until its matching stable
control is applied.
 
Without an active prerelease mode or a transition control, changes reaching
`main` publish ordinary stable releases and increment the patch from the latest
stable package. If prerelease mode is already active, untagged and unlabeled
merges keep incrementing the prerelease suffix until that project's stable
control is applied:
 
```text
10.0.1 -> 10.0.2 -> 10.0.3-prerelease-01 -> 10.0.3-prerelease-02 -> 10.0.3
``` 

Each project's controls can be Git tags or GitHub pull request labels:

| Project | Prerelease | Stable | Breaking change |
| --- | --- | --- | --- |
| prj1 | `prerelease_prj1` | `stable_prj1` | `breaking-change_prj1` |
| prj2 | `prerelease_prj2` | `stable_prj2` | `breaking-change_prj2` |
| prj3 | `prerelease_prj3` | `stable_prj3` | `breaking-change_prj3` |
 
- `prerelease_<project>` starts prerelease mode for that project.
- `stable_<project>` ends only that project's prerelease mode and publishes its
  current prerelease version without the suffix.
- `breaking-change_<project>` advances only that project's minor and resets
  its patch to `0`. 

For a pull request, a control Git tag must point to the exact latest PR commit;
for a direct commit to `main`, it must point to that exact pushed commit. Apply
labels to the pull request before it is merged. For example, start prj1
prerelease mode with:

```sh 
git tag --force prerelease_prj1 HEAD
git push --force origin refs/tags/prerelease_prj1
```
  
```text
previous stable: 10.0.0
prerelease mode starts: 10.0.1-prerelease-01
untagged/unlabeled merge: 10.0.1-prerelease-02
untagged/unlabeled merge: 10.0.1-prerelease-03
'stable_prj1' tag or label: 10.0.1
untagged/unlabeled merge: 10.0.2
'breaking-change_prj1' tag or label: 10.1.0
untagged/unlabeled merge: 10.1.1
'prerelease_prj1' tag or label: 10.1.2-prerelease-01
``` 

Once prerelease mode starts, subsequent merged pull requests remain
prereleases and increment the suffix even if they do not have the
`prerelease_<project>` tag or label. A project's `stable_<project>` always
wins over its `prerelease_<project>` control when both are present. The
stable-tagged or labeled merge publishes that prerelease's base version and exits
prerelease mode for that project only.

The following complete example starts at `10.0.1`:

```text
10.0.1
  -> 10.0.2 (ordinary merged PR)
  -> 10.0.3-prerelease-01 (prerelease_prj1 tag or label)
  -> 10.0.3-prerelease-02 (ordinary merged PR)
  -> 10.0.3 (stable_prj1 tag or label)
  -> 10.0.4 (ordinary merged PR)
  -> 10.1.0 (breaking-change_prj1 tag or label)
```

These histories stay isolated. If prj1 has published
`10.0.2-prerelease-01`, the next prj1 release can be
`10.0.2-prerelease-02`; prj2 with latest stable `10.0.4` remains in stable
mode and its next release is `10.0.5`.
  
```sh
git tag --force stable_prj1 <latest-pr-commit>
git push --force origin refs/tags/stable_prj1
git tag --force breaking-change_prj1 <latest-pr-commit>
git push --force origin refs/tags/breaking-change_prj1
```

For each project, the first prerelease increments the latest stable patch and
adds `-prerelease-01`. Each later prerelease increments the suffix from the
highest published prerelease version. Prerelease mode remains active while
that prerelease base is newer than the latest stable version; a
`stable_<project>` tag or label publishes that base without its suffix and
ends prerelease mode. A stable version with the same base takes precedence in
package history. This also applies to prereleases published under the previous
numbering scheme: if an active legacy prerelease has the same base as the
latest stable, history alone cannot distinguish it from a completed promotion.
Apply `prerelease_<project>` again on the next change to start a new prerelease
at the next patch. Stable merges advance the stable patch once, while a
`breaking-change_<project>` stable merge advances the minor and resets patch
to `0`.
Published packages retain the PR number in NuGet tags so per-PR reruns can be
resolved.

## Azure Artifacts and PAT setup

Azure Artifacts is the sole package publishing destination and version-history
source. The workflow uses this project-scoped NuGet V3 feed by default:

```text
https://pkgs.dev.azure.com/Orrick/38e62495-9b14-4209-a730-b99b507b1768/_packaging/PackageVersioningPOC/nuget/v3/index.json
```

To override it, add the GitHub Actions repository variable
`AZURE_ARTIFACTS_FEED_URL` with the feed's NuGet V3 `index.json` URL. The
resolver obtains versions from the feed's NuGet V3 index and reads the
published `.nupkg` nuspec tags for PR rerun provenance; no package/version
history is read from GitHub Packages.

Configure an Azure DevOps PAT before enabling publishing:

1. In Azure DevOps, create a PAT for an account that can access the target
   organization and feed. Grant the documented **Packaging: Read, write, &
   manage** scope (the GitHub Actions workflow needs package read access for
   version history and package publishing). Set an expiration consistent with
   your organization's policy.
2. In **Artifacts > PackageVersioningPOC > Feed settings > Permissions**, give
   the PAT owner's Azure DevOps identity **Feed Publisher (Contributor)**.
   This allows feed read/download and publish; do not grant Feed Owner solely
   for this workflow.
3. In the GitHub repository, open **Settings > Secrets and variables >
   Actions > New repository secret** and save the PAT as
   `AZURE_DEVOPS_TOKEN`. The workflow fails before resolving or publishing if
   this secret is missing. Do not put the PAT in repository files, command
   arguments, workflow outputs, or logs, and never share it in issues or PRs.
4. The resolver uses the PAT with HTTP Basic authentication for Azure Artifacts
   NuGet V3 feed/index/package requests. The publish step passes it to the
   Azure Artifacts Credential Provider through
   `VSS_NUGET_EXTERNAL_FEED_ENDPOINTS`; the secret is not persisted to later
   workflow steps. Publishing still targets only the Azure Artifacts feed.
5. Rotate the PAT before it expires: create a replacement with the same
   Packaging scope, update the GitHub `AZURE_DEVOPS_TOKEN` secret, verify a
   workflow run, then revoke the old PAT in Azure DevOps. If the PAT is
   compromised, revoke it immediately and replace the GitHub secret. Never
   print or paste the PAT while creating or testing it.

A `401` usually indicates an invalid, expired, or insufficiently scoped PAT; a
`403` indicates missing Azure DevOps organization or feed permission. The
resolver reports the feed endpoint and non-secret permission guidance without
printing the PAT. Live Azure feed access has not been verified from this
development session, so an authorized repository/Azure DevOps administrator
must configure the secret and feed role.

This setup follows Microsoft's [GitHub Actions to Azure Artifacts guide](https://learn.microsoft.com/en-us/azure/devops/artifacts/quickstarts/github-actions?view=azure-devops)
and [Azure Artifacts feed permissions](https://learn.microsoft.com/en-us/azure/devops/artifacts/feeds/feed-permissions?view=azure-devops).

The package major is read from the project's `TargetFramework`, so changing
`net10.0` to `net11.0` makes the package major `11`. The workflow overrides the
GitVersion baseline from that target framework. `+semver: breaking` commit
messages and PR text no longer control versioning. Required reviews and merge
permissions are configured through GitHub branch protection or rulesets; this
workflow does not enforce approvals and does not run on tag-push events.

Version resolution runs with PowerShell (`pwsh`) and has a dependency-free
test harness at `tests/test_resolve_package_version.ps1`. Run it with
`pwsh -NoLogo -NoProfile -File tests/test_resolve_package_version.ps1`.
Package history and publishing both use the authenticated Azure Artifacts NuGet
V3 feed. GitHub Actions permissions are `contents:read` for checkout and
`pull-requests:read` to retrieve merged-PR labels. The PAT owner's Azure
Artifacts feed permissions authorize version reads and package publishing;
GitHub Packages is not used.
