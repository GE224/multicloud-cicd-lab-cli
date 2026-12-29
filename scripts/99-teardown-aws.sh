#!/usr/bin/env bash
# Deletes only what 02-aws-setup.sh created. The lab-admin user is not touched. Takes about 5-10 minutes.
set -euo pipefail
source "$(dirname "$0")/00-config.sh"
echo "Deletes: CloudFront ${DIST_ID:-none}, bucket ${S3_BUCKET:-none} and its files, role $ROLE_NAME"
[ "${OIDC_CREATED:-}" != "yes" ] || echo "         and the GitHub identity provider (this lab created it)"
read -rp "Type delete to continue: " OK; [ "$OK" = "delete" ] || exit 1

if aws iam get-role --role-name "$ROLE_NAME" >/dev/null 2>&1; then
  aws iam delete-role-policy --role-name "$ROLE_NAME" --policy-name DeploySite || true
  aws iam delete-role --role-name "$ROLE_NAME"
fi
if [ "${OIDC_CREATED:-}" = "yes" ]; then
  ACCOUNT_ID=$(awsq sts get-caller-identity --query Account)
  aws iam delete-open-id-connect-provider --open-id-connect-provider-arn "arn:aws:iam::$ACCOUNT_ID:oidc-provider/$OIDC_HOST"
  sed -i '/^OIDC_CREATED=/d' "$STATE"
fi
if [ -n "${DIST_ID:-}" ]; then
  etag() { awsq cloudfront get-distribution-config --id "$DIST_ID" --query ETag; }
  if [ "$(awsq cloudfront get-distribution-config --id "$DIST_ID" --query DistributionConfig.Enabled)" = "True" ]; then
    # "Enabled": true appears once, at the top level; every nested one is already false.
    CONFIG=$(aws cloudfront get-distribution-config --id "$DIST_ID" --query DistributionConfig --output json | tr -d '\r' \
      | sed 's/"Enabled": true/"Enabled": false/')
    aws cloudfront update-distribution --id "$DIST_ID" --if-match "$(etag)" --distribution-config "$CONFIG" >/dev/null
  fi
  echo "CloudFront is disabled. Waiting for that to reach every location..."
  aws cloudfront wait distribution-deployed --id "$DIST_ID"
  aws cloudfront delete-distribution --id "$DIST_ID" --if-match "$(etag)"
  sed -i '/^DIST_ID=/d' "$STATE"
fi
if [ -n "${OAC_ID:-}" ]; then
  aws cloudfront delete-origin-access-control --id "$OAC_ID" \
    --if-match "$(awsq cloudfront get-origin-access-control --id "$OAC_ID" --query ETag)"
  sed -i '/^OAC_ID=/d' "$STATE"
fi
if [ -n "${S3_BUCKET:-}" ]; then
  aws s3 rb "s3://$S3_BUCKET" --force >/dev/null
  sed -i '/^S3_BUCKET=/d' "$STATE"
fi
echo "AWS side removed."
