# Online Boutique — Azure Container Apps Deployment

Infrastructure-as-Code for deploying Google's [Online Boutique](https://github.com/GoogleCloudPlatform/microservices-demo) microservices demo on **Azure Container Apps**, using Bicep.

## Architecture Overview

```
Internet
    │
    ▼ HTTPS (port 443, TLS terminated by ACA platform)
┌─────────────────────────────────────────────────────────────────┐
│               Azure Container Apps Environment (CAE)            │
│              francecentral │ Consumption (serverless)           │
│                                                                 │
│  ┌──────────────┐   gRPC    ┌──────────────────────┐           │
│  │   frontend   │──────────▶│ productcatalogservice │           │
│  │  (external)  │           └──────────────────────┘           │
│  │   port 8080  │   gRPC    ┌────────────────┐                 │
│  │              │──────────▶│ currencyservice│                 │
│  │              │   gRPC    ┌─────────────┐  │                 │
│  │              │──────────▶│ cartservice │  │                 │
│  │              │   gRPC    ┌───────────────────────┐           │
│  │              │──────────▶│ recommendationservice │           │
│  │              │   gRPC    ┌────────────────┐      │           │
│  │              │──────────▶│ shippingservice│      │           │
│  │              │   gRPC    ┌───────────────────┐   │           │
│  └──────────────┘──────────▶│  checkoutservice  │   │           │
│                             └─────────┬─────────┘   │           │
│          ┌──────────────────┬─────────┤             │           │
│          ▼ gRPC             ▼ gRPC    ▼ gRPC        │           │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐          │
│  │paymentservice│  │ emailservice │  │   adservice  │          │
│  └──────────────┘  └──────────────┘  └──────────────┘          │
│                                                                 │
│  cartservice ──TCP──▶ redis-cart (port 6379, internal only)     │
└─────────────────────────────────────────────────────────────────┘
         │                         │                    │
         ▼                         ▼                    ▼
  Azure Key Vault          Log Analytics WS         Azure ACR
  (secrets via MI)         (logs + metrics)       (private registry)
```

## Project Structure

```
projetazur/
├── main.bicep               # Root orchestrator — wires all modules
├── main.bicepparam          # Parameter values (edit before deploying)
├── modules/
│   ├── log-analytics.bicep          # Log Analytics Workspace
│   ├── container-registry.bicep     # Azure Container Registry (Basic SKU)
│   ├── managed-identity.bicep       # User-Assigned Managed Identity
│   ├── key-vault.bicep              # Key Vault + RBAC + demo secret
│   ├── acr-role-assignment.bicep    # AcrPull role for managed identity
│   ├── container-apps-environment.bicep  # CAE (Consumption, Log Analytics linked)
│   └── container-apps.bicep         # All 11 microservice Container Apps
├── deploy.sh                # Bash deployment script (Linux/macOS/WSL)
├── deploy.ps1               # PowerShell deployment script (Windows)
└── cleanup.sh               # Tear down all resources
```

## Prerequisites

- **Azure CLI** ≥ 2.60: [Install guide](https://docs.microsoft.com/cli/azure/install-azure-cli)
- **Bicep CLI**: `az bicep install`
- Azure subscription with **Contributor** + **User Access Administrator** roles
- `jq` (optional, for output parsing): `winget install jqlang.jq`

## Step-by-Step Deployment

### Step 1 — Edit Parameters

Open `main.bicepparam` and set:
- `location`: `"francecentral"` (or `"westeurope"` if quota issues)
- `environmentName`: any short prefix (2–8 chars)

### Step 2 — Login to Azure

```bash
az login
az account set --subscription "<your-subscription-id>"

# Verify your Object ID (needed for Key Vault access during deployment)
az ad signed-in-user show --query id -o tsv
```

### Step 3 — Install Bicep

```bash
az bicep install
az bicep version   # should be >= 0.26
```

### Step 4 — Deploy (PowerShell — Windows)

```powershell
# From the project root
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope Process
.\deploy.ps1
```

### Step 4 (alternative) — Deploy (Bash — WSL/Linux/macOS)

```bash
chmod +x deploy.sh
./deploy.sh
```

### Step 5 — Manual Bicep deploy (if you prefer granular control)

```bash
# 1. Create resource group
az group create --name rg-boutique-online-boutique --location francecentral

# 2. Get your Object ID
DEPLOYER_ID=$(az ad signed-in-user show --query id -o tsv)

# 3. Deploy Base Infrastructure (Skipping Container Apps)
az deployment group create \
  --resource-group rg-boutique-online-boutique \
  --template-file main.bicep \
  --parameters main.bicepparam \
  --parameters deployerPrincipalId=$DEPLOYER_ID \
               deployContainerApps=false

# 4. Import images (replace <acr-name> with output from step 3)
ACR_NAME="<acr-name>"
IMAGES="adservice cartservice checkoutservice currencyservice emailservice frontend paymentservice productcatalogservice recommendationservice shippingservice"
SOURCE="us-central1-docker.pkg.dev/google-samples/microservices-demo"
TAG="v0.10.4"

for img in $IMAGES; do
  az acr import --name $ACR_NAME --source "$SOURCE/$img:$TAG" --image "$img:$TAG" --force
done
az acr import --name $ACR_NAME --source "docker.io/library/redis:alpine" --image "redis-cart:$TAG" --force

# 5. Deploy Container Apps
az deployment group create \
  --resource-group rg-boutique-online-boutique \
  --template-file main.bicep \
  --parameters main.bicepparam \
  --parameters deployerPrincipalId=$DEPLOYER_ID \
               deployContainerApps=true
```

### Step 6 — Access the Application

The deploy script outputs the frontend URL:
```
https://frontend.<random>.<region>.azurecontainerapps.io
```

> **Cold start note**: With `minReplicas=0`, the first request after idle (~10 min) will trigger a cold start taking 30–60 seconds. This is the expected trade-off for zero-cost at rest.

## Cleanup (Stop Billing)

```bash
./cleanup.sh
# or PowerShell:
az group delete --name rg-boutique-online-boutique --yes
```

---

## 🛑 Erreurs Rencontrées & Résolutions

Durant l'élaboration de ce déploiement, plusieurs défis techniques ont été résolus :

1. **Le paradoxe de l'œuf et de la poule (ACR vs Container Apps) :**
   * **Erreur :** Le déploiement Bicep échouait car Azure Container Apps vérifie l'existence de l'image dans l'ACR au moment de sa création. Or, les images n'étaient pas encore importées dans l'ACR fraîchement créé.
   * **Solution :** Introduction du paramètre Bicep `deployContainerApps` pour permettre un déploiement en 2 étapes : création de la base de données (ACR, Key Vault, etc.), import des images, puis création des Container Apps. (Les scripts `deploy.ps1` et `deploy.sh` automatisent cela).

2. **Résolution DNS Interne et Ports gRPC (HTTP/2) :**
   * **Erreur :** Les microservices communiquaient avec des timeouts. Le frontend tentait de joindre `productcatalogservice:3550`.
   * **Solution :** Sur Azure Container Apps, l'Ingress Environment fait office de reverse proxy. Les requêtes internes entre conteneurs doivent cibler le **port 80** (même si le conteneur écoute sur 3550). Toutes les variables d'environnement `*_SERVICE_ADDR` ont été corrigées pour pointer vers le port 80.

3. **Panic Go au démarrage du Frontend :**
   * **Erreur :** Le pod `frontend` redémarrait en boucle avec l'erreur `panic: environment variable "SHOPPING_ASSISTANT_SERVICE_ADDR" not set`. La fonction `mustMapEnv` du code Go de Google exige cette variable.
   * **Solution :** Ajout de la variable avec une fausse valeur (`localhost:1234`) dans le Bicep pour satisfaire la validation stricte de l'application sans activer le service.

4. **Instabilité de l'API ARM (Container Apps) :**
   * **Erreur :** L'utilisation de l'API `2024-03-01` générait des erreurs aléatoires de schéma sur l'assignation des identités managées et la référence aux secrets Key Vault. L'utilisation du paramètre `exposedPort` pour les TCP ingress en mode sans VNet était également refusée.
   * **Solution :** Rétrogradation vers l'API stable `2023-05-01`, suppression de `exposedPort` (géré automatiquement de façon aléatoire par Azure hors VNet), et ajustement de l'authentification Key Vault via Managed Identity.

---

## Justification Rapport — Trois Piliers

### 💰 Cost-Effective

L'architecture repose sur le profil **Consumption** d'Azure Container Apps, qui est **serverless** : vous ne payez que pour les millisecondes de CPU/mémoire effectivement consommées. Grâce au paramètre `minReplicas = 0` (scale-to-zero), **tous les services sont éteints au repos** — idéal pour un environnement de développement/évaluation. L'utilisation du SKU **Basic** pour l'Azure Container Registry, du plan **Pay-per-GB** pour Log Analytics (plafonné à 1 Go/jour), et du Key Vault **Standard** minimise les coûts fixes. L'ensemble de l'infrastructure peut fonctionner dans l'enveloppe d'un crédit étudiant Azure de **100 $**.

### 📈 Scalable

Azure Container Apps intègre nativement un **auto-scaler basé sur KEDA** (Kubernetes Event-Driven Autoscaler). Chaque service est configuré avec une règle de scalabilité HTTP (`concurrentRequests: 10`) et un `maxReplicas` entre 2 et 3. Lorsque la charge augmente, la plateforme instancie automatiquement de nouvelles répliques en quelques secondes, **sans aucune intervention manuelle**. L'architecture microservices garantit que chaque composant (panier, paiement, catalogue) scale **indépendamment**, évitant les goulots d'étranglement monolithiques. Pour dépasser les limites actuelles, il suffit d'augmenter `maxReplicas` ou de migrer vers un profil **Dedicated** sans modifier le code.

### 🛡️ Reliable

La fiabilité repose sur plusieurs couches complémentaires. L'**Azure Container Apps Environment** gère automatiquement la santé des conteneurs et les redémarre en cas d'échec. La **séparation des responsabilités** (chaque microservice dans son propre Container App) limite le rayon d'explosion d'une panne. L'**observabilité centralisée** via Log Analytics permet de détecter et diagnostiquer rapidement les anomalies. La **sécurité renforcée** (Managed Identity, Key Vault, ingress interne strict sur 10 services sur 11) réduit la surface d'attaque. Enfin, l'ACR privé élimine la dépendance aux registres publics externes, garantissant la disponibilité des images même en cas de panne du registre Google.

---

## Security Summary

| Mécanisme | Implémentation |
|---|---|
| Secrets | Azure Key Vault — aucun secret en clair |
| Authentification | User-Assigned Managed Identity (pas de mot de passe) |
| Pull d'images | AcrPull via Managed Identity (pas d'admin ACR) |
| Exposition réseau | 1 seul service externe (`frontend`) — 10 services internes |
| Key Vault RBAC | `Key Vault Secrets User` pour l'identité, `Secrets Officer` pour le déployeur |
| ACR | `adminUserEnabled: false`, pull anonyme désactivé |
