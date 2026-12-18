#!/usr/bin/env bash
set -euo pipefail
mod=registry/vincentkoc/modules/agentrinse
artifacts="$GITHUB_WORKSPACE/qualification-output"
mkdir -p "$artifacts" "$RUNNER_TEMP/coder-demo/agentrinse" "$RUNNER_TEMP/coder-deb"
curl -fsSL https://github.com/coder/coder/releases/download/v2.39.7/coder_2.39.7_linux_amd64.deb -o "$RUNNER_TEMP/coder.deb"
echo "7c083bd15cf0db64639b015d24a842f7e0c0844db8371d3a0182a71e92f3231a  $RUNNER_TEMP/coder.deb" | sha256sum -c -
dpkg-deb -x "$RUNNER_TEMP/coder.deb" "$RUNNER_TEMP/coder-deb"
export PATH="$RUNNER_TEMP/coder-deb/usr/bin:$PATH" CODER_TELEMETRY_ENABLE=false
export CODER_URL=http://127.0.0.1:7080
docker pull node:24-bookworm
coder server --http-address 127.0.0.1:7080 --access-url "$CODER_URL" > "$RUNNER_TEMP/coder-server.log" 2>&1 &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
for i in {1..90}; do curl -fsS "$CODER_URL/api/v2/buildinfo" >/dev/null 2>&1 && break; kill -0 "$server"; sleep 2; done
curl -fsS "$CODER_URL/api/v2/buildinfo" >/dev/null
CODER_FIRST_USER_EMAIL=operator@example.invalid CODER_FIRST_USER_USERNAME=operator CODER_FIRST_USER_PASSWORD="$(openssl rand -hex 24)" CODER_FIRST_USER_TRIAL=false coder login "$CODER_URL"
cp "$mod/main.tf" "$RUNNER_TEMP/coder-demo/agentrinse"
cp -R "$mod/scripts" "$RUNNER_TEMP/coder-demo/agentrinse/"
cp .github/agentrinse-test-template.tf "$RUNNER_TEMP/coder-demo/main.tf"
coder templates push audit-demo --directory "$RUNNER_TEMP/coder-demo" --yes
sudo apt-get -qq update && sudo apt-get -qq install -y xterm xvfb imagemagick xdotool fonts-dejavu-core
export DISPLAY=:98
Xvfb "$DISPLAY" -screen 0 1200x740x24 > "$RUNNER_TEMP/xvfb.log" 2>&1 &
for i in {1..20}; do xdpyinfo >/dev/null 2>&1 && break; sleep 1; done
capture() {
  local label=$1 cmd=$2
  local donefile="$RUNNER_TEMP/$label.status"
  xterm -geometry 110x29 -fa 'DejaVu Sans Mono' -fs 13 -bg '#101820' -fg '#f3f5f7' -title "$label" -e bash -c 'printf "$ %s\n\n" "$1"; bash -c "$1"; rc=$?; printf "\nExit %d\n" "$rc"; echo "$rc" > "$2"; sleep 300' _ "$cmd" "$donefile" &
  terminal=$!
  for i in {1..150}; do [[ -e "$donefile" ]] && break; sleep 2; done
  if [[ ! -f "$donefile" ]] || [[ $(cat "$donefile") != 0 ]]; then kill "$terminal" 2>/dev/null || true; echo "$label failed" >&2; return 1; fi
  window=$(xdotool search --name "^$label$" | head -1)
  import -window "$window" "$artifacts/$label.png"
  kill "$terminal" 2>/dev/null || true
}
capture workspace-create 'coder create demo --template audit-demo --yes'
for i in {1..60}; do
  if coder ssh demo -- 'test -x "$HOME/.coder-modules/vincentkoc/agentrinse/bin/agentrinse"' >/dev/null 2>&1; then break; fi
  sleep 2
done
coder ssh demo -- 'test -x "$HOME/.coder-modules/vincentkoc/agentrinse/bin/agentrinse" || { cat "$HOME/.coder-modules/vincentkoc/agentrinse/logs/install.log" >&2; exit 1; }'
coder ssh demo -- 'mkdir -p "$HOME/.claude/debug" && echo fixture > "$HOME/.claude/debug/session.txt" && printf "{\"projects\":{}}\n" > "$HOME/.claude.json"'
capture workspace-audit 'coder ssh demo -- "~/.coder-modules/vincentkoc/agentrinse/bin/agentrinse audit --no-state --providers claude --json" | jq "{status, findings: [.data.findings[].resource | {adapter,kind}]}"'
coder ssh demo -- '~/.coder-modules/vincentkoc/agentrinse/bin/agentrinse audit --no-state --providers claude --json' | jq -e '.status == "ok" and any(.data.findings[]; .resource.adapter == "claude")' >/dev/null
