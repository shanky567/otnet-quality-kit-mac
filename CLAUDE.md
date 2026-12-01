# CLAUDE.md

@AGENTS.md

## Claude Code notes

- Skills live in `.github/skills/`. When a task matches the table in AGENTS.md, read that `SKILL.md` first.
- Before you say a task is done, run `dotnet build` and `dotnet test --filter "Category!=Integration"`.
  Before you say a branch is ready for a PR, run `dotnet run --file tools/PrCheck.cs` and fix every MUST item.
- `.claude/settings.json` runs `tools/PrCheck.cs -- agent-guard` before every edit and shell command.
  If it blocks you, tell the developer why and stop. Do not try a different command to get around it.
