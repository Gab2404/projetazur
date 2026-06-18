// =============================================================================
// Module: Container Apps Environment (CAE)
// Purpose:
//   - Provides the shared runtime for all Container Apps
//   - Connected to Log Analytics for centralized observability
//   - Workload profiles: Consumption (serverless, scale-to-zero)
// =============================================================================

param location string
param environmentName string
param logAnalyticsWorkspaceId string
@secure()
param logAnalyticsSharedKey string

resource containerAppsEnvironment 'Microsoft.App/managedEnvironments@2023-05-01' = {
  name: environmentName
  location: location
  properties: {
    appLogsConfiguration: {
      destination: 'log-analytics'
      logAnalyticsConfiguration: {
        customerId: logAnalyticsWorkspaceId
        sharedKey: logAnalyticsSharedKey
      }
    }
    workloadProfiles: [
      {
        // Consumption profile = serverless, pay-per-use, scale-to-zero
        name: 'Consumption'
        workloadProfileType: 'Consumption'
      }
    ]
    // Internal-only VNET is not required here since we use ingress controls per app
    // for the "internal" isolation requirement (no dedicated VNET = cost savings)
    zoneRedundant: false // Zone redundancy costs extra; not needed for student budget
  }
}

output environmentId string = containerAppsEnvironment.id
output environmentName string = containerAppsEnvironment.name
output defaultDomain string = containerAppsEnvironment.properties.defaultDomain
