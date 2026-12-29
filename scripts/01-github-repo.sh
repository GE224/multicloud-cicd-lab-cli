#!/usr/bin/env bash
# Phase 1: check the tools, create an empty GitHub repo, and find the exact name (OIDC subject) it signs in with.
# Nothing is pushed yet, so the pipeline can't run before the clouds are ready.
set -euo pipefail
source "$(dirname "$0")/00-config.sh"

echo "== 1. Tools and sign-ins"
for t in git gh aws az curl; do command -v "$t" >/dev/null || { echo "$t is not installed."; exit 1; }; done
gh auth status >/dev/null 2>&1 || { echo "Run: gh auth login"; exit 1; }
ARN=$(awsq sts get-caller-identity --query Arn)
case "$ARN" in *:root) echo "AWS is signed in as root. Switch to lab-admin."; exit 1;; esac
OWNER=$(ghq api user --jq .login)
echo "GitHub: $OWNER"
echo "AWS:    ${ARN##*/}"
echo "Azure:  $(azq account show --query name)"
SCOPES=$(gh auth status 2>&1 || true)
case "$SCOPES" in
  *"Token scopes"*workflow*) ;;
  *"Token scopes"*) echo "gh can't push workflow files yet. Run: gh auth refresh -s workflow"; exit 1;;
esac

echo "== 2. Local git repo and empty GitHub repo"
[ -d .git ] || git init -q -b main
REPO="$OWNER/$REPO_NAME"
if ! gh repo view "$REPO" >/dev/null 2>&1; then
  gh repo create "$REPO" --public --description "One GitHub Actions pipeline deploying to AWS and Azure with OIDC, no stored cloud keys"
fi
git remote get-url origin >/dev/null 2>&1 || git remote add origin "https://github.com/$REPO.git"

echo "== 3. The OIDC subject this repo will use"
# Repos created after 15 July 2026 include numeric IDs: repo:OWNER@ID/REPO@ID. The guide shows the older form.
PREFIX=$(ghq api "repos/$REPO/actions/oidc/customization/sub" --jq '.sub_claim_prefix // empty' 2>/dev/null || true)
case "$PREFIX" in
  repo:*) ;;
  *) PREFIX=$(ghq api "repos/$REPO" --jq '"repo:\(.owner.login)@\(.owner.id)/\(.name)@\(.id)"') ;;
esac
SUBJECT="$PREFIX:ref:refs/heads/main"
save REPO "$REPO"
save SUBJECT "$SUBJECT"
echo "$SUBJECT"
echo "Done. AWS and Azure will trust this exact text and nothing else."
