#!/usr/bin/env bash
# =============================================================================
# bootstrap.sh — set up (or repair) a developer machine on macOS or Linux.
#   bash tools/bootstrap.sh          # install / update everything
#   bash tools/bootstrap.sh --check  # only verify (runs tools/doctor.sh)
# Idempotent: safe to run as often as you like. Windows: use tools/bootstrap.ps1.
# =============================================================================
set -uo pipefail
cd "$(git rev-parse --show-toplevel)" || exit 1
source .githooks/_common.sh

[[ "${1:-}" == "--check" ]] && exec bash tools/doctor.sh

brew_has() { has brew; }
ensure() {  # command, brew formula (or "cask:name"), hint
  local cmd=$1 pkg=$2 hint=$3
  if has "$cmd"; then ok "$cmd found"; return; fi
  if brew_has && [[ -n "$pkg" ]]; then
    step "Installing $cmd ($pkg)"
    if [[ "$pkg" == cask:* ]]; then brew install --cask "${pkg#cask:}" >/dev/null 2>&1; else brew install "$pkg" >/dev/null 2>&1; fi
    has "$cmd" && ok "$cmd installed" || warn "$cmd still not found — open a new terminal, or install manually: $hint"
  else
    warn "$cmd missing — $hint"
  fi
}

step "Core tools"
if [[ "$(uname)" == "Darwin" ]] && ! brew_has; then
  warn "Homebrew not found — install it from https://brew.sh, then re-run this script"
fi
ensure git            git                         "https://git-scm.com"
ensure dotnet         cask:dotnet-sdk             "https://dot.net (version in global.json)"
ensure node           node@24                     "https://nodejs.org (version in .nvmrc)"
ensure uv             uv                          "https://docs.astral.sh/uv"
ensure terraform      hashicorp/tap/terraform     "https://developer.hashicorp.com/terraform/install (.terraform-version)"
ensure tflint         tflint                      "https://github.com/terraform-linters/tflint"
ensure gitleaks       gitleaks                    "https://github.com/gitleaks/gitleaks"
ensure terraform-docs terraform-docs              "https://terraform-docs.io"
ensure pwsh           cask:powershell             "needed by Serena's C# support and some scripts"

step "Git hooks"
git config core.hooksPath .githooks
chmod +x .githooks/* tools/*.sh 2>/dev/null
git update-index --chmod=+x .githooks/* tools/*.sh 2>/dev/null || true
ok "hooks active (.githooks)"

if has dotnet; then
  step ".NET local tools (pinned in .config/dotnet-tools.json)"
  [[ -f .config/dotnet-tools.json ]] || dotnet new tool-manifest >/dev/null
  grep -q dotnet-stryker .config/dotnet-tools.json || dotnet tool install dotnet-stryker >/dev/null
  dotnet tool restore >/dev/null && ok "dotnet tools restored"
fi

if has npm; then
  step "Node dev tools (pinned in package-lock.json)"
  if [[ ! -f package-lock.json ]]; then
    npm install --save-dev --save-exact eslint @eslint/js globals prettier eslint-config-prettier cspell markdownlint-cli2 >/dev/null 2>&1
  else
    npm ci --no-audit --no-fund >/dev/null 2>&1
  fi
  [[ -d node_modules ]] && ok "npm tools installed" || warn "npm install failed — run it manually to see why"
fi

if has uv; then
  step "Python dev tools + AI code graph"
  uv tool install --upgrade sqlfluff >/dev/null 2>&1
  uv tool install --upgrade diff-cover >/dev/null 2>&1
  uv tool install --upgrade "graphifyy[sql,terraform]" >/dev/null 2>&1   # double-y = official package
  ok "sqlfluff, diff-cover, graphify installed"
  if has graphify; then
    if [[ -f graphify-out/graph.json ]]; then graphify update . >/dev/null 2>&1; else graphify extract . --code-only >/dev/null 2>&1; fi
    ok "knowledge graph ready (graphify-out/)"
    echo "    Register once with your assistant:  graphify vscode install   |   graphify install --platform copilot"
  fi
fi

step "Verify"
bash tools/doctor.sh
