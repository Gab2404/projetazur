#!/usr/bin/env bash
# =============================================================================
# cleanup.sh — Destroy all resources to stop billing
# =============================================================================
# Usage: ./cleanup.sh
# WARNING: This deletes ALL resources in the resource group.
# =============================================================================

set -euo pipefail

ENV_NAME="boutique"
RESOURCE_GROUP="rg-${ENV_NAME}-online-boutique"

echo "⚠️  WARNING: This will permanently delete resource group: ${RESOURCE_GROUP}"
read -rp "Type 'yes' to confirm: " CONFIRM

if [[ "${CONFIRM}" != "yes" ]]; then
  echo "Aborted."
  exit 0
fi

echo "Deleting resource group ${RESOURCE_GROUP}..."
az group delete --name "${RESOURCE_GROUP}" --yes --no-wait
echo "✅ Deletion initiated. Resources will be removed in a few minutes."
echo "   Key Vault will remain soft-deleted for 7 days (by policy)."
echo "   To purge it immediately: az keyvault purge --name <kv-name>"
