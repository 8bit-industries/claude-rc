#!/usr/bin/env bash
#
# Install claude-rc from this checkout: link the command into ~/.local/bin
# and the systemd user unit into ~/.config/systemd/user. Both are links, so
# a `git pull` here updates them. Safe to run again.
#
#   ./install.sh

set -euo pipefail

here=$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)
bin="$HOME/.local/bin"
units="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"

for tool in systemctl systemd-escape python3 git claude; do
  command -v "$tool" >/dev/null 2>&1 || printf 'warning: %s not found; claude-rc needs it\n' "$tool" >&2
done

mkdir -p "$bin" "$units"
ln -sf "$here/src/claude-rc" "$bin/claude-rc"
ln -sf "$here/src/claude-rc@.service" "$units/claude-rc@.service"
systemctl --user daemon-reload

printf 'linked %s\n' "${bin/#$HOME/\~}/claude-rc" "${units/#$HOME/\~}/claude-rc@.service"
case ":$PATH:" in
  *":$bin:"*) ;;
  *) printf 'note: add %s to your PATH\n' "${bin/#$HOME/\~}" ;;
esac
cat <<'EOF'

Next:
  claude-rc config init   create ~/.config/claude-rc/config.json, then edit it
  claude-rc install       pick the folders to serve
EOF
