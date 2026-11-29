# Coding Standards — C# MVC · SQL · JS/jQuery · Terraform

> Rule zero: **write code for the next human who reads it.** If a reviewer needs you to explain it, rewrite it.

---

## 1. Core principles (all languages)

| Principle | In practice |
|---|---|
| **KISS** | Simplest solution that works. No clever one-liners. |
| **YAGNI** | Build only what today's ticket needs. No "just in case" params, layers or configs. |
| **DRY** | Extract on the **3rd** repetition, not the 2nd. Wrong abstraction > duplication in cost. |
| **SRP (S)** | One class / function = one reason to change. |
| **OCP (O)** | Add behaviour by adding new classes (strategy, DI), not by editing `if/else` chains. |
| **LSP (L)** | Subclasses must work anywhere the base works. No `NotImplementedException` overrides. |
| **ISP (I)** | Small, focused interfaces (`IOrderReader`, `IOrderWriter`) over one giant `IOrderService`. |
| **DIP (D)** | Depend on interfaces; inject via constructor. Never `new` a service inside another. |
| **Fail fast** | Validate at the boundary, throw clear errors early. |
| **Boy-scout rule** | Leave each file a little cleaner than you found it. |

**Readability limits** (enforced by linters where possible):

- Function ≤ ~30 lines, ≤ 4 parameters, nesting ≤ 3 levels, cyclomatic complexity ≤ 10.
- Use **guard clauses / early returns** instead of nested `if`s.
- Names reveal intent: `GetActiveCustomersAsync()`, not `GetData()`. No abbreviations.
- No magic numbers/strings — use named constants or enums.
- Comments explain **why**, never **what**. Delete commented-out code (Git remembers it).

---

## 2. C# / ASP.NET MVC

### Architecture

- **Thin controllers**: validate → call service → return view/result. No business logic or SQL in controllers.
- Layers: `Controller → Service (business logic) → Repository/DbContext (data)`.
- Never pass EF entities to views — use **ViewModels / DTOs**.
- Register everything with **dependency injection**; constructor injection only.
- Config via `IOptions<T>`, secrets via user-secrets / Key Vault — **never in `appsettings.json` committed to Git**.

### Null safety

- `<Nullable>enable</Nullable>` on all projects (in `Directory.Build.props`); nullable warnings are **errors**.
- Public method arguments: `ArgumentNullException.ThrowIfNull(customer);`
- `string?` means "may be null" — handle it. `string` means "never null" — trust it.
- Return **empty collections**, never `null` lists: `return Array.Empty<Order>();`
- Use `?.` and `??` for genuinely optional data; don't sprinkle `!` (null-forgiving) to silence the compiler.
- Use the `TryGet` pattern or `FirstOrDefault` + explicit check — never `.First()` on data that might be empty.

### Async & errors

- `async` all the way; never `.Result` or `.Wait()` (deadlocks). Suffix methods with `Async`.
- Pass `CancellationToken` through to DB/HTTP calls.
- Don't catch `Exception` unless at the top level (global exception middleware/filter). Never swallow exceptions.
- Use structured logging: `_logger.LogInformation("Order {OrderId} created", id);`

### Security

- `[ValidateAntiForgeryToken]` on every POST; model validation with DataAnnotations/FluentValidation.
- Razor encodes output by default — avoid `Html.Raw` with user data.
- Use `[Authorize]` by default; `[AllowAnonymous]` explicitly.

---

## 3. SQL

- **Always parameterised queries** (EF, Dapper params, `SqlParameter`). Never concatenate user input into SQL.
- **No `SELECT *`** — list columns explicitly.
- Explicit table aliases with `AS`; keywords in UPPERCASE.
- Every schema change is a **versioned migration script** (EF Migrations / DbUp / Flyway / SSDT) in Git.
- Index foreign keys and columns used in `WHERE`/`JOIN`; check execution plans for slow queries.
- Use `NOT NULL` + defaults wherever a value is always required — null safety starts in the schema.
- Wrap multi-statement changes in transactions; use `SET XACT_ABORT ON` in T-SQL procedures.
- Avoid cursors and scalar functions in `WHERE` on large tables; think set-based.
- Least-privilege DB users for the app (no `sa` / `db_owner` in connection strings).

---

## 4. JavaScript / jQuery

- `"use strict"`; `const` by default, `let` when reassigned, **never `var`**. Always `===`.
- No globals — wrap page code in a module/IIFE or a single namespace object.
- **Cache selectors**: `const $grid = $("#orders-grid");` — don't re-query the DOM in loops.
- **Event delegation** for dynamic content: `$(document).on("click", ".js-delete", handler);`
- Use `js-` prefixed classes for JS hooks; keep CSS classes for styling only.
- No inline `onclick=` or `<script>` blocks in views — put JS in files (enables CSP).
- AJAX: always handle failure (`.fail()` / `try/catch` with `await`), send anti-forgery token on POSTs.
- Never insert user data with `.html()` — use `.text()` to avoid XSS.
- Null checks: optional chaining `obj?.prop` for optional data; check `$el.length` before using a jQuery result.
- For new features, prefer vanilla JS (`fetch`, `querySelector`) over adding more jQuery.

---

## 5. Terraform

- **Remote state with locking** (Azure Storage / S3 + DynamoDB). Never commit `.tfstate`.
- Pin versions: `required_version` and every provider in `required_providers`. Commit `.terraform.lock.hcl`.
- Reusable **modules** for repeated infrastructure; one environment = one folder/workspace (`dev`, `test`, `prod`).
- Every variable has `type` + `description`; add `validation` blocks for inputs that can be wrong.
- **No secrets in `.tf` or `.tfvars`** — use Key Vault / Secrets Manager data sources; mark outputs `sensitive = true`.
- `snake_case` names; consistent tags (`environment`, `owner`, `cost_center`) on every resource.
- `terraform plan` runs on every PR and is **reviewed by a human** before `apply`.
- Use `prevent_destroy` on stateful resources (databases, storage).

---

## 6. Testing

**Pyramid:** many unit tests → fewer integration tests → a handful of end-to-end tests.

| Layer | Tools |
|---|---|
| C# unit | xUnit v3 + NSubstitute + AwesomeAssertions (open-source FluentAssertions fork) |
| C# integration | `WebApplicationFactory`, Testcontainers (real SQL Server in Docker) |
| SQL | tSQLt (unit tests inside SQL Server) |
| JS | Jest or Vitest (+ jsdom for DOM/jQuery code) |
| Terraform | `terraform test` (native), Terratest for full deploys |
| End-to-end | Playwright |

### Rules

- **Arrange – Act – Assert**; one behaviour per test.
- Name: `MethodName_Scenario_ExpectedResult` (e.g. `CalculateTotal_EmptyCart_ReturnsZero`).
- Always test edge cases: **null, empty, zero, negative, max values, invalid input, exceptions**.
- Tests are independent — no shared state, no order dependency.
- Mock external dependencies (DB, HTTP, time), not the class under test.
- Bug fix = **write the failing test first**, then fix.
- **Coverage gates:** whole codebase ≥ **80%**, and lines changed in the PR ≥ **90%** (`diff-cover`).
  Old code can't block you, but new code can't arrive untested.
- **Mutation testing (Stryker.NET):** on every PR for changed code (`--since`), weekly for everything.
  It changes your code (e.g. `>` → `>=`) and checks a test fails — proving tests actually assert
  behaviour, not just execute lines. Break threshold 60%, target 80%.

---

## 7. Workflow & tooling

- **Git**: short-lived feature branches, small focused commits, clear messages (`feat: add order export`, `fix: null ref on empty cart`).
- **Pull requests**: ≤ ~400 lines; at least 1 reviewer; CI must be green before merge. Protect `main`.
- **Banned APIs** (`BannedSymbols.txt`, build error RS0030): `DateTime.Now`, `Thread.Sleep`,
  `.Result`/`.Wait()`, `new HttpClient()`, `System.Data.SqlClient`, `Console.WriteLine`, MD5/SHA1,
  `BinaryFormatter` and more — each with the approved replacement in the error message.
- **Analyzers:** .NET analyzers + SonarAnalyzer + Meziantou + Roslynator; warnings are errors.
  Legacy project not ready? Add `<StrictBuild>false</StrictBuild>` to its `.csproj`
  (security, null and banned-API rules stay errors).
- **Pinned toolchain:** `global.json` (.NET 10 LTS), `.nvmrc`, `.terraform-version`,
  `Directory.Packages.props` + `packages.lock.json`, `package-lock.json`, `.config/dotnet-tools.json`.
  CI restores in locked mode. Renovate opens weekly update PRs (`renovate.json`).
- **Git hooks** (`.githooks/`, auto-installed on first build or by `tools/bootstrap.ps1`):
  - `pre-commit` — blocks commits to main, secrets, debug code; formats/lints staged C#, JS, SQL, TF.
  - `commit-msg` — `type(scope): summary #WorkItem`; auto-adds work item ID from branch name.
  - `pre-push` — runs `tools/pr-check.sh --no-ai` (build, tests, all strict checks); blocks pushes to main. `PR_AI_REVIEW=1 git push` adds the AI review.
  - `post-merge` / `post-checkout` / `post-commit` — auto `dotnet restore` / `npm ci`; warns about DB migrations & Terraform changes; refreshes the AI code graph.
- **Branch naming**: `feature/<workItemId>-short-name`, `bugfix/...`, `hotfix/...`.
- **Azure DevOps pipeline** (`azure-pipelines.yml`) + **branch policies** on `main`: reviewers, linked work items, comment resolution, build validation.
  - Validate stage: build, analyzers, tests, 80% coverage gate, lint SQL/JS/TF, security & secret scans.
  - Plan stage: `terraform plan` published as artifact. Apply stage: main only, after manual approval.
- **Static analysis**: .NET analyzers (built in), optionally SonarQube/SonarCloud for a dashboard.
- **Dependencies**: Dependabot/Renovate for updates; `dotnet list package --vulnerable` and `npm audit` in CI.
- **AI-generated code**: review it like a junior's PR — it must pass every rule above.

### Pre-PR self-check (zero-comment PRs)

Run before every PR: `./tools/pr-check.sh --fix` (deterministic part also runs on every `git push`).
It compares your branch with `main` and fails on:

- build/test/lint failures, formatting, spelling (cspell), markdown lint, broken doc links
- TODO/FIXME, debug output, commented-out code, warning suppressions
- risky logic: null-forgiving `!`, `.First()`, `.Result`/`.Wait()`, `async void`, empty/general catch, SQL string building, `SELECT *`, `Html.Raw`, jQuery `.html(var)`, missing anti-forgery, secrets
- changed code without tests
- **docs drift**: new config keys / env vars / endpoints / DB changes / Terraform variables not in any `.md`; stale terraform-docs README; CHANGELOG not updated
- comments next to changed code that may now be stale
- PR size > 400 lines, commit format, missing work item
Then (only if everything above is clean) an **AI deep review** of your diff (logic, edge cases, which `.md` files need what text) using
`tools/pr-review-prompt.md` — see `docs/AI-USAGE.md` for how tokens are kept low. Open the PR only when the report says **0 must-fix** and `VERDICT: READY`.

---

## 8. Code review checklist

- [ ] Does it do only what the ticket asks? (YAGNI)
- [ ] Can I understand each function in under a minute? (KISS)
- [ ] Are names clear and intent-revealing?
- [ ] Are null / empty / error cases handled?
- [ ] Are there tests, including edge cases? Is coverage maintained?
- [ ] Any SQL built from strings? Any secrets in code?
- [ ] Is business logic out of controllers and views?
- [ ] Any duplicated logic that's now on its 3rd copy?
- [ ] Logs useful, no sensitive data logged?
- [ ] Terraform plan reviewed — any unexpected destroys?
