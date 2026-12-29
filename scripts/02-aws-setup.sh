#!/usr/bin/env bash
# Phase 2: private S3 bucket, CloudFront in front of it, and the role GitHub can assume.
set -euo pipefail
source "$(dirname "$0")/00-config.sh"
: "${SUBJECT:?Run 01-github-repo.sh first}"
ACCOUNT_ID=$(awsq sts get-caller-identity --query Account)

echo "== 1. Private S3 bucket"
if [ -z "${S3_BUCKET:-}" ]; then
  S3_BUCKET="mc-cicd-aws-$(date +%s | tail -c 7)$RANDOM"
  if [ "$AWS_REGION" = "us-east-1" ]; then
    aws s3api create-bucket --bucket "$S3_BUCKET" >/dev/null
  else
    aws s3api create-bucket --bucket "$S3_BUCKET" --create-bucket-configuration "LocationConstraint=$AWS_REGION" >/dev/null
  fi
  save S3_BUCKET "$S3_BUCKET"
fi
aws s3api put-public-access-block --bucket "$S3_BUCKET" --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
aws s3api put-bucket-tagging --bucket "$S3_BUCKET" --tagging "TagSet=[{Key=Lab,Value=$LAB_TAG}]"
echo "$S3_BUCKET (Block Public Access on)"

echo "== 2. CloudFront with Origin Access Control"
if [ -z "${OAC_ID:-}" ]; then
  OAC_ID=$(awsq cloudfront create-origin-access-control --query OriginAccessControl.Id --origin-access-control-config \
    "Name=$S3_BUCKET,SigningProtocol=sigv4,SigningBehavior=always,OriginAccessControlOriginType=s3")
  save OAC_ID "$OAC_ID"
fi
if [ -z "${DIST_ID:-}" ]; then
  # The two policy IDs are AWS-managed: CachingOptimized and SecurityHeadersPolicy.
  DIST_ID=$(awsq cloudfront create-distribution-with-tags --query Distribution.Id --distribution-config-with-tags '{
    "DistributionConfig": {
      "CallerReference": "'"$S3_BUCKET"'", "Comment": "'"$LAB_TAG"'", "Enabled": true,
      "DefaultRootObject": "index.html", "PriceClass": "PriceClass_100", "HttpVersion": "http2and3",
      "Origins": {"Quantity": 1, "Items": [{
        "Id": "s3", "DomainName": "'"$S3_BUCKET.s3.$AWS_REGION.amazonaws.com"'",
        "OriginAccessControlId": "'"$OAC_ID"'", "S3OriginConfig": {"OriginAccessIdentity": ""}}]},
      "DefaultCacheBehavior": {
        "TargetOriginId": "s3", "ViewerProtocolPolicy": "redirect-to-https", "Compress": true,
        "CachePolicyId": "658327ea-f89d-4fab-a63d-7e88639e58f6",
        "ResponseHeadersPolicyId": "67f7725c-6f97-4210-82d7-5512b31e9d03"}},
    "Tags": {"Items": [{"Key": "Lab", "Value": "'"$LAB_TAG"'"}]}}')
  save DIST_ID "$DIST_ID"
fi
DOMAIN=$(awsq cloudfront get-distribution --id "$DIST_ID" --query Distribution.DomainName)
save AWS_SITE_URL "https://$DOMAIN"
DIST_ARN="arn:aws:cloudfront::$ACCOUNT_ID:distribution/$DIST_ID"

echo "== 3. Bucket policy: only this distribution can read"
aws s3api put-bucket-policy --bucket "$S3_BUCKET" --policy '{
  "Version":"2012-10-17","Statement":[{"Sid":"CloudFrontRead","Effect":"Allow",
  "Principal":{"Service":"cloudfront.amazonaws.com"},"Action":"s3:GetObject",
  "Resource":"arn:aws:s3:::'"$S3_BUCKET"'/*",
  "Condition":{"StringEquals":{"AWS:SourceArn":"'"$DIST_ARN"'"}}}]}'

echo "== 4. GitHub as an identity provider"
PROVIDER_ARN="arn:aws:iam::$ACCOUNT_ID:oidc-provider/$OIDC_HOST"
if AUDIENCES=$(awsq iam get-open-id-connect-provider --open-id-connect-provider-arn "$PROVIDER_ARN" --query ClientIDList 2>/dev/null); then
  echo "Already exists; reusing it."
  case "$AUDIENCES" in *sts.amazonaws.com*) ;; *) echo "It lacks the sts.amazonaws.com audience. Add it in IAM, then rerun."; exit 1;; esac
else
  aws iam create-open-id-connect-provider --url "https://$OIDC_HOST" --client-id-list sts.amazonaws.com >/dev/null
  save OIDC_CREATED "yes"
fi

echo "== 5. Deploy role: who can use it (trust) and what it can do (permissions)"
TRUST='{
  "Version":"2012-10-17","Statement":[{"Effect":"Allow",
  "Principal":{"Federated":"'"$PROVIDER_ARN"'"},
  "Action":"sts:AssumeRoleWithWebIdentity",
  "Condition":{"StringEquals":{
    "'"$OIDC_HOST"':aud":"sts.amazonaws.com",
    "'"$OIDC_HOST"':sub":"'"$SUBJECT"'"}}}]}'
if aws iam get-role --role-name "$ROLE_NAME" >/dev/null 2>&1; then
  aws iam update-assume-role-policy --role-name "$ROLE_NAME" --policy-document "$TRUST"
else
  aws iam create-role --role-name "$ROLE_NAME" --assume-role-policy-document "$TRUST" --tags "Key=Lab,Value=$LAB_TAG" >/dev/null
fi
aws iam put-role-policy --role-name "$ROLE_NAME" --policy-name DeploySite --policy-document '{
  "Version":"2012-10-17","Statement":[
  {"Effect":"Allow","Action":"s3:ListBucket","Resource":"arn:aws:s3:::'"$S3_BUCKET"'"},
  {"Effect":"Allow","Action":["s3:PutObject","s3:DeleteObject"],"Resource":"arn:aws:s3:::'"$S3_BUCKET"'/*"},
  {"Effect":"Allow","Action":"cloudfront:CreateInvalidation","Resource":"'"$DIST_ARN"'"}]}'
save AWS_ROLE_ARN "arn:aws:iam::$ACCOUNT_ID:role/$ROLE_NAME"

echo
echo "Site:    https://$DOMAIN (empty until the first deploy; CloudFront needs a few minutes)"
echo "Trusts:  $SUBJECT"
