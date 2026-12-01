# GitVersion NuGet demo

This repository contains a small .NET 10 library and publishes it to GitHub
Packages when a pull request is merged into `main`. The package major version is
derived from the target framework major version. Ordinary merged changes
increment the patch from the latest stable package. A `breaking-change` tag
increments the minor and resets the patch to `0`.

## Version changes

The `prerelease`, `stable`, and `breaking-change` names are Git tags that must
point to the exact latest commit in the pull request. Push or move a tag before
merging; only a tag targeting the PR's current head commit is honored. For
example: 

```sh
git tag --force prerelease <latest-pr-commit>
git push --force origin refs/tags/prerelease
```

Use `stable` to make a PR stable even if it also has the `prerelease` tag.
Without `prerelease`, merged PRs are stable by default; `stable` is not required.
Use `breaking-change` for a breaking release. These tags do not trigger a
publish themselves: the workflow runs when a PR targeting `main` is closed and
publishes only if GitHub reports that it was merged.
 
```sh
git tag --force stable <latest-pr-commit>
git push --force origin refs/tags/stable
git tag --force breaking-change <latest-pr-commit>
git push --force origin refs/tags/breaking-change
```

The first prerelease for a PR reuses the latest stable version's major, minor,
and patch, then adds `-prerelease-01`. Further prerelease builds for that PR
increment the suffix. A stable merge after prereleases advances the latest
stable patch once. Ordinary stable merges do the same, while a
`breaking-change`-tagged merge advances minor and resets patch to `0`. For
example: `10.0.1` -> `10.0.1-prerelease-01` ->
`10.0.1-prerelease-02` -> (stable-tagged merge) `10.0.2` -> `10.0.3` ->
(breaking-change-tagged merge) `10.1.0`. Published packages retain the PR
number in NuGet tags so prerelease counters and stable reruns can be resolved.

The package major is read from the project's `TargetFramework`, so changing
`net10.0` to `net11.0` makes the package major `11`. The workflow overrides the
GitVersion baseline from that target framework. `+semver: breaking` commit
messages and PR text no longer control versioning. Required reviews and merge
permissions are configured through GitHub branch protection or rulesets; this
workflow does not enforce approvals and does not run on tag-push events.
