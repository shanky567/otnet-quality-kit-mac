# dotnet-quality-kit

A layered quality system for **C# / ASP.NET Core MVC (.NET 10), SQL Server, JavaScript/jQuery
and Terraform** on **Azure DevOps**. Works the same on **Windows and macOS**, and is safe for
locked-down office laptops: no installers, no custom shell scripts, only the .NET SDK,
NuGet packages and markdown.

- Strict compiler, analyzers and banned APIs on every build
- Git pre/post hooks via Husky.Net, running one C# checker (`tools/PrCheck.cs`)
- AI workflows as markdown: `AGENTS.md`, skills, a read-only reviewer agent, for Copilot and Claude Code
- Azure DevOps gate: coverage on new code, mutation testing, security scans, Terraform plan approval

## Start here

1. [docs/ADD-TO-ONE-REPO.md](docs/ADD-TO-ONE-REPO.md): add it to one existing repo, step by step (including Claude Code)
2. [SETUP.md](SETUP.md): install into your repositories and Azure DevOps
3. [CODING-STANDARDS.md](CODING-STANDARDS.md): the rules for humans
4. [docs/AI-USAGE.md](docs/AI-USAGE.md): good AI help with fewer tokens

## Verify

```bash
dotnet run --file tools/PrCheck.cs -- selftest
```
