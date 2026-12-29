#!/usr/bin/env bash
# Phase 6: open a pull request with a broken page. Validate should fail and both deploys should be skipped.
set -euo pipefail
source "$(dirname "$0")/00-config.sh"
: "${REPO:?Run 01-github-repo.sh first}"
BRANCH="test-broken-page"
[ -z "$(git status --porcelain --untracked-files=no)" ] || { echo "Commit your changes first."; exit 1; }
git switch -q main
git switch -q -C "$BRANCH"
sed -i '/<\/html>/d' site/index.html
git commit -qam "Test: page with no closing html tag"
git push -q --force -u origin "$BRANCH"
SHA=$(git rev-parse HEAD)
git switch -q main
gh pr create --repo "$REPO" --base main --head "$BRANCH" --title "Test: broken page" --body "Should fail validation and deploy nothing."
RUN=""
for _ in $(seq 1 15); do
  RUN=$(ghq run list --repo "$REPO" --commit "$SHA" --json databaseId --jq '.[0].databaseId // empty')
  [ -z "$RUN" ] || break
  sleep 3
done
[ -n "$RUN" ] || { echo "No run found. Check the Actions tab."; exit 1; }
gh run watch "$RUN" --repo "$REPO" >/dev/null || true
echo
gh run view "$RUN" --repo "$REPO" --json jobs --jq '.jobs[] | "\(.name): \(.conclusion)"'
echo
echo "Take the screenshot, then close it:  gh pr close $BRANCH --repo $REPO --delete-branch"
