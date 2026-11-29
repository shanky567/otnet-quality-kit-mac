#!/usr/bin/env bash
# =============================================================================
# selftest.sh — tests the quality system itself, so a broken hook or script can
# never silently let bad code through. Runs in CI (first job) and locally:
#   bash tools/selftest.sh
# Creates a throw-away repo, plays realistic scenarios, asserts the outcome.
# =============================================================================
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/.githooks/_common.sh"
PASS=0; FAILN=0
pass() { PASS=$((PASS+1)); echo "${green}  ✔ $*${reset}"; }
bad()  { FAILN=$((FAILN+1)); echo "${red}  ✖ $*${reset}"; }
expect_fail() { local name=$1; shift; if "$@" >/tmp/st.out 2>&1; then bad "$name (expected to be blocked)"; sed 's/^/      /' /tmp/st.out | tail -n 5; else pass "$name"; fi; }
expect_ok()   { local name=$1; shift; if "$@" >/tmp/st.out 2>&1; then pass "$name"; else bad "$name (expected to pass)"; sed 's/^/      /' /tmp/st.out | tail -n 8; fi; }
expect_out()  { local name=$1 pattern=$2; if grep -qE -- "$pattern" /tmp/st.out; then pass "$name"; else bad "$name (missing: $pattern)"; fi; }

# ---------------------------------------------------------------------------
step "1. Config files parse"
if has python3; then
  expect_ok "YAML valid"  python3 -c "import yaml,sys;[yaml.safe_load(open(f)) for f in sys.argv[1:]]" "$ROOT/azure-pipelines.yml" "$ROOT/build/renovate-pipeline.yml"
  expect_ok "JSON valid"  python3 -c "import json,sys;[json.load(open(f)) for f in sys.argv[1:]]" "$ROOT/global.json" "$ROOT/package.json" "$ROOT/renovate.json" "$ROOT/cspell.json" "$ROOT/stryker-config.json" "$ROOT/.prettierrc.json"
  expect_ok "MSBuild XML valid" python3 -c "import xml.dom.minidom as m,sys;[m.parse(f) for f in sys.argv[1:]]" "$ROOT/Directory.Build.props" "$ROOT/Directory.Build.targets" "$ROOT/Directory.Packages.props"
else
  echo "  (python3 not found — config parse checks skipped)"
fi
expect_ok "All shell scripts have valid syntax" bash -c "for f in '$ROOT'/.githooks/* '$ROOT'/tools/*.sh; do bash -n \"\$f\" || exit 1; done"
expect_ok "Banned symbols file well-formed" bash -c "! grep -vE '^(\$|#|[TMPFE]:[^;]+;.+)' '$ROOT/BannedSymbols.txt'"

# ---------------------------------------------------------------------------
step "2. Hooks block bad commits"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
cp -r "$ROOT/." "$T/"; rm -rf "$T/.git" "$T/.pr-check" "$T/node_modules"
cd "$T" || exit 1
git init -q -b main; git config user.email selftest@example.com; git config user.name selftest
git config core.hooksPath .githooks; git config commit.gpgsign false
printf "# App\n\nIntro.\n" > README.md; mkdir -p src infra; printf '{\n  "Logging": {}\n}\n' > src/appsettings.json
git add -A
expect_fail "commit directly on main is blocked" git commit -qm "chore: init #1"
git -c core.hooksPath=/dev/null commit -qm "chore: init #1"
git update-ref refs/remotes/origin/main HEAD
git checkout -qb feature/4530-cart

echo 'const password = "SuperSecret123";' > src/secret.js; git add src/secret.js
expect_fail "hard-coded password is blocked" git commit -qm "feat: add secret #4530"
git rm -q --cached src/secret.js; rm src/secret.js

echo 'console.log("x");' > src/dbg.js; git add src/dbg.js
expect_fail "console.log is blocked" git commit -qm "feat: debug #4530"
git rm -q --cached src/dbg.js; rm src/dbg.js

echo 'secret' > .env; git add -f .env
expect_fail ".env file is blocked" git commit -qm "chore: env #4530"
git rm -q --cached .env; rm .env

echo "ok" > note.txt; git add note.txt
expect_fail "bad commit message is blocked" git commit -qm "stuff"
expect_ok   "good commit message passes" git commit -qm "docs: add note"
expect_ok   "work item auto-added from branch name" bash -c "git log -1 --format=%B | grep -q '#4530'"

# ---------------------------------------------------------------------------
step "3. pre-push blocks pushing to protected branches"
expect_fail "push to main is blocked" bash -c "echo 'refs/heads/feature/x abc refs/heads/main def' | .githooks/pre-push"

# ---------------------------------------------------------------------------
step "4. pr-check catches real problems"
mkdir -p src/Web/Controllers
cat > src/Web/Controllers/CartController.cs <<'CS'
public class CartController : Controller
{
    [HttpPost]
    public IActionResult Checkout(int id)
    {
        var cart = _db.Carts.First();
        var total = _svc.GetTotalAsync(id).Result;
        var sql = $"SELECT * FROM Orders WHERE Id = {id}";
        try { Save(); } catch (Exception) { }
        return View(cart!.Items);
    }
}
CS
printf '{\n  "Logging": {},\n  "PaymentGatewayUrl": "https://x"\n}\n' > src/appsettings.json
git add -A; git -c core.hooksPath=/dev/null commit -qm "feat(cart): checkout #4530"
SKIP_BUILD=1 BASE=origin/main bash tools/pr-check.sh --no-ai >/tmp/st.out 2>&1; rc=$?
(( rc != 0 )) && pass "pr-check fails on bad branch" || bad "pr-check should fail on bad branch"
expect_out "detects sync-over-async"        "Sync-over-async"
expect_out "detects SQL injection risk"     "SQL built by string"
expect_out "detects SELECT *"               "SELECT \\*"
expect_out "detects empty catch"            "Empty catch"
expect_out "detects null-forgiving"         "Null-forgiving"
expect_out "detects missing anti-forgery"   "ValidateAntiForgeryToken"
expect_out "detects missing tests"          "CartControllerTests.cs was not"
expect_out "detects undocumented config key" "PaymentGatewayUrl"

step "5. AI step: gated, cached, fails safe"
SKIP_BUILD=1 BASE=origin/main PR_REVIEW_CMD='echo should-not-run' bash tools/pr-check.sh >/tmp/st.out 2>&1
expect_out "AI skipped while must-fix items exist (saves tokens)" "Skipped: fix the"

# Make the branch clean: reset to a docs-only change
git reset -q --hard origin/main; git checkout -q -B feature/4531-docs
printf "\nMore docs.\n" >> README.md; git add -A; git -c core.hooksPath=/dev/null commit -qm "docs: expand readme #4531"
export PR_REVIEW_CMD='cat >/dev/null; printf -- "- [NIT] README.md:2 — fine\nVERDICT: READY\n"'
expect_ok  "clean branch + AI READY passes" env SKIP_BUILD=1 BASE=origin/main bash tools/pr-check.sh
expect_ok  "second run reuses cache (0 tokens)" env SKIP_BUILD=1 BASE=origin/main bash tools/pr-check.sh
expect_out "cache message shown" "reused cached AI review"

rm -rf .pr-check/ai-cache
export PR_REVIEW_CMD='cat >/dev/null; printf -- "- [BUG] README.md:2 — wrong\nVERDICT: NOT READY\n"'
expect_fail "AI [BUG] finding blocks the PR" env SKIP_BUILD=1 BASE=origin/main bash tools/pr-check.sh

rm -rf .pr-check/ai-cache
export PR_REVIEW_CMD='exit 3'
expect_ok  "AI crash does not block (fails safe to deterministic checks)" env SKIP_BUILD=1 BASE=origin/main bash tools/pr-check.sh
expect_out "AI failure reported" "AI review failed"

if has timeout; then
  rm -rf .pr-check/ai-cache
  export PR_REVIEW_CMD='sleep 5'
  expect_ok  "AI hang is cut off by timeout" env AI_TIMEOUT=1 SKIP_BUILD=1 BASE=origin/main bash tools/pr-check.sh
  expect_out "timeout reported" "timed out"
fi
unset PR_REVIEW_CMD

# ---------------------------------------------------------------------------
step "6. Post hooks never break git"
expect_ok "post-merge runs cleanly"    bash -c "git rev-parse HEAD > .git/ORIG_HEAD; .githooks/post-merge"
expect_ok "post-checkout runs cleanly" .githooks/post-checkout "$(git rev-parse HEAD~1)" "$(git rev-parse HEAD)" 1
expect_ok "post-commit runs cleanly"   .githooks/post-commit

echo
if (( FAILN )); then fail "selftest: $FAILN failed, $PASS passed"; fi
ok "selftest: all $PASS checks passed"
