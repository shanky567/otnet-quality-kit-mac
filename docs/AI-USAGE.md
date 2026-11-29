# Using AI assistants with fewer tokens (and better results)

Fewer tokens and better answers come from the same thing: give the AI **only the relevant context**.

## 1. Tools (set up once by `tools/bootstrap.ps1`)

| Tool | What it does | Saves tokens when… |
|---|---|---|
| **Graphify** (`graphifyy` on PyPI — double **y**) | Parses the repo locally (tree-sitter, offline) into a knowledge graph in `graphify-out/`. The assistant follows the graph to the right files instead of re-reading the codebase. | You ask "where/how/what calls…" questions or work across many files |
| **Serena** (optional MCP server) | Gives the assistant IDE-like tools: read one symbol, find references, edit one method. | You edit large C# files; avoids loading whole files |
| **`tools/pr-check.sh`** | Free deterministic checks first; AI review only on clean code, only the diff, cached. | Every PR |

### Graphify

```bash
uv tool install "graphifyy[sql,terraform]"   # official package name has two y's
graphify extract . --code-only               # first build: local, offline, no API key
graphify vscode install                      # VS Code Copilot Chat
graphify install --platform copilot          # GitHub Copilot CLI
```

- The graph refreshes automatically after every commit, pull and branch switch
  (`.githooks/post-*` run `graphify update .` in the background).
  **Do not** run `graphify hook install`: this repo uses `core.hooksPath=.githooks`, so hooks
  written to `.git/hooks` would silently never run.
- `.graphifyignore` keeps generated and vendored files out of the graph.
- Code never leaves your machine. Only PDFs/images/video extraction uses an AI model (and tokens).
- Using **Visual Studio** (not VS Code)? Graphify has no VS integration; use it from VS Code
  or Copilot CLI for exploration questions, or point Copilot Chat at `graphify-out/GRAPH_REPORT.md`
  (check the exact file name in `graphify-out/`) with `#file:`.

### Serena (optional, add later if the AI still reads too much)

- Supports C# (Roslyn language server, needs .NET 10+ and PowerShell 7 on Windows), TypeScript/JS,
  Bash and Terraform.
- Runs as an MCP server; add it to any MCP-capable client (VS Code Copilot agent mode, Copilot CLI).
  Follow the current install command in the [Serena docs](https://oraios.github.io/serena/).
- Start with Graphify only; add Serena if editing large files is still expensive. Using both at
  once adds tool descriptions to every request, which costs tokens too.

## 2. Habits that save the most

1. **One task per chat. New task → new chat.** Long chats resend the whole history every turn.
2. **Name the files.** "In `OrderService.cs`, method `CalculateTotal`…" beats "look at the project".
3. **Paste the 20 relevant lines** of a stack trace/log, not the whole log.
4. **Ask for a plan first on big changes**, approve it, then implement — avoids expensive rewrites.
5. **Right-size the model.** Small/cheap model for renames, tests, boilerplate; strongest model for
   design, tricky bugs and reviews.
6. **Keep always-loaded instruction files short** (`AGENTS.md`, `copilot-instructions.md`, `CLAUDE.md`):
   they are sent with *every* request. This repo deliberately has none.
7. **Let linters fix style.** Run `./tools/pr-check.sh --fix` instead of asking the AI to format code.
8. **Small PRs.** `pr-check` refuses AI review for diffs over `AI_MAX_KB` (default 120 KB ≈ 30k tokens).

## 3. What `pr-check` does to keep AI cost low

- AI review is **skipped** while any deterministic must-fix item exists (`--ai-force` to override).
- Sends only changed lines with 5 lines of context, ignores whitespace-only changes, and drops lock
  files, minified/vendored files, EF migration designers/snapshots and binaries.
- **Caches** reviews by a hash of the prompt: re-running on an unchanged diff costs 0 tokens.
- Copilot CLI runs **read-only** (`--deny-tool=write`, `--deny-tool=shell`) with
  `--no-custom-instructions`, and is killed after `AI_TIMEOUT` seconds so a push never hangs.
