#!/usr/bin/env bash
# Shared settings. Every other script loads this file; edit values here only.
export AWS_REGION="us-east-1"        # the guide uses ap-south-1; same region as Project 4
export AWS_DEFAULT_REGION="$AWS_REGION"
export AWS_PAGER=""
# export AWS_PROFILE="lab-admin"     # uncomment if lab-admin is a named profile, not your default
export MSYS_NO_PATHCONV=1            # stops Git Bash rewriting /subscriptions/... IDs; harmless elsewhere

REPO_NAME="multicloud-cicd-lab-cli"
ROLE_NAME="GitHubActionsS3DeployRole"
OIDC_HOST="token.actions.githubusercontent.com"
AZ_LOCATION="eastus2"
AZ_RG="rg-mc-cicd-lab"
AZ_APP_NAME="github-actions-multicloud-deploy"
LAB_TAG="multicloud-cicd"

LAB_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$LAB_ROOT" || exit 1
STATE=".lab-state"                   # IDs saved between scripts (git-ignored)
if [ -f "$STATE" ]; then source "./$STATE"; fi
save() {  # replaces any earlier value
  touch "$STATE"; sed -i "/^$1=/d" "$STATE"; echo "$1=\"$2\"" >> "$STATE"
}
awsq() { aws "$@" --output text | tr -d '\r'; }
azq()  { az "$@" -o tsv | tr -d '\r'; }
ghq()  { gh "$@" | tr -d '\r'; }
