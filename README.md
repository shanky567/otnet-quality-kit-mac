# dotnet-quality-kit (macOS edition)

A layered quality system for **C# / ASP.NET Core MVC (.NET 10), SQL Server, JavaScript/jQuery and
Terraform** on **Azure DevOps**: strict compiler and analyzers, banned APIs, Git hooks, a strict
pre-PR self-review, new-code coverage and mutation-testing gates, pinned toolchain, automatic
dependency updates, and low-token AI review.

- **Developer machine:** Terminal (zsh/bash) + Homebrew
- **Set up:** `bash tools/bootstrap.sh`
- **Windows developers:** use the `dotnet-quality-kit-windows` edition. Both editions contain the same rules and
  checks, so a repo set up with either works for the whole team.

## Start here

1. [SETUP.md](SETUP.md): install into your repositories and Azure DevOps
2. [CODING-STANDARDS.md](CODING-STANDARDS.md): the rules for humans
3. [docs/AI-USAGE.md](docs/AI-USAGE.md): getting good AI help with fewer tokens

## Verify the kit

```bash
bash tools/selftest.sh
```
