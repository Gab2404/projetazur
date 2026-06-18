// =============================================================================
// Module: User-Assigned Managed Identity
// Purpose: Single identity used for:
//   - ACR image pull (AcrPull role)
//   - Key Vault secret access (Key Vault Secrets User role)
// =============================================================================

param location string
param identityName string

resource managedIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: identityName
  location: location
}

output identityId string = managedIdentity.id
output principalId string = managedIdentity.properties.principalId
output clientId string = managedIdentity.properties.clientId
