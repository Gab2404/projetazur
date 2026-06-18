// =============================================================================
// Module: Log Analytics Workspace
// Purpose: Centralized log & metrics collection for the CAE
// =============================================================================

param location string
param workspaceName string

resource logAnalyticsWorkspace 'Microsoft.OperationalInsights/workspaces@2022-10-01' = {
  name: workspaceName
  location: location
  properties: {
    sku: {
      name: 'PerGB2018' // Pay-per-use, cheapest option
    }
    retentionInDays: 30  // Minimal retention to control costs
    features: {
      enableLogAccessUsingOnlyResourcePermissions: true
    }
    workspaceCapping: {
      dailyQuotaGb: 1  // Hard cap at 1 GB/day to protect budget
    }
  }
}

output workspaceId string = logAnalyticsWorkspace.properties.customerId
output sharedKey string = logAnalyticsWorkspace.listKeys().primarySharedKey
output resourceId string = logAnalyticsWorkspace.id
