#!/usr/bin/env bash
# Shared helpers for the hooks. Works in Git Bash on Windows, macOS and Linux.
red=$'\e[31m'; green=$'\e[32m'; yellow=$'\e[33m'; blue=$'\e[36m'; reset=$'\e[0m'

has()  { command -v "$1" >/dev/null 2>&1; }
step() { echo "${blue}▶ $*${reset}"; }
ok()   { echo "${green}✔ $*${reset}"; }
warn() { echo "${yellow}⚠ $*${reset}"; }
fail() { echo "${red}✖ $*${reset}" >&2; exit 1; }

# Files changed between two refs (used by post-merge / post-checkout)
changed_between() { git diff --name-only "$1" "$2" 2>/dev/null || true; }

# Refresh the AI knowledge graph in the background (never blocks git, never fails it).
# Only runs if graphify is installed AND the repo already has a graph.
refresh_graph() {
  has graphify && [[ -f graphify-out/graph.json ]] || return 0
  ( graphify update . >/dev/null 2>&1 & ) 2>/dev/null
}
