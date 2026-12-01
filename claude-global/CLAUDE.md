# My standards (all projects)

Copy this file to `~/.claude/CLAUDE.md` (Mac) or `%USERPROFILE%\.claude\CLAUDE.md` (Windows).
A repository's own `CLAUDE.md` / `AGENTS.md` overrides anything here.

## How I work

- Stack: C# / ASP.NET Core MVC on .NET 10, SQL Server, JavaScript + jQuery, Terraform on Azure, Azure DevOps.
- Read the repo's `CLAUDE.md`, `AGENTS.md` and the matching skill before changing code. Don't guess conventions.
- Keep answers and diffs short. Read only the files you need; search before opening whole folders.
- Ask before large refactors, new dependencies, schema changes or anything hard to undo.

## Code

- SOLID where it earns its keep; YAGNI and KISS first. No speculative abstractions or "just in case" options.
- Small methods, clear names, no magic numbers. Comments say *why*, not *what*; delete stale comments.
- Nullable reference types are on. Handle nulls; never silence a warning with `!`.
- Async all the way: no `.Result`, `.Wait()` or `async void`. Pass `CancellationToken` through.
- Controllers stay thin. No data access in controllers or views. Validate input; use anti-forgery on POST.
- SQL is parameterised, never `SELECT *`, and schema changes go in migration scripts.
- Never put secrets in code, config, `.tf` or `.tfvars`. Use Key Vault or user-secrets.
- jQuery: no inline handlers, no `.html()` with user data, cache selectors.
- Terraform: every variable has a type and description; pin providers; never run `apply` or `destroy`.

## Tests and docs

- Every behaviour change ships with tests (xUnit, Arrange-Act-Assert, `Method_Scenario_Expected`),
  including the null, empty and failure cases.
- When config keys, endpoints, env vars, DB schema or Terraform variables change, update README/docs and CHANGELOG in the same change.

## Before you say "done"

1. `dotnet build` passes with zero warnings.
2. `dotnet test` passes.
3. If the repo has `tools/PrCheck.cs`, run `dotnet run --file tools/PrCheck.cs` and fix every MUST item.
4. Re-read your own diff as a strict reviewer: logic, edge cases, naming, comments, docs, tests.
5. Commit messages: `type(scope): summary #WorkItem`. Never push, force-push or use `--no-verify`. I push myself.
