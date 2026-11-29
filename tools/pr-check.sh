#!/usr/bin/env bash
# =============================================================================
# pr-check.sh — STRICT self-review of your branch BEFORE you open a Pull Request.
#
# Goal: everything an AI/human reviewer would comment on is found and fixed here.
#
#   ./tools/pr-check.sh            # all checks + AI review
#   ./tools/pr-check.sh --fix      # auto-fix formatting, lint, spelling first
#   ./tools/pr-check.sh --no-ai    # deterministic checks only (fast; used by pre-push)
#   ./tools/pr-check.sh --ai-force # run AI review even if must-fix items exist (costs tokens)
#
# Env:
#   BASE=origin/develop            # branch you will merge into (default origin/main)
#   PR_REVIEW_CMD="..."            # custom AI command; reads the prompt on stdin
#   AI_MAX_KB=120                  # max diff size sent to AI (~30k tokens); larger PRs must be split
#   AI_TIMEOUT=600                 # seconds before the AI step is abandoned (never hangs a push)
#   SKIP_BUILD=1                   # skip build/test (CI runs them in a separate job)
#
# Token savers: AI runs only after all deterministic checks pass, sees only changed lines
# (+5 context, whitespace ignored, generated files excluded), and identical diffs reuse the
# cached review instead of paying again.
#
# Output: .pr-check/report.md  (exit 1 if any MUST-FIX item)
# =============================================================================
set -uo pipefail
cd "$(git rev-parse --show-toplevel)" || exit 1
source .githooks/_common.sh

FIX=0; AI=1; AI_FORCE=0
for a in "$@"; do
  case $a in --fix) FIX=1 ;; --no-ai) AI=0 ;; --ai-force) AI_FORCE=1 ;; esac
done
AI_MAX_KB=${AI_MAX_KB:-120}; AI_TIMEOUT=${AI_TIMEOUT:-600}; SKIP_BUILD=${SKIP_BUILD:-0}

BASE=${BASE:-origin/main}
git fetch -q origin 2>/dev/null || warn "Could not fetch origin; comparing with local $BASE"
MB=$(git merge-base "$BASE" HEAD 2>/dev/null) || fail "Cannot find merge-base with $BASE"

OUT=.pr-check; mkdir -p "$OUT"; REPORT="$OUT/report.md"
MUST=0; SHOULD=0
: >"$REPORT"
echo "# PR self-check — $(git branch --show-current) vs $BASE" >>"$REPORT"

must()   { MUST=$((MUST+1));   echo "- ❌ **MUST FIX:** $*" >>"$REPORT"; echo "${red}  ✖ $*${reset}"; }
should() { SHOULD=$((SHOULD+1)); echo "- ⚠️ **SHOULD FIX:** $*" >>"$REPORT"; echo "${yellow}  ⚠ $*${reset}"; }
npxhas() { has npx && npx --no-install "$1" --version >/dev/null 2>&1; }
section(){ echo -e "\n## $*" >>"$REPORT"; step "$*"; }

files()  { git diff --name-only --diff-filter=ACMR "$MB" HEAD -- "$@" 2>/dev/null; }
added()  { git diff -U0 "$MB" HEAD -- "$@" 2>/dev/null | grep -E '^\+[^+]' ; }   # added lines only
# Added lines that match a regex, shown as file:line
hits() {  # $1 = regex, rest = pathspecs
  local re=$1; shift
  git diff -U0 "$MB" HEAD -- "$@" ':!tools/**' ':!.githooks/**' 2>/dev/null | RE="$re" awk '
    /^\+\+\+ b\// { f=substr($0,7); next }
    /^@@/ { split($3,a,","); n=substr(a[1],2)+0; next }
    /^\+/ { if (substr($0,2) ~ ENVIRON["RE"]) print f ":" n ": " substr($0,2); n++ }'
}

ALL=$(files); CS=$(files '*.cs'); JS=$(files '*.js' ':!*.min.js' ':!**/lib/**'); SQL=$(files '*.sql')
TF=$(files '*.tf'); MD=$(files '*.md'); CSHTML=$(files '*.cshtml')
[[ -z "$ALL" ]] && { ok "No changes vs $BASE"; exit 0; }

# -----------------------------------------------------------------------------
# 0. Auto-fix (so trivial comments never happen)
# -----------------------------------------------------------------------------
if (( FIX )); then
  section "Auto-fix"
  has dotnet && [[ -n "$CS" ]] && dotnet format >/dev/null 2>&1 && echo "  dotnet format applied"
  [[ -n "$JS" ]] && npxhas eslint && { npx --no-install eslint --fix $JS >/dev/null 2>&1; npx --no-install prettier --write $JS >/dev/null 2>&1; echo "  eslint/prettier applied"; }
  [[ -n "$SQL" ]] && has sqlfluff && sqlfluff fix -f $SQL >/dev/null 2>&1 && echo "  sqlfluff fix applied"
  [[ -n "$TF" ]] && has terraform && terraform fmt -recursive >/dev/null && echo "  terraform fmt applied"
  [[ -n "$MD" ]] && npxhas markdownlint-cli2 && npx --no-install markdownlint-cli2 --fix $MD >/dev/null 2>&1 && echo "  markdownlint fix applied"
  git diff --quiet || warn "Auto-fixes changed files — review and commit them."
fi

# -----------------------------------------------------------------------------
# 1. Build, analyzers, tests (the basics must be green)
# -----------------------------------------------------------------------------
section "Build & tests"
SLN=$(ls ./*.sln ./*.slnx 2>/dev/null | head -1)
if [[ -n "$CS" ]] && has dotnet && [[ "$SKIP_BUILD" != "1" ]] && [[ -n "$SLN" ]]; then
  dotnet format --verify-no-changes >/dev/null 2>&1 || must "C# formatting/analyzer issues — run with --fix"
  if dotnet build -c Debug -v q --nologo >"$OUT/build.log" 2>&1; then
    rm -rf "$OUT/coverage"
    dotnet test --no-build -v q --nologo --collect:"XPlat Code Coverage" --results-directory "$OUT/coverage" >"$OUT/test.log" 2>&1 \
      || must "Tests failed (see .pr-check/test.log)"
    # New-code coverage: lines YOU changed must be tested (same gate as the pipeline)
    mapfile -t COV < <(find "$OUT/coverage" -name coverage.cobertura.xml 2>/dev/null)
    if (( ${#COV[@]} )) && has diff-cover; then
      diff-cover "${COV[@]}" --compare-branch="$BASE" --fail-under="${NEW_CODE_COVERAGE:-90}" >"$OUT/diff-cover.log" 2>&1 \
        || must "New/changed lines are under ${NEW_CODE_COVERAGE:-90}% covered (see .pr-check/diff-cover.log for the exact lines)"
    fi
  else
    must "Build failed (see .pr-check/build.log)"
  fi
fi
if [[ -n "$JS" ]] && npxhas eslint; then
  npx --no-install eslint --max-warnings=0 $JS >"$OUT/eslint.log" 2>&1 || must "ESLint issues (see .pr-check/eslint.log)"
fi
[[ -n "$JS" ]] && ! npxhas eslint && should "ESLint not installed — run npm i (JS not linted)"
[[ -n "$SQL" ]] && has sqlfluff && { sqlfluff lint $SQL >"$OUT/sql.log" 2>&1 || must "SQL lint issues (see .pr-check/sql.log)"; }
[[ -n "$TF" ]] && has terraform && { terraform fmt -check -recursive >/dev/null || must "Terraform not formatted"; }

# -----------------------------------------------------------------------------
# 2. Leftovers reviewers always flag
# -----------------------------------------------------------------------------
section "Leftovers & debug code"
while read -r h; do [[ -n "$h" ]] && must "TODO/FIXME/HACK added — finish it or create a work item: $h"; done \
  < <(hits '(TODO|FIXME|HACK|XXX)' .)
while read -r h; do [[ -n "$h" ]] && must "Debug output left in: $h"; done \
  < <(hits '(Console\.Write|Debug\.Write|Debugger\.Break|Thread\.Sleep\()' '*.cs'; hits '(console\.(log|debug)\(|debugger;|alert\()' '*.js' '*.cshtml')
while read -r h; do [[ -n "$h" ]] && must "Commented-out code (Git keeps history — delete it): $h"; done \
  < <(hits '^[[:space:]]*//[[:space:]]*([a-zA-Z_.]+\(.*\)|.*=[^=].*);[[:space:]]*$' '*.cs' '*.js'; hits '^[[:space:]]*--[[:space:]]*(SELECT|INSERT|UPDATE|DELETE|DROP) ' '*.sql')
while read -r h; do [[ -n "$h" ]] && must "Pragma/suppression added — fix the warning instead or justify it: $h"; done \
  < <(hits '(#pragma warning disable|SuppressMessage|eslint-disable|tflint-ignore|noqa)' .)

# -----------------------------------------------------------------------------
# 3. Risky logic patterns (null, async, security, data)
# -----------------------------------------------------------------------------
section "Risky logic patterns"
risk() { local level=$1 msg=$2 re=$3; shift 3; while read -r h; do [[ -n "$h" ]] && $level "$msg: $h"; done < <(hits "$re" "$@"); }
# Null safety
risk must   "Null-forgiving '!' hides a possible null"           '[A-Za-z0-9_)\]]![.;,)]'                 '*.cs'
risk should ".First()/.Single() throws on empty — use FirstOrDefault + null check, or prove non-empty" '\.(First|Single|Last)\(\)' '*.cs'
risk should "Use 'is null' / 'is not null' instead of == null"   '[!=]= null'                              '*.cs'
# Async
risk must   "Sync-over-async (.Result / .Wait()) can deadlock"   '\.(Result|Wait\(\))[^A-Za-z]'           '*.cs'
risk must   "async void (only allowed for event handlers)"       'async void '                             '*.cs'
# Exceptions
risk must   "Catching base Exception — catch specific types"     'catch[[:space:]]*\([[:space:]]*Exception' '*.cs'
risk must   "Empty catch swallows errors"                        'catch[^{]*\{[[:space:]]*\}'             '*.cs' '*.js'
risk should "throw ex; resets the stack trace — use throw;"      'throw [a-z]+;'                           '*.cs'
# Security
risk must   "SQL built by string concat/interpolation — use parameters" '(\$"|"[^"]*"[[:space:]]*\+).*(SELECT|INSERT|UPDATE|DELETE|WHERE) ' '*.cs'
risk must   "Html.Raw with possible user data (XSS)"             'Html\.Raw\('                              '*.cshtml' '*.cs'
risk must   "jQuery .html()/.append() with a variable (XSS) — use .text()" '\.(html|append|prepend)\([^)"'\''<]' '*.js' '*.cshtml'
risk must   "eval / new Function"                                '(eval\(|new Function\()'                  '*.js'
risk must   "Hard-coded credential/connection string"            '([Pp]assword|[Pp]wd|[Ss]ecret|[Aa]pi[Kk]ey)[[:space:]]*[=:][[:space:]]*"[^"]{4,}"' '*.cs' '*.js' '*.json' '*.tf'
# Data / SQL
risk must   "SELECT * — list the columns"                        'SELECT[[:space:]]+\*'                     '*.sql' '*.cs'
risk must   "UPDATE/DELETE without WHERE"                        '^[[:space:]]*(DELETE FROM|UPDATE)[^;]*;[[:space:]]*$' '*.sql'
risk should "NOLOCK can return dirty data"                       'NOLOCK'                                   '*.sql'
# MVC
for f in $(files '*Controller.cs'); do
  if git diff "$MB" HEAD -- "$f" | grep -qE '^\+.*\[HttpPost' && ! grep -qE 'ValidateAntiForgeryToken|AutoValidateAntiforgeryToken' "$f"; then
    must "$f: [HttpPost] without [ValidateAntiForgeryToken]"
  fi
  if grep -qE 'DbContext|SqlConnection|\.ExecuteSql' "$f"; then
    should "$f: data access inside a controller — move to a service/repository"
  fi
done
# Terraform
risk must   "Secret-looking value in Terraform"                  '(password|secret|key)[[:space:]]*=[[:space:]]*"[^"$]{4,}"' '*.tf'
for f in $TF; do
  grep -qE '^variable ' "$f" && awk '/^variable /{v=$2; d=0} /description/{d=1} /^}/{ if(v!="" && !d) print v; v="" }' "$f" \
    | while read -r v; do [[ -n "$v" ]] && must "$f: variable $v has no description"; done
done

# -----------------------------------------------------------------------------
# 4. Tests for changed code
# -----------------------------------------------------------------------------
section "Tests for changed code"
for f in $CS; do
  [[ "$f" =~ (Tests?/|\.Tests?\.|/Migrations/|Program\.cs|Startup\.cs|\.Designer\.cs|AssemblyInfo) ]] && continue
  cls=$(basename "$f" .cs)
  if ! echo "$ALL" | grep -qiE "${cls}Tests?\.cs"; then
    if git diff "$MB" HEAD -- "$f" | grep -qE '^\+.*(public|internal|protected).*\(.*\)'; then
      must "$f changed methods but ${cls}Tests.cs was not added/updated"
    else
      should "$f changed but no test file changed — confirm behaviour is covered"
    fi
  fi
done
for f in $JS; do
  b=$(basename "$f" .js); [[ "$b" =~ \.test$|\.spec$ ]] && continue
  echo "$ALL" | grep -qE "${b}\.(test|spec)\.js" || should "$f changed without a ${b}.test.js"
done

# -----------------------------------------------------------------------------
# 5. Documentation drift — does any .md need updating?
# -----------------------------------------------------------------------------
section "Documentation (README / docs / CHANGELOG)"
DOCS_CHANGED=$(echo "$MD" | grep -c . || true)
needs_docs() { (( DOCS_CHANGED == 0 )) && must "$1 — update README.md or docs/"; }

# New config keys in appsettings must be documented
for f in $(files '*appsettings*.json'); do
  for k in $(git diff -U0 "$MB" HEAD -- "$f" | grep -E '^\+[^+]' | grep -oE '"[A-Za-z0-9_]+"[[:space:]]*:' | grep -oE '[A-Za-z0-9_]+' | sort -u); do
    git show "$MB:$f" 2>/dev/null | grep -q "\"$k\"" && continue   # existed before
    grep -rqs --include='*.md' "$k" . || must "New config key '$k' ($f) is not documented in any .md file"
  done
done
# New environment variables
for v in $(added '*.cs' '*.js' '*.ps1' '*.sh' '*.yml' | grep -oE 'GetEnvironmentVariable\("[A-Z0-9_]+"|process\.env\.[A-Z0-9_]+|\$\{?[A-Z][A-Z0-9_]{3,}' | grep -oE '[A-Z][A-Z0-9_]{3,}' | sort -u); do
  grep -rqs --include='*.md' "$v" . || should "Environment variable $v is not documented"
done
# Public surface changes → docs
[[ -n "$(files '*Controller.cs')" ]] && git diff "$MB" HEAD -- '*Controller.cs' | grep -qE '^\+.*\[(Http(Get|Post|Put|Delete)|Route)' \
  && needs_docs "New/changed endpoints or routes"
[[ -n "$(files '*.csproj' 'package.json')" ]] && git diff "$MB" HEAD -- '*.csproj' 'package.json' | grep -qE '^\+.*(PackageReference|"[a-z@].*":)' \
  && should "Dependencies added — mention in README if setup changes"
[[ -n "$(files '**/Migrations/*' '*.sql')" ]] && needs_docs "Database schema changed (document migration/run steps)"
# Terraform module docs
if [[ -n "$TF" ]]; then
  git diff "$MB" HEAD -- '*.tf' | grep -qE '^\+(variable|output) ' && needs_docs "Terraform variables/outputs changed"
  if has terraform-docs; then
    for d in $(echo "$TF" | xargs -n1 dirname | sort -u); do
      [[ -f "$d/README.md" ]] && ! terraform-docs markdown table --output-check "$d" >/dev/null 2>&1 \
        && must "$d/README.md is out of date — run: terraform-docs markdown table --output-file README.md $d"
    done
  fi
fi
# CHANGELOG
[[ -f CHANGELOG.md ]] && ! echo "$ALL" | grep -qx CHANGELOG.md && must "CHANGELOG.md not updated"
# Markdown quality + broken relative links in changed .md files
if [[ -n "$MD" ]]; then
  npxhas markdownlint-cli2 && { npx --no-install markdownlint-cli2 $MD >"$OUT/md.log" 2>&1 || must "Markdown lint issues (see .pr-check/md.log)"; }
  for f in $MD; do
    grep -oE '\]\([^)#:]+\)' "$f" | sed -E 's/\]\(([^)]+)\)/\1/' | while read -r l; do
      [[ -e "$(dirname "$f")/$l" ]] || must "$f: broken link → $l"
    done
  done
fi

# -----------------------------------------------------------------------------
# 6. Comments & spelling
# -----------------------------------------------------------------------------
section "Comments & spelling"
if npxhas cspell && [[ -f cspell.json ]]; then
  # shellcheck disable=SC2086
  npx --no-install cspell --no-progress --no-summary $ALL >"$OUT/spelling.log" 2>&1 || must "Spelling mistakes (see .pr-check/spelling.log)"
fi
# Comment above a changed line but the comment itself was not touched → may be stale
for f in $CS $JS; do
  git diff -U1 "$MB" HEAD -- "$f" | awk -v f="$f" '
    /^@@/ { split($3,a,","); n=substr(a[1],2)+0; prev=""; next }
    /^ / { if ($0 ~ /^ [[:space:]]*(\/\/|\/\*|\*)/) { prev=n } else prev=""; n++; next }
    /^\+/ { if (prev!="" && $0 !~ /^\+[[:space:]]*(\/\/|\/\*|\*)/) print f ":" prev; prev=""; n++; next }' \
  | sort -u | while read -r h; do should "Check comment is still accurate after the code below changed: $h"; done
done
# XML doc <param> mismatches are compiler errors (CS1572/CS1573) via Directory.Build.props

# -----------------------------------------------------------------------------
# 7. PR hygiene
# -----------------------------------------------------------------------------
section "PR hygiene"
LINES=$(git diff --numstat "$MB" HEAD | awk '{s+=$1+$2} END{print s+0}')
(( LINES > 400 )) && should "PR is $LINES changed lines — split it (reviewers miss more in big PRs)"
git log --format=%s "$MB"..HEAD | grep -vqE '^(feat|fix|refactor|test|docs|chore|perf|build|ci|infra|db)(\(|:|!)' \
  && should "Some commit messages don't follow 'type(scope): summary' — squash/reword"
git log --format=%B "$MB"..HEAD | grep -qE '#[0-9]+' || must "No Azure DevOps work item (#1234) linked in commits"
git status --porcelain | grep -q . && should "Uncommitted changes in working tree"

# -----------------------------------------------------------------------------
# 8. AI deep review (logic, edge cases, docs, naming) — runs LOCALLY on your diff
# -----------------------------------------------------------------------------
if (( AI )); then
  section "AI deep review"
  if (( MUST > 0 && ! AI_FORCE )); then
    # Biggest token saver: don't pay an AI to repeat what the free checks already found.
    warn "Skipped: fix the $MUST must-fix item(s) first (AI tokens are spent only on clean code). Use --ai-force to override."
    echo "- ℹ️ AI review skipped until deterministic must-fix items are resolved." >>"$REPORT"
  else
    PROMPT="$OUT/ai-prompt.md"; DIFF="$OUT/ai-diff.patch"
    # Only what matters: changed lines + 5 context, ignore whitespace, drop generated/vendored/binary files
    git diff -U5 -w --diff-algorithm=histogram --no-color "$MB" HEAD -- . \
      ':!**/packages.lock.json' ':!package-lock.json' ':!**/*.min.js' ':!**/*.min.css' ':!**/wwwroot/lib/**' \
      ':!**/Migrations/*.Designer.cs' ':!**/Migrations/*ModelSnapshot.cs' ':!**/*.svg' ':!**/*.png' ':!**/*.jpg' \
      ':!**/*.ico' ':!**/*.pdf' ':!.terraform.lock.hcl' ':!**/*.tfstate*' ':!graphify-out/**' >"$DIFF"
    kb=$(( $(wc -c <"$DIFF") / 1024 ))
    if (( kb > AI_MAX_KB )); then
      should "Diff is ${kb} KB (> ${AI_MAX_KB} KB) — too big for a reliable AI review. Split the PR (or raise AI_MAX_KB)."
    else
      { cat tools/pr-review-prompt.md
        echo -e "\n## Automated findings already reported (do not repeat)\n"; sed -n '/^- /p' "$REPORT" | head -40
        echo -e "\n## Documentation files that exist\n"; git ls-files '*.md' | grep -vE '(^|/)(node_modules|graphify-out)/' | head -60
        echo -e "\n## Diff (base $BASE)\n\n\`\`\`diff"; cat "$DIFF"; echo '```'
      } >"$PROMPT"

      # Cache: same diff + same prompt template => reuse the previous answer (0 tokens)
      key=$(cat "$PROMPT" | { sha256sum 2>/dev/null || shasum -a 256; } | cut -c1-16)
      CACHE="$OUT/ai-cache/$key.md"; mkdir -p "$OUT/ai-cache"
      to() { if has timeout; then timeout "$AI_TIMEOUT" "$@"; else "$@"; fi; }
      run_ai() {
        if [[ -n "${PR_REVIEW_CMD:-}" ]]; then to bash -c "$PR_REVIEW_CMD" <"$PROMPT"
        elif has copilot; then
          # Read-only: may read files, may NOT write or run shell. No extra instruction files loaded.
          to copilot -p "Read the file .pr-check/ai-prompt.md and perform exactly the review it describes. Output only the review." \
            -s --no-ask-user --no-custom-instructions --allow-all-tools --deny-tool='write' --deny-tool='shell'
        elif has claude; then
          to claude -p "Perform exactly the code review described in the input. Output only the review." <"$PROMPT"
        else return 99; fi
      }
      if [[ -s "$CACHE" ]]; then
        cp "$CACHE" "$OUT/ai-review.md"; rc=0; echo "  (reused cached AI review — 0 tokens)"
      else
        echo "  sending ${kb} KB (~$(( kb * 256 )) tokens) to AI…"
        run_ai >"$OUT/ai-review.md" 2>"$OUT/ai-error.log"; rc=$?
        (( rc == 0 )) && grep -q 'VERDICT:' "$OUT/ai-review.md" && cp "$OUT/ai-review.md" "$CACHE"
      fi
      if (( rc == 99 )); then
        warn "No AI CLI found. In Copilot Chat send:  #file:.pr-check/ai-prompt.md  Do this review."
        echo "- ℹ️ AI review not run automatically — paste \`.pr-check/ai-prompt.md\` into Copilot Chat." >>"$REPORT"
      elif (( rc == 124 )); then
        should "AI review timed out after ${AI_TIMEOUT}s (deterministic checks still apply)"
      elif (( rc != 0 )) || ! grep -q 'VERDICT:' "$OUT/ai-review.md"; then
        should "AI review failed or gave no verdict (see .pr-check/ai-error.log) — deterministic checks still apply"
      else
        echo -e "\n### AI review\n" >>"$REPORT"; cat "$OUT/ai-review.md" >>"$REPORT"
        n=$(grep -cE '\[(BUG|SECURITY|MUST)\]' "$OUT/ai-review.md" || true)
        (( n > 0 )) && { MUST=$((MUST+n)); echo "${red}  ✖ AI review found $n must-fix item(s)${reset}"; }
        grep -q 'VERDICT: NOT READY' "$OUT/ai-review.md" && (( n == 0 )) && should "AI verdict NOT READY — read the AI section of the report"
      fi
    fi
  fi
fi

# -----------------------------------------------------------------------------
echo -e "\n---\n**Result:** $MUST must-fix, $SHOULD should-fix" >>"$REPORT"
echo
if (( MUST > 0 )); then
  fail "$MUST must-fix, $SHOULD should-fix. Full report: $REPORT"
fi
(( SHOULD > 0 )) && warn "$SHOULD should-fix items — fix them to avoid review comments. Report: $REPORT"
ok "Ready for PR. Report: $REPORT"
