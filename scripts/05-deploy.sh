#!/usr/bin/env bash
# Phase 5: commit, push to main, and watch the pipeline.
#   bash scripts/05-deploy.sh            first deploy
#   bash scripts/05-deploy.sh lab-v2     change the release label, then deploy
#   bash scripts/05-deploy.sh rollback   undo the last commit, then deploy
set -euo pipefail
source "$(dirname "$0")/00-config.sh"
: "${REPO:?Run 01-github-repo.sh first}"
[ -f .github/workflows/deploy.yml ] || { echo "Move deploy.yml into .github/workflows first."; exit 1; }
[ "$(git branch --show-current)" = "main" ] || { echo "Switch to main first: git switch main"; exit 1; }

case "${1:-}" in
  rollback) git revert --no-edit HEAD ;;
  "") git add -A
      git diff --cached --quiet || git commit -q -m "Multi-cloud CI/CD pipeline with OIDC" ;;
  *)  [[ "$1" =~ ^[A-Za-z0-9._-]+$ ]] || { echo "Use letters, numbers, dots and dashes only."; exit 1; }
      sed -i "s|Release: [^<]*|Release: $1|" site/index.html
      git add site/index.html
      git diff --cached --quiet && { echo "The page already says $1."; exit 1; }
      git commit -q -m "Release $1" ;;
esac
git push -u origin main

SHA=$(git rev-parse HEAD)
RUN=""
for _ in $(seq 1 15); do
  RUN=$(ghq run list --repo "$REPO" --commit "$SHA" --json databaseId --jq '.[0].databaseId // empty')
  [ -z "$RUN" ] || break
  sleep 3
done
[ -n "$RUN" ] || { echo "No run found for this commit. Check the Actions tab."; exit 1; }
if ! gh run watch "$RUN" --repo "$REPO" --exit-status; then
  echo "The run failed. See why with: gh run view $RUN --repo $REPO --log-failed"; exit 1
fi

echo
for url in "$AWS_SITE_URL" "$AZURE_SITE_URL"; do
  echo "$url"
  echo "  $(curl -fsS "$url/" | grep -o 'Release: [^<]*' | tr -d '\r')   commit $(curl -fsS "$url/version.txt" | cut -c1-7)"
done
