---
name: update-docs
description: Update README and other markdown documentation after a code change. Use when asked to update docs, or when a change adds or modifies config keys, endpoints, environment variables, database schema, Terraform variables/outputs or setup steps.
---

# Update documentation

1. Get the change: run `dotnet run --file tools/PrCheck.cs` and read `.pr-check/diff.patch`
   (or `git diff origin/main...HEAD` if asked about uncommitted work).
2. List what changed that a reader of the docs needs to know:
   - new or renamed **config keys** in `appsettings*.json` → name, purpose, example value (never a real secret)
   - new or changed **endpoints/routes** → method, path, purpose, auth
   - new **environment variables**
   - **database** changes → migration name and how to apply it (`dotnet ef database update`)
   - **Terraform** variables/outputs → name, type, description, default
   - changed **setup/run/test** steps
3. Find the right file: the nearest `README.md` to the changed code first, then the root
   `README.md`, then `docs/`. Add a `CHANGELOG.md` entry if the repo has one.
4. Edit the existing section in its current style. Don't restructure or rewrite unrelated text.
5. Keep relative links valid; check every link you add points to an existing file.
6. Summarise which files you changed and why, in one line each.
