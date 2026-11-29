# dotnet-quality-kit

A layered quality system for **C# / ASP.NET Core MVC (.NET 10), SQL Server, JavaScript/jQuery
and Terraform** on **Azure DevOps**. Works the same on **Windows and macOS**, and is safe for
locked-down office laptops: no installers, no custom shell scripts, only the .NET SDK,
NuGet packages and markdown.

- Strict compiler, analyzers and banned APIs on every build
- Git pre/post hooks via Husky.Net, running one C# checker (`tools/PrCheck.cs`)
- AI workflows as markdown: `AGENTS.md`, Copilot skills, a read-only reviewer agent
- Azure DevOps gate: coverage on new code, mutation testing, security scans, Terraform plan approval

## Start here

1. [SETUP.md](SETUP.md): install into your repositories and Azure DevOps
2. [CODING-STANDARDS.md](CODING-STANDARDS.md): the rules for humans
3. [docs/AI-USAGE.md](docs/AI-USAGE.md): good AI help with fewer tokens

## Verify

```bash
dotnet run --file tools/PrCheck.cs -- selftest
```
