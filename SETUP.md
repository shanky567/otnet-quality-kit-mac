# Quality system — setup guide (macOS edition)

C# (ASP.NET Core MVC, .NET 10) · SQL Server · JavaScript/jQuery · Terraform · Azure DevOps

## How it protects you — 7 layers

Each layer catches what the one before missed. No single layer has to be perfect.

| # | Layer | Where | Catches |
|---|---|---|---|
| 1 | **Compiler + analyzers + banned APIs** | IDE, every build | Nulls, async misuse, insecure/forbidden APIs, style |
| 2 | **pre-commit / commit-msg hooks** | Your machine, every commit | Secrets, debug code, unformatted files, bad messages, commits to main |
| 3 | **pre-push → `pr-check`** | Your machine, every push | Risky patterns, missing tests, doc drift, stale comments, new-code coverage |
| 4 | **AI self-review** (optional, `PR_AI_REVIEW=1`) | Your machine | Logic bugs, edge cases, which docs need what text |
| 5 | **PR pipeline + branch policies** | Azure DevOps | Everything again on a clean machine (hooks can be skipped, this can't), mutation testing, security scans |
| 6 | **Terraform plan → approval → apply** | Azure DevOps | Unreviewed infra changes, accidental destroys |
| 7 | **Renovate + weekly deep run** | Azure DevOps | Outdated/vulnerable dependencies, slowly decaying test quality |

The system **tests itself** (`tools/selftest.sh`, first CI job): if someone breaks a hook or
script, the pipeline fails instead of silently letting bad code through.

## Install into your repository

1. Copy everything in this kit to the repo root (next to your `.sln`). Merge, don't overwrite,
   if you already have `.gitignore` or `.editorconfig`.
2. Move your Terraform into `infra/` (or change `tfDir` in `azure-pipelines.yml`).
3. Run once per machine:

   ```powershell
   bash tools/bootstrap.sh   # installs tools with Homebrew, hooks and pinned versions, then runs a health check
   # both install tools, hooks and pinned versions, then run a health check
   ```

4. First build: `dotnet restore` creates `packages.lock.json` files and floats analyzer/test
   packages to the newest stable versions. **Commit** `packages.lock.json`, `package-lock.json`
   and `.config/dotnet-tools.json`. From then on, CI uses exactly those versions.
5. Run `bash tools/selftest.sh` — it should end with `all … checks passed`.
6. Azure DevOps:
   - Create a pipeline from `azure-pipelines.yml`, then set the branch policies listed at the
     top of that file (build validation **required**, comment resolution **required**).
   - Create an environment named `production` with approvals.
   - Optional: pipeline from `build/renovate-pipeline.yml` for automatic dependency updates.

## Roll out gradually on existing code

Turning everything on at once in a legacy codebase produces hundreds of errors. Instead:

| Week | Turn on |
|---|---|
| 1 | Hooks, `pr-check --no-ai`, pipeline with coverage gates on **new code only** |
| 2 | Analyzers: add `<StrictBuild>false</StrictBuild>` to legacy `.csproj` files, strict for new ones |
| 3+ | Remove `StrictBuild=false` one project at a time as each gets clean |
| Later | Stryker break threshold from 40 → 60 → 80 as tests improve |

## Daily use

```bash
git checkout -b feature/4530-short-name     # work item ID in the branch name
# ... code ...
git commit -m "feat(cart): handle empty cart"   # hooks check it; #4530 is added automatically
./tools/pr-check.sh --fix                        # before opening the PR
PR_AI_REVIEW=1 git push                          # push + optional AI self-review
```

Something odd on one machine? `bash tools/doctor.sh`.

## Things to verify for your setup

These depend on your environment and could not be tested from here:

- **.NET 10 (ASP.NET Core MVC):** the pipeline uses fast `ubuntu-latest` agents. The CI
  agent's OS is independent of whether developers use Mac or Windows.
- **Banned symbols:** after the first build, confirm `RS0030` fires (e.g. write `DateTime.Now`
  once). Some entries without a parameter list may need one line per overload.
- **Copilot CLI flags** in `tools/pr-check.sh` match its docs as of late 2026; run
  `copilot --help` if the AI step reports a failure.
- **Version pins** (`global.json` → .NET 10 LTS, `.nvmrc` → Node 24 LTS, `.terraform-version`
  → 1.16.1) were current in November 2026; Renovate will propose updates from here on.

## File map

```text
.editorconfig            style + analyzer severities        tools/bootstrap.sh    set up a machine
.githooks/               pre/post commit, push hooks        tools/doctor.sh       check a machine
Directory.Build.props    strictness for all projects        tools/pr-check.sh     pre-PR self-review
Directory.Build.targets  StrictBuild switch, hook install   tools/selftest.sh     tests this system
Directory.Packages.props one place for NuGet versions       tools/pr-review-prompt.md  AI checklist
BannedSymbols.txt        forbidden APIs + replacements      docs/AI-USAGE.md      low-token AI usage
global.json .nvmrc .terraform-version  pinned toolchain     azure-pipelines.yml   PR gate + deploy
stryker-config.json      mutation testing                   build/renovate-pipeline.yml  updates
eslint/prettier/cspell/markdownlint/sqlfluff/tflint configs renovate.json         update policy
CODING-STANDARDS.md      the rules for humans
```
