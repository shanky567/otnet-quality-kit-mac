# Quality system: setup guide

C# (ASP.NET Core MVC, .NET 10) · SQL Server · JavaScript/jQuery · Terraform · Azure DevOps.
One repository for **Windows and macOS**.

## Designed for locked-down office laptops

- **Nothing to install** beyond the .NET 10 SDK and your IDE, which you already have.
- **No custom shell or PowerShell scripts.** The checker is one readable C# file
  (`tools/PrCheck.cs`) run with `dotnet run`.
- **Everything comes from NuGet or Microsoft:** analyzers, Husky.Net (git hooks), Stryker.NET.
  NuGet can be routed through your company's Azure Artifacts feed.
- **The heavy scanning runs on Azure DevOps agents**, not on laptops.

## How it protects you: 6 layers

| # | Layer | Made of | Runs |
|---|---|---|---|
| 1 | Compiler + analyzers + banned APIs | `Directory.Build.props`, `.editorconfig`, `BannedSymbols.txt` | Every build in Visual Studio / VS Code |
| 2 | Git pre-hooks | Husky.Net → `dotnet format`, `PrCheck` (pre-commit, commit-msg, pre-push) | Every commit / push |
| 3 | Git post-hooks | Husky.Net → `dotnet restore`, `PrCheck post-merge` | After pull / checkout |
| 4 | AI workflows | `AGENTS.md`, `.github/skills/*`, `.github/agents/reviewer.agent.md` | When you ask Copilot |
| 5 | AI guard-rails (preview) | `.github/hooks/quality.json` → `PrCheck agent-guard` | When Copilot agent edits / runs commands |
| 6 | Final gate nobody can skip | `azure-pipelines.yml` + branch policies | Every PR on Azure DevOps |

The checker **tests itself** (`PrCheck selftest`, the first CI job). If anyone breaks a rule,
the pipeline fails instead of silently letting bad code through.

## Install into a repository

First time? Follow [docs/ADD-TO-ONE-REPO.md](docs/ADD-TO-ONE-REPO.md), which also sets up Claude Code.

1. Copy this kit's files to the repo root (next to the `.sln`). Merge, don't overwrite, any
   existing `.gitignore` / `.editorconfig`.
2. Put Terraform in `infra/` (or change `tfDir` in `azure-pipelines.yml`).
3. Build once: `dotnet build`. This restores the pinned tools and installs the git hooks
   automatically. Commit the generated `packages.lock.json` files.
4. Check the machine and the checker:

   ```bash
   dotnet run --file tools/PrCheck.cs -- doctor
   dotnet run --file tools/PrCheck.cs -- selftest
   ```

5. Azure DevOps (once, by an admin):
   - Install the **Microsoft Security DevOps** extension.
   - Create a pipeline from `azure-pipelines.yml`; set the branch policies listed at its top.
   - Create an environment `production` with approvals (Terraform apply).
   - Optional: enable **GitHub Secret Protection** push protection, then set `useGitleaks: false`.
   - Optional: pipeline from `build/renovate-pipeline.yml` for weekly dependency updates.

Git hooks not allowed by your IT policy? Set the environment variable `HUSKY=0`. Layers 1, 4
and 6 still apply, and the pipeline runs the same `PrCheck` on every PR.

## Daily use

```bash
git checkout -b feature/4530-empty-cart        # work item ID in the branch name
git commit -m "fix(cart): handle empty cart"   # hooks check it; #4530 is added automatically
dotnet run --file tools/PrCheck.cs             # before opening the PR
```

Then in Copilot Chat ask: **"review my changes"**. The `pr-self-review` skill runs the
checker, reviews only the trimmed diff, lists docs to update, and ends with a verdict.
Or pick the **reviewer** agent for a strict read-only review.

## Roll out gradually on existing code

| Week | Turn on |
|---|---|
| 1 | Hooks, skills, pipeline (coverage gate applies to **new** lines only) |
| 2 | Analyzers: `<StrictBuild>false</StrictBuild>` in legacy `.csproj` files, strict for new ones |
| 3+ | Remove `StrictBuild=false` one project at a time |
| Later | Raise the Stryker break threshold 40 → 60 → 80 |

## Verify for your environment

- **Skills** need Visual Studio 2026 or VS Code with Copilot. **Agent hooks** (layer 5) currently
  work in VS Code (preview) and Copilot CLI; Visual Studio ignores them, and nothing breaks.
- **Banned symbols:** after the first build, confirm `RS0030` fires (write `DateTime.Now` once).
- **Pinned versions** (.NET 10 SDK, Husky.Net 0.9.1, Stryker.NET 5.1.0, Terraform 1.16.1) were
  current in November 2026; Renovate proposes updates from here on.

## File map

```text
AGENTS.md                        short always-on context for AI (stack, commands, rules, skills)
.github/skills/*/SKILL.md        AI workflows: pr-self-review, update-docs, write-tests, sql-change, terraform-change
.github/agents/reviewer.agent.md strict read-only reviewer
.github/hooks/quality.json       Copilot agent guard-rails (preview)
.husky/                          git hooks (Husky.Net); every task is a dotnet command
tools/PrCheck.cs                 the checker: rules, hooks logic, doctor, selftest
.config/dotnet-tools.json        pinned tools: husky, dotnet-stryker
Directory.Build.props/.targets   strictness for all projects; StrictBuild switch; hook install
Directory.Packages.props         one place for NuGet versions (+ lock files)
BannedSymbols.txt                forbidden APIs with their replacements
global.json  .terraform-version  pinned SDK / Terraform
stryker-config.json              mutation testing
azure-pipelines.yml              server-side gate + Terraform plan/apply
renovate.json  build/            dependency updates
CODING-STANDARDS.md              the rules for humans
docs/AI-USAGE.md                 getting good AI help with fewer tokens
```
