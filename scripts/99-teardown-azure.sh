#!/usr/bin/env bash
# Deletes the lab's resource group and the GitHub app registration, then switches the workflow off.
set -euo pipefail
source "$(dirname "$0")/00-config.sh"
if [ "$(azq group exists -n "$AZ_RG")" = "true" ]; then
  [ "$(azq group show -n "$AZ_RG" --query tags.Lab)" = "$LAB_TAG" ] || { echo "$AZ_RG does not carry this lab's tag. Stopping."; exit 1; }
  az resource list -g "$AZ_RG" --query "[].{Name:name, Type:type}" -o table
fi
echo "Also deletes the app registration $AZ_APP_NAME."
read -rp "Type delete to remove all of the above: " OK; [ "$OK" = "delete" ] || exit 1
if [ "$(azq group exists -n "$AZ_RG")" = "true" ]; then az group delete -n "$AZ_RG" --yes -o none; fi
if [ -n "${AZURE_APP_ID:-}" ]; then az ad app delete --id "$AZURE_APP_ID"; fi
[ ! -f "$STATE" ] || sed -i '/^AZURE_/d' "$STATE"
if [ -n "${REPO:-}" ]; then
  gh workflow disable deploy.yml --repo "$REPO" || true   # later README pushes won't trigger failing deploys
  for v in $(ghq variable list --repo "$REPO" --json name --jq '.[].name'); do gh variable delete "$v" --repo "$REPO"; done
fi
echo "Azure side and GitHub variables removed."
