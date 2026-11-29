# AGENTS.md

C# / ASP.NET Core MVC on **.NET 10**, SQL Server (T-SQL), JavaScript + jQuery, Terraform (Azure).
CI/CD and work items: **Azure DevOps**. Developers use Windows and macOS.

## Commands

| Task | Command |
|---|---|
| Build (warnings are errors) | `dotnet build` |
| Unit tests | `dotnet test --filter "Category!=Integration"` |
| Format C# | `dotnet format` |
| Full pre-PR check | `dotnet run --file tools/PrCheck.cs` |
| Check this machine | `dotnet run --file tools/PrCheck.cs -- doctor` |
| Terraform | `terraform fmt -recursive && terraform validate` (in `infra/`) |

## Rules the code can't tell you

- Nullable reference types are on. Never use `!` to silence a warning; handle the null.
- Banned APIs are listed in `BannedSymbols.txt`; the build error names the replacement.
- Controllers stay thin: validate → call one service → return. No data access in controllers or views.
- SQL is always parameterised. Schema changes are migration scripts. Never `SELECT *`.
- Secrets never go in code, `appsettings.json`, `.tf` or `.tfvars`; use Key Vault / user-secrets.
- Every behaviour change ships with tests (xUnit, Arrange-Act-Assert, `Method_Scenario_Expected`).
- A change to config keys, endpoints, env vars, DB schema or Terraform variables updates the docs.
- Commit messages: `type(scope): summary #WorkItem` (types: feat fix refactor test docs chore perf build ci infra db).
- Do not edit `.env`, `appsettings.*.json` secrets, `*.tfstate`, `*.tfvars`, or run `git push`, `terraform apply`.

## Workflows: load the matching skill instead of improvising

| When you are asked to… | Skill |
|---|---|
| review changes / prepare a PR / "is this ready?" | `.github/skills/pr-self-review` |
| update documentation after a change | `.github/skills/update-docs` |
| write or fix tests | `.github/skills/write-tests` |
| change SQL, a stored procedure or a migration | `.github/skills/sql-change` |
| change Terraform | `.github/skills/terraform-change` |

Human-readable standards: `CODING-STANDARDS.md`.
