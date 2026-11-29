# Using AI assistants with fewer tokens (and better results)

Fewer tokens and better answers come from the same thing: give the AI **only the relevant context**.

## 1. How this repo is set up for that

| File | Loaded | Why it's cheap |
|---|---|---|
| `AGENTS.md` | Every request | Kept to ~40 lines: stack, commands, the few non-obvious rules, links to skills |
| `.github/skills/*/SKILL.md` | Only when the task matches | Detailed workflows cost nothing until needed |
| `.github/agents/reviewer.agent.md` | Only when you pick the agent | Strict reviewer persona |
| `tools/PrCheck.cs` | Never sent to the AI | Exact checks run for free; AI only sees the result |

The `pr-self-review` skill saves the most:

- It runs the free deterministic checker **first** and stops if there are must-fix items,
  so you don't pay an AI to find what a regex already found.
- The AI reads only `.pr-check/diff.patch`: changed lines + 5 lines of context, whitespace-only
  changes ignored, lock files / minified / generated / binary files removed. The checker prints
  its size in tokens.
- Diffs over 120 KB are flagged: split the PR rather than paying for an unreliable review.

## 2. Habits that save the most

1. **One task per chat. New task → new chat.** Long chats resend the whole history every turn.
2. **Name the files.** "In `OrderService.cs`, method `CalculateTotal`…" beats "look at the project".
3. **Paste the 20 relevant lines** of a stack trace or log, not the whole log.
4. **Plan first on big changes**, approve, then implement; it avoids expensive rewrites.
5. **Right-size the model:** a small model for renames, tests and boilerplate; the strongest for
   design, tricky bugs and reviews.
6. **Don't ask the AI to format code.** `dotnet format` does it for free.
7. **Keep `AGENTS.md` short.** Add a rule only after the AI got it wrong twice; put long
   procedures in a skill instead.

## 3. Optional: code knowledge graph (personal machines)

[Graphify](https://pypi.org/project/graphifyy/) (`graphifyy` on PyPI, double **y**) builds a local
graph of the codebase so assistants follow it instead of re-reading files. It needs Python and is
**not** part of this kit, so office laptops stay install-free. Ask your IT team before using it at work.
