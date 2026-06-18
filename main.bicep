// =============================================================================
// Online Boutique - Azure Container Apps Deployment
// Architecture: Cost-Effective | Scalable | Reliable
// Region: France Central (fallback: West Europe)
// =============================================================================

targetScope = 'resourceGroup'

// ---------------------------------------------------------------------------
// Parameters
// ---------------------------------------------------------------------------
@description('Azure region for all resources.')
param location string = 'francecentral'

@description('Environment prefix used for naming resources.')
@minLength(2)
@maxLength(8)
param environmentName string = 'boutique'

@description('Image tag for all microservices.')
param imageTag string = 'v0.10.4'

@description('Principal ID of the current user/SP executing the deployment (for Key Vault access during setup).')
param deployerPrincipalId string

@description('Flag to control if container apps should be deployed (used to solve the chicken-and-egg ACR problem).')
param deployContainerApps bool = true

// ---------------------------------------------------------------------------
// Variables
// ---------------------------------------------------------------------------
var prefix = '${environmentName}-${uniqueString(resourceGroup().id)}'
var sourceRegistry = 'us-central1-docker.pkg.dev/google-samples/microservices-demo'

// ---------------------------------------------------------------------------
// Modules
// ---------------------------------------------------------------------------

// 1. Log Analytics Workspace
module logAnalytics 'modules/log-analytics.bicep' = {
  name: 'deploy-log-analytics'
  params: {
    location: location
    workspaceName: 'law-${prefix}'
  }
}

// 2. Azure Container Registry (ACR)
module acr 'modules/container-registry.bicep' = {
  name: 'deploy-acr'
  params: {
    location: location
    registryName: 'acr${replace(prefix, '-', '')}'
  }
}

// 3. Managed Identity (User-Assigned)
module identity 'modules/managed-identity.bicep' = {
  name: 'deploy-identity'
  params: {
    location: location
    identityName: 'id-${prefix}'
  }
}

// 4. Key Vault + Secret + RBAC
module keyVault 'modules/key-vault.bicep' = {
  name: 'deploy-keyvault'
  params: {
    location: location
    keyVaultName: 'kv-${take(prefix, 16)}'
    managedIdentityPrincipalId: identity.outputs.principalId
    deployerPrincipalId: deployerPrincipalId
  }
}

// 5. Assign AcrPull role to managed identity on the ACR
module acrRoleAssignment 'modules/acr-role-assignment.bicep' = {
  name: 'deploy-acr-role'
  params: {
    acrName: acr.outputs.registryName
    principalId: identity.outputs.principalId
  }
}

// 6. Container Apps Environment
module cae 'modules/container-apps-environment.bicep' = {
  name: 'deploy-cae'
  params: {
    location: location
    environmentName: 'cae-${prefix}'
    logAnalyticsWorkspaceId: logAnalytics.outputs.workspaceId
    logAnalyticsSharedKey: logAnalytics.outputs.sharedKey
  }
}

// 7. All Container Apps (microservices)
module containerApps 'modules/container-apps.bicep' = if (deployContainerApps) {
  name: 'deploy-container-apps'
  params: {
    location: location
    environmentId: cae.outputs.environmentId
    acrLoginServer: acr.outputs.loginServer
    managedIdentityId: identity.outputs.identityId
    keyVaultName: keyVault.outputs.keyVaultName
    imageTag: imageTag
  }
  dependsOn: [
    acrRoleAssignment
  ]
}

// ---------------------------------------------------------------------------
// Outputs
// ---------------------------------------------------------------------------
output frontendUrl string = deployContainerApps ? containerApps.outputs.frontendUrl : ''
output acrLoginServer string = acr.outputs.loginServer
output keyVaultName string = keyVault.outputs.keyVaultName
output logAnalyticsWorkspaceId string = logAnalytics.outputs.workspaceId
