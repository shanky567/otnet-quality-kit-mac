#!/usr/bin/env bash
# =============================================================================
# doctor.sh — verifies a machine matches the repo's pinned toolchain.
# Exit 1 if a REQUIRED tool is missing or on the wrong major version.
# Run any time something "works on my machine" but not elsewhere.
# =============================================================================
set -uo pipefail
cd "$(git rev-parse --show-toplevel)" || exit 1
source .githooks/_common.sh
bad=0

req() {  # name, command, expected-major (or ""), install hint
  local name=$1 cmd=$2 want=$3 hint=$4 ver
  if ! has "${cmd%% *}"; then echo "${red}  ✖ $name missing — $hint${reset}"; bad=1; return; fi
  ver=$($cmd 2>/dev/null | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -1)
  if [[ -n "$want" && "${ver%%.*}" != "$want" ]]; then
    echo "${yellow}  ⚠ $name $ver (repo expects $want.x) — $hint${reset}"; bad=1
  else
    echo "${green}  ✔ $name ${ver:-ok}${reset}"
  fi
}
opt() {  # optional tool
  local name=$1 cmd=$2 why=$3
  if has "${cmd%% *}"; then echo "${green}  ✔ $name${reset}"; else echo "${yellow}  ○ $name not installed — $why${reset}"; fi
}

dotnet_major=$(grep -oE '"version": *"[0-9]+' global.json 2>/dev/null | grep -oE '[0-9]+$')
node_major=$(cut -d. -f1 .nvmrc 2>/dev/null)
tf_major_minor=$(cut -d. -f1,2 .terraform-version 2>/dev/null)

step "Required"
req ".NET SDK"  "dotnet --version"  "$dotnet_major" "install .NET $dotnet_major SDK (global.json)"
req "Node.js"   "node --version"    "$node_major"   "install Node $node_major LTS (.nvmrc) — nvm/fnm/volta"
req "Git"       "git --version"     ""              "install Git for Windows (includes Git Bash)"
if has terraform; then
  tfv=$(terraform version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)
  [[ "${tfv%.*}" == "$tf_major_minor" ]] && echo "${green}  ✔ Terraform $tfv${reset}" \
    || { echo "${yellow}  ⚠ Terraform $tfv (repo expects $tf_major_minor.x, see .terraform-version) — use tfenv/winget${reset}"; bad=1; }
else echo "${yellow}  ○ Terraform not installed (needed only for infra work)${reset}"; fi

step "Repo wiring"
[[ "$(git config core.hooksPath)" == ".githooks" ]] && echo "${green}  ✔ git hooks active${reset}" \
  || { echo "${red}  ✖ git hooks not active — run: git config core.hooksPath .githooks${reset}"; bad=1; }
[[ -d node_modules ]] && echo "${green}  ✔ node_modules present${reset}" || { echo "${yellow}  ⚠ run: npm ci${reset}"; bad=1; }
if has dotnet && [[ -f .config/dotnet-tools.json ]]; then
  dotnet tool restore >/dev/null 2>&1 && echo "${green}  ✔ dotnet local tools${reset}" || { echo "${red}  ✖ dotnet tool restore failed${reset}"; bad=1; }
fi

step "Optional (more checks run when present)"
opt "gitleaks"       "gitleaks version"       "secret scanning falls back to a basic regex"
opt "sqlfluff"       "sqlfluff --version"     "SQL lint skipped locally (CI still runs it)"
opt "tflint"         "tflint --version"       "Terraform lint skipped locally"
opt "terraform-docs" "terraform-docs --version" "module README drift not checked locally"
opt "diff-cover"     "diff-cover --version"   "new-code coverage not checked locally"
opt "graphify"       "graphify --help"        "AI uses more tokens without the code graph"
opt "Copilot CLI"    "copilot --version"      "AI self-review falls back to manual paste"

echo
if (( bad )); then fail "Doctor found problems. Fix them or run: pwsh ./tools/bootstrap.ps1"; fi
ok "Machine is correctly set up."
