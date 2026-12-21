#!/usr/bin/env bash
# Builds and publishes the latest main on the OVH VPS (static site served by nginx).
# Run by GitHub Actions over SSH (.github/workflows/deploy-vps.yml) or by hand:
#   /www/wwwroot/offre.guelichweb.online/repo/deploy/vps/deploy.sh
# The live site keeps running until the new build is ready; a failed build changes nothing.
set -euo pipefail

# git checkout below may rewrite this file while it runs: run from a private copy.
if [ -z "${OG_DEPLOY_COPY:-}" ]; then
  tmp=$(mktemp /tmp/og-deploy.XXXXXX.sh); cp "$0" "$tmp"
  OG_DEPLOY_COPY=1 exec bash "$tmp" "$@"
fi
trap 'rm -f "$0"' EXIT

# Over SSH (forced command) the branch comes from the client: "deploy <branch>".
if [ -n "${SSH_ORIGINAL_COMMAND:-}" ]; then
  set -- $SSH_ORIGINAL_COMMAND
  [ "${1:-}" = deploy ] || { echo "usage: deploy [branch]"; exit 2; }
  [ -n "${2:-}" ] && DEPLOY_BRANCH=$2
fi
[[ "${DEPLOY_BRANCH:-main}" =~ ^[A-Za-z0-9._/-]+$ ]] || { echo "bad branch"; exit 2; }
exec 9>/tmp/offre-guelichweb-deploy.lock
flock -w 600 9

BASE=/www/wwwroot/offre.guelichweb.online
REPO=$BASE/repo
BRANCH=${DEPLOY_BRANCH:-main}
export PATH=/opt/node22/bin:$PATH

cd "$REPO"
git fetch -q origin "$BRANCH"
git checkout -q -f -B "$BRANCH" "origin/$BRANCH"
SHA=$(git rev-parse --short HEAD)
echo "==> Building $SHA"
npm ci --no-audit --no-fund --loglevel=error
# Vite reads the public VITE_* values from this file at build time (gitignored).
ln -sfn "$BASE/shared/.env" "$REPO/.env.production.local"
npm run build

REL=$BASE/releases/$(date +%Y%m%d%H%M%S)-$SHA
mkdir -p "$BASE/releases"
cp -a dist "$REL"
[ -f "$REL/index.html" ] || { echo "build has no index.html"; rm -rf "$REL"; exit 1; }
ln -sfn "$REL" "$BASE/current.new" && mv -Tf "$BASE/current.new" "$BASE/current"

# Keep the 5 newest releases.
ls -1dt "$BASE"/releases/*/ | tail -n +6 | xargs -r rm -rf
echo "==> Live: $SHA"
