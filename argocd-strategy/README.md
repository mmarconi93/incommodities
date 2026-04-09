# GitOps Promotion Strategy — Technical Proposal

**Author:** Mal | **Scope:** Dev → QA → Prod Promotion on AKS via ArgoCD (40+ Applications)

---

## Architecture Overview

CI/CD responsibility is split cleanly between two systems:

| Concern | Tool |
|---|---|
| Linting, testing, versioning, image build/push, scan | GitHub Actions |
| All deployments (dev, QA, prod) | ArgoCD |
| Secret resolution at runtime | External Secrets Operator + Azure Key Vault |

### Repository Layout

**App repo** — source code and a minimal base manifest used as a CI template:

```
my-service/
├── src/
├── Dockerfile
├── manifests/
│   └── base.deployment.yaml     # Used only by CI for --dry-run validation
│                                # NOT deployed directly — Kustomize overlays are
└── .github/workflows/ci.yaml
```

**GitOps repo** (`gitops-manifests`) — single source of truth for everything ArgoCD deploys:

```
gitops-manifests/
├── infra/
│   ├── dev/
│   │   └── <service>/
│   │       └── deployment.yaml      # Rendered by CI — ArgoCD auto-syncs to dev AKS
│   └── prod/
│       └── <service>/
│           └── deployment.yaml      # Rendered by release train — ArgoCD syncs to prod AKS
├── base/
│   └── <service>/
│       ├── deployment.yaml          # Shared spec: containers, probes, ports (Kustomize base)
│       ├── service.yaml
│       ├── externalsecret.yaml      # ArgoCD applies this — ESO resolves secrets at runtime
│       └── kustomization.yaml
├── overlays/
│   ├── dev/
│   │   └── <service>/
│   │       ├── kustomization.yaml   # Patches: image digest, 1 replica, lower limits
│   │       └── patch-resources.yaml
│   └── prod/
│       └── <service>/
│           ├── kustomization.yaml   # Patches: image digest, 3 replicas, higher limits
│           └── patch-resources.yaml
└── release-train/
    └── services.txt                 # One service name per line — defines the promotable fleet
```

ArgoCD has a separate `Application` resource per service per environment, each pointing at its overlay path. When ArgoCD detects a `kustomization.yaml`, it runs `kustomize build` automatically. The `infra/dev/` and `infra/prod/` paths reflect the current working layout; `base/` and `overlays/` represent the Kustomize target state that eliminates duplicated per-environment manifests.

No environment-specific secrets or credentials are hardcoded anywhere. All sensitive values are Key Vault secret name references declared in `base/externalsecret.yaml` and resolved at runtime by ESO.

---

## 1. Repository Strategy: Kustomize Overlays + Release Train Promotion

### Why Kustomize

With 40+ services/repos we usually have a `dev.deployment.yaml` and `prod.deployment.yaml`, those files are typically 85–90% identical. Every structural change such as: adding a sidecar, updating a liveness probe, changing a label, requires the same edit in two files per service, 80+ files across the fleet. That duplication is the root cause of environment config drift.

Kustomize eliminates the duplication without introducing a templating engine or new abstractions. The `base/` contains everything shared. The overlays contain only what differs per environment in practice, just the image digest and resource limits:

```yaml
# overlays/dev/kustomization.yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - ../../base
patches:
  - path: patch-resources.yaml   # dev: cpu 250m, memory 256Mi, 1 replica
images:
  - name: my-service
    newName: myregistry.azurecr.io/my-service
    newDigest: sha256:abc123...  # ← CI patches this single line on every deploy
```

```yaml
# overlays/prod/kustomization.yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - ../../base
patches:
  - path: patch-resources.yaml   # prod: cpu 1000m, memory 1Gi, 3 replicas
images:
  - name: my-service
    newName: myregistry.azurecr.io/my-service
    newDigest: sha256:abc123...  # ← Release train patches this on promotion
```

A developer making a structural change edits `base/deployment.yaml` once. It propagates to both environments automatically on next sync. There is no way for the environments to drift on shared config.

### CI Pipeline (triggers on PR merge to `main`)

```
Stage 1 — Validate (pre-build, no cluster needed)
  ├── Lint
  ├── Unit Tests
  └── kubectl apply --dry-run=server -k gitops-repo/apps/my-service/overlays/dev/
        (Kustomize-aware dry-run: validates the full rendered manifest including
         all patches against live cluster admission webhooks and OPA/Kyverno policies
         before any image is built)

Stage 2 — Version
  └── GitVersion → VERSION=1.4.2, IMAGE_TAG=1.4.2-sha-abc123

Stage 3 — Scan & Build
  ├── docker build → push to ACR as :IMAGE_TAG
  ├── Trivy scan against the just-pushed image
  │     --severity CRITICAL,HIGH --exit-code 1 --ignore-unfixed
  │     Pipeline fails here if scan fails. Image exists in ACR but no
  │     manifest references it — it cannot be deployed by ArgoCD.
  └── On scan pass → record IMAGE_DIGEST=sha256:...

Stage 4 — Publish & Deploy to Dev
  ├── Git tag app repo at VERSION, create release/1.4.2 branch
  ├── Clone gitops-manifests repo via SSH deploy key (fetched from Key Vault)
  ├── Render dev manifest:
  │     envsubst < manifests/dev.deployment.yml > rendered-deployment.yml
  │     (substitutes IMAGE_REF, ENV, TAG — secrets are NOT rendered, ESO injects them)
  │   With Kustomize target state:
  │     kustomize edit set image <service>=<registry>/<service>@sha256:<digest>
  │     (patches the single newDigest field in overlays/dev/kustomization.yaml)
  ├── Copy rendered manifest → gitops-manifests/infra/dev/<service>/deployment.yaml
  ├── Copy unrendered prod template → gitops-manifests/templates/<service>/prod.deployment.yml
  ├── git add . && git commit -m "ci(dev): deploy <service> <tag>" && git push origin main
  │     ↑ Direct push to main — no PRs, no branches. This push IS the ArgoCD trigger.
  │       ArgoCD watches the gitops-manifests main branch and reconciles on every change.
  └── ArgoCD detects the commit, renders the manifest, and syncs to dev AKS cluster

Stage 5 — Smoke Tests (post-deploy, requires a running instance)
  ├── argocd app wait my-service-dev --health --timeout 120
  ├── curl --fail https://my-service.dev.internal/healthz
  └── curl --fail https://my-service.dev.internal/api/v1/ping
        Failure here marks the service as unpromotable. The release train
        will skip it (warning, not hard failure) until a passing build exists.
```

### Promotion: Manual Release Train (Dev → Prod)

The release train is a single manually triggered pipeline in GitHub Actions, one button promotes all services simultaneously. The list of services to promote is maintained in `release-train/services.txt` in the gitops repo, one service name per line. Adding a new service to the fleet requires only appending its name to that file.

```
release-train/services.txt
───────────────────────────
my-service
backend-app
frontend-app
... (one name per line, comments with # supported)
```

The pipeline iterates over every service in the file and promotes all of them in a single run, committing all prod manifest changes in one atomic commit. ArgoCD detects the push and syncs all changed services to the prod cluster. No per-service pipeline runs, no manual version specification, one click promotes the entire fleet.

**Pipeline flow (per service, inside the loop):**

```
For each service in services.txt:

  Step 1 — Read current image tag from dev overlay
    Extract image reference from apps/<service>/overlays/dev/kustomization.yaml.
    This is the tag that passed Trivy and has been running in dev.

  Step 2 — Resolve immutable digest from ACR
    IMAGE_DIGEST=$(az acr manifest show-metadata \
      --registry <registry> \
      --name <service> \
      --version <tag> \
      --query digest -o tsv)
    Converts the mutable tag into an immutable sha256 digest, guaranteeing
    the scanned image and the deployed image are provably the same object.

  Step 3 — Dry-run against prod cluster
    kubectl apply --dry-run=server -k apps/<service>/overlays/prod/
    Catches prod-specific OPA/Kyverno policy violations before any
    manifest is patched. Service is skipped (not failed) if dry-run fails,
    so one bad service does not block the rest of the fleet.

  Step 4 — Patch prod overlay with digest
    cd apps/<service>/overlays/prod
    kustomize edit set image <service>=<registry>/<service>@sha256:<digest>
    Stages the change — not committed yet.

After all services are processed:

  Step 5 — Single atomic commit and push to main
    git add infra/prod/
    git commit -m "release-train: promote to prod
      - my-service @ sha256:abc123
      - frontend-app @ sha256:def456
      ..."
    git push origin main
    ↑ Direct push to gitops-manifests main branch — no PRs, no feature branches.
      This push IS the deployment trigger. ArgoCD watches main and reconciles
      the prod cluster to match whatever is now in infra/prod/.

  Step 6 — ArgoCD auto-syncs all changed prod Applications
    ArgoCD detects the push, renders each prod manifest, and deploys to prod AKS.
    No kubectl apply — ArgoCD owns all deployments. Progress is visible in the
    ArgoCD UI per-service in real time.
```

**Skipped vs failed:** a service with no dev manifest, no prod template, or a failed dry-run is logged as skipped with a warning. The pipeline only hard-fails if a service explicitly errors (e.g. ACR digest resolution fails). A broken service does not block the rest of the fleet from promoting.

---

## 2. Secret Management: Workload Identity + ESO, No Credentials for Developers
 
Developers declare _what_ secret they need. The platform resolves _how_ to fetch it. No client secrets, thumbprints, or kubeconfigs ever leave the platform team.
 
**One identity for ESO, cluster-wide — not one identity per service.** With 40+ services, a per-service managed identity means 40+ identities, 40+ federated credentials, and 40+ RBAC assignments to provision, rotate, and audit. Instead, the single ESO cluster component gets the identity. Every service's `ExternalSecret` flows through ESO, so ESO is the only thing that ever authenticates to Key Vault.
 
**Trust chain:**
 
```
ExternalSecret CRD (declared per service — no identity required from the developer)
  → ESO ClusterSecretStore (one instance, cluster-wide, platform-owned)
    → Single User-Assigned Managed Identity (assigned to ESO's service account only)
      → Azure Key Vault (RBAC: Key Vault Secrets User on dev-vault / prod-vault)
        → Kubernetes Secret (created and rotated automatically by ESO)
          → Pod consumes secret as env var or mounted volume
```
 
**One-time platform setup per cluster:**
 
```bash
# 1. Create ONE managed identity for ESO
az identity create --name eso-keyvault-identity -g <rg>
 
# 2. Federate it to ESO's own service account via OIDC
az identity federated-credential create \
  --identity-name eso-keyvault-identity \
  --issuer $(az aks show -n <cluster> -g <rg> \
      --query oidcIssuerProfile.issuerUrl -o tsv) \
  --subject system:serviceaccount:external-secrets:external-secrets \
  --name eso-fed-cred
 
# 3. Grant it read access to the dev and prod vaults separately
az role assignment create \
  --role "Key Vault Secrets User" \
  --assignee <eso-identity-client-id> \
  --scope $(az keyvault show -n dev-vault --query id -o tsv)
 
az role assignment create \
  --role "Key Vault Secrets User" \
  --assignee <eso-identity-client-id> \
  --scope $(az keyvault show -n prod-vault --query id -o tsv)
```

**ClusterSecretStore** — deployed once by the platform team via ArgoCD:
 
```yaml
# clustersecretstore.yaml
apiVersion: external-secrets.io/v1beta1
kind: ClusterSecretStore
metadata:
  name: azure-keyvault-store
spec:
  provider:
    azurekv:
      authType: WorkloadIdentity
      vaultUrl: https://dev-vault.vault.azure.net
      serviceAccountRef:
        name: external-secrets
        namespace: external-secrets
```
 
A separate `ClusterSecretStore` exists for the prod vault, applied to the prod cluster. Developers reference either by name in their `ExternalSecret`.
 
**What is written** in `gitops-manifests/base/<service>/externalsecret.yaml`:
 
```yaml
apiVersion: external-secrets.io/v1beta1
kind: ExternalSecret
metadata:
  name: my-service-secrets
spec:
  refreshInterval: 1h
  secretStoreRef:
    name: azure-keyvault-store   # ClusterSecretStore — platform-owned, developer-referenced
    kind: ClusterSecretStore
  target:
    name: my-service-secrets
  data:
    - secretKey: DATABASE_URL
      remoteRef:
        key: my-service-database-url   # Naming convention: <service>-<secret-name>
    - secretKey: API_KEY
      remoteRef:
        key: my-service-api-key
```
 
This file lives in `base/` because the Key Vault secret names are the same across environments, only the values differ, and those live in Key Vault, not in Git. ArgoCD applies the `ExternalSecret`; ESO resolves it. Developers never see a credential at any point in the chain.
 
**The one tradeoff:** a single ESO identity can technically read any secret in the vault. This is mitigated by enforcing a naming convention (`<service>-<secret-name>`) and recognising that ESO is a platform-controlled component, no developer can instruct it to fetch another service's secrets without write access to the gitops-manifests repo, which is already a controlled trust boundary.
 
---
 
## 3. The Safety Valve: Layered Gates Before and During ArgoCD Sync
 
A vulnerable or misconfigured image is stopped before it is ever referenced in a manifest. Each gate is independent so there is no single point of failure.
 
```
Gate 1 — Pre-build Kustomize dry-run (Stage 1, CI)
  Renders the full dev overlay and validates it server-side against the live
  cluster. Catches schema errors, missing CRDs, and OPA/Kyverno policy
  violations before a build even starts.
 
Gate 2 — Post-build vulnerability scan (Stage 3, CI)
  Trivy blocks on CRITICAL/HIGH CVEs with available fixes.
  The image exists in ACR but the gitops-repo manifest is never updated,
  so ArgoCD has no reference to it and cannot deploy it.
 
Gate 3 — Promotion dry-run (Release Train)
  Renders the prod overlay and validates server-side against the prod cluster
  before the manifest is patched. Catches prod-specific policy differences
  that don't exist in dev (stricter PodSecurityAdmission, different Kyverno
  policies, resource quota limits, etc.)
 
Gate 4 — ArgoCD PreSync Hook (prod only)
  A Kubernetes Job that runs an in-cluster health check before ArgoCD
  finalises the sync. If it fails, the sync is aborted and the previous
  version stays live.
 
  Add to any Job manifest in the prod overlay:
    annotations:
      argocd.argoproj.io/hook: PreSync
      argocd.argoproj.io/hook-delete-policy: HookSucceeded
 
Gate 5 — Manual release train approval (existing, unchanged)
  Prod Application sync is not automated. A named operator triggers the
  release train and approves the ArgoCD sync — a human checkpoint at
  every prod release.
```
 
**Failure impact at each gate:**
 
| Gate | Failure result |
|---|---|
| Stage 1 — dry-run / tests | PR cannot merge; no image built |
| Stage 3 — Trivy scan | Pipeline stops; image quarantined in ACR; dev manifest never updated; ArgoCD not triggered |
| Release train dry-run | Prod manifest not patched; prod cluster completely untouched |
| ArgoCD PreSync hook | Sync aborted automatically; previous version remains live |
| Manual approval | Human holds or rejects; nothing moves without explicit sign-off |
 
---
 
## Summary
 
This proposal preserves the current working model — per-app repos, GitVersion tagging, tagged branches, a separate gitops repo, a `services.txt`-driven release train, and ArgoCD-driven deploys across 40+ services — and makes four targeted improvements:
 
1. **Kustomize overlays in the gitops repo** replace duplicated `dev.deployment.yaml` / `prod.deployment.yaml` pairs with a single `base/` and two minimal overlays. Environment drift on shared config becomes structurally impossible. CI and the release train each update one field (`newDigest`) via `kustomize edit set image`.
 
2. **ExternalSecret manifests live in the gitops repo** (`base/externalsecret.yaml`) where ArgoCD can track, apply, and audit them alongside the rest of the service's resources.
 
3. **Trivy scan + immutable digest pinning** ensure the image that passed testing is provably the image that runs in every environment. The release train resolves the digest from ACR at promotion time — the mutable tag is never written into the prod overlay.
 
4. **Smoke tests moved to Stage 5** (post-deploy) where they belong — hitting a live running instance in dev after ArgoCD sync completes, not pre-build where no instance exists yet. A service that fails smoke tests cannot be promoted by the release train.
 