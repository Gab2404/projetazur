#!/usr/bin/env bash
# =============================================================================
# deploy.sh — Online Boutique on Azure Container Apps
# =============================================================================
# Usage:
#   chmod +x deploy.sh
#   ./deploy.sh
#
# Prerequisites:
#   - Azure CLI >= 2.60 installed and logged in (az login)
#   - Bicep CLI installed (az bicep install)
#   - Docker daemon running (for ACR import)
#   - Subscription with sufficient quota
# =============================================================================

set -euo pipefail

# ---------------------------------------------------------------------------
# Configuration — edit these values
# ---------------------------------------------------------------------------
LOCATION="francecentral"          # Primary region (fallback: westeurope)
ENV_NAME="boutique"               # Short prefix (2-8 chars)
IMAGE_TAG="v0.10.4"               # Google microservices-demo tag
SUBSCRIPTION_ID=""                # Leave empty to use current subscription
RESOURCE_GROUP="rg-${ENV_NAME}-online-boutique"
SOURCE_REGISTRY="us-central1-docker.pkg.dev/google-samples/microservices-demo"

# List of all microservice images to import into ACR
IMAGES=(
  "adservice"
  "cartservice"
  "checkoutservice"
  "currencyservice"
  "emailservice"
  "frontend"
  "paymentservice"
  "productcatalogservice"
  "recommendationservice"
  "shippingservice"
)

# ---------------------------------------------------------------------------
# Color helpers
# ---------------------------------------------------------------------------
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'
info()    { echo -e "${CYAN}[INFO]${NC}  $*"; }
success() { echo -e "${GREEN}[OK]${NC}    $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error()   { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }

# ---------------------------------------------------------------------------
# 0. Preflight checks
# ---------------------------------------------------------------------------
info "Running preflight checks..."

command -v az  >/dev/null 2>&1 || error "Azure CLI not found. Install from https://docs.microsoft.com/cli/azure/install-azure-cli"
command -v jq  >/dev/null 2>&1 || warn  "jq not found — some output parsing may be limited"

az account show >/dev/null 2>&1 || error "Not logged in to Azure. Run: az login"

if [[ -n "${SUBSCRIPTION_ID}" ]]; then
  az account set --subscription "${SUBSCRIPTION_ID}"
fi

CURRENT_SUB=$(az account show --query '{name:name, id:id}' -o json)
info "Using subscription: $(echo "$CURRENT_SUB" | jq -r '.name') ($(echo "$CURRENT_SUB" | jq -r '.id'))"

# Get the current user's Object ID for Key Vault Secrets Officer
DEPLOYER_PRINCIPAL_ID=$(az ad signed-in-user show --query id -o tsv 2>/dev/null || \
  az account show --query user.name -o tsv | xargs -I{} az ad user show --id {} --query id -o tsv 2>/dev/null || \
  echo "")

if [[ -z "${DEPLOYER_PRINCIPAL_ID}" ]]; then
  warn "Could not automatically determine deployer principal ID."
  warn "If using a Service Principal, update main.bicepparam with your SP's Object ID."
  read -rp "Enter your Azure AD Object ID: " DEPLOYER_PRINCIPAL_ID
fi
info "Deployer principal ID: ${DEPLOYER_PRINCIPAL_ID}"

# ---------------------------------------------------------------------------
# 1. Create Resource Group
# ---------------------------------------------------------------------------
info "Creating resource group: ${RESOURCE_GROUP} in ${LOCATION}..."
az group create \
  --name "${RESOURCE_GROUP}" \
  --location "${LOCATION}" \
  --tags "project=online-boutique" "environment=${ENV_NAME}" "cost-center=student" \
  --output none
success "Resource group ready."

# ---------------------------------------------------------------------------
# 2. Deploy Base Infrastructure
# ---------------------------------------------------------------------------
info "Deploying Base Bicep infrastructure (this takes ~3-5 minutes)..."

DEPLOYMENT_OUTPUT=$(az deployment group create \
  --resource-group "${RESOURCE_GROUP}" \
  --name "deploy-base-$(date +%Y%m%d-%H%M%S)" \
  --template-file "main.bicep" \
  --parameters "main.bicepparam" \
  --parameters "deployerPrincipalId=${DEPLOYER_PRINCIPAL_ID}" \
               "location=${LOCATION}" \
               "environmentName=${ENV_NAME}" \
               "imageTag=${IMAGE_TAG}" \
               "deployContainerApps=false" \
  --output json)

ACR_LOGIN_SERVER=$(echo "${DEPLOYMENT_OUTPUT}" | jq -r '.properties.outputs.acrLoginServer.value')
KV_NAME=$(echo "${DEPLOYMENT_OUTPUT}"          | jq -r '.properties.outputs.keyVaultName.value')
LAW_ID=$(echo "${DEPLOYMENT_OUTPUT}"           | jq -r '.properties.outputs.logAnalyticsWorkspaceId.value')

success "Base infrastructure deployment complete!"
info "  ACR Login Server:  ${ACR_LOGIN_SERVER}"
info "  Key Vault:         ${KV_NAME}"
info "  Log Analytics:     ${LAW_ID}"

# ---------------------------------------------------------------------------
# 3. Import images from Google registry into ACR
# ---------------------------------------------------------------------------
info "Importing microservice images into ACR (this may take 5-15 minutes)..."
info "Source: ${SOURCE_REGISTRY}"
info "Destination: ${ACR_LOGIN_SERVER}"

# Extract ACR name from login server (remove .azurecr.io)
ACR_NAME="${ACR_LOGIN_SERVER%.azurecr.io}"

for IMAGE in "${IMAGES[@]}"; do
  SOURCE_IMAGE="${SOURCE_REGISTRY}/${IMAGE}:${IMAGE_TAG}"
  TARGET_IMAGE="${IMAGE}:${IMAGE_TAG}"
  info "  Importing ${IMAGE}..."
  az acr import \
    --name "${ACR_NAME}" \
    --source "${SOURCE_IMAGE}" \
    --image "${TARGET_IMAGE}" \
    --force \
    --output none && success "  ✓ ${IMAGE}" || warn "  ✗ Failed to import ${IMAGE} (may already exist)"
done

# Import Redis separately (uses official Docker Hub image)
info "  Importing redis:alpine (for redis-cart)..."
az acr import \
  --name "${ACR_NAME}" \
  --source "docker.io/library/redis:alpine" \
  --image "redis-cart:${IMAGE_TAG}" \
  --force \
  --output none && success "  ✓ redis-cart (redis:alpine)" || warn "  ✗ Failed to import redis"

success "All images imported into ACR."

# ---------------------------------------------------------------------------
# 4. Deploy Container Apps
# ---------------------------------------------------------------------------
info "Deploying Container Apps (this takes ~5-10 minutes)..."

APP_DEPLOYMENT_OUTPUT=$(az deployment group create \
  --resource-group "${RESOURCE_GROUP}" \
  --name "deploy-apps-$(date +%Y%m%d-%H%M%S)" \
  --template-file "main.bicep" \
  --parameters "main.bicepparam" \
  --parameters "deployerPrincipalId=${DEPLOYER_PRINCIPAL_ID}" \
               "location=${LOCATION}" \
               "environmentName=${ENV_NAME}" \
               "imageTag=${IMAGE_TAG}" \
               "deployContainerApps=true" \
  --output json)

FRONTEND_URL=$(echo "${APP_DEPLOYMENT_OUTPUT}" | jq -r '.properties.outputs.frontendUrl.value')
success "Container Apps deployment complete!"

# ---------------------------------------------------------------------------
# 5. Verify deployment
# ---------------------------------------------------------------------------
info "Waiting for frontend Container App to become ready (up to 3 minutes)..."
for i in {1..18}; do
  STATUS=$(az containerapp show \
    --name "frontend" \
    --resource-group "${RESOURCE_GROUP}" \
    --query "properties.runningStatus" -o tsv 2>/dev/null || echo "Unknown")
  if [[ "${STATUS}" == "Running" ]]; then
    success "Frontend is running!"
    break
  fi
  echo -n "."
  sleep 10
done
echo ""

# ---------------------------------------------------------------------------
# 6. Summary
# ---------------------------------------------------------------------------
echo ""
echo -e "${GREEN}============================================================${NC}"
echo -e "${GREEN}  Deployment Complete!${NC}"
echo -e "${GREEN}============================================================${NC}"
echo -e "  ${CYAN}Frontend URL:${NC}    ${FRONTEND_URL}"
echo -e "  ${CYAN}ACR:${NC}             ${ACR_LOGIN_SERVER}"
echo -e "  ${CYAN}Key Vault:${NC}       ${KV_NAME}"
echo -e "  ${CYAN}Resource Group:${NC}  ${RESOURCE_GROUP}"
echo -e "  ${CYAN}Region:${NC}          ${LOCATION}"
echo ""
echo -e "  ${YELLOW}NOTE:${NC} Scale-to-zero is active. First request may take"
echo -e "        ~30-60s for cold start. This is expected behavior."
echo -e "${GREEN}============================================================${NC}"
