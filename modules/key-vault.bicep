// =============================================================================
// Module: Azure Key Vault + RBAC
// Purpose:
//   - Store application secrets securely
//   - Grant "Key Vault Secrets User" role to the managed identity
//   - Grant "Key Vault Secrets Officer" role to the deployer for initial seeding
// =============================================================================

param location string
param keyVaultName string
param managedIdentityPrincipalId string
param deployerPrincipalId string

// Built-in Role Definition IDs
var keyVaultSecretsUserRoleId   = '4633458b-17de-408a-b874-0445c86b69e6'
var keyVaultSecretsOfficerRoleId = 'b86a8fe4-44ce-4948-aee5-eccb2c155cd7'

resource keyVault 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: keyVaultName
  location: location
  properties: {
    sku: {
      family: 'A'
      name: 'standard'
    }
    tenantId: subscription().tenantId
    enableRbacAuthorization: true       // Use RBAC instead of legacy access policies
    enableSoftDelete: true
    softDeleteRetentionInDays: 7        // Minimum retention for cost/cleanup
    enabledForTemplateDeployment: false
    publicNetworkAccess: 'Enabled'
    networkAcls: {
      defaultAction: 'Allow'
      bypass: 'AzureServices'
    }
  }
}

// Dummy secret for demonstration — value is not sensitive
resource dummySecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: keyVault
  name: 'DUMMY-SECRET'
  properties: {
    value: 'demo-secret-value-online-boutique'
    contentType: 'text/plain'
    attributes: {
      enabled: true
    }
  }
}

// Allow the managed identity to READ secrets (runtime access for Container Apps)
resource roleAssignmentSecretsUser 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(keyVault.id, managedIdentityPrincipalId, keyVaultSecretsUserRoleId)
  scope: keyVault
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', keyVaultSecretsUserRoleId)
    principalId: managedIdentityPrincipalId
    principalType: 'ServicePrincipal'
  }
}

// Allow the deployer (user/SP running the deployment) to CREATE secrets
resource roleAssignmentSecretsOfficer 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(keyVault.id, deployerPrincipalId, keyVaultSecretsOfficerRoleId)
  scope: keyVault
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', keyVaultSecretsOfficerRoleId)
    principalId: deployerPrincipalId
    principalType: 'User'
  }
}

output keyVaultName string = keyVault.name
output keyVaultUri string = keyVault.properties.vaultUri
output dummySecretUri string = dummySecret.properties.secretUri
