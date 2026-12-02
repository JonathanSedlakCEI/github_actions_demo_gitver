# GitVersion NuGet demo

This repository contains three independently versioned .NET libraries and
publishes affected packages to GitHub Packages when changes reach `main`,
whether through a merged pull request or a direct commit. Each package uses its own package history. The package major
version is derived from that project's target framework major version.
Ordinary merged changes increment the patch from the latest stable package. A
project's `breaking-change_<project>` control increments its minor and resets
the patch to `0`.

## Projects

| Project | Project folder | Package ID |
| --- | --- | --- |
| prj1 (existing project) | `prj1` | `GitVersionNuGetDemo` |
| prj2 | `prj2` | `GitVersionNuGetDemo.Prj2` |
| prj3 | `prj3` | `GitVersionNuGetDemo.Prj3` |

Each project folder contains its own `.gitignore`, README, solution, and .NET
project. Shared release configuration and workflow code remain at the
repository root. The project list is maintained in `.github/projects.json`.
The workflow compares the pull request's base and head commits and versions,
packs, and publishes only the project directories with changed files. For
example, a `prerelease_prj1` label starts prerelease mode for prj1 only; a
change to prj2 still resolves against prj2's own package history.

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
 
Without a transition control, changes reaching `main` publish ordinary stable
releases and increment the patch from the latest stable package:
 
```text
10.0.1 -> 10.0.2 -> prerelease mode -> stable release -> 10.0.4
``` 

Each project's controls can be Git tags or GitHub pull request labels:

| Project | Prerelease | Stable | Breaking change |
| --- | --- | --- | --- |
| prj1 | `prerelease_prj1` | `stable_prj1` | `breaking-change_prj1` |
| prj2 | `prerelease_prj2` | `stable_prj2` | `breaking-change_prj2` |
| prj3 | `prerelease_prj3` | `stable_prj3` | `breaking-change_prj3` |
 
- `prerelease_<project>` starts prerelease mode for that project.
- `stable_<project>` ends only that project's prerelease mode and publishes its
  next stable patch.
- `breaking-change_<project>` advances only that project's minor and resets
  its patch to `0`.

If a control is a Git tag, it must point to the exact latest commit in the pull
request. Apply labels to the pull request before it is merged. For example,
start prj1 prerelease mode with:

```sh 
git tag --force prerelease_prj1 <latest-pr-commit>
git push --force origin refs/tags/prerelease_prj1
```
  
```text
prerelease mode starts: 10.0.2-prerelease-01
untagged/unlabeled merge: 10.0.2-prerelease-02
untagged/unlabeled merge: 10.0.2-prerelease-03
'stable_prj1' tag or label: 10.0.3
untagged/unlabeled merge: 10.0.4
'breaking-change_prj1' tag or label: 10.1.0
``` 

Once prerelease mode starts, subsequent merged pull requests remain
prereleases and increment the suffix even if they do not have the
`prerelease_<project>` tag or label. A project's `stable_<project>` always
wins over its `prerelease_<project>` control when both are present. The
stable-tagged or labeled merge publishes the next stable patch and exits
prerelease mode for that project only.

The following complete example starts at `10.0.1`:

```text
10.0.1
  -> 10.0.2 (ordinary merged PR)
  -> 10.0.2-prerelease-01 (prerelease_prj1 tag or label)
  -> 10.0.2-prerelease-02 (ordinary merged PR)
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

For each project, the first prerelease reuses its latest stable major, minor,
and patch, then
adds `-prerelease-01`. Each later prerelease increments the suffix from the
highest published prerelease version, even if the package feed lists a stable
release with the same base version first. Prerelease mode remains active while
that prerelease base is at or ahead of the latest stable version; a
`stable_<project>` tag or label advances the stable patch past it and ends
prerelease mode. Stable merges advance the stable patch once, while a
`breaking-change_<project>` stable merge advances the minor and resets patch
to `0`.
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
workflow token rather than the GitHub Packages REST API. The workflow token
needs `contents:read`, `pull-requests:read` to retrieve labels for merged PRs,
and `packages:write` to publish. If the feed returns HTTP 403, confirm the
repository is allowed under the package's **Manage Actions access** settings.
