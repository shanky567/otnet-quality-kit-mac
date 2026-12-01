# Add the kit to one existing repo

About 20 minutes. Everything happens on a new branch, so your `main` is never touched until the PR is merged.

## 1. Get the kit and make a branch

Mac (Terminal):

```bash
git clone https://github.com/shanky567/dotnet-quality-kit-windows ~/dotnet-quality-kit
cd ~/Projects/YourRepo            # the folder that contains your .sln
git switch -c chore/quality-kit
```

Windows (PowerShell):

```powershell
git clone https://github.com/shanky567/dotnet-quality-kit-windows $HOME\dotnet-quality-kit
cd C:\src\YourRepo                # the folder that contains your .sln
git switch -c chore/quality-kit
```

## 2. Copy the files (never overwrites your files)

Mac:

```bash
rsync -a --ignore-existing --exclude .git --exclude README.md --exclude claude-global \
  ~/dotnet-quality-kit/ ./
```

Windows:

```powershell
robocopy $HOME\dotnet-quality-kit . /E /XC /XN /XO /XD .git claude-global /XF README.md
```

Then check which kit files your repo **already had** and were skipped:

```bash
git status --short    # new files show as ??
```

For each skipped file that exists in both (often `.gitignore`, `.editorconfig`, `Directory.Build.props`,
`azure-pipelines.yml`), open both versions and merge the kit's lines into yours by hand.

## 3. Start in safe mode

Existing code usually has many warnings. Open `Directory.Build.props` and set:

```xml
<StrictBuild>false</StrictBuild>
```

The analyzers and the Git hooks still run, but warnings don't fail the build yet.

## 4. Build and test the kit

```bash
dotnet build                                      # also installs the git hooks
dotnet run --file tools/PrCheck.cs -- selftest    # must end with "all checks passed"
dotnet run --file tools/PrCheck.cs -- doctor
dotnet test
```

If `selftest` fails, send the output so the checker can be fixed.

## 5. Commit and open the PR

```bash
git add -A
git commit -m "chore(build): add quality kit #<WorkItemId>"
git push -u origin chore/quality-kit
```

The commit-msg hook checks the format and the pre-push hook runs the build, tests and PR check.
In Azure DevOps, create the pipeline from `azure-pipelines.yml` (see SETUP.md, step 5).

## 6. Tighten over the next weeks

1. Fix warnings folder by folder, then set `<StrictBuild>true</StrictBuild>`.
2. Turn on the branch policies listed at the top of `azure-pipelines.yml`.
3. Copy the kit to the next repo.

## 7. Make Claude Code follow it

Two levels. Use both.

**This repo** (already done by step 2, and shared with your team through git):

- `CLAUDE.md` loads `AGENTS.md`, so Claude follows the same rules and skills as Copilot.
- `.claude/settings.json` runs the agent guard before every edit and shell command. It blocks
  edits to secret files, force pushes, `terraform apply` and `--no-verify`.
- `.claude/agents/reviewer.md` adds a read-only reviewer. Ask: "use the reviewer agent on my branch".

**Every project on your machine** (your personal Claude folder):

Mac:

```bash
mkdir -p ~/.claude
cp ~/dotnet-quality-kit/claude-global/CLAUDE.md ~/.claude/CLAUDE.md
```

Windows:

```powershell
New-Item -ItemType Directory -Force $HOME\.claude | Out-Null
Copy-Item $HOME\dotnet-quality-kit\claude-global\CLAUDE.md $HOME\.claude\CLAUDE.md
```

If you already have a `~/.claude/CLAUDE.md`, paste the kit's sections into it instead of replacing it.
Check it worked: start `claude` in any folder and run `/memory`. Both the user file and the project
`CLAUDE.md` should be listed.
