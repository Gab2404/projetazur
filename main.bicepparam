using './main.bicep'

// ---------------------------------------------------------------------------
// Deployment Parameters
// Edit these values before deploying.
// ---------------------------------------------------------------------------

// Azure region. francecentral is preferred; use westeurope as fallback.
param location = 'francecentral'

// Short prefix for all resource names (2-8 chars, alphanumeric + hyphens)
param environmentName = 'boutique'

// Image tag for all microservices from Google's registry
param imageTag = 'v0.10.4'

// Your Azure AD Object ID (run: az ad signed-in-user show --query id -o tsv)
// Required to grant you Key Vault Secrets Officer during deployment
param deployerPrincipalId = 'a05ab3ce-09d8-4fbe-9128-b087ca4f23c6'
