#!/usr/bin/env bash
# Phase 4: tell the workflow which resources to use. These are names and IDs, not passwords.
set -euo pipefail
source "$(dirname "$0")/00-config.sh"
: "${AWS_ROLE_ARN:?Run 02-aws-setup.sh first}" "${AZURE_APP_ID:?Run 03-azure-setup.sh first}"
put() { [ -n "$2" ] || { echo "$1 is empty."; exit 1; }; gh variable set "$1" --repo "$REPO" --body "$2"; }
put AWS_ROLE_ARN               "$AWS_ROLE_ARN"
put AWS_REGION                 "$AWS_REGION"
put S3_BUCKET                  "$S3_BUCKET"
put CLOUDFRONT_DISTRIBUTION_ID "$DIST_ID"
put AWS_SITE_URL               "$AWS_SITE_URL"
put AZURE_CLIENT_ID            "$AZURE_APP_ID"
put AZURE_TENANT_ID            "$(azq account show --query tenantId)"
put AZURE_SUBSCRIPTION_ID      "$(azq account show --query id)"
put AZURE_STORAGE_ACCOUNT      "$AZURE_STORAGE_ACCOUNT_NAME"
put AZURE_SITE_URL             "$AZURE_SITE_URL"
echo "Secrets stored in this repo (should be none):"
gh secret list --repo "$REPO"
