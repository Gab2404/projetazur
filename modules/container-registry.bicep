// =============================================================================
// Module: Azure Container Registry (ACR)
// Purpose: Private registry to host all microservice images
//          Images are imported from the public Google registry via the deploy script.
// =============================================================================

param location string
param registryName string

resource acr 'Microsoft.ContainerRegistry/registries@2023-07-01' = {
  name: registryName
  location: location
  sku: {
    name: 'Basic' // Cheapest tier, sufficient for this use-case
  }
  properties: {
    adminUserEnabled: false // Security best practice: use managed identity instead
    publicNetworkAccess: 'Enabled'
    zoneRedundancy: 'Disabled'
  }
}

output registryName string = acr.name
output loginServer string = acr.properties.loginServer
output resourceId string = acr.id
