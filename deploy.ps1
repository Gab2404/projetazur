# =============================================================================
# deploy.ps1 — Online Boutique on Azure Container Apps (PowerShell version)
# =============================================================================
# Usage (run from the project root):
#   Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope Process
#   .\deploy.ps1
#
# Prerequisites:
#   - Azure CLI >= 2.60 installed and logged in (az login)
#   - Bicep CLI installed (az bicep install)
# =============================================================================

param(
    [string]$Location      = "francecentral",
    [string]$EnvName       = "boutique",
    [string]$ImageTag      = "v0.10.4",
    [string]$SubscriptionId = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
$ResourceGroup   = "rg-$EnvName-online-boutique"
$SourceRegistry  = "us-central1-docker.pkg.dev/google-samples/microservices-demo"

$Images = @(
    "adservice", "cartservice", "checkoutservice", "currencyservice",
    "emailservice", "frontend", "paymentservice", "productcatalogservice",
    "recommendationservice", "shippingservice"
)

function Write-Info    { param($Msg) Write-Host "[INFO]  $Msg" -ForegroundColor Cyan }
function Write-Success { param($Msg) Write-Host "[OK]    $Msg" -ForegroundColor Green }
function Write-Warn    { param($Msg) Write-Host "[WARN]  $Msg" -ForegroundColor Yellow }
function Write-Err     { param($Msg) Write-Host "[ERROR] $Msg" -ForegroundColor Red; exit 1 }

# ---------------------------------------------------------------------------
# 0. Preflight
# ---------------------------------------------------------------------------
Write-Info "Checking prerequisites..."
try { az account show | Out-Null } catch { Write-Err "Not logged in. Run: az login" }

if ($SubscriptionId) {
    az account set --subscription $SubscriptionId
}

$CurrentSub = az account show --query "{name:name,id:id}" -o json | ConvertFrom-Json
Write-Info "Using subscription: $($CurrentSub.name) ($($CurrentSub.id))"

# Get current user Object ID
try {
    $DeployerPrincipalId = az ad signed-in-user show --query id -o tsv
} catch {
    Write-Warn "Could not auto-detect user Object ID."
    $DeployerPrincipalId = Read-Host "Enter your Azure AD Object ID"
}
Write-Info "Deployer principal ID: $DeployerPrincipalId"

# ---------------------------------------------------------------------------
# 1. Create Resource Group
# ---------------------------------------------------------------------------
Write-Info "Creating resource group: $ResourceGroup in $Location..."
az group create `
    --name $ResourceGroup `
    --location $Location `
    --tags "project=online-boutique" "environment=$EnvName" "cost-center=student" `
    --output none
Write-Success "Resource group ready."

# ---------------------------------------------------------------------------
# 2. Deploy Base Infrastructure (ACR, Key Vault, Log Analytics, CAE)
# ---------------------------------------------------------------------------
Write-Info "Deploying Base Bicep infrastructure (3-5 minutes)..."

$DeploymentName = "deploy-base-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
$DeploymentOutput = az deployment group create `
    --resource-group $ResourceGroup `
    --name $DeploymentName `
    --template-file "main.bicep" `
    --parameters "main.bicepparam" `
    --parameters "deployerPrincipalId=$DeployerPrincipalId" `
                 "location=$Location" `
                 "environmentName=$EnvName" `
                 "imageTag=$ImageTag" `
                 "deployContainerApps=false" `
    --output json | ConvertFrom-Json

$AcrLoginServer = $DeploymentOutput.properties.outputs.acrLoginServer.value
$KvName         = $DeploymentOutput.properties.outputs.keyVaultName.value
$LawId          = $DeploymentOutput.properties.outputs.logAnalyticsWorkspaceId.value

Write-Success "Base infrastructure deployment complete!"
Write-Info "  ACR:          $AcrLoginServer"
Write-Info "  Key Vault:    $KvName"
Write-Info "  Log Analytics: $LawId"

# ---------------------------------------------------------------------------
# 3. Import images into ACR
# ---------------------------------------------------------------------------
Write-Info "Importing images into ACR (5-15 minutes)..."
$AcrName = $AcrLoginServer -replace '\.azurecr\.io$', ''

foreach ($Image in $Images) {
    $SourceImage = "${SourceRegistry}/${Image}:${ImageTag}"
    $TargetImage = "${Image}:${ImageTag}"
    Write-Info "  Importing $Image..."
    try {
        az acr import --name $AcrName --source $SourceImage --image $TargetImage --force --output none
        Write-Success "  ✓ $Image"
    } catch {
        Write-Warn "  ✗ Failed to import $Image"
    }
}

# Redis (from Docker Hub)
Write-Info "  Importing redis:alpine (redis-cart)..."
try {
    az acr import --name $AcrName --source "docker.io/library/redis:alpine" --image "redis-cart:${ImageTag}" --force --output none
    Write-Success "  ✓ redis-cart"
} catch {
    Write-Warn "  ✗ Failed to import redis"
}

# ---------------------------------------------------------------------------
# 4. Deploy Container Apps
# ---------------------------------------------------------------------------
Write-Info "Deploying Container Apps (5-10 minutes)..."
$AppDeploymentName = "deploy-apps-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
$AppDeploymentOutput = az deployment group create `
    --resource-group $ResourceGroup `
    --name $AppDeploymentName `
    --template-file "main.bicep" `
    --parameters "main.bicepparam" `
    --parameters "deployerPrincipalId=$DeployerPrincipalId" `
                 "location=$Location" `
                 "environmentName=$EnvName" `
                 "imageTag=$ImageTag" `
                 "deployContainerApps=true" `
    --output json | ConvertFrom-Json

$FrontendUrl = $AppDeploymentOutput.properties.outputs.frontendUrl.value
Write-Success "Container Apps deployed successfully!"

# ---------------------------------------------------------------------------
# 5. Summary
# ---------------------------------------------------------------------------
Write-Host ""
Write-Host "============================================================" -ForegroundColor Green
Write-Host "  Deployment Complete!" -ForegroundColor Green
Write-Host "============================================================" -ForegroundColor Green
Write-Host "  Frontend URL:   $FrontendUrl" -ForegroundColor Cyan
Write-Host "  ACR:            $AcrLoginServer" -ForegroundColor Cyan
Write-Host "  Key Vault:      $KvName" -ForegroundColor Cyan
Write-Host "  Resource Group: $ResourceGroup" -ForegroundColor Cyan
Write-Host "  Region:         $Location" -ForegroundColor Cyan
Write-Host ""
Write-Host "  NOTE: Scale-to-zero active. First request may take 30-60s." -ForegroundColor Yellow
Write-Host "============================================================" -ForegroundColor Green
