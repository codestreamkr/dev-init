#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"
BREWFILE="${ROOT_DIR}/config/brew/Brewfile"

DRY_RUN=false
NO_UPGRADE=false

usage() {
  cat <<'EOF'
Usage: scripts/macos/bootstrap.sh [options]

Options:
  --dry-run      Print planned actions without installing packages.
  --no-upgrade   Skip upgrades, including packages in the Brewfile.
  -h, --help     Show this help message.
EOF
}

for arg in "$@"; do
  case "$arg" in
    --dry-run)
      DRY_RUN=true
      ;;
    --no-upgrade)
      NO_UPGRADE=true
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      usage
      exit 1
      ;;
  esac
done

require_macos() {
  if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "This script must run on macOS." >&2
    exit 1
  fi
}

install_homebrew() {
  if command -v brew >/dev/null 2>&1; then
    return
  fi

  if [[ -x /opt/homebrew/bin/brew ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
    return
  fi

  if [[ -x /usr/local/bin/brew ]]; then
    eval "$(/usr/local/bin/brew shellenv)"
    return
  fi

  if [[ "$DRY_RUN" == "true" ]]; then
    echo "[dry-run] Homebrew is not installed. It would be installed."
    return
  fi

  echo "Installing Homebrew..."
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"

  if [[ -x /opt/homebrew/bin/brew ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  elif [[ -x /usr/local/bin/brew ]]; then
    eval "$(/usr/local/bin/brew shellenv)"
  fi
}

require_brewfile() {
  if [[ ! -f "$BREWFILE" ]]; then
    echo "Brewfile not found: $BREWFILE" >&2
    exit 1
  fi
}

run_brew_bundle() {
  if [[ "$DRY_RUN" == "true" ]]; then
    echo "[dry-run] Brewfile: $BREWFILE"
    echo "[dry-run] brew update"
    if [[ "$NO_UPGRADE" != "true" ]]; then
      echo "[dry-run] brew upgrade --greedy"
    fi
    echo "[dry-run] brew bundle --file $BREWFILE$([[ "$NO_UPGRADE" == "true" ]] && echo " --no-upgrade")"
    sed -n '/^[[:space:]]*#/d;/^[[:space:]]*$/d;p' "$BREWFILE"
    return
  fi

  brew update

  if [[ "$NO_UPGRADE" != "true" ]]; then
    brew upgrade --greedy
  fi

  if [[ "$NO_UPGRADE" == "true" ]]; then
    brew bundle --file "$BREWFILE" --no-upgrade
  else
    brew bundle --file "$BREWFILE"
  fi
}

configure_node_lts() {
  if [[ "$DRY_RUN" == "true" ]]; then
    echo '[dry-run] Add Homebrew node@24/bin to PATH and ~/.zprofile.'
    return
  fi

  local node_bin
  node_bin="$(brew --prefix node@24)/bin"
  export PATH="$node_bin:$PATH"
  local path_line='export PATH="$(brew --prefix node@24)/bin:$PATH"'
  if ! grep -Fqx "$path_line" "$HOME/.zprofile" 2>/dev/null; then
    printf '\n%s\n' "$path_line" >> "$HOME/.zprofile"
  fi
}

main() {
  require_macos
  require_brewfile
  install_homebrew
  run_brew_bundle
  configure_node_lts
}

main "$@"
