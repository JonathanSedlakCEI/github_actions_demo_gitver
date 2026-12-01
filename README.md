# GitVersion NuGet demo

This repository contains a small .NET 10 library and publishes it to GitHub
Packages when a pull request is merged into `main`. The package major version is
derived from the target framework major version. Ordinary merged changes
increment the patch from the latest stable package. A `breaking-change` tag
increments the minor and resets the patch to `0`.

## Version changes

The `prerelease`, `stable`, and `breaking-change` controls can be Git tags or
GitHub PR labels. A Git tag must point to the exact latest commit in the pull
request; labels must be applied to the PR before it is merged. For example:

```sh
git tag --force prerelease <latest-pr-commit>
git push --force origin refs/tags/prerelease
```

The first PR merged with the `prerelease` tag or label starts prerelease mode.
Subsequent merged PRs remain prereleases and increment the sequence even
without a `prerelease` tag or label. Mode ends only when a PR is merged with
the `stable` tag or label; `stable` wins if both transition controls are
present. After that, ordinary merges are stable until another `prerelease`
control starts a new prerelease period. Use `breaking-change` for a breaking
release. During prerelease mode it advances the minor and resets patch while
remaining a prerelease; combined with `stable`, it produces a stable minor
bump. These controls do not trigger a publish themselves: the workflow runs
when a PR targeting `main` is closed and publishes only if GitHub reports that
it was merged.
 
```sh
git tag --force stable <latest-pr-commit>
git push --force origin refs/tags/stable
git tag --force breaking-change <latest-pr-commit>
git push --force origin refs/tags/breaking-change
```

Ordinary merged PRs advance the stable patch from the latest stable package.
The first prerelease reuses that stable version's major, minor, and patch, then
adds `-prerelease-01`. Every later merged PR in prerelease mode increments the
suffix from the latest published package, regardless of which PR started the
mode. A stable-tagged or labeled merge advances the latest stable patch once.
Ordinary stable merges do the same, while a `breaking-change`-tagged or labeled
stable merge advances minor and resets patch to `0`. For example:
`10.0.1` -> `10.0.2` -> (prerelease tag/label) `10.0.2-prerelease-01` ->
`10.0.2-prerelease-02` -> (stable tag/label) `10.0.3` -> `10.0.4` ->
(breaking-change tag/label) `10.1.0`. Published packages retain the PR number
in NuGet tags so per-PR reruns can be resolved.

The package major is read from the project's `TargetFramework`, so changing
`net10.0` to `net11.0` makes the package major `11`. The workflow overrides the
GitVersion baseline from that target framework. `+semver: breaking` commit
messages and PR text no longer control versioning. Required reviews and merge
permissions are configured through GitHub branch protection or rulesets; this
workflow does not enforce approvals and does not run on tag-push events.
