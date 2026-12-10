---
roles: [repository-maintainer, developer-contributor, reviewer-approver, automation-workflow]
scopes: [project]
toolchain: [github, github-actions, git, dotnet, gitversion, powershell, azure-artifacts]
---

# Version and Publish NuGet Packages

This process versions and publishes the .NET libraries in this repository as
independent NuGet packages. When project changes reach `main`, GitHub Actions
uses each package's Azure Artifacts history to determine its next version and
publish it. A NuGet package is a distributable library; Azure Artifacts is the
package feed (the storage and history source).

## Condition / Trigger / Initiation

Use this process when a change to one or more project folders should be
released. A push to `main`, either directly or through a merged pull request
(PR), starts the workflow. It compares the push's before and after commits and
publishes only projects with changes in their own folders. A push containing
no project-folder changes publishes no packages.

A Git tag or GitHub label alone does not start a release. The control must be
available when the project change reaches `main`. PR labels are attached to
the PR in GitHub; control Git tags must point to the exact latest PR head
commit or the exact commit pushed to `main`. The workflow also checks the
pushed commit for tags on PR merges.

## Roles and Responsibilities

### Repository Maintainer

Maintains release configuration and coordinates access with the appropriate
GitHub and Azure DevOps administrators.

* Configure the feed variable and personal access token (PAT) secret, and
  arrange the Azure feed permissions described below.
* Configure required reviews and merge permissions through GitHub branch
  protection or rulesets. The workflow does not enforce approvals itself.
* Investigate failed workflow runs and rotate the PAT before it expires.

### Developer/Contributor

Prepares changes and selects the intended version transition for each project.

* Change the relevant project folder and submit a PR, or make a direct commit
  to `main` if authorized.
* Add the correct project-specific PR label or exact-commit Git tag when a
  transition is needed. A normal change needs no control.
* Check the workflow result and published version.

### Reviewer/Approver

Reviews changes and the intended release when the repository's separately
configured review rules require it.

* Review project changes and confirm any version control is appropriate.
* Approve or request changes in GitHub according to repository policy.

### Automation/Workflow

The GitHub Actions workflow performs the release after a push to `main`.

* Identify changed project folders and retrieve associated PR labels and
  exact-commit tags.
* Read each affected package's Azure Artifacts history, resolve its version,
  pack the library, and publish it to Azure Artifacts.
* Report failures in the Actions run. It does not grant feed access, configure
  branch permissions, or approve changes.

## Process Overview

The developer prepares the change and any release controls. After the change
reaches `main`, automation handles each affected project using its own history.
An authorized maintainer configures access before publishing is attempted.

```mermaid
flowchart TD
    setup@{ shape: manual-input, label: "Maintainer configures access" }
    change@{ shape: manual-input, label: "Developer prepares change and controls" }
    review@{ shape: manual-input, label: "Review and merge, or direct commit" }
    start([Push to main])
    affected{Project folder changed?}
    resolve[Read package history and resolve version]
    publish[Pack and publish affected packages]
    done([Process complete])
    setup --> change --> review --> start --> affected
    affected -- Yes --> resolve --> publish --> done
    affected -- No --> done
```

## Process Step-by-step

### 1. Identify the affected projects

1. Choose the folder for each library being changed:

   | Project | Folder | NuGet package ID |
   | --- | --- | --- |
   | prj1 | `prj1` | `GitVersionNuGetDemo` |
   | prj2 | `prj2` | `GitVersionNuGetDemo.Prj2` |
   | prj3 | `prj3` | `GitVersionNuGetDemo.Prj3` |

2. Make changes in the relevant folder. Each has its own project, solution,
   README, and `.gitignore`; `.github/projects.json` defines the shared
   project list. A change to one folder does not advance another package.
3. Ensure the feed and access have been configured using the Azure Artifacts
   subprocess below.

### 2. Choose version controls

1. Decide whether the next release should follow the current mode or start a
   transition. A version has the form `major.minor.patch`; prereleases add
   `-prerelease-01`, `-prerelease-02`, and so on.
2. For each affected project requiring a transition, use its matching label
   or tag:

   | Project | Start prerelease | Promote to stable | Breaking change |
   | --- | --- | --- | --- |
   | prj1 | `prerelease_prj1` | `stable_prj1` | `breaking-change_prj1` |
   | prj2 | `prerelease_prj2` | `stable_prj2` | `breaking-change_prj2` |
   | prj3 | `prerelease_prj3` | `stable_prj3` | `breaking-change_prj3` |

3. For a PR, attach the label in GitHub before merging, or create a Git tag
   pointing to the exact latest PR head commit. For a direct commit, which has
   no PR label, use a Git tag pointing to the exact commit pushed to `main`.
   Push the tag before the workflow needs to read it. See the Git tag
   subprocess below.
4. If no control is applied, a stable package advances its patch; an active
   prerelease increments its prerelease number. Prerelease mode persists
   independently for each package until its stable control is applied.

### 3. Review and release

1. Submit and review a PR as required by the repository's external policies,
   or push an authorized direct commit to `main`.
2. After the push, inspect the **Actions** run named **Publish NuGet packages**.
   The workflow uses a single main-push trigger for both routes, avoiding a
   separate PR-closed publish run.
3. Check the affected package versions in Azure Artifacts. If publishing
   fails, use the Actions logs and the troubleshooting subprocess below.

## Subprocess: Understand version transitions

Roles: [developer-contributor, reviewer-approver, automation-workflow]

For an existing stable package, the prerelease control increments the patch
once and starts its suffix at `01`. Later changes increment only that suffix.
The stable control removes the suffix without incrementing the patch. A
breaking-change control increments the minor and resets the patch to zero.

| Change | Example version |
| --- | --- |
| Existing stable | `10.0.0` |
| Prerelease control | `10.0.1-prerelease-01` |
| Regular change | `10.0.1-prerelease-02` |
| Regular change | `10.0.1-prerelease-03` |
| Stable control | `10.0.1` |
| Regular change | `10.0.2` |
| Breaking-change control | `10.1.0` |
| Regular change | `10.1.1` |
| Prerelease control | `10.1.2-prerelease-01` |

If stable and prerelease controls are both present for a project, stable wins.
If a breaking-change control is applied during prerelease mode, the next
version advances the minor and starts a new prerelease at patch zero; with a
stable control it publishes that new minor as stable. A stable control outside
prerelease mode follows the normal stable increment.

The package major version comes from the project's target framework major:
for example, `net10.0` uses major `10`. GitVersion supplies the baseline,
while the PowerShell resolver uses each package's feed history and controls.
`+semver: breaking` in commit messages or PR text does not select a transition.
Published packages retain the PR number in NuGet metadata tags so the
resolver can identify stable PR reruns.

The resolver considers a prerelease active when its base version is newer than
the latest stable version. A legacy prerelease with the same base as an
already published stable version cannot be distinguished from a completed
promotion. Apply the project's prerelease control again on the next change to
start a new prerelease at the next patch.

## Subprocess: Apply a Git tag

Roles: [developer-contributor]

Git tags name commits; they are not GitHub PR labels. For a PR, first check out
its latest head commit. For a direct release, use the exact commit that will be
pushed to `main`. For example, to start prj1 prerelease mode at `HEAD`:

```sh
git tag --force prerelease_prj1 HEAD
git push --force origin refs/tags/prerelease_prj1
```

The force options move the existing control tag if it already exists; use them
only when authorized. If another commit is added to the PR, move the tag to the
new exact head before merging. Tag pushes do not themselves publish a package.

## Subprocess: Configure Azure Artifacts access

Roles: [repository-maintainer]

Azure Artifacts is the sole package destination and version-history source;
GitHub Packages is not used. Configure access outside the workflow:

1. Set the GitHub Actions repository variable `AZURE_ARTIFACTS_FEED_URL` to
   the Azure Artifacts NuGet V3 `index.json` URL. The feed used for this demo
   is:

   ```text
   https://pkgs.dev.azure.com/Orrick/38e62495-9b14-4209-a730-b99b507b1768/_packaging/PackageVersioningPOC/nuget/v3/index.json
   ```

2. Create an Azure DevOps PAT for an account that can access the organization
   and feed, with **Packaging: Read, write, & manage** scope. In the feed's
   permissions, grant that identity **Feed Publisher (Contributor)**.
   These permissions are configured externally, not by the workflow.
3. Save the PAT as the GitHub Actions repository secret `AZURE_DEVOPS_TOKEN`.
   The workflow fails if it is missing. Never put the PAT in repository files,
   command arguments, workflow outputs, logs, issues, or PRs.
4. Rotate the PAT before expiry: create a replacement, update the secret,
   verify a workflow run, and revoke the old PAT. Revoke a compromised PAT
   immediately.

The resolver authenticates feed and package-history requests with the PAT;
the publish step passes it to the Azure Artifacts Credential Provider. The
workflow uses `contents: read` and `pull-requests: read` GitHub permissions;
Azure feed access comes from the PAT owner's separately configured rights.
See Microsoft's [GitHub Actions to Azure Artifacts guide](https://learn.microsoft.com/en-us/azure/devops/artifacts/quickstarts/github-actions?view=azure-devops)
and [feed permissions documentation](https://learn.microsoft.com/en-us/azure/devops/artifacts/feeds/feed-permissions?view=azure-devops).

## Subprocess: Troubleshoot or verify locally

Roles: [repository-maintainer, developer-contributor]

1. Inspect the failed Actions step. A `401` usually indicates an invalid,
   expired, or insufficiently scoped PAT; a `403` usually indicates missing
   Azure DevOps organization or feed permission.
2. Check that the feed URL, secret, project-specific control, and exact tag
   commit are correct. Do not print or share the PAT.
3. To run the dependency-free PowerShell resolver tests locally, use:

   ```sh
   pwsh -NoLogo -NoProfile -File tests/test_resolve_package_version.ps1
   ```

The workflow and resolver live in `.github/workflows/publish-nuget.yml` and
`.github/scripts/resolve_package_version.ps1`; project selection and controls
are in `.github/scripts/project_config.ps1`.
