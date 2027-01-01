# templatr

Components: reusable parts of a project, such as an Apple app, a Swift command-line tool, a Vapor server on Fly, or a Supabase database. Each one says how to recognize a project that uses it, what it needs to know about the project, which secrets it needs and where they come from, what to check and set up, and which shared workflows, lanes and Makefile fragments it uses.

Shared lanes and Makefile fragments are here. Reusable GitHub workflows are in [armcknight/workflows](https://github.com/armcknight/workflows), and the components' scaffolds call them.

The `templatr` command, and the `Templatr` library under it, read the components and set projects up with them: see [Setting up a project](#setting-up-a-project). [superlinear](https://github.com/armcknight/superlinear)'s `bootstrap` command uses the library. People can also follow a manifest by hand.

This repository holds no secrets: only their names and where to get them.

## Components

| Component | What it sets up |
| --- | --- |
| [apple-app](components/apple-app) | An app for iOS (with an optional embedded watch app), tvOS, macOS or more than one of them, from one Xcode project in `apple/`, tested on each pull request, with staging builds on demand, and uploaded to TestFlight by hand with `make apple <platform> deploy-beta`. |
| [base](components/base) | The root files that every project has with its other components: the Makefile that includes each component's targets, and the README.md that links to each component's README. |
| [github-repo](components/github-repo) | A repository on GitHub whose pull requests are squashed when they merge, with their branches deleted, and whose default branch cannot be deleted or force-pushed except by the owner. |
| [mcknight-io-listing](components/mcknight-io-listing) | A project listed on mcknight.io's projects page, which asks the site to refresh when it releases or merges to its default branch, with the `SITE_DISPATCH_TOKEN` secret and `secrets: inherit` on each job that calls armcknight/workflows. It is opt-in: add `[components.mcknight-io-listing]` to `.templatr.toml` by hand. |
| [linear-workspace](components/linear-workspace) | A Linear workspace that superlinear works from: each team has an In Review state after In Progress, a Todo state, Triage, and superlinear's labels; the owner has a "superlinear proposals" view in their favorites; and no onboarding issue is open. See [The linear-workspace component](#the-linear-workspace-component). |
| [vapor-fly](components/vapor-fly) | A Swift server in `server/`, built with Vapor and run on Fly.io, built and tested on Linux on each pull request, and deployed by the owner, by hand with `make server deploy` or on a merge. |
| [supabase](components/supabase) | A Postgres database on Supabase for a Vapor server on Fly.io, with its files in `supabase/`, local and test databases, Supabase's root CA in the server's image, a local and remote parity check, and migrations with the Supabase CLI before each deploy or with Fluent when the server starts. |
| [swift-cli](components/swift-cli) | A command line tool built with the Swift Package Manager, whose package is at the root and whose `component.mk`, `README.md` and `Brewfile` are in `cli/`: a version that `make cli patch` bumps with vrsn and that `make cli install` builds with its commit in `--version`, a Keep a Changelog `CHANGELOG.md`, CI on each pull request, and a release on each version tag that `make cli deploy` pushes, as a Homebrew cask in armcknight/homebrew-tools, signed and notarized, or as a GitHub release. |
| [static-site](components/static-site) | A static website in `site/`, built with Jekyll, Hugo, Vite or nothing, served from a private S3 bucket through CloudFront with its own certificate and DNS records, which one CloudFormation stack owns, and deployed by the owner with `make site deploy`, which records the commit that is live in `site/DEPLOYED` and on the site. Its `site/README.md` has the checklist of what a site needs before and after it is deployed. One site for each repository. |

## Layout

```
components/<name>/component.toml   the manifest
components/<name>/scaffold/        files copied into a project, at the paths they have there, and kept in step
components/<name>/CLAUDE.md        conventions for agents, included by projects
components/<name>/bin/             scripts the manifest's steps run
components/apple-app/match-certificates/  the Swift package that bin/list-match-certificates builds and runs
components/apple-app/xcodegen/     the templates of the files that bin/new-xcodegen-spec writes
components/vapor-fly/package/      the templates of the files that bin/new-vapor-package writes
components/supabase/files/         the template of the config.toml that bin/new-supabase-config writes
components/static-site/cloudformation/  the stacks that host a site and redirect old domains to it, with their functions
.github/workflows/ci.yml           this repository's own CI
fastlane/                          shared lanes, imported with import_from_git
make/                              Makefile fragments
schema/component.schema.json       the manifest's JSON Schema, for editors
schema/check-report.schema.json    the format of `templatr check --json`
Package.swift                      the libraries and the commands
Makefile                           the templatr command's builds and releases
CHANGELOG.md                       the templatr command's changes
Sources/ComponentManifest/         the manifest's types and the checks
Sources/validate-components/       the validator command
Sources/Templatr/                  the library that sets projects up
Sources/TemplatrCLI/               the templatr command
Tests/ComponentManifestTests/      the validator's tests
Tests/TemplatrTests/               the Templatr library's tests
```

## Releases

The templates — the components, the `make/*.mk` fragments and the shared Fastfile — have releases with three-part tags: `v1.0.0`, `v1.1.0`, `v2.0.0`. Their version is in [components/VERSION](components/VERSION) and their changes are in [components/CHANGELOG.md](components/CHANGELOG.md). Each release also moves the alias of its major version, `v1` or `v2`, to it, and projects pin the alias — in `import_from_git(branch: "v1")`, `TEMPLATES_TAG = v1` and `.templatr.toml` — never a full tag or `main`. The workflows from armcknight/workflows are called the same way, at their major alias, such as `@4`, never `@main`.

A compatible change, such as a fixed lane or a new optional input, is a minor or patch release, and reaches every project pinned to its alias on that project's next `make templates-update` or fastlane run. A change that a project must act on, such as a renamed input, a new required secret or a lane that behaves differently, is a new major version; moving a project from `v1` to `v2` is a change in that project, and `templatr check` reports each component that is pinned to an older major than the newest alias. It also reports each component whose templates are behind the release its alias points at, after a release of any level: see [`templatr check`](#templatr-check-repository---json---private).

* `make templates-patch`, `make templates-minor` or `make templates-major` bumps `components/VERSION` and commits it.
* `make templates-deploy` moves the `[Unreleased]` section of `components/CHANGELOG.md` into a section for the version, commits, tags the commit with the version and a `v`, such as `v1.1.0`, and pushes. [release.yml](.github/workflows/release.yml) then calls armcknight/workflows' [github-release.yml](https://github.com/armcknight/workflows/blob/main/.github/workflows/github-release.yml), which makes the GitHub release from that section, moves the alias `v1` to the tag when the tag is on `main` and is the newest of its major, and asks mcknight.io to refresh its projects page when the `SITE_DISPATCH_TOKEN` secret is set.
* `make templates-deploy-beta` does the same for a release candidate, such as `v1.1.0-RC1`, which is a prerelease and does not move the alias. Pin one project to it, with `TEMPLATES_TAG` and `import_from_git`, to try a lane or a fragment before every project gets it.

The `templatr` command has releases of its own, with three-part tags without the `v`, such as `0.1.0`, and its changes are in [CHANGELOG.md](CHANGELOG.md). Its targets come from the swift-cli component, with which this repository is bootstrapped: `make cli patch`, `make cli minor` or `make cli major` bumps the version in `Sources/TemplatrCLI/Version.swift` and commits it. `make cli deploy` moves the changelog's `[Unreleased]` section into a section for the version, tags the commit, pushes, and makes a GitHub release; `make cli deploy-beta` does the same for a release candidate, such as `0.1.0-RC1`. The tag starts [release.yml](.github/workflows/release.yml), which builds, signs and notarizes the binary and ships it to the templatr cask in armcknight/homebrew-tools. A component is never pinned to one of these tags, as `templatr` reads only the `v*` tags.

`make help` lists both families of targets. vrsn and prepare-release come from the armcknight/tools cask.

## Shared pieces

| Piece | Kind | Used by | What it does |
| --- | --- | --- | --- |
| [components/base/scaffold/Brewfile](components/base/scaffold/Brewfile) | brewfile | base | The repository's tools that are not one component's, which `make init` installs before each component's Brewfile: gh. |
| [fastlane/Fastfile](fastlane/Fastfile) | fastlane | apple-app | The `test` and `beta` lanes for `ios`, `tvos` and `mac`, and the `stage` lane for `ios`. |
| [armcknight/workflows: ios-ci.yml](https://github.com/armcknight/workflows/blob/4/.github/workflows/ios-ci.yml) | workflow | apple-app | Runs the `test` lane on each pull request, and on a `/build-staging` comment the `stage` lane, with an install link. |
| [armcknight/workflows: ota-refresh.yml](https://github.com/armcknight/workflows/blob/4/.github/workflows/ota-refresh.yml) | workflow | apple-app | Signs a staging build's install link again on a `/refresh-staging` comment, and asks for a new build when the old one is gone. |
| [armcknight/workflows: ota-cleanup.yml](https://github.com/armcknight/workflows/blob/4/.github/workflows/ota-cleanup.yml) | workflow | apple-app | Deletes a pull request's staging builds when it closes. |
| [make/apple-app.mk](make/apple-app.mk) | make | apple-app | The `apple-app-init` target, `apple-app-test` and `apple-app-deploy-beta` for every platform, `apple-app-<platform>-test` and `apple-app-<platform>-deploy-beta` for each, `apple-app-ios-stage`, and `apple-app-patch`, `apple-app-minor` and `apple-app-major`, which `apple/component.mk` runs as `make apple <command>` and `make apple <platform> <command>`. |
| [components/apple-app/scaffold/apple/Brewfile](components/apple-app/scaffold/apple/Brewfile) | brewfile | apple-app | The tools the lanes use. |
| [components/apple-app/bin/check-app-store-connect](components/apple-app/bin/check-app-store-connect) | script | apple-app | Checks the app record and its tester group in App Store Connect. |
| [components/apple-app/bin/list-match-certificates](components/apple-app/bin/list-match-certificates) | script | apple-app | Lists the certificates and profiles in the fastlane match repository, with their expiry dates. It builds and runs the `list-match-certificates` command of the Swift package in [components/apple-app/match-certificates](components/apple-app/match-certificates), so its first run takes longer. |
| [components/apple-app/bin/new-xcodegen-spec](components/apple-app/bin/new-xcodegen-spec) | script | apple-app | Writes a new app's XcodeGen spec, `apple/project.yml`, for its `xcode-project` step: an app target and a test target that build for each platform in the `platforms` input (`ios` is iOS, `tvos` tvOS and `mac` macOS in XcodeGen's `supportedDestinations`), with the xcconfig, a SwiftUI app and a test that it needs. It fills in the templates in [components/apple-app/xcodegen](components/apple-app/xcodegen). An app that has an Xcode project, a workspace, a spec or a Tuist manifest already passes the step's check, and nothing is written. |
| [components/apple-app/bin/check-shared-lanes](components/apple-app/bin/check-shared-lanes) | script | apple-app | Checks that `fastlane/Fastfile` uses the shared lanes. |
| [armcknight/workflows: vapor-ci.yml](https://github.com/armcknight/workflows/blob/4/.github/workflows/vapor-ci.yml) | workflow | vapor-fly | Builds and tests the package on Linux in the swift image on each pull request. It does not build the Docker image: a deploy builds it on Fly's builder. |
| [armcknight/workflows: fly-deploy.yml](https://github.com/armcknight/workflows/blob/4/.github/workflows/fly-deploy.yml) | workflow | vapor-fly | Deploys the default branch's tip to Fly with its `GIT_SHA`, by hand or on a merge, then waits for the health check to answer. |
| [make/vapor-fly.mk](make/vapor-fly.mk) | make | vapor-fly | The `vapor-fly-init`, `vapor-fly-build`, `vapor-fly-serve`, `vapor-fly-serve-docker`, `vapor-fly-deploy` and `vapor-fly-status` targets, which `server/component.mk` runs as `make server <command>`. |
| [components/vapor-fly/scaffold/server/Brewfile](components/vapor-fly/scaffold/server/Brewfile) | brewfile | vapor-fly | The tools the Makefile targets use. |
| [components/vapor-fly/bin/check-fly-config](components/vapor-fly/bin/check-fly-config) | script | vapor-fly | Checks that `fly.toml` names the app, forces HTTPS, scales to zero and has the health check. |
| [components/vapor-fly/bin/new-vapor-package](components/vapor-fly/bin/new-vapor-package) | script | vapor-fly | Writes a new server's Swift package in `server/` for its `swift-package` step: `Package.swift`, with the `product` input as its executable product and Vapor, the `App` target with the health check at `health_check_path`, which answers with `GIT_SHA`, and a test of it, then resolves `Package.resolved`. It fills in the templates in [components/vapor-fly/package](components/vapor-fly/package). A server that has a `Package.swift` already passes the step's check, and nothing is written. |
| [components/vapor-fly/bin/check-fly-secrets](components/vapor-fly/bin/check-fly-secrets) | script | vapor-fly, supabase | Checks that the Fly app has each runtime secret, by name. |
| [armcknight/workflows: swift-package-ci.yml](https://github.com/armcknight/workflows/blob/4/.github/workflows/swift-package-ci.yml) | workflow | swift-cli | Builds and tests the package on macOS on each pull request. |
| [armcknight/workflows: swiftpm-cask-release.yml](https://github.com/armcknight/workflows/blob/4/.github/workflows/swiftpm-cask-release.yml) | workflow | swift-cli | On a version tag, builds the binaries, checks the tag against the version, signs and notarizes them, and ships them to the cask in armcknight/homebrew-tools. |
| [armcknight/workflows: github-release.yml](https://github.com/armcknight/workflows/blob/4/.github/workflows/github-release.yml) | workflow | swift-cli | On a version tag, makes the GitHub release from the version's `CHANGELOG.md` section, for a tool that is not a cask. |
| [make/swift-cli.mk](make/swift-cli.mk) | make | swift-cli | The `swift-cli-init`, `swift-cli-build`, `swift-cli-test`, `swift-cli-install`, `swift-cli-uninstall`, `swift-cli-patch`, `swift-cli-minor`, `swift-cli-major`, `swift-cli-deploy` and `swift-cli-deploy-beta` targets, which `cli/component.mk` runs as `make cli <command>`. |
| [components/swift-cli/scaffold/cli/Brewfile](components/swift-cli/scaffold/cli/Brewfile) | brewfile | swift-cli | The tools the Makefile targets use: vrsn and prepare-release. |
| [components/swift-cli/bin/swift-cli-package](components/swift-cli/bin/swift-cli-package) | script | swift-cli | Reads the tool's executables, version file, version key and cask from `Package.swift`, `Sources/` and the workflows, for the component's inputs. |
| [components/swift-cli/bin/new-version-files](components/swift-cli/bin/new-version-files) | script | swift-cli | Writes a new tool's `Version.swift`, with 0.1.0, and `BuildMetadata.swift`, with `fullVersion`, and gitignores the build metadata that `make cli install` writes, for its `version` step. A tool with a version file keeps it, and nothing is written. |
| [components/swift-cli/bin/new-release-workflow](components/swift-cli/bin/new-release-workflow) | script | swift-cli | Writes `.github/workflows/swift-cli-release.yml`, which calls `swiftpm-cask-release.yml` for a cask or `github-release.yml` for a GitHub release. |
| [components/swift-cli/files/CHANGELOG.md](components/swift-cli/files/CHANGELOG.md) | template | swift-cli | A new tool's `CHANGELOG.md`, in Keep a Changelog form. |
| [make/supabase.mk](make/supabase.mk) | make | supabase | The `supabase-init`, `supabase-db-init`, `supabase-db-reset`, `supabase-db-migrate`, `supabase-db-test-start`, `supabase-db-test-stop`, `supabase-db-status`, `supabase-status-diff` and `supabase-refresh-ca` targets, which `supabase/component.mk` runs as `make local-db tools`, `make local-db <command>`, `make server status-diff` and `make server refresh-ca`. |
| [components/supabase/scaffold/supabase/Brewfile](components/supabase/scaffold/supabase/Brewfile) | brewfile | supabase | The tools the Makefile targets and the tools step use: the Supabase CLI, Postgres at `pg_version`, OpenSSL 3 and jq. |
| [components/supabase/bin/check-supabase-project](components/supabase/bin/check-supabase-project) | script | supabase | Checks that the Supabase CLI can see the project. |
| [components/supabase/bin/create-supabase-project](components/supabase/bin/create-supabase-project) | script | supabase | Makes the Supabase project, unless the CLI can see one with its name, and writes its reference ID to `supabase/.temp/project-ref`. |
| [components/supabase/bin/new-supabase-config](components/supabase/bin/new-supabase-config) | script | supabase | Writes a new database's Supabase CLI project in `supabase/` for its `cli-project` step, in the cli style: `config.toml`, from [components/supabase/files/config.toml](components/supabase/files/config.toml), with the local stack named from `project_name` and Postgres at `pg_version`, and an empty `migrations/`. It never changes a file that exists. |
| [components/supabase/bin/supabase-ca](components/supabase/bin/supabase-ca) | script | supabase | Downloads the database's root CA certificate and verifies the database's TLS certificate against it. |
| [components/supabase/bin/db-snapshot](components/supabase/bin/db-snapshot) | script | supabase | Writes a database's tables, columns, row counts and applied migrations as JSON. |
| [components/supabase/bin/db-snapshot-diff](components/supabase/bin/db-snapshot-diff) | script | supabase | Compares two snapshots, and exits 1 when the databases differ. |
| [components/github-repo/bin/check-merge-options](components/github-repo/bin/check-merge-options) | script | github-repo | Checks that pull requests merge only by squashing, titled with the pull request's title, that GitHub offers to update their branches, and that it deletes them after a merge. |
| [components/github-repo/bin/set-merge-options](components/github-repo/bin/set-merge-options) | script | github-repo | Sets the merge options that check-merge-options checks, then waits until GitHub's API shows them. |
| [components/github-repo/bin/check-rulesets-available](components/github-repo/bin/check-rulesets-available) | script | github-repo | Checks that GitHub offers rulesets for the repository, which it does not for a private repository on the free plan. |
| [components/github-repo/bin/check-default-branch-protection](components/github-repo/bin/check-default-branch-protection) | script | github-repo | Checks that a ruleset that the owner can bypass stops the default branch from being deleted or force-pushed, when GitHub offers rulesets for the repository. |
| [components/github-repo/bin/protect-default-branch](components/github-repo/bin/protect-default-branch) | script | github-repo | Makes or updates the `Default branch` ruleset, which stops the default branch from being deleted or force-pushed, with a bypass for the repository's admins. |
| [make/static-site.mk](make/static-site.mk) | make | static-site | The `static-site-init`, `static-site-build`, `static-site-serve`, `static-site-endserve`, `static-site-deploy`, `static-site-bust-cache`, `static-site-invalidations`, `static-site-stack` and `static-site-status` targets, which `site/component.mk` runs as `make site <command>`. |
| [components/static-site/scaffold/site/Brewfile](components/static-site/scaffold/site/Brewfile) | brewfile | static-site | The tools the Makefile targets use. |
| [components/static-site/cloudformation/site.yml](components/static-site/cloudformation/site.yml) | template | static-site | The CloudFormation stack that hosts a site: a private S3 bucket that only the distribution reads, an ACM certificate validated through the hosted zone, a CloudFront distribution with the managed security headers, a 404 page and the viewer-request function, and the A and AAAA records. `templatr check` compares the stack with it. |
| [components/static-site/cloudformation/viewer-request.js](components/static-site/cloudformation/viewer-request.js) | template | static-site | The distribution's viewer-request function: a directory's address with a slash gets its `index.html`, one without redirects to the one with, and `www.<domain>` redirects to the domain. |
| [components/static-site/cloudformation/redirect.yml](components/static-site/cloudformation/redirect.yml) | template | static-site | The stack for a domain in `redirect_from`: a certificate for the domain and its www, a distribution whose function answers every request with a permanent redirect to the same path on the site, and the A and AAAA records. It has no bucket. |
| [components/static-site/cloudformation/redirect.js](components/static-site/cloudformation/redirect.js) | template | static-site | The redirect distribution's viewer-request function: a permanent redirect of every request to the same path on the site, with the query string kept. |
| [components/static-site/bin/site-template](components/static-site/bin/site-template) | script | static-site | Prints `site.yml` or `redirect.yml` with its function in place of the `@FUNCTION` marker line: the template that `deploy-stack` deploys and `check-stack` compares with. |
| [components/static-site/bin/site-zone](components/static-site/bin/site-zone) | script | static-site | Prints the ID of the Route 53 hosted zone that has the domain, or its nearest parent. |
| [components/static-site/bin/check-stack](components/static-site/bin/check-stack) | script | static-site | Checks that a site or redirect stack of a domain is complete, was made from its template, and has the parameters given. |
| [components/static-site/bin/deploy-stack](components/static-site/bin/deploy-stack) | script | static-site | Makes or updates a site or redirect stack of a domain from its template, in us-east-1, with the domain's hosted zone, and prints its outputs. The first run waits for the certificate and the distribution. |
| [components/static-site/bin/check-redirect-stacks](components/static-site/bin/check-redirect-stacks) | script | static-site | Checks each `redirect_from` domain's stack with `check-stack`. |
| [components/static-site/bin/deploy-redirect-stacks](components/static-site/bin/deploy-redirect-stacks) | script | static-site | Makes or updates each `redirect_from` domain's stack with `deploy-stack`. |
| [components/static-site/bin/check-site-answers](components/static-site/bin/check-site-answers) | script | static-site | Checks that the site answers over HTTPS, that HTTP redirects to it, that a page that does not exist is a 404, that www redirects when it is served, and that each `redirect_from` domain redirects to the site. |
| [components/static-site/bin/deploy-site](components/static-site/bin/deploy-site) | script | static-site | Uploads the built site to the stack's bucket, with immutable caching for content-hashed directories and `no-cache` for the rest, clears CloudFront, then writes and commits the `DEPLOYED` stamp as `deploy(<name>): <commit>`. It refuses a working tree with uncommitted changes, and a failed upload never stamps. |
| [components/static-site/bin/serve-site.py](components/static-site/bin/serve-site.py) | script | static-site | Serves the built site on localhost as the distribution does: directory indexes, and `404.html` with a 404 status for a page that does not exist. |
| [components/mcknight-io-listing/bin/check-secrets-inherit](components/mcknight-io-listing/bin/check-secrets-inherit) | script | mcknight-io-listing | Checks that each job that calls a workflow in armcknight/workflows passes its secrets, with `secrets: inherit`, so that the shared workflows' notify step gets `SITE_DISPATCH_TOKEN`; and that at least one job calls one. |
| [components/linear-workspace/bin/linear-workspace](components/linear-workspace/bin/linear-workspace) | script | linear-workspace | Checks, and sets up, the Linear workspace's teams' states, Triage and labels, the proposals view, the onboarding issues and the initiatives, with Linear's API. |

## The linear-workspace component

Its steps check, and `bootstrap` sets up, the Linear workspace that superlinear works from. They run like any other component's steps, and their results are in the same report.

It is detected by an `.envrc` (or `.envrc.example`) that sets `LINEAR_API_KEY` or `LINCTL_API_KEY`. A project without one can add `linear-workspace` to `.templatr.toml` by hand. Its input `linear_teams` has the keys of the teams to check, separated by spaces, such as `STA`; empty, the default, means every team in the workspace. superlinear gives the teams of its `teamIds`. Set `linear_initiatives` to `true` when the project's spec should be under an initiative. `linear_workspace` is the workspace's URL key, the path after `linear.app/`: the script reads it from the API with `print workspace`, when the key is in the environment, and `bootstrap` links the workspace from the README's "Further reading".

| Step | Check | Fix |
| --- | --- | --- |
| `linear-key` | `LINEAR_API_KEY`, else `LINCTL_API_KEY`, is set, Linear accepts it, and its user is an admin of the workspace or of each team, which the fixes need. | Human: make a personal API key in Linear's settings, as the workspace's owner, and export it in the project's `.envrc`. |
| `envrc-ignored` | An `.envrc` that holds a key is ignored by git. | Adds `.envrc` to `.gitignore`. |
| `in-review-state` | Each team has an "In Review" state of type `started`, after "In Progress": superlinear sets it after it opens a pull request. | Makes the state, or moves it, after the team's last `started` state and before its first `completed` one. |
| `todo-state` | Each team has a state of type `unstarted`, which superlinear's `ready` mode starts from. | Human. |
| `triage` | Triage is on in each team: superlinear puts its proposals there. | Turns it on. |
| `labels` | Each team has the labels `Needs human`, `superlinear`, `superlinear: proposed`, `superlinear: spec` and `superlinear: hands off`, as team or workspace labels. | Makes the missing ones as team labels. |
| `proposals-view` | A custom view named "superlinear proposals" shows the open issues labeled `superlinear: proposed`, and is in the key's user's favorites. superlinear's comments are written with the owner's own key, so they do not reach the owner's inbox; this view is where pending proposals are found. | Makes the view, or corrects its filter, and adds it to the favorites. |
| `onboarding-issues` | None of the issues Linear makes in a new workspace ("Get familiar with Linear", "Set up your teams", "Connect your tools", "Import your data") is open: in `ready` mode, superlinear would start agents on them. | Cancels the open issues with exactly those titles. |
| `initiatives` | Only when `linear_initiatives` is `true`: the workspace has an initiative. The API cannot tell whether initiatives are on, but there are initiatives only when they are. | Human: turn initiatives on in the workspace's settings. The API cannot. |

The steps read the key from their environment: `LINEAR_API_KEY`, else `LINCTL_API_KEY`. A project's `.envrc` already exports `LINCTL_API_KEY` for `linctl`, and direnv loads it in the shell; a script runs `direnv exec <repository> swift run templatr check <repository>`. superlinear's daemon has no `.envrc`, so it gives each workspace's key from its own config to the steps, with `Services.system(environment:)`.

The script calls Linear's GraphQL API with `curl`, and reads its JSON with JavaScript for Automation, which every Mac has; the steps that use it run only on macOS. It never prints the key, and gives it to `curl` in a header file that only the user can read, never on a command line. Each fix is safe to run again.

## The manifest

`component.toml` has these parts. The `ComponentManifest` library's types, in [Sources/ComponentManifest/Manifest.swift](Sources/ComponentManifest/Manifest.swift), are the format. [schema/component.schema.json](schema/component.schema.json) says the same for editors, and a test keeps the two the same.

### `name`, `description`

The component's name, which is also its directory's name, and one sentence about what it sets up.

### `directory`, `blurb`, `base`

`directory` is the project's subdirectory that the component's files are in, such as `server` for vapor-fly and `apple` for apple-app. It names the part's role, not its framework or how it is deployed, so that it stays right when those change, and so that a second app can have its own, such as `android`. A component has its own directory also when a project has no other component. A tool that does not run in its directory can leave its files where it needs them: [swift-cli](components/swift-cli)'s Swift package is at the root, where SwiftPM tools and the shared workflows expect it, and only its `component.mk`, `README.md` and `Brewfile` are in `cli/`. Its `detect` and `infer` rules read files in it, but for those with `root = true`, and its steps run in it.

`blurb` is a summary of the component's part of the project, with placeholders. `templatr bootstrap` writes it in the root README.md, with a link to the README.md in `directory`.

A component with `base = true` comes with every other component, so it has no `detect` and no `directory`: [base](components/base) has the root Makefile and README.md. There is at most one.

### Project layout

Each component's scaffold has the files at the paths they have in the project: under its `directory`, such as `scaffold/server/fly.toml`, with its own `README.md`, `.gitignore` and `Brewfile` there, and its workflows in `scaffold/.github/workflows/`, each named with the component's name first, such as `vapor-fly-ci.yml`, because GitHub reads workflows only there. The tools run in the directory, or are told where it is: `fly deploy server`, `docker compose --file server/docker-compose.yml`, `cd apple && bundle exec fastlane`, and the shared workflows' `working-directory` input. No two components have a file at the same path.

The root Makefile, from the base component, has `TEMPLATES_TAG`, the rule that downloads the Makefile fragments, `help`, `templates-update` and `init`, and includes every `*/component.mk`. Each component's `component.mk` sets its values, adds its namespace to `NAMESPACES`, its fragment to `TEMPLATES_FRAGMENTS` and the target that installs its tools to `INITS`, includes the fragment, and maps `make <namespace> <command>` to the fragment's targets, such as `make server deploy` to `vapor-fly-deploy`. `make init` installs the root Brewfile, from the base scaffold, and then runs each target in `INITS`, such as `server-init`, which trusts the component's taps and installs its directory's Brewfile. A component with a directory keeps its tools in that Brewfile; a tool that is the repository's, such as gh, is in the root one.

### `detect`

How to know that a repository uses the component, from its files only. Each rule is a `glob`, relative to the component's `directory`, or to the repository root when it has none (`**` matches any number of directories), with an optional `contains`: a regular expression that the contents of at least one matching file must match. The component is detected when every rule in `all` matches, if `any` has rules at least one of them does, and no rule in `none` does.

```toml
[detect]
all = [
  { glob = "fly.toml" },
  { glob = "Package.swift", contains = "github\\.com/vapor/vapor" },
]
```

`none` has the files of a repository of another kind, so that it is not taken for one that uses the component: [swift-cli](components/swift-cli) is a `Package.swift` with an executable target, but not one next to an Xcode project or an XcodeGen spec, which is an app's, or one that depends on Vapor, which is a server's. `none` alone is not enough: `all` or `any` is required.

A rule with `root = true` reads from the repository root instead, so that a component can be detected from another part of the project before its own directory exists, such as a database from the server's `Package.swift`. `root` is only for a component with a `directory`; the validator rejects it otherwise.

```toml
[detect]
any = [
  { glob = "component.mk" },
  { glob = "server/Package.swift", contains = "fluent-postgres-driver", root = true },
]
```

### `inputs`

Values that differ for each project, such as the bundle ID or the team ID. Each has a `name`, a `description`, an `example`, an optional `default`, and `infer`: where to read the value in the repository, tried in order.

An input whose value a step makes, such as the ID of a project that the step's fix makes, has `madeBy`: that step's id. It is never asked for and not reported as missing. When its infer rules find nothing, the step runs, and after its fix works, bootstrap infers the input again, records it, and runs the later steps that need it. The step must have a command fix, and the input `infer` rules.

| `from` | Reads |
| --- | --- |
| `build-setting` | `key` from `xcodebuild -showBuildSettings` for the project's scheme, in the Release configuration when the project has one. With `separator`, the setting is a list separated by white space, such as `SUPPORTED_PLATFORMS`: `map` replaces each word, a value already in the list is dropped, and the values are joined with `separator`. |
| `fastlane-config` | The first argument of the call `key` in `file`, such as `team_id("…")` in `fastlane/Appfile`. An array's values are joined with commas. |
| `toml` | The dotted `key` in the TOML `file`, such as `app` in `fly.toml`. |
| `yaml` | The dotted `key` in the YAML `file`, such as `global_secrets` in `.arkana.yml`. A list's values are joined with `separator`, a comma by default. |
| `glob` | The path of the first file that matches `glob` and, with `contains`, whose contents match that regular expression; with `stem = true`, that file's name without its directory and extension; with `exists = true`, `true` or `false`. |
| `regex` | The first capture group of `pattern` in the first file that matches `glob`. |
| `command` | What the shell command `command` prints, trimmed, when it exits 0 and prints something, for a value that is not in a file, such as one a service's API gives. It runs in the component's `directory`, with the `templates` and `templates.tag` placeholders filled in, and no input, as none is known yet. The linear-workspace component's `linear_workspace` runs its script with `print workspace`. |

Any rule can have `map`, which replaces the value found with the value of its key, such as `{ iphoneos = "ios" }`. A rule that reads a file or runs a command, every source but `build-setting`, can have `root = true`, as a `detect` rule can, to read its `file` or `glob` from the repository root instead of the component's `directory`, or run there, such as `{ from = "toml", file = "server/fly.toml", key = "app", root = true }`. An input with no `infer`, or whose value is not found and has no `default`, is asked for one time.

### `secrets`

Secrets, by name. Each has a `description`, a `source` — `keychain:<item>`, `1password:op://<vault>/<item>/<field>`, or `generate:<kind>`, where `<kind>` is `ssh-key`, `password` or `hex32` — and a `scope`: `team` (one value for every project), `app` or `repo`, each set as a GitHub Actions secret; or `local`, a value kept only in the owner's Keychain for commands run on their Mac, such as `make deploy-beta`, and never set as a GitHub secret. A `local` secret's source is a Keychain item. A source can name an input, such as `keychain:templatr.fly.{{inputs.fly_app}}.deploy-token` for a value that each app has. `human` is a step a person must do to get the value, with `twoFactor = true` when it needs a two-factor prompt. `rotateEvery`, such as `90d` or `1y`, is how often to make a new value. `when`, such as `{ input = "migration_style", equals = "cli" }`, is the input value that the component needs the secret for: with another value, the secret is not read, set, reported or listed in the README. Without `when`, the component always needs it.

### `steps`

Ordered. Each has an `id`, a `description`, a `check` — a shell command, run in the component's `directory`, or at the repository root when it has none, that exits 0 when the step is done — and a `fix`: a shell command, or `{ human = { text = "…" } }`, which becomes a Needs human issue. `scope = "app"` marks a step done one time for each app. `when`, as for a secret, is the input value that the step applies for: with another value, it does not run and is not listed in the README.

A fix's output is shown only when the step still fails after it. To tell the owner something when it works, such as the ID of what it made, a fix writes lines to the file named in `TEMPLATR_NOTES`: `templatr bootstrap` prints them under the step's "Fixed" line.

The commands of the steps and `certificates` get the component's `local` secrets that are in the Keychain in their environment, by name, such as `ASC_KEY_ID`. A variable that the environment already has, such as one from `.envrc`, keeps its value.

### `shared`

The reusable pieces that the component uses: `kind` (`workflow`, `fastlane`, `make`, `brewfile`, `script` or `template`, such as a CloudFormation template), `path`, `version` and a `description`. A piece in another repository has `repo`, such as `armcknight/workflows`, and its `version` is the tag projects call it at, such as `4`; the validator does not look for its path here. For a piece in this repository, `version` is the tag that has it in its current form, such as `v1`. This README links to each piece: one in another repository at `https://github.com/<repo>/blob/<version>/<path>`.

### `docs`

Sections of the superlinear guide that explain the component, each with a `title` and an `anchor` listed in its [Anchors](https://github.com/armcknight/superlinear/blob/main/docs/anchors.md) page, as `<page>.md#<id>`, such as `builds.md#testflight`.

### `links`

Optional. Links to the project's own pages for the component, each with a `title` and a `url`, which `bootstrap` writes under "Further reading" in the root README's section, after the guide's links. The URL can have placeholders, such as `https://linear.app/{{inputs.linear_workspace}}`; a link whose input has no value, or an empty one, is left out.

### `certificates`

Optional. Signing certificates, provisioning profiles and other files that stop working on a date. Each has an `id`, a `description`, a `list` command — a shell command, run in the component's `directory`, or at the repository root when it has none, that prints one line for each certificate: its expiry as an ISO 8601 date and time, such as `2027-03-01T12:00:00Z`, a tab, and its name — and `renew`, the human step to replace one, as `{ text = "…", twoFactor = true }`. `templatr check` reports each one that expires within 30 days, or has expired, with the `renew` text. A `list` command that exits with a status other than 0, or prints a line in another form, is reported as an error. The `apple-app` component lists the certificates and profiles in the fastlane match repository with [components/apple-app/bin/list-match-certificates](components/apple-app/bin/list-match-certificates), which runs the Swift package in [components/apple-app/match-certificates](components/apple-app/match-certificates). It decrypts them in memory with `MATCH_PASSWORD`.

```toml
[[certificates]]
id = "match"
description = "The signing certificates and provisioning profiles in the fastlane match repository."
list = "{{templates}}/components/apple-app/bin/list-match-certificates {{inputs.match_git_url}} {{inputs.app_identifiers}}"
renew = { text = "Renew them with match.", twoFactor = true }
```

### Placeholders

Scaffold files, step commands, certificates' `list` commands, secrets' sources, human texts and blurbs can contain:

* `{{inputs.<name>}}`: an input's value. In `check`, `fix` and `list` commands, the value is quoted for the shell.
* `{{inputs.<name>.compact}}`: the value without white space, for a name people see, such as `Bae Today`, where a file or an identifier needs `BaeToday`.
* `{{templates}}`: the path of a checkout of this repository at the project's tag, for the scripts in `components/<name>/bin/`.
* `{{templates.tag}}`: the project's tag, such as `v1`.

GitHub Actions expressions, `${{ … }}`, are not placeholders.

## The root README

The base component's `scaffold/README.md`, the project's root README.md, has a section between these markers:

```
<!-- templatr:begin swift-cli -->
[cli/](cli/README.md): The command line tool, `templatr`. `make cli install` builds it with its commit in `--version`, `make cli test` runs its tests, and the owner releases it with `make cli patch` and `make cli deploy`.
<!-- templatr:end -->

<!-- templatr:begin how-this-is-built -->
<!-- templatr bootstrap writes this section from the components' manifests. Do not edit it. -->
## How this project is built

This project uses these components from [armcknight/templatr](https://github.com/armcknight/templatr):

* [base](https://github.com/armcknight/templatr/tree/v3/components/base) at `v3`: The project's root files, which every project has with its other components: the Makefile that includes each component's targets, and the README.md that links to each component's README.
* [github-repo](https://github.com/armcknight/templatr/tree/v3/components/github-repo) at `v3`: A repository on GitHub whose pull requests are squashed when they merge, and whose default branch cannot be deleted or force-pushed except by the owner.
* [linear-workspace](https://github.com/armcknight/templatr/tree/v3/components/linear-workspace) at `v3`: A Linear workspace that superlinear works from: each team has an In Review state, a Todo state, Triage and superlinear's labels, the owner has a view of the pending proposals, and no onboarding issue is open.
* [swift-cli](https://github.com/armcknight/templatr/tree/v3/components/swift-cli) at `v3`, in `cli/`: A command line tool built with the Swift Package Manager: a version that vrsn bumps and that a local build prints with its commit, a Keep a Changelog CHANGELOG.md, CI on each pull request, and a release on each version tag, as a Homebrew cask in armcknight/homebrew-tools or as a GitHub release.

### Shared pieces

* [components/github-repo/bin/check-merge-options](https://github.com/armcknight/templatr/blob/v3/components/github-repo/bin/check-merge-options), script: Checks that pull requests merge only by squashing, titled with the pull request's title, that branches can be updated, and that they are deleted after a merge.
* [components/github-repo/bin/check-rulesets-available](https://github.com/armcknight/templatr/blob/v3/components/github-repo/bin/check-rulesets-available), script: Checks that GitHub offers rulesets for the repository, which it does not for a private repository on the free plan.
* [components/github-repo/bin/check-default-branch-protection](https://github.com/armcknight/templatr/blob/v3/components/github-repo/bin/check-default-branch-protection), script: Checks that a ruleset that the owner can bypass stops the default branch from being deleted or force-pushed, when GitHub offers rulesets for the repository.
* [components/github-repo/bin/protect-default-branch](https://github.com/armcknight/templatr/blob/v3/components/github-repo/bin/protect-default-branch), script: Makes or updates the Default branch ruleset, which stops the default branch from being deleted or force-pushed, with a bypass for the repository's admins.
* [components/linear-workspace/bin/linear-workspace](https://github.com/armcknight/templatr/blob/v3/components/linear-workspace/bin/linear-workspace), script: Checks, and sets up, a Linear workspace's teams' states, Triage and labels, the superlinear proposals view, the onboarding issues and the initiatives, with Linear's API and a key from the environment, and prints the workspace's URL key.
* [armcknight/workflows: .github/workflows/swift-package-ci.yml](https://github.com/armcknight/workflows/blob/4/.github/workflows/swift-package-ci.yml), workflow: Builds and tests the package on macOS on each pull request.
* [armcknight/workflows: .github/workflows/swiftpm-cask-release.yml](https://github.com/armcknight/workflows/blob/4/.github/workflows/swiftpm-cask-release.yml), workflow: On a version tag, builds the binaries, checks the tag against the version, signs and notarizes them, and ships them to the cask in armcknight/homebrew-tools.
* [armcknight/workflows: .github/workflows/github-release.yml](https://github.com/armcknight/workflows/blob/4/.github/workflows/github-release.yml), workflow: On a version tag, makes the GitHub release from the version's CHANGELOG.md section.
* [make/swift-cli.mk](https://github.com/armcknight/templatr/blob/v3/make/swift-cli.mk), make: The swift-cli-init, swift-cli-build, swift-cli-test, swift-cli-install, swift-cli-uninstall, swift-cli-patch, swift-cli-minor, swift-cli-major, swift-cli-deploy and swift-cli-deploy-beta targets.
* [components/swift-cli/scaffold/cli/Brewfile](https://github.com/armcknight/templatr/blob/v3/components/swift-cli/scaffold/cli/Brewfile), brewfile: The tools the Makefile targets use: vrsn and prepare-release.
* [components/swift-cli/bin/swift-cli-package](https://github.com/armcknight/templatr/blob/v3/components/swift-cli/bin/swift-cli-package), script: Reads the tool's executables, version file and cask from Package.swift, Sources/ and the workflows.
* [components/swift-cli/bin/new-version-files](https://github.com/armcknight/templatr/blob/v3/components/swift-cli/bin/new-version-files), script: Writes a new tool's Version.swift and BuildMetadata.swift, and gitignores the generated build metadata.
* [components/swift-cli/bin/new-release-workflow](https://github.com/armcknight/templatr/blob/v3/components/swift-cli/bin/new-release-workflow), script: Writes the release workflow, for a cask or a GitHub release.
* [components/swift-cli/files/CHANGELOG.md](https://github.com/armcknight/templatr/blob/v3/components/swift-cli/files/CHANGELOG.md), template: A new tool's CHANGELOG.md, in Keep a Changelog form.

### Secrets

Only their names are here, never their values.

* `TAP_RELEASE_TOKEN` (team): A fine-grained personal access token with Contents read and write on armcknight/homebrew-tools only, with which the release uploads the binaries and updates the cask. From the Keychain item `templatr.homebrew-tools.release-token`. To get it: As armcknight, make a fine-grained personal access token at https://github.com/settings/personal-access-tokens/new: resource owner armcknight, only the repository armcknight/homebrew-tools, the repository permission Contents read and write and no other, and an expiry of one year. Store it in the Keychain item templatr.homebrew-tools.release-token, with `security add-generic-password -U -a templatr -s templatr.homebrew-tools.release-token -w`, which asks for the value so that it is not in the shell history. The token can change every cask in the tap, and nothing in another repository.
* `MATCH_PASSWORD` (team): The passphrase that decrypts the fastlane match repository. From the Keychain item `templatr.match.password`.
* `MATCH_DEPLOY_KEY` (team): The private half of a read-only deploy key on the fastlane match repository. Generated (ssh-key) and kept in the Keychain item `templatr.match-deploy-key`. To get it: Add the public half of the generated key (the Keychain item templatr.match-deploy-key.pub) to the fastlane match repository as a read-only deploy key.
* `NOTARY_KEY` (team): The App Store Connect API key's .p8 file, base64 encoded, with which the release notarizes the binaries. From the Keychain item `templatr.asc.key-p8-base64`. To get it: In App Store Connect, Users and Access, Integrations, App Store Connect API, Team Keys: generate a key with the App Manager role. Store its key ID, its issuer ID and the downloaded .p8 file, base64 encoded, in the Keychain items templatr.asc.key-id, templatr.asc.issuer-id and templatr.asc.key-p8-base64, with `templatr store-secrets --asc-key <file> --asc-key-id <id> --asc-issuer-id <id>`. The .p8 file downloads only one time.
* `NOTARY_KEY_ID` (team): The key ID of the App Store Connect API key that notarizes. From the Keychain item `templatr.asc.key-id`.
* `NOTARY_ISSUER_ID` (team): The issuer ID of the App Store Connect API key that notarizes. From the Keychain item `templatr.asc.issuer-id`.

### Steps a person does

* The root Makefile includes each component's component.mk, and has the help and templates-update targets. If not: Copy the Makefile from the base scaffold, or add its TEMPLATES_TAG, NAMESPACES, TEMPLATES_FRAGMENTS, the include of */component.mk, the namespace rule, the fragment download rule, help and templates-update to the project's Makefile. Move the targets that were in it for one component, such as its VAPOR_FLY_* or APPLE_APP_* values, into that component's component.mk.
* The GitHub CLI is logged in. If not: Run `gh auth login` on this Mac, as the owner of the repository.
* The repository is on GitHub, and the logged-in user can administer it. If not: Push the repository to GitHub, with a remote that points to it, and run `gh auth login` as its owner or as an admin of it.
* GitHub offers rulesets for the repository: it is public, or its owner has a paid plan. If not: The repository is private on GitHub's free plan, so GitHub offers no rulesets, and nothing stops its default branch from being deleted or force-pushed. Make the repository public, or upgrade to GitHub Pro; or accept the risk, with `templatr bootstrap --private`, which records it.
* LINEAR_API_KEY, else LINCTL_API_KEY, is set, Linear accepts it, and its user is an admin of each team. If not: As the owner of the Linear workspace, make a personal API key in Linear's settings (Security & access), and export it as LINCTL_API_KEY in the project's .envrc. Its user must be an admin of the workspace or of each team.
* Each team has at least one state of type unstarted, such as Todo, which superlinear's ready mode starts issues from. If not: In each team's settings in Linear (Issue statuses & automations), add a status of the Todo type.
* When the project's spec should be under an initiative (linear_initiatives is true), the workspace has initiatives. If not: Turn on initiatives in the Linear workspace's settings (Initiatives), and make the project's initiative. The API cannot turn them on.
* The tool reads the build metadata that `make cli install` writes in the gitignored BuildMetadata.generated.swift, next to the version file. If not: Add BuildMetadata.swift next to Sources/TemplatrCLI/Version.swift, as `//components/swift-cli/bin/new-version-files` writes it for a new tool: a `fullVersion` that appends `+` and `buildMetadata` to the version when it is not nil, and `let buildMetadata: String? = nil` when the build is not a `make cli install` build. The root command's CommandConfiguration takes `version:` with `fullVersion`. Add BuildMetadata.generated.swift, in the same directory, to .gitignore.
* cli/component.mk includes make/swift-cli.mk, with the cli commands, and adds the cli namespace. If not: Copy cli/component.mk from the swift-cli scaffold, with its SWIFT_CLI_* values, the include and the cli-* targets, and remove the root Makefile's build, test, install, uninstall, patch, minor, major, deploy and deploy-beta targets, which `make cli <command>` replaces. A tool whose build metadata is not a `let buildMetadata` sets SWIFT_CLI_METADATA_DECLARATION, as armcknight/tools sets `public let toolsBuildMetadata: String?`.
* The repository calls armcknight/workflows' swift-package-ci.yml on each pull request. If not: Copy .github/workflows/swift-cli-ci.yml from the swift-cli scaffold, and remove the workflow that it replaces.
* armcknight/homebrew-tools has the cask file, which each release updates. If not: Add Casks/templatr.rb to armcknight/homebrew-tools, as its other casks are, with a `binary` line for each of templatr. The release workflow updates its version, sha256 and binary lines, but never makes the file.

### Further reading

* [The life of an issue](https://github.com/armcknight/superlinear/blob/main/docs/lifecycle.md#overview)
* [Planning](https://github.com/armcknight/superlinear/blob/main/docs/planning.md#proposals)
* [Bootstrap](https://github.com/armcknight/superlinear/blob/main/docs/bootstrap.md#components)
* [Builds](https://github.com/armcknight/superlinear/blob/main/docs/builds.md#ci)
* [bootstrap --check](https://github.com/armcknight/superlinear/blob/main/docs/bootstrap.md#bootstrap-check)
* [The pull request](https://github.com/armcknight/superlinear/blob/main/docs/lifecycle.md#pull-request)
* [The merge](https://github.com/armcknight/superlinear/blob/main/docs/lifecycle.md#merge)
* [A workspace's API key](https://github.com/armcknight/superlinear/blob/main/docs/configuration.md#api-key)
* [A workspace's teams](https://github.com/armcknight/superlinear/blob/main/docs/configuration.md#team-ids)
* [Secrets](https://github.com/armcknight/superlinear/blob/main/docs/bootstrap.md#secrets)
* [The release rule](https://github.com/armcknight/superlinear/blob/main/docs/builds.md#release-rule)
* [Linear workspace](https://linear.app/templatr)
<!-- templatr:end -->
```

`templatr bootstrap` writes it one time for the whole project, from the manifests of the components the project uses, and changes nothing outside the markers. The components' own READMEs, in their directories, do not have it. It has a "How this project is built" heading and:

* the components the project uses, each linked to `components/<name>` here at the pinned tag, with its directory;
* each shared workflow, lane, Makefile fragment and Brewfile the project uses, linked here at the pinned tag, or in its own repository at its `version`;
* the secrets by name, never their values, with where each comes from, and the human steps;
* links to the superlinear guide's [life of an issue](https://github.com/armcknight/superlinear/blob/main/docs/lifecycle.md#overview), [planning](https://github.com/armcknight/superlinear/blob/main/docs/planning.md#proposals), [bootstrap](https://github.com/armcknight/superlinear/blob/main/docs/bootstrap.md#components) and [builds](https://github.com/armcknight/superlinear/blob/main/docs/builds.md#ci) sections, and to the components' own `docs` anchors;
* the components' `links`, such as the Linear workspace, and the links given with `--link`, such as the project's spec document.

Above it, each component with a `blurb` has its own section, which bootstrap writes between `<!-- templatr:begin <name> -->` and `<!-- templatr:end -->`: a link to its directory's README.md and its blurb.

## Setting up a project

`templatr` is a Homebrew cask in [armcknight/homebrew-tools](https://github.com/armcknight/homebrew-tools):

```sh
brew install --cask armcknight/tools/templatr
templatr bootstrap ~/Code/babysittr     # set the project up
templatr check ~/Code/babysittr         # report what it still needs, and change nothing
```

The cask's `templatr` has no checkout of this repository, so it keeps a clone of its own in `~/Library/Application Support/templatr/templates`: made on first use, its tags fetched on each run, and checked out at the newest alias, such as `v3`, so the components it reads are a release's. Without a network it stays at the release it last fetched. `--templates DIR` uses a checkout of yours instead, and `--tag` another release.

To work on templatr itself, run it from a checkout: `swift run templatr …` and `make cli install` use the checkout they are built from, at its working tree, whatever it pins. `make init` installs what the command and the Makefile targets shell out to, from the [Brewfile](Brewfile); `make cli install` puts a release build in Homebrew's bin, over the cask's link, so that it runs in every shell, and removes an older build from `~/.local/bin`, where `make install` put them before the component, when one would shadow it; its `--version` names the commit it was built from, such as `2.1.0+d0a4bc2`, with `.dirty` when the tree had changes. `make cli uninstall` removes it and installs the cask again, so the cask's `templatr` runs. Both come from the swift-cli component's fragment, which `cli/component.mk` includes from this checkout's `make/`, not from a release as other projects do, so a change to the fragment is tried here before it is released.

```sh
git clone https://github.com/armcknight/templatr && cd templatr
make init
swift run templatr check ~/Code/babysittr
```

`bootstrap` needs `gh`, logged in, in the project's directory to read and set its secrets; `security` for the Keychain; `op` for 1Password secrets; and `xcodebuild` for build settings. `{{templates}}` in the steps is the checkout or the clone it runs from.

### `templatr bootstrap [<repository>]`

1. **Which components.** On the first run it matches each component's `detect` rules against the files in its directory, or the repository's for a rule with `root = true`; it can find more than one, and the base component comes with them. It reads each input from where its `infer` says, then shows the values it found to confirm, and asks for the ones it did not find. Leave an answer empty to skip it: the steps and scaffold files that need it wait for a later run. `--with` names components to use whether or not they are detected, as for a new project; see [A new project](#a-new-project).
2. **The record.** It writes `.templatr.toml` at the repository's root: each component, the tag it is pinned to, the full release that the tag points at now, and its inputs. Later runs read it instead of detecting again, and a change made to it by hand wins. A component that detection finds later, such as a watch app added to the project, is reported, not added: add it to the file to use it. A record without `release` is read as at the alias's first release, such as `v1.0.0`.

   ```toml
   [components.apple-app]
   tag = "v1"
   release = "v1.1.0"
   keep = ["apple/fastlane/Fastfile"]

   [components.apple-app.inputs]
   bundle_id = "io.mcknight.babysittr"
   ```

   `keep` is optional: the component's scaffold files that the project keeps as they are, which the next step only reports.

3. **Scaffold.** It copies each scaffold file that the project does not have yet, with its placeholders filled in. It never overwrites a file. A path that two components' scaffolds have is an error, and neither file is copied.

   A file that the project has already gets the values that a later release added to the scaffold. Its placeholders have the project's values, and the project may have changed them, so it is compared with the scaffold, rendered with the project's inputs, by its structure, not its text:

   * a workflow in `.github/workflows/`, by its YAML keys: a key that the scaffold has and the project's file does not, such as `jobs.ci.with.ui-screenshots-scheme`, is added with the comment directly above it, after the last key of its mapping. A key that the project gave another value, or whose value is not a mapping where the scaffold's is, is the project's; so is a key that only the project has. The file must read as it did, with only the key added, or it is not changed and the key is reported.
   * a `component.mk` or a Fastfile, by the variables it assigns, `NAME = …` (or `:=`, `?=`, `!=`; `+=` appends, and is not compared) or `ENV["NAME"] ||= …`: a variable that the project's file does not assign is added with the comment directly above it, after the variable that comes before it in the scaffold, or else after the file's last assignment.
   * a `.gitignore`, by its patterns: a missing one is added at the end, with the comment above its group when the project's file does not have it.

   It prints an "Added" line for each value. A component's `keep` in the record lists the files that it only reports. A value whose lines need a missing input waits, as a step does. The README's and CLAUDE.md's marked sections are step 6's, and the scaffold's other files are the project's once they are copied.
4. **Steps.** It runs each step's `check`, and its `fix` command when the check fails, then the check again. A failing step whose fix is `human` is reported with its text, whether it needs two-factor, and links to the manifest and the guide. A step that is done one time for each app (`scope = "app"`) runs one time.
5. **Secrets.** It reads the repository's secret names with `gh secret list`. For each missing one, after it asks, it reads the value from its `source` and gives it to `gh secret set` on standard input. A `generate:` secret is made on this Mac and stored first in the Keychain item `templatr.<name>`, such as `templatr.match-deploy-key`, with an SSH key's public half in `templatr.<name>.pub`. A `local` secret is only looked for in the Keychain, and never set in GitHub. Values never go to a log, the output or a file.
6. **README and CLAUDE.md.** It writes the root README's "How this project is built" section between its markers, adding them at the end when the README does not have them, and each component's blurb between its own markers, adding them above that section; it changes nothing outside them. It copies each component's `CLAUDE.md` to `.templatr/<name>/CLAUDE.md` and imports those copies in the project's `CLAUDE.md`, between `<!-- templatr:begin components -->` and `<!-- templatr:end -->`.

It then reports what is left, as `check` does. Running it again changes nothing that is already done.

Options: `--yes` accepts the inputs found and sets missing secrets without asking; without a terminal, nothing is asked, and secrets are set only with `--yes`. `--link TITLE=URL`, which can be given more than one time, adds a link to the README section, such as the project's spec document; the linear-workspace component links the Linear workspace itself. `--tag TAG` is the tag new components are pinned to, the checkout's newest alias, such as `v1`, by default (a full tag, such as `v1.0.1`, can be given), and `--templates DIR` another checkout of this repository. `--with COMPONENTS` names components to use whether or not they are detected, separated by commas; with a record, they are added to it. `--private` says that the GitHub repository stays private on purpose: it records the github-repo component's `private` input as `true` in `.templatr.toml`, and then a private repository on GitHub's free plan, which has no rulesets, is not reported as a step for a person. `--no-private` records `false`. Without either, a repository is public, or keeps what `.templatr.toml` has.

#### A new project

A repository that has only a README has no files that a component's `detect` rules find. `--with` names its components, separated by commas, and the base component comes with them:

```sh
templatr bootstrap --with apple-app,vapor-fly,supabase
```

They are recorded in `.templatr.toml`, and later runs read it, as for a project whose components were detected. The inputs that nothing in an empty repository gives, such as apple-app's `app_name`, `bundle_id` and `team_id`, vapor-fly's `product`, `fly_app` and `swift_version`, and supabase's `migration_style` and `project_name`, are asked for. A step of each component then makes the project's own files, as it would for any project that lacks them, and changes no file that exists:

* apple-app's `xcode-project` step writes the XcodeGen spec, `apple/project.yml`, with an app, a test and the xcconfig, with [new-xcodegen-spec](components/apple-app/bin/new-xcodegen-spec). `xcodegen` makes the Xcode project from it before each build.
* vapor-fly's `swift-package` step writes `server/Package.swift`, a Vapor app in `server/Sources/App` with the health check at `health_check_path`, and a test, with [new-vapor-package](components/vapor-fly/bin/new-vapor-package). `swift build` in `server/` builds it.
* supabase's `cli-project` step, in the cli style, writes `supabase/config.toml` and an empty `supabase/migrations/`, with [new-supabase-config](components/supabase/bin/new-supabase-config); its `supabase-project` step makes the Supabase project.

The scaffolds, the other steps and the secrets then apply as for an existing project, and `templatr check` reports what is left: the steps a person does and the secrets.

### `templatr check [<repository>] [--json] [--private]`

The checks only; it changes nothing. It reports the values that the project's copies of scaffold files are missing, as [bootstrap's scaffold step](#templatr-bootstrap-repository) finds them, the steps whose checks fail, the human steps, the inputs and the secrets that are missing (by name), secrets due for a new value within 30 days of their `rotateEvery`, certificates and profiles that expire within 30 days, from the manifests' `certificates`, components pinned to an older major version than the newest alias (`v1` when `v2` exists, but not when only `v1.0.1` does), templates behind the release their alias points at, and links in the README that no longer resolve. `--offline` skips the web links.

Templates behind their release are reported at any level, in a section of their own, with `make templates-update && templatr bootstrap` as the fix. First, the `v` tags of the templatr checkout are fetched from its `origin` with `--force`, so that an alias a release moved names the new release. A component is behind when the release in `.templatr.toml` is older than the one its alias points at, such as `v1.0.0` when `v1` is at `v1.1.0`, even when only the shared Fastfile changed. Each file that the project downloaded or copied at the alias is compared by its contents with the file at the alias, with `git show`, and each one that differs is named: the Makefile fragment `.templatr/make/<name>.mk`, the scripts and templates that it downloads to `.templatr/make/<name>/`, and the CLAUDE.md copy in `.templatr/<name>/`. A file that is not downloaded yet is not compared. The scaffold's files, which have placeholders, are not compared by their contents: their missing values are reported as above. When the checkout has no such tag, the section says so and compares nothing. `--private` and `--no-private` are as for `bootstrap`, for this run only: `check` records nothing.

With `--json`, it prints the report in the format of [schema/check-report.schema.json](schema/check-report.schema.json), which superlinear reads. Its `version` changes only when a change would break a reader.

The exit status is 0 when nothing is left to do, 1 when the report lists something or an error stops the run, and 64 for a usage error. `templatr --help` and `templatr <subcommand> --help` show all the options.

### `templatr store-secrets`

Stores the secrets that the owner makes for the `apple-app` and `vapor-fly` components in the Keychain, under the item names that the manifests' `source` fields give, from any directory. Apple has no command line or API that makes an App Store Connect team API key: first make each key on the website (Users and Access, Integrations, App Store Connect API, Team Keys) and download its `.p8` file, which downloads only one time. Fly deploy tokens it makes itself, with `fly tokens create deploy`, when `fly` is logged in.

```sh
templatr store-secrets \
  --asc-key ~/Downloads/AuthKey_ABC123DEFG.p8 --asc-key-id ABC123DEFG --asc-issuer-id <issuer-id> \
  --asc-admin-key ~/Downloads/AuthKey_HIJ456KLMN.p8 --asc-admin-key-id HIJ456KLMN --asc-admin-issuer-id <issuer-id> \
  --fly-app mtg-armcknight \
  --check ~/Code/babysittr --check ~/Code/mtg
```

* `--asc-key`, `--asc-key-id` and `--asc-issuer-id` are the Uploads key, with the App Manager role, stored as `ASC_KEY_P8_BASE64` (the file, base64 encoded), `ASC_KEY_ID` and `ASC_ISSUER_ID`. The `--asc-admin-…` options are the same for the Admin key, which match needs to make or renew certificates and profiles, stored as `ASC_ADMIN_KEY_P8_BASE64`, `ASC_ADMIN_KEY_ID` and `ASC_ADMIN_ISSUER_ID`. Give a key's three options together, or none of them.
* `--fly-app`, which can be given more than one time, makes a deploy token for the app that expires in a year, and stores it as the app's `FLY_API_TOKEN`.
* `--check`, which can be given more than one time, runs `templatr check` on the repository at the end.
* `--dry-run` prints the item that each value would go in, and stores nothing, makes no token and runs no check.
* `--templates DIR` and `--tag TAG` are as for `bootstrap`: the checkout whose manifests name the items.

It also looks for `MATCH_PASSWORD` and `MATCH_DEPLOY_KEY` in the Keychain, and says how to add each one that is missing; it does not make them. It never prints a value, and never puts one in a command's arguments, where `ps` can show it: values go to `security -i` on standard input, as `bootstrap` stores a generated secret. Running it again replaces the values. The exit status is 0 when everything was stored and nothing is missing, 1 when something failed or is missing, and 64 for a usage error.

## Adding a component

1. Make `components/<name>/` with `component.toml`, with its `directory` and `blurb`, `CLAUDE.md`, and `scaffold/<directory>/README.md`, without the markers. Put its files under `scaffold/<directory>/`, its Makefile targets in `scaffold/<directory>/component.mk`, and its workflows in `scaffold/.github/workflows/<name>-*.yml`.
2. Put shared lanes, Makefile fragments and scripts at the top level, and reusable workflows in armcknight/workflows. Add them to the manifest's `shared` and to the table above.
3. Add any new guide section to superlinear's `docs/`, with its anchor listed in `docs/anchors.md`, first.
4. Add it to the `[Unreleased]` section of [components/CHANGELOG.md](components/CHANGELOG.md), and run the checks below. Its release is the next `make templates-minor` and `make templates-deploy`.

## The package

[Package.swift](Package.swift) has four products:

* `ComponentManifest`, a library: `Manifest` and its `Codable` types for `component.toml`, and `Validator`, the checks below. Decoding is strict: an unknown key, an empty text, a value that does not match its pattern, or an empty list is an error with its path in the file, such as `secrets/0/source`. The library does not run `detect` rules or `infer` rules; the `Templatr` library below does that on these types.
* `validate-components`, a command: `validate-components [--root DIR] [--anchors PATH_OR_URL|none]`. The root is the current directory by default. The anchors come from superlinear's `docs/anchors.md` on `main` by default; a path or a URL replaces that, and `none` skips the check. It prints each problem to stderr and exits 1 when there are any.
* `Templatr`, a library on the `ComponentManifest` types: `Bootstrapper`'s `resolve`, `bootstrap` and `check` do what [Setting up a project](#setting-up-a-project) says, and return a `Report`, the same values that `check --json` prints. Only the `linear-workspace` component's steps use Linear, with a key from the environment: superlinear turns the report into issues. The programs it runs, the Keychain, 1Password and GitHub are behind the protocols in `Services`, which the tests replace. `ProcessRunner(environment:)` adds environment variables to the commands it runs, such as a Linear API key for the steps. Its tests run each component's `detect` and `infer` rules with `resolve`, against fixtures taken from the projects the component comes from; set `MTG_REPOSITORY` to a checkout of mtg to also test `vapor-fly` against it, and `SWIFT_CLI_REPOSITORIES` to checkouts of tools, separated by colons, to test `swift-cli` against them.
* `templatr`, a command: a thin layer on the library, which asks the questions.

The package builds on macOS and Linux. [TOMLKit](https://github.com/LebJe/TOMLKit) parses the TOML, [Yams](https://github.com/jpsim/Yams) the YAML of the `yaml` infer rules and of the scaffolds' workflows, and [swift-tagged](https://github.com/pointfreeco/swift-tagged) gives values that are strings but not the same thing, such as a key ID and its issuer ID, types of their own.

superlinear uses the library at a templates release. The alias `v1` is not a three-part version, so a `Package.swift` pins it as a revision:

```swift
.package(url: "https://github.com/armcknight/templatr", revision: "v1")
```

### What the validator checks

For each `components/<name>/component.toml`:

* the manifest decodes;
* `name` is the directory's name;
* input names, secret names, step IDs and `certificates` IDs are unique;
* a `local` secret's source is a Keychain item;
* `CLAUDE.md` exists;
* a component with a `directory` has `scaffold/<directory>/README.md`, without the generated section's markers, and its other scaffold files are under `scaffold/<directory>/` or are workflows named `.github/workflows/<name>-*`; a component with neither has only such workflows;
* the base component has `scaffold/README.md`, with the generated section's markers, one time each and in order;
* there is at most one base component, no two components have the same `directory`, no two scaffolds have a file at the same path, and no scaffold has a file in another component's directory;
* each YAML file in a scaffold parses;
* each `{{placeholder}}` in the scaffold, the steps, the certificates' `list` commands, the secrets' sources, the human texts and the blurb names a declared input, with or without `.compact`, `templates` or `templates.tag`;
* each regular expression compiles, and each `regex` infer rule has a capture group;
* a `detect` or `infer` rule has `root = true` only in a component with a `directory`;
* each shared path in this repository exists; a path in another `repo` is not checked;
* each docs anchor is listed in superlinear's `docs/anchors.md`.

And `README.md` links to each component and each shared piece: a path in this repository, or `https://github.com/<repo>/blob/<version>/<path>`.

## Checks

CI runs these on each pull request and push, in the `swift` Docker image on Linux:

```sh
swift build
swift test                                    # the validator's and the Templatr library's tests, and the components' detect and infer rules against fixtures
swift run validate-components                 # the manifests, and the guide's docs/anchors.md
```

and checks every link in the Markdown files with [lychee](https://github.com/lycheeverse/lychee). It also runs `swift test` on macOS, where the tests also run the `linear-workspace` component's script against a fake Linear API.

<!-- superlinear:begin how-this-is-built -->
<!-- templatr bootstrap writes this section from the components' manifests. Do not edit it. -->
## How this project is built

This project uses these components from [armcknight/templatr](https://github.com/armcknight/templatr):

* [base](https://github.com/armcknight/templatr/tree/v1/components/base) at `v1`: The project's root files, which every project has with its other components: the Makefile that includes each component's targets, and the README.md that links to each component's README.
* [github-repo](https://github.com/armcknight/templatr/tree/v1/components/github-repo) at `v1`: A repository on GitHub whose pull requests are squashed when they merge, and whose default branch cannot be deleted or force-pushed except by the owner.
* [linear-workspace](https://github.com/armcknight/templatr/tree/v1/components/linear-workspace) at `v1`: A Linear workspace that superlinear works from: each team has an In Review state, a Todo state, Triage and superlinear's labels, the owner has a view of the pending proposals, and no onboarding issue is open.

### Shared pieces

* [components/github-repo/bin/check-merge-options](https://github.com/armcknight/templatr/blob/v1/components/github-repo/bin/check-merge-options), script: Checks that pull requests merge only by squashing, titled with the pull request's title, that branches can be updated, and that they are deleted after a merge.
* [components/github-repo/bin/check-rulesets-available](https://github.com/armcknight/templatr/blob/v1/components/github-repo/bin/check-rulesets-available), script: Checks that GitHub offers rulesets for the repository, which it does not for a private repository on the free plan.
* [components/github-repo/bin/check-default-branch-protection](https://github.com/armcknight/templatr/blob/v1/components/github-repo/bin/check-default-branch-protection), script: Checks that a ruleset that the owner can bypass stops the default branch from being deleted or force-pushed, when GitHub offers rulesets for the repository.
* [components/github-repo/bin/protect-default-branch](https://github.com/armcknight/templatr/blob/v1/components/github-repo/bin/protect-default-branch), script: Makes or updates the Default branch ruleset, which stops the default branch from being deleted or force-pushed, with a bypass for the repository's admins.
* [components/linear-workspace/bin/linear-workspace](https://github.com/armcknight/templatr/blob/v1/components/linear-workspace/bin/linear-workspace), script: Checks, and sets up, a Linear workspace's teams' states, Triage and labels, the superlinear proposals view, the onboarding issues and the initiatives, with Linear's API and a key from the environment.

### Steps a person does

* The root Makefile includes each component's component.mk, and has the help and templates-update targets. If not: Copy the Makefile from the base scaffold, or add its TEMPLATES_TAG, NAMESPACES, TEMPLATES_FRAGMENTS, the include of */component.mk, the namespace rule, the fragment download rule, help and templates-update to the project's Makefile. Move the targets that were in it for one component, such as its VAPOR_FLY_* or APPLE_APP_* values, into that component's component.mk.
* The GitHub CLI is logged in. If not: Run `gh auth login` on this Mac, as the owner of the repository.
* The repository is on GitHub, and the logged-in user can administer it. If not: Push the repository to GitHub, with a remote that points to it, and run `gh auth login` as its owner or as an admin of it.
* GitHub offers rulesets for the repository: it is public, or its owner has a paid plan. If not: The repository is private on GitHub's free plan, so GitHub offers no rulesets, and nothing stops its default branch from being deleted or force-pushed. Make the repository public, or upgrade to GitHub Pro; or accept the risk, with `templatr bootstrap --private`, which records it.
* LINEAR_API_KEY, else LINCTL_API_KEY, is set, Linear accepts it, and its user is an admin of each team. If not: As the owner of the Linear workspace, make a personal API key in Linear's settings (Security & access), and export it as LINCTL_API_KEY in the project's .envrc. Its user must be an admin of the workspace or of each team.
* Each team has at least one state of type unstarted, such as Todo, which superlinear's ready mode starts issues from. If not: In each team's settings in Linear (Issue statuses & automations), add a status of the Todo type.
* When the project's spec should be under an initiative (linear_initiatives is true), the workspace has initiatives. If not: Turn on initiatives in the Linear workspace's settings (Initiatives), and make the project's initiative. The API cannot turn them on.

### Further reading

* [The life of an issue](https://github.com/armcknight/superlinear/blob/main/docs/lifecycle.md#overview)
* [Planning](https://github.com/armcknight/superlinear/blob/main/docs/planning.md#proposals)
* [Bootstrap](https://github.com/armcknight/superlinear/blob/main/docs/bootstrap.md#components)
* [Builds](https://github.com/armcknight/superlinear/blob/main/docs/builds.md#ci)
* [bootstrap --check](https://github.com/armcknight/superlinear/blob/main/docs/bootstrap.md#bootstrap-check)
* [The pull request](https://github.com/armcknight/superlinear/blob/main/docs/lifecycle.md#pull-request)
* [The merge](https://github.com/armcknight/superlinear/blob/main/docs/lifecycle.md#merge)
* [A workspace's API key](https://github.com/armcknight/superlinear/blob/main/docs/configuration.md#api-key)
* [A workspace's teams](https://github.com/armcknight/superlinear/blob/main/docs/configuration.md#team-ids)
<!-- superlinear:end -->
