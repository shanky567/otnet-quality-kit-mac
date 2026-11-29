---
name: pr-self-review
description: Strict self-review of the current branch before a pull request. Use when asked to review changes, prepare or check a PR, or "is this ready to merge". Finds logic bugs, edge cases, security issues, missing tests, stale comments and documentation that must be updated.
---

# PR self-review

Goal: the author fixes everything you find **before** opening the PR, so reviewers (human or AI)
have nothing small left to comment on. Be thorough, but never invent issues.

## Steps

1. Run the deterministic checker first (it is free and exact):
   `dotnet run --file tools/PrCheck.cs`
   - It writes `.pr-check/report.md` and `.pr-check/diff.patch`.
   - If the report has any **MUST FIX** items, list them, offer to fix them, and **stop**.
     Do not spend effort on a deep review until the free checks pass.
2. Read `.pr-check/report.md`, then `.pr-check/diff.patch`.
   Review only the diff. Open a full file only when the diff is not enough to judge a change.
3. Check every changed line against the checklist below.
4. For documentation, look at the `.md` files in the repo and name each one that must change,
   with the exact text to add.
5. Write the result in the format below. Then offer to apply the fixes.

## Checklist

1. **Logic**: wrong or inverted conditions, off-by-one, wrong variable, copy-paste errors,
   integer division, money as `double` (use `decimal`), time zones (use UTC / `TimeProvider`).
2. **Edge cases**: null, empty string or collection, zero, negative, max values, duplicates,
   missing DB rows, concurrent requests, failed HTTP/AJAX calls, double-submit.
3. **Errors**: swallowed exceptions, wrong exception type, missing transaction/rollback,
   undisposed resources, error messages leaking internals.
4. **Security**: injection (SQL/HTML/JS), missing `[Authorize]` or anti-forgery, secrets,
   sensitive data in logs, open Terraform resources (public access, no encryption, open NSG).
5. **Performance**: N+1 queries, queries in loops, missing `AsNoTracking`, unpaged result sets,
   DOM queries in loops.
6. **Design**: logic in controllers/views, needless complexity (KISS), speculative code (YAGNI),
   duplication on its third copy, methods doing more than one thing.
7. **Readability**: misleading names, magic numbers, deep nesting.
8. **Comments**: comments that no longer match the code, comments that restate the code,
   wrong XML doc `<param>`/`<returns>`, typos.
9. **Tests**: changed behaviour without tests, missing edge-case tests, tests that assert nothing.
10. **Docs**: README setup steps, config keys, endpoints, env vars, DB changes, Terraform
    variables/outputs, CHANGELOG.

Do **not** comment on formatting or naming style (the build and `dotnet format` enforce them)
or on findings already in `.pr-check/report.md`.

## Output format

```text
- [BUG|SECURITY|MUST|SHOULD|NIT] path/File.cs:42 — problem → exact fix
...
### Docs to update
- README.md — add: "…"
VERDICT: READY | NOT READY
```

One line per issue, most severe first. Group repeated issues into one line with all locations.
Use `[BUG]`, `[SECURITY]` and `[MUST]` only for things that are actually wrong or risky.
