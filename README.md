# GitVersion NuGet demo

This repository contains a small .NET 10 library and publishes it to GitHub
Packages when a pull request is merged into `main`. The package major version is
derived from the target framework major version. Ordinary merged changes
increment the patch from the latest stable package. A `breaking-change` tag
increments the minor and resets the patch to `0`.

## Version flow
 
Publishing is triggered only after a pull request is merged into `main`. A
version is never advanced by pushing a tag or label.
 
Without a transition control, merged pull requests publish ordinary stable
releases and increment the patch from the latest stable package:
 
```text
10.0.1 -> 10.0.2 -> prerelease mode -> stable release -> 10.0.4
``` 

The `prerelease`, `stable`, and `breaking-change` controls can be Git tags or
GitHub pull request labels:
 
- `prerelease` starts prerelease mode.
- `stable` ends prerelease mode and publishes the next stable patch.
- `breaking-change` advances the minor and resets the patch to `0`.

If a control is a Git tag, it must point to the exact latest commit in the pull
request. Apply labels to the pull request before it is merged. For example:

```sh 
git tag --force prerelease <latest-pr-commit>
git push --force origin refs/tags/prerelease
```
  
```text
prerelease mode starts: 10.0.2-prerelease-01
untagged/unlabeled merge: 10.0.2-prerelease-02
untagged/unlabeled merge: 10.0.2-prerelease-03
'stable' tag or label:      10.0.3
untagged/unlabeled merge: 10.0.4
'breaking-change' tag or label: 10.1.0
``` 

Once prerelease mode starts, subsequent merged pull requests remain
prereleases and increment the suffix even if they do not have the
`prerelease` tag or label. `stable` always wins over `prerelease` when both
controls are present. The stable-tagged or labeled merge publishes the next
stable patch and exits prerelease mode.

The following complete example starts at `10.0.1`:

```text
10.0.1
  -> 10.0.2 (ordinary merged PR)
  -> 10.0.2-prerelease-01 (prerelease tag or label)
  -> 10.0.2-prerelease-02 (ordinary merged PR)
  -> 10.0.3 (stable tag or label)
  -> 10.0.4 (ordinary merged PR)
  -> 10.1.0 (breaking-change tag or label)
```
 
```sh
git tag --force stable <latest-pr-commit>
git push --force origin refs/tags/stable
git tag --force breaking-change <latest-pr-commit>
git push --force origin refs/tags/breaking-change
```

The first prerelease reuses the latest stable major, minor, and patch, then
adds `-prerelease-01`. Each later prerelease increments the suffix from the
highest published prerelease version, even if the package feed lists a stable
release with the same base version first. Prerelease mode remains active while
that prerelease base is at or ahead of the latest stable version; a `stable`
tag or label advances the stable patch past it and ends prerelease mode. Stable
merges advance the stable patch once, while a
`breaking-change` stable merge advances the minor and resets patch to `0`.
Published packages retain the PR number in NuGet tags so per-PR reruns can be
resolved.

The package major is read from the project's `TargetFramework`, so changing
`net10.0` to `net11.0` makes the package major `11`. The workflow overrides the
GitVersion baseline from that target framework. `+semver: breaking` commit
messages and PR text no longer control versioning. Required reviews and merge
permissions are configured through GitHub branch protection or rulesets; this
workflow does not enforce approvals and does not run on tag-push events.

Version resolution runs with PowerShell (`pwsh`) and has a dependency-free
test harness at `tests/test_resolve_package_version.ps1`. Run it with
`pwsh -NoLogo -NoProfile -File tests/test_resolve_package_version.ps1`.
Package history is read from the authenticated NuGet V3 feed using the
workflow token rather than the GitHub Packages REST API. If the feed returns
HTTP 403, confirm the publish job has `packages:write` and that the repository
is allowed under the package's **Manage Actions access** settings.
