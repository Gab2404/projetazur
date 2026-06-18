// =============================================================================
// Module: Container Apps (all 11 microservices)
// API Version: 2023-05-01 (stable, broad regional availability)
// Purpose:
//   - Deploy all Online Boutique microservices as Container Apps
//   - Wire inter-service communication via environment variables
//   - Scale-to-zero (minReplicas=0) for cost optimization
//   - Inject Key Vault secret via managed identity
// =============================================================================

param location string
param environmentId string
param acrLoginServer string
param managedIdentityId string
param keyVaultName string
param imageTag string

// ---------------------------------------------------------------------------
// Key Vault reference for the shared secret (versioned URI not required for ACA)
// ---------------------------------------------------------------------------
var kvSecretRef = 'https://${keyVaultName}${environment().suffixes.keyvaultDns}/secrets/DUMMY-SECRET'

// ---------------------------------------------------------------------------
// Shared HTTP scaling rule (KEDA HTTP scaler)
// ---------------------------------------------------------------------------
var httpScaleRule = [
  {
    name: 'http-scale'
    http: {
      metadata: {
        concurrentRequests: '10'
      }
    }
  }
]

// ---------------------------------------------------------------------------
// Shared registry config (reused on every Container App)
// ---------------------------------------------------------------------------
var registryConfig = [
  {
    server: acrLoginServer
    identity: managedIdentityId
  }
]

// ---------------------------------------------------------------------------
// redis-cart
// NOTE: TCP ingress without VNet does NOT support exposedPort.
//       The platform assigns a random external TCP port; internal apps use
//       the Container Apps internal DNS: redis-cart:6379.
// ---------------------------------------------------------------------------
resource redisCart 'Microsoft.App/containerApps@2023-05-01' = {
  name: 'redis-cart'
  location: location
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${managedIdentityId}': {}
    }
  }
  properties: {
    environmentId: environmentId
    configuration: {
      ingress: {
        external: false
        targetPort: 6379
        transport: 'tcp'
      }
      registries: registryConfig
    }
    template: {
      containers: [
        {
          name: 'redis-cart'
          image: '${acrLoginServer}/redis-cart:${imageTag}'
          resources: {
            cpu: json('0.25')
            memory: '0.5Gi'
          }
        }
      ]
      scale: {
        minReplicas: 0
        maxReplicas: 2
        rules: httpScaleRule
      }
    }
  }
}

// ---------------------------------------------------------------------------
// productcatalogservice
// ---------------------------------------------------------------------------
resource productCatalogService 'Microsoft.App/containerApps@2023-05-01' = {
  name: 'productcatalogservice'
  location: location
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${managedIdentityId}': {}
    }
  }
  properties: {
    environmentId: environmentId
    configuration: {
      ingress: {
        external: false
        targetPort: 3550
        transport: 'http2'   // grpc uses http2
      }
      registries: registryConfig
    }
    template: {
      containers: [
        {
          name: 'productcatalogservice'
          image: '${acrLoginServer}/productcatalogservice:${imageTag}'
          resources: {
            cpu: json('0.25')
            memory: '0.5Gi'
          }
          env: [
            { name: 'PORT', value: '3550' }
            { name: 'DISABLE_PROFILER', value: '1' }
            { name: 'DISABLE_STATS', value: '1' }
            { name: 'DISABLE_TRACING', value: '1' }
          ]
        }
      ]
      scale: {
        minReplicas: 0
        maxReplicas: 3
        rules: httpScaleRule
      }
    }
  }
}

// ---------------------------------------------------------------------------
// currencyservice
// ---------------------------------------------------------------------------
resource currencyService 'Microsoft.App/containerApps@2023-05-01' = {
  name: 'currencyservice'
  location: location
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${managedIdentityId}': {}
    }
  }
  properties: {
    environmentId: environmentId
    configuration: {
      ingress: {
        external: false
        targetPort: 7000
        transport: 'http2'
      }
      registries: registryConfig
    }
    template: {
      containers: [
        {
          name: 'currencyservice'
          image: '${acrLoginServer}/currencyservice:${imageTag}'
          resources: {
            cpu: json('0.25')
            memory: '0.5Gi'
          }
          env: [
            { name: 'PORT', value: '7000' }
            { name: 'DISABLE_PROFILER', value: '1' }
            { name: 'DISABLE_STATS', value: '1' }
            { name: 'DISABLE_TRACING', value: '1' }
          ]
        }
      ]
      scale: {
        minReplicas: 0
        maxReplicas: 2
        rules: httpScaleRule
      }
    }
  }
}

// ---------------------------------------------------------------------------
// cartservice
// ---------------------------------------------------------------------------
resource cartService 'Microsoft.App/containerApps@2023-05-01' = {
  name: 'cartservice'
  location: location
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${managedIdentityId}': {}
    }
  }
  properties: {
    environmentId: environmentId
    configuration: {
      ingress: {
        external: false
        targetPort: 7070
        transport: 'http2'
      }
      registries: registryConfig
    }
    template: {
      containers: [
        {
          name: 'cartservice'
          image: '${acrLoginServer}/cartservice:${imageTag}'
          resources: {
            cpu: json('0.25')
            memory: '0.5Gi'
          }
          env: [
            { name: 'REDIS_ADDR', value: 'redis-cart:6379' }
          ]
        }
      ]
      scale: {
        minReplicas: 0
        maxReplicas: 3
        rules: httpScaleRule
      }
    }
  }
  dependsOn: [redisCart]
}

// ---------------------------------------------------------------------------
// shippingservice
// ---------------------------------------------------------------------------
resource shippingService 'Microsoft.App/containerApps@2023-05-01' = {
  name: 'shippingservice'
  location: location
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${managedIdentityId}': {}
    }
  }
  properties: {
    environmentId: environmentId
    configuration: {
      ingress: {
        external: false
        targetPort: 50051
        transport: 'http2'
      }
      registries: registryConfig
    }
    template: {
      containers: [
        {
          name: 'shippingservice'
          image: '${acrLoginServer}/shippingservice:${imageTag}'
          resources: {
            cpu: json('0.25')
            memory: '0.5Gi'
          }
          env: [
            { name: 'PORT', value: '50051' }
            { name: 'DISABLE_PROFILER', value: '1' }
            { name: 'DISABLE_STATS', value: '1' }
            { name: 'DISABLE_TRACING', value: '1' }
          ]
        }
      ]
      scale: {
        minReplicas: 0
        maxReplicas: 2
        rules: httpScaleRule
      }
    }
  }
}

// ---------------------------------------------------------------------------
// paymentservice
// ---------------------------------------------------------------------------
resource paymentService 'Microsoft.App/containerApps@2023-05-01' = {
  name: 'paymentservice'
  location: location
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${managedIdentityId}': {}
    }
  }
  properties: {
    environmentId: environmentId
    configuration: {
      ingress: {
        external: false
        targetPort: 50051
        transport: 'http2'
      }
      registries: registryConfig
    }
    template: {
      containers: [
        {
          name: 'paymentservice'
          image: '${acrLoginServer}/paymentservice:${imageTag}'
          resources: {
            cpu: json('0.25')
            memory: '0.5Gi'
          }
          env: [
            { name: 'PORT', value: '50051' }
            { name: 'DISABLE_PROFILER', value: '1' }
            { name: 'DISABLE_STATS', value: '1' }
            { name: 'DISABLE_TRACING', value: '1' }
          ]
        }
      ]
      scale: {
        minReplicas: 0
        maxReplicas: 2
        rules: httpScaleRule
      }
    }
  }
}

// ---------------------------------------------------------------------------
// emailservice
// ---------------------------------------------------------------------------
resource emailService 'Microsoft.App/containerApps@2023-05-01' = {
  name: 'emailservice'
  location: location
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${managedIdentityId}': {}
    }
  }
  properties: {
    environmentId: environmentId
    configuration: {
      ingress: {
        external: false
        targetPort: 8080
        transport: 'http2'
      }
      registries: registryConfig
    }
    template: {
      containers: [
        {
          name: 'emailservice'
          image: '${acrLoginServer}/emailservice:${imageTag}'
          resources: {
            cpu: json('0.25')
            memory: '0.5Gi'
          }
          env: [
            { name: 'PORT', value: '8080' }
            { name: 'DISABLE_PROFILER', value: '1' }
            { name: 'DISABLE_STATS', value: '1' }
            { name: 'DISABLE_TRACING', value: '1' }
          ]
        }
      ]
      scale: {
        minReplicas: 0
        maxReplicas: 2
        rules: httpScaleRule
      }
    }
  }
}

// ---------------------------------------------------------------------------
// recommendationservice
// ---------------------------------------------------------------------------
resource recommendationService 'Microsoft.App/containerApps@2023-05-01' = {
  name: 'recommendationservice'
  location: location
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${managedIdentityId}': {}
    }
  }
  properties: {
    environmentId: environmentId
    configuration: {
      ingress: {
        external: false
        targetPort: 8080
        transport: 'http2'
      }
      registries: registryConfig
    }
    template: {
      containers: [
        {
          name: 'recommendationservice'
          image: '${acrLoginServer}/recommendationservice:${imageTag}'
          resources: {
            cpu: json('0.25')
            memory: '0.5Gi'
          }
          env: [
            { name: 'PORT', value: '8080' }
            { name: 'PRODUCT_CATALOG_SERVICE_ADDR', value: 'productcatalogservice:80' }
            { name: 'DISABLE_PROFILER', value: '1' }
            { name: 'DISABLE_STATS', value: '1' }
            { name: 'DISABLE_TRACING', value: '1' }
          ]
        }
      ]
      scale: {
        minReplicas: 0
        maxReplicas: 2
        rules: httpScaleRule
      }
    }
  }
  dependsOn: [productCatalogService]
}

// ---------------------------------------------------------------------------
// adservice
// ---------------------------------------------------------------------------
resource adService 'Microsoft.App/containerApps@2023-05-01' = {
  name: 'adservice'
  location: location
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${managedIdentityId}': {}
    }
  }
  properties: {
    environmentId: environmentId
    configuration: {
      ingress: {
        external: false
        targetPort: 9555
        transport: 'http2'
      }
      registries: registryConfig
    }
    template: {
      containers: [
        {
          name: 'adservice'
          image: '${acrLoginServer}/adservice:${imageTag}'
          resources: {
            cpu: json('0.25')
            memory: '0.5Gi'
          }
          env: [
            { name: 'PORT', value: '9555' }
            { name: 'DISABLE_STATS', value: '1' }
            { name: 'DISABLE_TRACING', value: '1' }
          ]
        }
      ]
      scale: {
        minReplicas: 0
        maxReplicas: 2
        rules: httpScaleRule
      }
    }
  }
}

// ---------------------------------------------------------------------------
// checkoutservice — also demonstrates Key Vault secret injection
// ---------------------------------------------------------------------------
resource checkoutService 'Microsoft.App/containerApps@2023-05-01' = {
  name: 'checkoutservice'
  location: location
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${managedIdentityId}': {}
    }
  }
  properties: {
    environmentId: environmentId
    configuration: {
      ingress: {
        external: false
        targetPort: 5050
        transport: 'http2'
      }
      registries: registryConfig
      // Key Vault secret injected via managed identity — no plaintext secret!
      secrets: [
        {
          name: 'dummy-secret'
          keyVaultUrl: kvSecretRef
          identity: managedIdentityId
        }
      ]
    }
    template: {
      containers: [
        {
          name: 'checkoutservice'
          image: '${acrLoginServer}/checkoutservice:${imageTag}'
          resources: {
            cpu: json('0.5')
            memory: '1Gi'
          }
          env: [
            { name: 'PORT',                          value: '5050'                        }
            { name: 'PRODUCT_CATALOG_SERVICE_ADDR',  value: 'productcatalogservice:80'    }
            { name: 'SHIPPING_SERVICE_ADDR',         value: 'shippingservice:80'          }
            { name: 'PAYMENT_SERVICE_ADDR',          value: 'paymentservice:80'           }
            { name: 'EMAIL_SERVICE_ADDR',            value: 'emailservice:80'             }
            { name: 'CURRENCY_SERVICE_ADDR',         value: 'currencyservice:80'          }
            { name: 'CART_SERVICE_ADDR',             value: 'cartservice:80'              }
            { name: 'DISABLE_STATS',                 value: '1'                           }
            { name: 'DISABLE_TRACING',               value: '1'                           }
            { name: 'DISABLE_PROFILER',              value: '1'                           }
            {
              // Secret pulled from Key Vault at runtime via managed identity
              name: 'DUMMY_SECRET'
              secretRef: 'dummy-secret'
            }
          ]
        }
      ]
      scale: {
        minReplicas: 0
        maxReplicas: 3
        rules: httpScaleRule
      }
    }
  }
  dependsOn: [
    productCatalogService
    shippingService
    paymentService
    emailService
    currencyService
    cartService
  ]
}

// ---------------------------------------------------------------------------
// frontend — the ONLY externally exposed service (HTTPS, port 8080)
// ---------------------------------------------------------------------------
resource frontend 'Microsoft.App/containerApps@2023-05-01' = {
  name: 'frontend'
  location: location
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${managedIdentityId}': {}
    }
  }
  properties: {
    environmentId: environmentId
    configuration: {
      ingress: {
        external: true      // ← Internet-facing; all others are internal
        targetPort: 8080
        transport: 'http'
        traffic: [
          {
            weight: 100
            latestRevision: true
          }
        ]
      }
      registries: registryConfig
    }
    template: {
      containers: [
        {
          name: 'frontend'
          image: '${acrLoginServer}/frontend:${imageTag}'
          resources: {
            cpu: json('0.5')
            memory: '1Gi'
          }
          env: [
            { name: 'PORT',                             value: '8080'                        }
            { name: 'PRODUCT_CATALOG_SERVICE_ADDR',     value: 'productcatalogservice:80'    }
            { name: 'CURRENCY_SERVICE_ADDR',            value: 'currencyservice:80'          }
            { name: 'CART_SERVICE_ADDR',                value: 'cartservice:80'              }
            { name: 'RECOMMENDATION_SERVICE_ADDR',      value: 'recommendationservice:80'    }
            { name: 'SHIPPING_SERVICE_ADDR',            value: 'shippingservice:80'          }
            { name: 'CHECKOUT_SERVICE_ADDR',            value: 'checkoutservice:80'          }
            { name: 'AD_SERVICE_ADDR',                  value: 'adservice:80'                }
            { name: 'SHOPPING_ASSISTANT_SERVICE_ADDR',  value: 'localhost:1234'              }
            { name: 'ENABLE_PROFILER',                  value: '0'                           }
            { name: 'DISABLE_TRACING',                  value: '1'                           }
            { name: 'ENV_PLATFORM',                     value: 'azure'                       }
          ]
        }
      ]
      scale: {
        minReplicas: 0
        maxReplicas: 3
        rules: httpScaleRule
      }
    }
  }
  dependsOn: [
    productCatalogService
    currencyService
    cartService
    recommendationService
    shippingService
    checkoutService
    adService
  ]
}

// ---------------------------------------------------------------------------
// Outputs
// ---------------------------------------------------------------------------
output frontendUrl string = 'https://${frontend.properties.configuration.ingress.fqdn}'
