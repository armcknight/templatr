# Changelog

All notable changes to the templates are documented in this file: the
components, the `make/*.mk` fragments and the shared Fastfile, which projects
fetch at a `v*` tag. Their releases are tagged `v1.0.0`, `v1.1.0` and so on,
and projects pin the major alias, such as `v1`; see
[Releases](../README.md#releases). The `templatr` command's changes are in
[CHANGELOG.md](../CHANGELOG.md).

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- vapor-fly: the `swift-package` step writes a new server's Swift package, a Vapor app with the health check and its test, in `server/`.
- supabase: the `cli-project` step writes a new database's `supabase/config.toml` and an empty `supabase/migrations/` in the cli style.

### Fixed

- supabase: in the fluent style, `supabase-db-migrate` (`make local-db migrate`, and `init` and `reset`, which run it) gives the server's `migrate` command `DATABASE_URL` as `SUPABASE_LOCAL_DATABASE_URL`, as `supabase-db-status` does, so that it no longer migrates the remote database whose connection string direnv exports. The supabase `CLAUDE.md` says so.

## [v4.0.0] 2026-12-19

### Changed

- vapor-fly: the scaffold's `vapor-fly-ci.yml` no longer builds the Docker image (`docker-build: false`), which only a deploy builds now, on Fly's builder; existing projects can add the same line.

## [v3.4.1] 2026-12-18

### Fixed

- vapor-fly: `make vapor-fly-deploy` stops when `VAPOR_FLY_BUILD_CONTEXT` is outside the repository root (`git rev-parse --show-toplevel`), with or without an ignore file, as the armcknight/workflows build-context check does. The vapor-fly `CLAUDE.md` says so.

## [v3.4.0] 2026-12-18

### Added

- `VAPOR_FLY_BUILD_CONTEXT` in `make/vapor-fly.mk`: the Docker build context of `vapor-fly-deploy`, `VAPOR_FLY_DIR` by default. Set it to `.` when the image needs a local package at the repository's root. `vapor-fly-deploy` gives `fly deploy` the absolute paths of `VAPOR_FLY_DIR`'s `fly.toml` and Dockerfile, so they stay in the server's directory. The vapor-fly `CLAUDE.md` says how to move the context in the workflows and `docker-compose.yml` too; the workflows' `build-context` input needs the armcknight/workflows release that adds it.
- vapor-fly: with it, `make vapor-fly-deploy` stops when `VAPOR_FLY_BUILD_CONTEXT` reaches beyond `VAPOR_FLY_DIR` and has no ignore file (its `.dockerignore`, or `fly.toml`'s `ignorefile`), so that files such as `.envrc`, `.env`, `.git` and `worktrees/` are not sent to Fly's builder. The vapor-fly `CLAUDE.md` says how to write an allow-list `.dockerignore` for the root.

## [v3.3.0] 2026-12-15

### Fixed

- `vapor-fly-deploy` says that `fly deploy` failed and nothing was deployed when it fails, not that the deploy finished and the health check did not answer.

### Added

- `make init` in the root Makefile installs the tools: the root Brewfile's, then each component's through the target its `component.mk` adds to `INITS`. The base scaffold has the root Brewfile, with gh.
- `apple-app-init`, `vapor-fly-init`, `static-site-init` and `supabase-init` in the fragments, and `make apple init`, `make server init`, `make site init` and `make local-db tools` in the scaffolds: each trusts the component's taps and installs its directory's Brewfile; apple-app and static-site also install the Gemfile's or package.json's packages.
- The supabase component has `supabase/Brewfile`, with the Supabase CLI, Postgres at `pg_version`, OpenSSL 3 and jq.

### Changed

- The supabase tools step and the github-repo gh-cli step install from the Brewfiles, not from a list of their own. A project bootstrapped before this tag gets the root Brewfile from `templatr bootstrap`.

## [v3.2.0] 2026-12-15

### Added

- The supabase component's `project_ref` is made by its supabase-project step (`madeBy`), so bootstrap never asks for it: it finds the project, or makes one. This needs the `templatr` command release that reads `madeBy`.
- The supabase component's supabase-project step makes the Supabase project with the CLI when it cannot see one named `project_name`, in the Supabase region nearest the Fly app's (`region`) and the account's only organization or `org_id`, with `SUPABASE_DB_PASSWORD` from the project's `.envrc` as the database password. It writes the reference ID to `supabase/.temp/project-ref`, where the Supabase CLI keeps it and from which `project_ref` is inferred, and prints it, so the owner can keep it, such as in a password manager. The printed ID needs the `templatr` command release that shows `TEMPLATR_NOTES`.

### Changed

- `swift-cli-install` removes a binary of the tool's name from `~/.local/bin` when it shadows the one just installed, since each tool's own `make install` put its builds there before the component, and such a build would keep printing its old version. A same-named binary anywhere else is still only warned about.

### Fixed

- The github-repo component's merge-options step no longer fails after its fix: the fix, now `bin/set-merge-options`, waits until GitHub's API shows the new settings, which it can give late.
- The supabase component finds `project_ref` in `supabase/.temp/project-ref`, which `supabase link` writes. Its rule read the file as a regex rule, which sees only files that git does not ignore, and the component's gitignore step ignores `.temp/`; it now reads it with a command.
- The supabase component's `check-supabase-project` reads the project list of Supabase CLI 3, which wraps it in an object.

## [v3.1.0] 2026-11-17

### Added

- The swift-cli component, for a SwiftPM command line tool: `make cli install`, `patch` and `deploy`, version and changelog files, CI, and a cask or GitHub release workflow.
- A manifest's `[detect]` can have `none` rules, which no file may match; it needs the `templatr` command release that reads them, so release the command first.

## [v3.0.1] 2026-11-06

### Changed

- The apple-app and vapor-fly components' human steps for the App Store
  Connect API keys and the Fly deploy token name `templatr store-secrets`,
  with its flags, in place of the templatr checkout's `bin/store-secrets`,
  which templatr 2.0.0 removes.

## [v3.0.0] 2026-11-06

### Added

- The github-repo component's `private` input, `false` by default, which
  `templatr bootstrap --private` records as `true`: the owner keeps the
  repository private and accepts that GitHub's free plan has no rulesets for
  it. Then the `rulesets-available` step does not run, so it is not a step for
  a person.

### Changed

- The supabase component needs `SUPABASE_ACCESS_TOKEN` and
  `SUPABASE_DB_PASSWORD` only when its `migration_style` is `cli`, with the
  manifests' new `when`. A `fluent` project no longer gets them as missing
  secrets or steps for a person, or in its README.

### Fixed

- The apple-app component's `app-record` and `tester-group` checks run with
  `rbenv exec` when rbenv is installed. They run with `/bin/sh`, whose PATH
  has no rbenv shims, so `bundle exec` used another Ruby than the project's,
  could not load its bundle, and the checks reported the app record and the
  tester group as missing.

## [v2.0.0] 2026-11-06

### Added

- The static-site component: a website in `site/`, built with Jekyll, Hugo,
  Vite or nothing, served from a private S3 bucket through CloudFront. One
  CloudFormation template, `components/static-site/cloudformation/site.yml`,
  owns the bucket, the certificate, the distribution (with the managed
  security headers, a 404 page, and a viewer-request function for directory
  indexes, the trailing-slash redirect and the www redirect) and the DNS
  records; the `hosting-stack` step deploys it, and `templatr check` compares
  the stack with it. `make/static-site.mk` has `build`, `serve`,
  `endserve`, `deploy`, `bust-cache`, `invalidations`, `stack` and `status`.
  `make site deploy` refuses uncommitted changes, uploads the build, clears
  CloudFront, and commits `site/DEPLOYED`, the commit that is live, as
  `deploy(site): <commit>`; `https://<domain>/DEPLOYED` is the same file. The
  scaffold's `site/README.md` is the checklist of what a site needs before
  and after it is deployed: titles, descriptions, canonical links, Open Graph
  tags, icons, `404.html`, `robots.txt`, the sitemap, Search Console, Bing,
  the link-preview debuggers and the quality checks. Old domains in the
  `redirect_from` input, such as `armcknight.com tworingsoft.com`, each get a
  stack from `redirect.yml`: a certificate for the domain and its www, and a
  distribution whose function answers every request with a permanent redirect
  to the same path on the site; `make site redirects` makes them, and
  `templatr check` checks them and that each domain redirects. The manifest's
  `shared` pieces have a new kind, `template`.
- The linear-workspace component links the Linear workspace from the README's
  "Further reading". Its new input `linear_workspace` is the workspace's URL
  key, the path after `linear.app/`, which its script reads from the API with
  `print workspace` when the key is in the environment. A project that already
  uses the component gets the input on its next `bootstrap`.
- The root Makefile downloads its fragments to `.templatr/make/`, next to the
  components' `CLAUDE.md` copies, and no longer to `.superlinear/make/`. The
  base component's `.gitignore` check and fix follow. A project with the old
  directory can delete it: the fragments download again on first use.
- The root README's "How this project is built" section sits between
  `<!-- templatr:begin how-this-is-built -->` and `<!-- templatr:end -->`, the
  same family as the component sections, and no longer `superlinear:begin`. A
  README that has the old markers must be edited, or bootstrap adds a second
  section at its end.
- The Keychain items that every component's secrets come from are named
  `templatr.<name>`, such as `templatr.asc.key-id` and
  `templatr.fly.<app>.deploy-token`, and no longer `superlinear.<name>`. An
  item stored under the old name must be moved by hand: `security` has no
  rename, so read it with `find-generic-password -w`, add it under the new
  name, and delete the old one.
- The `mcknight-io-listing` component, for a project listed on mcknight.io's
  projects page: the `SITE_DISPATCH_TOKEN` repository secret, a fine-grained
  personal access token for armcknight/mcknight.io only, from the Keychain item
  `templatr.mcknight-io.dispatch-token` and made again each year, and a step
  that checks that each job that calls a workflow in armcknight/workflows has
  `secrets: inherit`, so that the shared workflows' notify step can ask the
  site to refresh. It is opt-in: it is detected only when `.templatr.toml`
  lists it.
- The `apple-app` component's `ASC_ADMIN_KEY_ID`, `ASC_ADMIN_ISSUER_ID` and
  `ASC_ADMIN_KEY_P8_BASE64` local secrets: the App Store Connect API key with
  the Admin role, which match needs to make or renew certificates and
  profiles. `templatr check` reports them as missing until they are in the
  Keychain.

### Changed

- The apple-app component's `app_name` is the name people see, which can have
  spaces, such as `Bae Today`: it is inferred from the display name
  (`INFOPLIST_KEY_CFBundleDisplayName`, else `APP_DISPLAY_NAME`) before
  `PRODUCT_NAME`. The staging IPA, `apple/fastlane/Fastfile`'s
  `APPLE_APP_NAME` and a new app's `PRODUCT_NAME` are the name without spaces,
  and a new app's display name is the name as given. The shared `stage` lane
  also removes spaces from `APPLE_APP_NAME`. A project whose name has no
  spaces changes nothing.
- The `make/*.mk` fragments write their logs to a `logs/` directory in the
  component's directory, such as `apple/logs/deploy-beta-44.log` and
  `server/logs/vapor-fly-deploy-abc1234.log`, and no longer next to the
  project files. The scaffolds' `.gitignore` files ignore `logs/`, and the
  supabase component's `gitignore` step checks for it. `APPLE_APP_LOG_DIR`,
  `VAPOR_FLY_LOG_DIR` and `SUPABASE_LOG_DIR` change the directory.

## [v1.0.0] 2026-10-18

### Added

- The `base` component: the project's root Makefile, which includes each
  component's targets and downloads the `make/*.mk` fragments at
  `TEMPLATES_TAG`, and the root README.md that links to each component's README.
- The `apple-app` component: an app for iOS (with an optional embedded watch
  app), tvOS, macOS or more than one of them, from one Xcode project in
  `apple/`, with an XcodeGen spec for a new app, the shared `test`, `beta` and
  `stage` lanes in `fastlane/Fastfile`, the `make/apple-app.mk` targets, tests
  on each pull request, staging builds on demand, and the expiry dates of its
  signing certificates and profiles.
- The `github-repo` component: a repository on GitHub whose pull requests are
  squashed when they merge, with their branches deleted, and whose default
  branch cannot be deleted or force-pushed except by the owner.
- The `linear-workspace` component: a Linear workspace that superlinear works
  from, with its states, Triage, labels, proposals view and initiatives.
- The `vapor-fly` component: a Swift server in `server/`, built with Vapor and
  run on Fly.io, built and tested on Linux on each pull request, and deployed
  by hand or on a merge, with the `make/vapor-fly.mk` targets.
- The `supabase` component: a Postgres database on Supabase for a Vapor server
  on Fly.io, with local and test databases, Supabase's root CA in the server's
  image, a local and remote parity check, migrations, and the
  `make/supabase.mk` targets.
