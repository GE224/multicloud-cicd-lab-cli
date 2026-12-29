#!/usr/bin/env bash
# Phase 3: storage account with a static website, and an app GitHub can sign in as. No client secret.
set -euo pipefail
source "$(dirname "$0")/00-config.sh"
: "${SUBJECT:?Run 01-github-repo.sh first}"

echo "== 1. Resource group and storage account"
az provider register --namespace Microsoft.Storage --wait
if [ "$(azq group exists -n "$AZ_RG")" = "true" ]; then
  [ "$(azq group show -n "$AZ_RG" --query tags.Lab)" = "$LAB_TAG" ] || { echo "$AZ_RG exists but isn't from this lab. Change AZ_RG."; exit 1; }
else
  az group create -n "$AZ_RG" -l "$AZ_LOCATION" --tags "Lab=$LAB_TAG" -o none
fi
if [ -z "${AZURE_STORAGE_ACCOUNT_NAME:-}" ]; then
  AZURE_STORAGE_ACCOUNT_NAME="mccicd$(date +%s | tail -c 7)$RANDOM"
  az storage account create -n "$AZURE_STORAGE_ACCOUNT_NAME" -g "$AZ_RG" -l "$AZ_LOCATION" --sku Standard_LRS --kind StorageV2 \
    --https-only true --min-tls-version TLS1_2 --allow-blob-public-access false -o none
  save AZURE_STORAGE_ACCOUNT_NAME "$AZURE_STORAGE_ACCOUNT_NAME"
fi
echo "$AZURE_STORAGE_ACCOUNT_NAME"

echo "== 2. Static website (creates the \$web container)"
website() { az storage blob service-properties update --account-name "$AZURE_STORAGE_ACCOUNT_NAME" \
  --static-website true --index-document index.html -o none "$@"; }
website --auth-mode login || website --auth-mode key
WEB=$(azq storage account show -n "$AZURE_STORAGE_ACCOUNT_NAME" -g "$AZ_RG" --query primaryEndpoints.web)
save AZURE_SITE_URL "${WEB%/}"
# Turn off the account's master keys, so signing in is the only way to write.
az storage account update -n "$AZURE_STORAGE_ACCOUNT_NAME" -g "$AZ_RG" --allow-shared-key-access false -o none

echo "== 3. App registration and service principal"
APP_ID=$(azq ad app list --display-name "$AZ_APP_NAME" --query "[?displayName=='$AZ_APP_NAME'].appId | [0]")
if [ -z "$APP_ID" ]; then
  APP_ID=$(azq ad app create --display-name "$AZ_APP_NAME" --sign-in-audience AzureADMyOrg --query appId)
fi
save AZURE_APP_ID "$APP_ID"
SP_ID=$(azq ad sp list --filter "appId eq '$APP_ID'" --query "[0].id")
for _ in 1 2 3 4 5 6; do
  [ -z "$SP_ID" ] || break
  SP_ID=$(azq ad sp create --id "$APP_ID" --query id 2>/dev/null) || { SP_ID=""; sleep 10; }
done
[ -n "$SP_ID" ] || { echo "Could not create the service principal. Wait a minute and rerun."; exit 1; }

echo "== 4. Federated credential: trust this repo's main branch"
cat > .lab-fic.json <<JSON
{"name": "github-main", "issuer": "https://$OIDC_HOST", "subject": "$SUBJECT", "audiences": ["api://AzureADTokenExchange"]}
JSON
FIC=$(azq ad app federated-credential list --id "$APP_ID" --query "[?name=='github-main'].id | [0]")
if [ -n "$FIC" ]; then
  az ad app federated-credential update --id "$APP_ID" --federated-credential-id "$FIC" --parameters @.lab-fic.json -o none
else
  az ad app federated-credential create --id "$APP_ID" --parameters @.lab-fic.json -o none
fi

echo "== 5. Storage Blob Data Contributor, on this storage account only"
SCOPE=$(azq storage account show -n "$AZURE_STORAGE_ACCOUNT_NAME" -g "$AZ_RG" --query id)
az role assignment create --assignee-object-id "$SP_ID" --assignee-principal-type ServicePrincipal \
  --role "Storage Blob Data Contributor" --scope "$SCOPE" -o none

echo
echo "Site:    ${WEB%/} (404 until the first deploy)"
echo "Trusts:  $SUBJECT"
echo "Role assignments can take a few minutes to become active."
