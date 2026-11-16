#!/usr/bin/env bash
# Installs VS Code, Obsidian, OpenCode, Ollama (local model = no paid tokens), Tailscale (+SSH),
# tmux/git/node, and the overnight swarm tools. Safe to re-run: each step is independent,
# a failure is recorded and the script keeps going, and a summary is printed at the end.
# Usage: ./setup/install.sh [VAULT_DIR]   (macOS or Linux)
set -uo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
VAULT="${1:-$HOME/ObsidianVault}"
OS="$(uname -s)"
FAILED=()

have() { command -v "$1" >/dev/null 2>&1; }
step() { # step "name" cmd...
  local name="$1"; shift
  echo; echo "==> $name"
  if "$@"; then echo "    ok"; else echo "    FAILED: $name"; FAILED+=("$name"); fi
}
brew_cask() { [ -d "/Applications/$2.app" ] || brew install --cask "$1"; }
brew_pkg()  { brew list "$1" >/dev/null 2>&1 || brew install "$1"; }

if [ "$OS" = "Darwin" ]; then
  for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do [ -x "$b" ] && eval "$("$b" shellenv)"; done
  have brew || { echo "Homebrew missing. Install it from https://brew.sh then re-run."; exit 1; }
  sudo -v || { echo "Admin password needed."; exit 1; }
  step "VS Code"    brew_cask visual-studio-code "Visual Studio Code"
  step "Obsidian"   brew_cask obsidian Obsidian
  for p in ollama tailscale tmux git node; do step "$p" brew_pkg "$p"; done
  step "OpenCode"   bash -c 'have() { command -v "$1" >/dev/null 2>&1; }; have opencode || brew install opencode || npm install -g opencode-ai'
  step "Ollama service"    bash -c 'brew services start ollama; sleep 6'
  step "Tailscale service" sudo brew services start tailscale
  step "No sleep on power" sudo pmset -c sleep 0
elif [ "$OS" = "Linux" ]; then
  step "tmux/git/node" bash -c 'command -v apt-get >/dev/null && sudo apt-get install -y tmux git nodejs npm || true'
  step "VS Code"  bash -c 'command -v snap >/dev/null && sudo snap install code --classic || echo "install VS Code manually"'
  step "Obsidian" bash -c 'command -v snap >/dev/null && sudo snap install obsidian --classic || echo "install Obsidian manually"'
  step "Ollama"   bash -c 'command -v ollama >/dev/null || curl -fsSL https://ollama.com/install.sh | sh'
  step "Tailscale" bash -c 'command -v tailscale >/dev/null || curl -fsSL https://tailscale.com/install.sh | sh'
  step "OpenCode" bash -c 'command -v opencode >/dev/null || npm install -g opencode-ai || curl -fsSL https://opencode.ai/install | bash'
else
  echo "Unsupported OS: $OS (use setup/install.ps1 on Windows)"; exit 1
fi

step "Local model (a few GB, be patient)" bash -c 'for i in 1 2 3; do ollama list >/dev/null 2>&1 && break; sleep 5; done; ollama pull qwen2.5-coder:7b'

step "OpenCode config" bash -c "mkdir -p '$HOME/.config/opencode' && cp '$REPO/setup/opencode.json' '$HOME/.config/opencode/opencode.json'"
step "Vault + skills" bash -c "mkdir -p '$VAULT/.claude/skills' '$HOME/.opencode/skills' && cp -R '$REPO/skills/.' '$VAULT/.claude/skills/' && cp -R '$REPO/skills/.' '$HOME/.opencode/skills/'"
step "Swarm tools" bash -c "mkdir -p '$HOME/work' '$HOME/swarm' && cp -R '$REPO/swarm/.' '$HOME/swarm/' && chmod +x '$HOME/swarm/'*.sh"

echo; echo "==> Tailscale login + SSH (open the link it prints, approve in your browser)"
if [ "$OS" = "Darwin" ]; then
  sudo tailscale up --ssh || { echo "    FAILED: tailscale up"; FAILED+=("Tailscale login"); }
else
  sudo tailscale up --ssh || FAILED+=("Tailscale login")
fi
[ -n "${TS_SERVE_PORT:-}" ] && sudo tailscale serve --bg "$TS_SERVE_PORT"

echo; echo "================ SUMMARY ================"
for t in code obsidian ollama opencode tailscale tmux; do
  if have "$t" || { [ "$t" = obsidian ] && [ -d /Applications/Obsidian.app ]; } || { [ "$t" = code ] && [ -d "/Applications/Visual Studio Code.app" ]; }; then echo "  installed: $t"; else echo "  MISSING:   $t"; fi
done
have ollama && ollama list 2>/dev/null | grep -q qwen2.5-coder && echo "  model:     qwen2.5-coder:7b ready" || echo "  MODEL NOT READY: run 'ollama pull qwen2.5-coder:7b'"
if [ ${#FAILED[@]} -gt 0 ]; then echo; echo "Failed steps:"; printf '  - %s\n' "${FAILED[@]}"; echo "Re-run the script, or paste this summary to Claude."; else echo "All steps ok."; fi
echo "Swarm tools: ~/swarm   Repos: ~/work   Vault: $VAULT"
