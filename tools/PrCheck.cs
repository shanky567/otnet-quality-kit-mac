#!/usr/bin/env dotnet
// =============================================================================
// PrCheck.cs — the repository's quality checker. One C# file, no NuGet packages,
// identical on Windows, macOS and the Azure DevOps agent. Requires the .NET 10 SDK.
//
//   dotnet run --file tools/PrCheck.cs                 # full pre-PR check (default)
//   dotnet run --file tools/PrCheck.cs -- pr --base origin/develop
//   dotnet run --file tools/PrCheck.cs -- doctor       # is this machine set up correctly?
//   dotnet run --file tools/PrCheck.cs -- selftest     # tests this checker itself
//
// Called automatically by Husky.Net git hooks (.husky/task-runner.json):
//   pre-commit | commit-msg <file> | pre-push | post-merge
// Called by Copilot agent hooks (.github/hooks/quality.json):
//   agent-guard   (reads the tool call as JSON on stdin; exit 2 = deny)
//
// Output of `pr`: .pr-check/report.md and .pr-check/diff.patch (a trimmed diff that
// the pr-self-review skill gives to the AI, so it never has to read the whole repo).
// Exit code 1 = at least one MUST-FIX item.
// =============================================================================
#:property ImplicitUsings=enable
#:property Nullable=enable
#:property PublishAot=false
using System.Diagnostics;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

var mode = args.Length > 0 && !args[0].StartsWith("--", StringComparison.Ordinal) ? args[0] : "pr";
var options = args.SkipWhile(a => a == mode).ToArray();

var top = Git.Run("rev-parse", "--show-toplevel");
if (top.Code == 0) Directory.SetCurrentDirectory(top.Out.Trim());

try
{
    return mode switch
    {
        "pr" => Checks.Pr(Opt(options, "--base") ?? Environment.GetEnvironmentVariable("BASE") ?? "origin/main"),
        "pre-commit" => Checks.PreCommit(),
        "commit-msg" => Checks.CommitMsg(options.FirstOrDefault() ?? ".git/COMMIT_EDITMSG"),
        "pre-push" => Checks.PrePush(Opt(options, "--base") ?? "origin/main"),
        "post-merge" => Checks.PostMerge(),
        "agent-guard" => Checks.AgentGuard(Console.In.ReadToEnd()),
        "doctor" => Checks.Doctor(),
        "selftest" => SelfTest.Run(),
        _ => Usage(),
    };
}
catch (Exception ex) when (mode is "post-merge" or "agent-guard")
{
    // Post hooks and agent guards must never break git or the editor.
    Console.Error.WriteLine($"PrCheck {mode}: {ex.Message}");
    return 0;
}

static string? Opt(string[] a, string name)
{
    var i = Array.IndexOf(a, name);
    return i >= 0 && i + 1 < a.Length ? a[i + 1] : null;
}

static int Usage()
{
    Console.WriteLine("usage: dotnet run --file tools/PrCheck.cs -- [pr|pre-commit|commit-msg <file>|pre-push|post-merge|agent-guard|doctor|selftest]");
    return 2;
}

// =============================================================================
// Rules: one place, easy to read, easy to extend. Add a rule when a reviewer
// (human or AI) makes the same comment twice.
// =============================================================================
enum Level { Must, Should }

sealed record Rule(Level Level, string Message, Regex Pattern, string[] Extensions);

static class Rules
{
    const RegexOptions O = RegexOptions.Compiled | RegexOptions.CultureInvariant;
    const RegexOptions I = O | RegexOptions.IgnoreCase;
    static readonly string[] Code = [".cs", ".js", ".ts", ".cshtml", ".razor", ".sql", ".tf"];
    static readonly string[] Cs = [".cs"];
    static readonly string[] CsView = [".cs", ".cshtml", ".razor"];
    static readonly string[] Js = [".js", ".ts", ".cshtml", ".razor"];
    static readonly string[] Sql = [".sql"];
    static readonly string[] Config = [".cs", ".js", ".json", ".config", ".tf", ".yml", ".yaml", ".ps1", ".sql"];
    static readonly string[] ConfigFiles = [".json", ".config", ".yml", ".yaml", ".ps1", ".tf"];

    // Secrets & debug output: also blocked at commit time.
    public static readonly Rule[] Commit =
    [
        new(Level.Must, "Hard-coded credential — use user-secrets / Key Vault / pipeline variables",
            new(@"(password|pwd|secret|apikey|api_key|accountkey|clientsecret)\s*[""']?\s*[=:]\s*[""'][^""'\s]{4,}[""']", I), Config),
        new(Level.Must, "Password inside a connection string — use Key Vault / managed identity",
            new(@"(password|pwd)\s*=\s*[^;""'\s{$]{3,}", I), ConfigFiles),
        new(Level.Must, "Password inside a connection string — use Key Vault / managed identity",
            new(@"""[^""]*(password|pwd)\s*=\s*[^;""'\s{]{3,}", I), Cs),
        new(Level.Must, "Private key committed", new(@"-----BEGIN [A-Z ]*PRIVATE KEY-----", O), ["*"]),
        new(Level.Must, "Debug output left in — use ILogger<T>",
            new(@"\b(Console\.Write(Line)?|Debug\.Write(Line)?|Debugger\.Break)\s*\(", O), Cs),
        new(Level.Must, "Debug output left in", new(@"\bconsole\.(log|debug)\(|\bdebugger;|\balert\(", O), Js),
    ];

    public static readonly Rule[] Pr =
    [
        .. Commit,
        new(Level.Must, "TODO/FIXME/HACK — finish it or create a work item", new(@"\b(TODO|FIXME|HACK|XXX)\b", O), Code),
        new(Level.Must, "Commented-out code — delete it (Git keeps history)",
            new(@"^\s*//\s*([\w.<>]+\(.*\)|[^=]*[^=!<>]=[^=].*);\s*$", O), [".cs", ".js", ".ts"]),
        new(Level.Must, "Commented-out SQL — delete it", new(@"^\s*--\s*(SELECT|INSERT|UPDATE|DELETE|DROP)\s", I), Sql),
        new(Level.Must, "Warning suppressed — fix the cause, or justify it in the PR description",
            new(@"#pragma\s+warning\s+disable|\[SuppressMessage|eslint-disable|tflint-ignore", O), Code),
        new(Level.Must, "Null-forgiving '!' hides a possible null — handle the null case",
            new(@"[\w\)\]]!(\.|;|,|\))", O), Cs),
        new(Level.Should, ".First()/.Single()/.Last() throw on empty — use *OrDefault + null check, or prove non-empty",
            new(@"\.(First|Single|Last)\(\)", O), Cs),
        new(Level.Should, "Prefer 'is null' / 'is not null' over == null / != null", new(@"[!=]=\s*null\b", O), Cs),
        new(Level.Must, "Sync-over-async (.Result / .Wait()) can deadlock — use await",
            new(@"\.Result\b(?!s)|\.Wait\(\)|\.GetAwaiter\(\)\.GetResult\(\)", O), Cs),
        new(Level.Must, "async void — only allowed for event handlers; return Task", new(@"\basync\s+void\b", O), Cs),
        new(Level.Must, "Catching base Exception — catch specific exceptions", new(@"catch\s*\(\s*(System\.)?Exception\b", O), Cs),
        new(Level.Must, "Empty catch swallows errors", new(@"catch\b[^{]*\{\s*\}", O), [".cs", ".js", ".ts"]),
        new(Level.Should, "'throw ex;' resets the stack trace — use 'throw;'", new(@"\bthrow\s+[a-z]\w*\s*;", O), Cs),
        new(Level.Must, "SQL built from strings — use parameters (EF, Dapper params, SqlParameter)",
            new(@"(\$@?""|""\s*\+|\+\s*""|string\.Format\().*\b(SELECT|INSERT|UPDATE|DELETE|WHERE)\s", O), Cs),
        new(Level.Must, "SELECT * — list the columns", new(@"\bSELECT\s+\*", I), [".sql", ".cs"]),
        new(Level.Must, "UPDATE/DELETE without WHERE", new(@"^\s*(DELETE\s+FROM|UPDATE)\b(?!.*\bWHERE\b).*;\s*$", I), Sql),
        new(Level.Should, "NOLOCK can return uncommitted (dirty) data", new(@"\bNOLOCK\b", I), Sql),
        new(Level.Must, "Html.Raw with possible user data (XSS)", new(@"Html\.Raw\(", O), CsView),
        new(Level.Must, "jQuery .html()/.append() with a variable (XSS) — use .text() or build elements",
            new(@"\.(html|append|prepend|after|before)\(\s*(?!\$\()[A-Za-z_$]", O), Js),
        new(Level.Must, "eval / new Function", new(@"\beval\(|new\s+Function\(", O), Js),
        new(Level.Should, "== / != in JavaScript — use === / !==", new(@"[^=!<>]==[^=]|!=[^=]", O), [".js", ".ts"]),
        new(Level.Should, "var in JavaScript — use const / let", new(@"(^|[^\w.])var\s", O), [".js", ".ts"]),
        new(Level.Must, "Secret-looking value in Terraform — use a Key Vault data source",
            new(@"\b\w*(password|secret|token|access_key|api_key)\w*\s*=\s*""[^""$]{4,}""", I), [".tf"]),
    ];

    /// <summary>Paths never scanned for code patterns (docs and this checker contain examples).</summary>
    public static bool Skip(string path) =>
        path.EndsWith(".md", StringComparison.OrdinalIgnoreCase) ||
        path.StartsWith(".github/", StringComparison.Ordinal) ||
        path.Equals("tools/PrCheck.cs", StringComparison.Ordinal) ||
        path.Contains("/Migrations/", StringComparison.Ordinal) ||
        path.Contains("wwwroot/lib/", StringComparison.Ordinal) ||
        path.EndsWith(".min.js", StringComparison.Ordinal);

    public static IEnumerable<(Rule Rule, Line Line)> Scan(IEnumerable<Line> lines, Rule[] rules) =>
        from line in lines
        where !Skip(line.File)
        let ext = Path.GetExtension(line.File).ToLowerInvariant()
        from rule in rules
        where (rule.Extensions.Contains("*") || rule.Extensions.Contains(ext)) && rule.Pattern.IsMatch(line.Text)
        select (rule, line);
}

sealed record Line(string File, int Number, string Text);

// =============================================================================
// Checks for each mode
// =============================================================================
static class Checks
{
    static readonly Regex Protected = new(@"^(main|master|develop|release/.+)$", RegexOptions.Compiled);
    static readonly Regex Conventional = new(
        @"^(feat|fix|refactor|test|docs|chore|perf|build|ci|infra|db)(\([a-z0-9._/-]+\))?!?: .{5,}", RegexOptions.Compiled);
    static readonly Regex WorkItem = new(@"(^|\s)(AB)?#\d+\b", RegexOptions.Compiled);

    // ----- pre-commit: fast, staged files only --------------------------------------------
    public static int PreCommit()
    {
        var r = new Report("pre-commit");
        var branch = Git.Branch();
        if (Protected.IsMatch(branch))
            r.Must($"Direct commits to '{branch}' are not allowed. Create a branch: git checkout -b feature/<workitem>-<name>");

        var staged = Git.Lines("diff", "--cached", "--name-only", "--diff-filter=ACMR");
        foreach (var f in staged)
        {
            if (Regex.IsMatch(f, @"(^|/)(\.env|appsettings\.(Development|Local)\.json|secrets\.json)$|\.tfstate(\.backup)?$|\.tfvars$|\.(pfx|pem|key)$"))
                r.Must($"{f}: local settings / state / key files must not be committed");
            if (File.Exists(f) && new FileInfo(f).Length > 1_048_576)
                r.Must($"{f}: larger than 1 MB — don't commit binaries");
        }
        foreach (var (rule, line) in Rules.Scan(Diff.Added(Git.Run("diff", "--cached", "-U0", "--no-color").Out), Rules.Commit))
            r.Add(rule.Level, $"{rule.Message}: {line.File}:{line.Number}");
        return r.Finish();
    }

    // ----- commit-msg ------------------------------------------------------------------------
    public static int CommitMsg(string file)
    {
        var text = File.ReadAllText(file);
        var result = ValidateCommitMessage(text, Git.Branch(), Environment.GetEnvironmentVariable("REQUIRE_WORK_ITEM") != "0");
        if (result.NewText is not null) File.WriteAllText(file, result.NewText);
        if (result.Error is null) { if (result.Note is not null) Out.Warn(result.Note); return 0; }
        Out.Fail(result.Error);
        return 1;
    }

    public sealed record CommitResult(string? Error, string? NewText, string? Note);

    public static CommitResult ValidateCommitMessage(string text, string branch, bool requireWorkItem)
    {
        var subject = text.Split('\n')[0].Trim();
        if (Regex.IsMatch(subject, @"^(Merge|Revert|fixup!|squash!)")) return new(null, null, null);
        if (!Conventional.IsMatch(subject))
            return new($"Bad commit message: \"{subject}\"\n  Use:  type(scope): summary #WorkItem\n  e.g.  fix(cart): handle empty cart #4530\n  types: feat fix refactor test docs chore perf build ci infra db", null, null);
        if (subject.Length > 100) return new($"Subject is {subject.Length} characters; keep it under 100.", null, null);
        if (!requireWorkItem || WorkItem.IsMatch(text)) return new(null, null, null);
        var id = Regex.Match(branch, @"\d{3,}");
        return id.Success
            ? new(null, text.TrimEnd() + $"\n\n#{id.Value}\n", $"Linked work item #{id.Value} from the branch name.")
            : new("Link an Azure DevOps work item: add #1234 to the message, or put the ID in the branch name (feature/1234-name).", null, null);
    }

    // ----- pre-push --------------------------------------------------------------------------
    public static int PrePush(string baseRef)
    {
        var branch = Git.Branch();
        if (Protected.IsMatch(branch))
        {
            Out.Fail($"Pushing '{branch}' directly is blocked. Push a feature branch and open a Pull Request.");
            return 1;
        }
        return Pr(baseRef);
    }

    // ----- post-merge (after git pull) -------------------------------------------------------
    public static int PostMerge()
    {
        var changed = Git.Lines("diff", "--name-only", "ORIG_HEAD", "HEAD");
        if (changed.Any(f => f.Contains("/Migrations/", StringComparison.Ordinal) || f.EndsWith(".sql", StringComparison.Ordinal)))
            Out.Warn("Database migrations/scripts changed. Update your local DB, e.g.: dotnet ef database update");
        if (changed.Any(f => f.EndsWith(".tf", StringComparison.Ordinal) || f.EndsWith(".terraform.lock.hcl", StringComparison.Ordinal)))
            Out.Warn("Terraform changed. Re-run: terraform init -upgrade (in the infra folder)");
        if (changed.Any(f => f is ".config/dotnet-tools.json" || f.StartsWith(".husky/", StringComparison.Ordinal)))
            Out.Warn("Tooling changed. Run: dotnet tool restore");
        return 0;
    }

    // ----- pr: the full pre-PR self-check ---------------------------------------------------
    public static int Pr(string baseRef)
    {
        var r = new Report($"PR self-check — {Git.Branch()} vs {baseRef}");
        Git.Run("fetch", "--quiet", "origin");
        var mb = Git.Run("merge-base", baseRef, "HEAD");
        if (mb.Code != 0) { Out.Fail($"Cannot find merge-base with {baseRef}. Pass --base <branch>."); return 1; }
        var b = mb.Out.Trim();

        var changed = Git.Lines("diff", "--name-only", "--diff-filter=ACMR", b, "HEAD");
        if (changed.Count == 0) { Out.Ok($"No changes vs {baseRef}."); return 0; }
        var added = Diff.Added(Git.Run("diff", "-U0", "--no-color", b, "HEAD").Out).ToList();
        string Ext(string f) => Path.GetExtension(f).ToLowerInvariant();
        bool docsChanged = changed.Any(f => Ext(f) == ".md");
        var allDocs = string.Join("\n", Git.Lines("ls-files", "*.md").Where(File.Exists).Select(x => File.ReadAllText(x)));

        // 1. Code patterns
        r.Section("Code patterns");
        foreach (var (rule, line) in Rules.Scan(added, Rules.Pr))
            r.Add(rule.Level, $"{rule.Message}: {line.File}:{line.Number}");

        // 2. MVC specifics
        r.Section("ASP.NET MVC");
        foreach (var f in changed.Where(x => x.EndsWith("Controller.cs", StringComparison.Ordinal) && File.Exists(x)))
        {
            var src = File.ReadAllText(f);
            var addsPost = added.Any(l => l.File == f && Regex.IsMatch(l.Text, @"\[Http(Post|Put|Delete|Patch)"));
            if (addsPost && !src.Contains("[ApiController]", StringComparison.Ordinal) &&
                !Regex.IsMatch(src, "ValidateAntiForgeryToken|AutoValidateAntiforgeryToken|IgnoreAntiforgeryToken"))
                r.Must($"{f}: state-changing action without [ValidateAntiForgeryToken] (CSRF)");
            if (Regex.IsMatch(src, @"\bDbContext\b|\bSqlConnection\b|\.ExecuteSql"))
                r.Should($"{f}: data access inside a controller — move it to a service/repository");
        }

        // 3. Tests for changed code
        r.Section("Tests");
        foreach (var f in changed.Where(x => Ext(x) == ".cs" && !Regex.IsMatch(x,
                     @"(Tests?/|\.Tests?/|Tests?\.cs$|/Migrations/|Program\.cs$|\.Designer\.cs$|AssemblyInfo|GlobalUsings|^tools/)")))
        {
            var cls = Path.GetFileNameWithoutExtension(f);
            if (changed.Any(c => Regex.IsMatch(Path.GetFileName(c), $@"^{Regex.Escape(cls)}Tests?\.cs$"))) continue;
            var newMembers = added.Any(l => l.File == f && Regex.IsMatch(l.Text, @"^\s*(public|internal|protected)\s[^=;]*\("));
            if (newMembers) r.Must($"{f}: methods added/changed but {cls}Tests.cs was not added or updated");
            else r.Should($"{f}: changed without a test change — confirm the behaviour is covered");
        }

        // 4. Documentation drift
        r.Section("Documentation");
        foreach (var f in changed.Where(x => Regex.IsMatch(Path.GetFileName(x), @"^appsettings.*\.json$")))
        {
            var before = Git.Run("show", $"{b}:{f}").Out;
            var keys = added.Where(l => l.File == f)
                .SelectMany(l => Regex.Matches(l.Text, @"""([A-Za-z0-9_]+)""\s*:").Select(m => m.Groups[1].Value))
                .Distinct();
            foreach (var k in keys.Where(x => !before.Contains($"\"{x}\"", StringComparison.Ordinal) && !allDocs.Contains(x, StringComparison.Ordinal)))
                r.Must($"New config key '{k}' ({f}) is not documented in any .md file");
        }
        foreach (var v in added.SelectMany(l => Regex.Matches(l.Text, @"GetEnvironmentVariable\(""([A-Z0-9_]{3,})""|process\.env\.([A-Z0-9_]{3,})")
                     .Select(m => m.Groups[1].Success && m.Groups[1].Value.Length > 0 ? m.Groups[1].Value : m.Groups[2].Value)).Distinct())
            if (!allDocs.Contains(v, StringComparison.Ordinal)) r.Should($"Environment variable {v} is not documented");
        if (!docsChanged)
        {
            if (added.Any(l => l.File.EndsWith("Controller.cs", StringComparison.Ordinal) && Regex.IsMatch(l.Text, @"\[(Http(Get|Post|Put|Delete|Patch)|Route)")))
                r.Must("New/changed endpoints — update README.md or docs/");
            if (changed.Any(f => f.Contains("/Migrations/", StringComparison.Ordinal) || Ext(f) == ".sql"))
                r.Must("Database schema/scripts changed — document migration/run steps");
            if (added.Any(l => Ext(l.File) == ".tf" && Regex.IsMatch(l.Text, @"^\s*(variable|output)\s+""")))
                r.Must("Terraform variables/outputs changed — update the module README");
        }
        foreach (var f in changed.Where(x => Ext(x) == ".tf" && File.Exists(x)))
            foreach (Match m in Regex.Matches(File.ReadAllText(f), @"variable\s+""(\w+)""\s*\{(.*?)\n\}", RegexOptions.Singleline))
                if (!m.Groups[2].Value.Contains("description", StringComparison.Ordinal))
                    r.Must($"{f}: variable '{m.Groups[1].Value}' has no description");
        if (File.Exists("CHANGELOG.md") && !changed.Contains("CHANGELOG.md")) r.Must("CHANGELOG.md not updated");
        foreach (var f in changed.Where(x => Ext(x) == ".md" && File.Exists(x)))
            foreach (Match m in Regex.Matches(File.ReadAllText(f), @"\]\(([^)#:\s]+)(#[^)]*)?\)"))
                if (!File.Exists(Path.Combine(Path.GetDirectoryName(f) ?? "", m.Groups[1].Value)) &&
                    !Directory.Exists(Path.Combine(Path.GetDirectoryName(f) ?? "", m.Groups[1].Value)))
                    r.Must($"{f}: broken link → {m.Groups[1].Value}");

        // 5. Comments that may now be stale (code under an untouched comment changed)
        r.Section("Comments");
        foreach (var (file, line) in Diff.ModifiedHunkStarts(Git.Run("diff", "-U0", "--no-color", b, "HEAD").Out)
                     .Where(h => Ext(h.File) is ".cs" or ".js" && !Rules.Skip(h.File) && File.Exists(h.File)))
        {
            var src = File.ReadAllLines(file);
            if (line >= 2 && line - 2 < src.Length && Regex.IsMatch(src[line - 2], @"^\s*(//|/\*|\*)"))
                r.Should($"Check the comment above {file}:{line} still matches the changed code");
        }

        // 6. PR hygiene
        r.Section("PR hygiene");
        var size = Git.Lines("diff", "--numstat", b, "HEAD")
            .Sum(l => l.Split('\t').Take(2).Sum(n => int.TryParse(n, out var x) ? x : 0));
        if (size > 400) r.Should($"PR changes {size} lines — split it (reviewers and AI miss more in big PRs)");
        var subjects = Git.Lines("log", "--format=%s", $"{b}..HEAD");
        if (subjects.Any(s => !Conventional.IsMatch(s) && !s.StartsWith("Merge", StringComparison.Ordinal)))
            r.Should("Some commit messages don't follow 'type(scope): summary' — reword or squash");
        if (!WorkItem.IsMatch(Git.Run("log", "--format=%B", $"{b}..HEAD").Out))
            r.Must("No Azure DevOps work item (#1234) linked in the commits");
        if (Git.Lines("status", "--porcelain").Count > 0) r.Should("Uncommitted changes in the working tree");

        // 7. Trimmed diff for the AI review skill: changed lines + 5 context, no generated files
        Directory.CreateDirectory(".pr-check");
        var diff = Git.Run("diff", "-U5", "-w", "--diff-algorithm=histogram", "--no-color", b, "HEAD", "--", ".",
            ":!**/packages.lock.json", ":!package-lock.json", ":!**/*.min.js", ":!**/*.min.css", ":!**/wwwroot/lib/**",
            ":!**/Migrations/*.Designer.cs", ":!**/Migrations/*ModelSnapshot.cs", ":!**/*.png", ":!**/*.jpg", ":!**/*.svg",
            ":!.terraform.lock.hcl").Out;
        File.WriteAllText(".pr-check/diff.patch", diff);
        r.Info($"Trimmed diff for AI review: .pr-check/diff.patch ({diff.Length / 1024} KB ≈ {diff.Length / 4:N0} tokens)");
        if (diff.Length > 120 * 1024) r.Should("Diff is over 120 KB — too large for a reliable AI review; split the PR");

        return r.Finish(".pr-check/report.md");
    }

    // ----- agent-guard: Copilot preToolUse + Claude Code PreToolUse hook ---------------------
    // Copilot reads the JSON on stdout; Claude Code blocks on exit code 2 and shows stderr.
    static readonly Regex AgentProtectedFile = new(
        @"(^|[\\/""'\s])(\.env|appsettings\.(Development|Local|Production)\.json|secrets\.json|[\w.-]+\.tfstate|[\w.-]+\.tfvars|id_rsa|[\w.-]+\.(pfx|pem|key))([""'\s,}]|$)",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);
    static readonly Regex AgentDangerousCommand = new(
        @"git\s+push\b.*(--force|-f\b|\b(main|master|develop)\b)|git\s+reset\s+--hard|rm\s+-rf?\s+[/~.]|Remove-Item\b.*-Recurse|terraform\s+(apply|destroy)|DROP\s+(DATABASE|TABLE)|--no-verify",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    public static int AgentGuard(string input)
    {
        var (deny, reason) = AgentDecision(input);
        if (!deny) return 0;
        Console.WriteLine($"{{\"permissionDecision\":\"deny\",\"permissionDecisionReason\":\"{JsonEncodedText.Encode(reason)}\"}}");
        Console.Error.WriteLine(reason);
        return 2;
    }

    public static (bool Deny, string Reason) AgentDecision(string input)
    {
        string tool = "", argsText = input;
        try
        {
            using var doc = JsonDocument.Parse(input);
            var rootEl = doc.RootElement;
            if (rootEl.ValueKind == JsonValueKind.Object)
            {
                if (rootEl.TryGetProperty("toolName", out var t) || rootEl.TryGetProperty("tool_name", out t)) tool = t.ToString();
                if (rootEl.TryGetProperty("toolArgs", out var a) || rootEl.TryGetProperty("tool_input", out a)) argsText = a.ToString();
            }
        }
        catch (JsonException) { /* unknown format: fall back to scanning the raw text */ }

        var writes = Regex.IsMatch(tool, "edit|write|create|replace|patch|delete|insert", RegexOptions.IgnoreCase);
        if (writes && AgentProtectedFile.IsMatch(argsText))
            return (true, "Protected file (secrets/state/keys). Edit it manually; never let the agent change it.");
        if (AgentDangerousCommand.IsMatch(argsText))
            return (true, "Blocked command (force push / push to protected branch / hard reset / recursive delete / terraform apply / DROP / --no-verify). Ask the developer to run it.");
        return (false, "");
    }

    // ----- doctor -----------------------------------------------------------------------------
    public static int Doctor()
    {
        var bad = false;
        var sdk = Proc.Run("dotnet", "--version").Out.Trim();
        var want = File.Exists("global.json") ? Regex.Match(File.ReadAllText("global.json"), @"""version""\s*:\s*""(\d+)").Groups[1].Value : "";
        Check(sdk.Split('.')[0] == want || want == "", $".NET SDK {sdk} (repo expects {want}.x from global.json)");
        var hooks = Git.Run("config", "core.hooksPath").Out.Trim();
        Check(hooks == ".husky", $"git hooks active (core.hooksPath = '{hooks}'; expected '.husky' — run: dotnet tool restore && dotnet husky install)");
        var tools = Proc.Run("dotnet", "tool", "list", "--local").Out;
        Check(tools.Contains("husky", StringComparison.OrdinalIgnoreCase), "Husky.Net restored (run: dotnet tool restore)");
        Check(Git.Run("config", "user.email").Out.Trim().Length > 0, "git user.email configured");
        if (bad) { Out.Fail("Doctor found problems (see above)."); return 1; }
        Out.Ok("Machine is correctly set up.");
        return 0;

        void Check(bool ok, string what) { if (ok) Out.Ok(what); else { Out.Fail(what); bad = true; } }
    }
}

// =============================================================================
// Diff parsing
// =============================================================================
static class Diff
{
    static readonly Regex Hunk = new(@"^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@", RegexOptions.Compiled);

    /// <summary>Added lines from a unified diff (-U0), with file and new line number.</summary>
    public static IEnumerable<Line> Added(string diff)
    {
        string? file = null; var n = 0;
        foreach (var raw in diff.Split('\n'))
        {
            var l = raw.TrimEnd('\r');
            if (l.StartsWith("+++ ", StringComparison.Ordinal)) { file = l.StartsWith("+++ b/", StringComparison.Ordinal) ? l[6..] : null; continue; }
            var h = Hunk.Match(l);
            if (h.Success) { n = int.Parse(h.Groups[3].Value); continue; }
            if (file is not null && l.StartsWith('+')) { yield return new Line(file, n, l[1..]); n++; }
        }
    }

    /// <summary>Start line of hunks that MODIFIED existing lines (not pure additions).</summary>
    public static IEnumerable<(string File, int Line)> ModifiedHunkStarts(string diff)
    {
        string? file = null;
        foreach (var raw in diff.Split('\n'))
        {
            var l = raw.TrimEnd('\r');
            if (l.StartsWith("+++ ", StringComparison.Ordinal)) { file = l.StartsWith("+++ b/", StringComparison.Ordinal) ? l[6..] : null; continue; }
            var h = Hunk.Match(l);
            if (!h.Success || file is null) continue;
            var oldCount = h.Groups[2].Success ? int.Parse(h.Groups[2].Value) : 1;
            if (oldCount > 0) yield return (file, int.Parse(h.Groups[3].Value));
        }
    }
}

// =============================================================================
// Report, output, processes
// =============================================================================
sealed class Report(string title)
{
    readonly StringBuilder md = new($"# {title}\n");
    int must, should;

    public void Section(string name) { md.Append($"\n## {name}\n"); Out.Step(name); }
    public void Must(string m) => Add(Level.Must, m);
    public void Should(string m) => Add(Level.Should, m);
    public void Info(string m) { md.Append($"- ℹ️ {m}\n"); Console.WriteLine($"  {m}"); }

    public void Add(Level level, string m)
    {
        if (level == Level.Must) { must++; md.Append($"- ❌ **MUST FIX:** {m}\n"); Out.Fail(m, indent: true); }
        else { should++; md.Append($"- ⚠️ **SHOULD FIX:** {m}\n"); Out.Warn(m, indent: true); }
    }

    public int Finish(string? path = null)
    {
        md.Append($"\n---\n**Result:** {must} must-fix, {should} should-fix\n");
        if (path is not null) { Directory.CreateDirectory(Path.GetDirectoryName(path)!); File.WriteAllText(path, md.ToString()); }
        var where = path is null ? "" : $" Report: {path}";
        Console.WriteLine();
        if (must > 0) { Out.Fail($"{must} must-fix, {should} should-fix.{where}"); return 1; }
        if (should > 0) Out.Warn($"{should} should-fix items — fix them to avoid review comments.{where}");
        else Out.Ok($"All checks passed.{where}");
        return 0;
    }
}

static class Out
{
    static readonly bool Color = !Console.IsOutputRedirected && Environment.GetEnvironmentVariable("NO_COLOR") is null;
    static string C(string code, string s) => Color ? $"\u001b[{code}m{s}\u001b[0m" : s;
    public static void Step(string s) => Console.WriteLine(C("36", $"▶ {s}"));
    public static void Ok(string s) => Console.WriteLine(C("32", $"✔ {s}"));
    public static void Warn(string s, bool indent = false) => Console.WriteLine(C("33", $"{(indent ? "  " : "")}⚠ {s}"));
    public static void Fail(string s, bool indent = false) => Console.Error.WriteLine(C("31", $"{(indent ? "  " : "")}✖ {s}"));
}

static class Proc
{
    public static (int Code, string Out) Run(string exe, params string[] args)
    {
        try
        {
            var psi = new ProcessStartInfo(exe) { RedirectStandardOutput = true, RedirectStandardError = true, UseShellExecute = false };
            foreach (var a in args) psi.ArgumentList.Add(a);
            using var p = Process.Start(psi)!;
            var stdout = p.StandardOutput.ReadToEndAsync();
            var stderr = p.StandardError.ReadToEndAsync();
            p.WaitForExit();
            return (p.ExitCode, stdout.Result);
        }
        catch (System.ComponentModel.Win32Exception) { return (127, ""); }
    }
}

static class Git
{
    public static (int Code, string Out) Run(params string[] args) => Proc.Run("git", args);
    public static List<string> Lines(params string[] args) =>
        [.. Run(args).Out.Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)];
    public static string Branch() => Run("branch", "--show-current").Out.Trim();
}

// =============================================================================
// Self-test: proves the checker catches what it claims to. Runs first in CI.
// =============================================================================
static class SelfTest
{
    public static int Run()
    {
        var failed = 0; var passed = 0;
        void Expect(bool ok, string name) { if (ok) { passed++; Out.Ok(name); } else { failed++; Out.Fail(name); } }
        bool Flags(string file, string code, string messageStart) =>
            Rules.Scan([new Line(file, 1, code)], Rules.Pr).Any(x => x.Rule.Message.StartsWith(messageStart, StringComparison.Ordinal));
        bool Clean(string file, string code) => !Rules.Scan([new Line(file, 1, code)], Rules.Pr).Any();

        Out.Step("Rules catch real problems");
        Expect(Flags("a.cs", "var total = _svc.GetTotalAsync(id).Result;", "Sync-over-async"), "sync-over-async");
        Expect(Flags("a.cs", "var sql = $\"SELECT * FROM Orders WHERE Id = {id}\";", "SQL built from strings"), "SQL injection risk");
        Expect(Flags("a.cs", "var sql = $\"SELECT * FROM Orders WHERE Id = {id}\";", "SELECT *"), "SELECT *");
        Expect(Flags("a.cs", "try { Save(); } catch (Exception) { }", "Empty catch"), "empty catch");
        Expect(Flags("a.cs", "try { Save(); } catch (Exception ex) { Log(ex); }", "Catching base Exception"), "catch Exception");
        Expect(Flags("a.cs", "return View(cart!.Items);", "Null-forgiving"), "null-forgiving");
        Expect(Flags("a.cs", "public async void Load() { }", "async void"), "async void");
        Expect(Flags("a.cs", "Console.WriteLine(total);", "Debug output"), "Console.WriteLine");
        Expect(Flags("a.cs", "// TODO handle discount", "TODO"), "TODO");
        Expect(Flags("a.cs", "// var old = Legacy(id);", "Commented-out code"), "commented-out code");
        Expect(Flags("a.cs", "const string Password = \"SuperSecret123\";", "Hard-coded credential"), "hard-coded password");
        Expect(Flags("a.json", "\"Default\": \"Server=x;Database=y;Password=abc123;\"", "Password inside"), "password in connection string");
        Expect(Flags("a.js", "$(\"#box\").html(msg);", "jQuery"), "jQuery .html(variable)");
        Expect(Flags("a.js", "console.log(msg);", "Debug output"), "console.log");
        Expect(Flags("a.js", "if (a == b) {", "== / !="), "== in JS");
        Expect(Flags("a.sql", "DELETE FROM Orders;", "UPDATE/DELETE without WHERE"), "DELETE without WHERE");
        Expect(Flags("main.tf", "admin_password = \"P@ssw0rd123\"", "Secret-looking value"), "secret in Terraform");

        Out.Step("No false alarms on good code");
        Expect(Clean("a.cs", "var total = await _svc.GetTotalAsync(id, ct);"), "await is fine");
        Expect(Clean("a.cs", "if (cart is null) return NotFound();"), "is null is fine");
        Expect(Clean("a.cs", "var order = await db.Orders.FirstOrDefaultAsync(o => o.Id == id, ct);"), "FirstOrDefaultAsync is fine");
        Expect(Clean("a.cs", "if (!ModelState.IsValid) return View(model);"), "! negation is fine");
        Expect(Clean("a.cs", "var results = items.Select(i => i.Results).ToList();"), ".Results property is fine");
        Expect(Clean("a.js", "$(\"#box\").text(msg);"), ".text() is fine");
        Expect(Clean("a.sql", "UPDATE Orders SET Status = 1 WHERE Id = @Id;"), "UPDATE with WHERE is fine");
        Expect(Clean("README.md", "Never call .Result or Console.WriteLine"), "docs are not scanned");
        Expect(Clean("a.cs", "user.Password = model.Password;"), "assigning a Password property is fine");
        Expect(Clean("a.js", "$list.append($(\"<li>\").text(name));"), "appending a built element is fine");
        Expect(Clean("main.tf", "key_vault_id = \"/subscriptions/abc/vaults/kv\""), "key_vault_id is fine");
        Expect(Flags("a.cs", "var cs = \"Server=x;Password=abc123;\";", "Password inside"), "password in C# connection string");

        Out.Step("Commit messages");
        Expect(Checks.ValidateCommitMessage("stuff", "feature/1", true).Error is not null, "rejects 'stuff'");
        Expect(Checks.ValidateCommitMessage("fix(cart): handle empty cart #4530", "x", true).Error is null, "accepts conventional + work item");
        var auto = Checks.ValidateCommitMessage("fix(cart): handle empty cart", "feature/4530-cart", true);
        Expect(auto.Error is null && auto.NewText?.Contains("#4530", StringComparison.Ordinal) == true, "adds work item from branch name");
        Expect(Checks.ValidateCommitMessage("fix(cart): handle empty cart", "feature/cart", true).Error is not null, "requires a work item");
        Expect(Checks.ValidateCommitMessage("Merge branch 'main'", "x", true).Error is null, "allows merge commits");

        Out.Step("Agent guard (Copilot hooks)");
        Expect(Checks.AgentDecision("""{"toolName":"edit","toolArgs":{"path":"src/appsettings.Development.json"}}""").Deny, "blocks editing appsettings.Development.json");
        Expect(Checks.AgentDecision("""{"toolName":"create","toolArgs":{"path":".env"}}""").Deny, "blocks creating .env");
        Expect(Checks.AgentDecision("""{"toolName":"bash","toolArgs":{"command":"git push --force origin feature/x"}}""").Deny, "blocks force push");
        Expect(Checks.AgentDecision("""{"toolName":"bash","toolArgs":{"command":"git push origin main"}}""").Deny, "blocks push to main");
        Expect(Checks.AgentDecision("""{"toolName":"powershell","toolArgs":{"command":"terraform apply -auto-approve"}}""").Deny, "blocks terraform apply");
        Expect(!Checks.AgentDecision("""{"toolName":"edit","toolArgs":{"path":"src/OrderService.cs"}}""").Deny, "allows normal edits");
        Expect(!Checks.AgentDecision("""{"toolName":"bash","toolArgs":{"command":"dotnet test"}}""").Deny, "allows dotnet test");
        Expect(!Checks.AgentDecision("not json at all").Deny, "unknown input does not block work");
        Expect(Checks.AgentDecision("""{"tool_name":"Edit","tool_input":{"file_path":"/repo/.env"}}""").Deny, "blocks Claude Code editing .env");
        Expect(Checks.AgentDecision("""{"tool_name":"Bash","tool_input":{"command":"terraform apply"}}""").Deny, "blocks Claude Code terraform apply");
        Expect(!Checks.AgentDecision("""{"tool_name":"Write","tool_input":{"file_path":"/repo/src/OrderService.cs"}}""").Deny, "allows Claude Code normal writes");

        Out.Step("Diff parsing");
        const string sample = "diff --git a/x.cs b/x.cs\n--- a/x.cs\n+++ b/x.cs\n@@ -10,2 +10,3 @@\n-old\n+new1\n+new2\n@@ -0,0 +20,1 @@\n+added\n";
        var lines = Diff.Added(sample).ToList();
        Expect(lines.Count == 3 && lines[0] == new Line("x.cs", 10, "new1") && lines[2].Number == 20, "added lines and numbers");
        Expect(Diff.ModifiedHunkStarts(sample).Count() == 1, "modified hunks detected");

        Console.WriteLine();
        if (failed > 0) { Out.Fail($"selftest: {failed} failed, {passed} passed"); return 1; }
        Out.Ok($"selftest: all {passed} checks passed");
        return 0;
    }
}
