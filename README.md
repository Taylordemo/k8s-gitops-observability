# GitOps on Kubernetes with Argo CD, Prometheus and Grafana

A small Flask API deployed to Kubernetes using **GitOps**: Git is the single source of truth, and **Argo CD** keeps the cluster in sync with it.
The app exposes **Prometheus metrics**, and a monitoring stack (Prometheus + Grafana) is installed through Git as well, with a ready-made dashboard and alert rules.

## Architecture

```mermaid
flowchart LR
    Dev[Developer] -->|git push| GH[GitHub repo]
    GH --> CI[GitHub Actions: test + pip-audit]
    CI -->|build and push image| GHCR[(GHCR registry)]
    CI -->|commit new image tag| GH
    Argo[Argo CD in cluster] -->|pulls and syncs| GH
    Argo --> App[demo-app: 2 pods]
    Argo --> Mon[Prometheus + Grafana]
    GHCR -->|image pull| App
    Mon -->|scrapes /metrics| App
```

## What this project demonstrates

| Area | Implementation |
|---|---|
| GitOps | Argo CD with automated sync, pruning and self-healing; no `kubectl apply` for deployments |
| CI | GitHub Actions: unit tests, `pip-audit`, Docker build check, then image push to GHCR |
| Kubernetes | Deployment (2 replicas), Service, readiness and liveness probes, resource requests and limits, hardened `securityContext` |
| Config management | Kustomize; the CI pipeline updates the image tag to the commit SHA |
| Observability | App metrics (request counter, latency histogram); `ServiceMonitor`, `PrometheusRule` alerts and a Grafana dashboard as code |
| Package management | kube-prometheus-stack installed with Helm, driven by Argo CD |
| Supply-chain hygiene | Actions pinned to commit SHAs, pinned chart and Argo CD versions, Dependabot |

## Repository structure

```
app/                    Flask app with /metrics, plus tests
Dockerfile              Non-root container image
k8s/base/               Kubernetes manifests (Kustomize)
argocd/                 Argo CD Application definitions (app + monitoring stack)
.github/workflows/      CI pipeline: builds the image and updates the manifest
scripts/                Traffic generators for the demo (PowerShell and bash)
```

## Getting started (Windows, runs on your laptop, no cloud costs)

**Prerequisites:** Windows 10/11 with WSL 2, Docker Desktop (running), `kubectl`, `kind`, Git, a GitHub account.
(`winget install -e --id Kubernetes.kubectl` and `winget install -e --id Kubernetes.kind`.)

1. **Create a PUBLIC GitHub repo** named `k8s-gitops-observability` with *Add README* switched **off**. From the project folder:
   ```powershell
   git init
   git add .
   git commit -m "Initial commit"
   git branch -M main
   git remote add origin https://github.com/taylordemo/k8s-gitops-observability.git
   git push -u origin main
   ```
2. **Wait for the green tick** on the repo's *Actions* tab. The pipeline publishes the image and commits its tag. Run `git pull`, and make sure the package under your profile's *Packages* tab is **Public**.
3. **Create the cluster and install Argo CD:**
   ```powershell
   kind create cluster --name gitops-demo
   kubectl create namespace argocd
   kubectl apply -n argocd --server-side --force-conflicts -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.2/manifests/install.yaml
   kubectl -n argocd rollout status deploy/argocd-server --timeout=300s
   ```
4. **Let Argo CD deploy everything from Git:**
   ```powershell
   kubectl apply -f argocd/monitoring-app.yaml -f argocd/demo-app.yaml
   kubectl get applications -n argocd -w
   ```
   Wait for both to show `Synced` and `Healthy` (up to 10 minutes). The first sync of `demo-app` may retry a few times while the monitoring CRDs arrive.
5. **Open the tools** (each in its own terminal tab):
   ```powershell
   kubectl port-forward svc/demo-app -n demo 8080:80
   kubectl port-forward svc/kps-grafana -n monitoring 3000:80
   kubectl port-forward svc/kps-prometheus -n monitoring 9090:9090
   kubectl port-forward svc/argocd-server -n argocd 8081:443
   ```
   - App: http://localhost:8080
   - Grafana: http://localhost:3000 (user `admin`, password `prom-operator`)
   - Prometheus: http://localhost:9090
   - Argo CD: https://localhost:8081 (user `admin`). Get the password with:
     ```powershell
     [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String((kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}")))
     ```
6. **Generate traffic and watch the dashboard** (*Dashboards -> Demo App Overview*):
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\generate-traffic.ps1 -Errors
   ```
   After 2 to 3 minutes the `DemoAppHighErrorRate` alert shows **Firing** on Prometheus' *Alerts* page.
7. **See GitOps in action:** change the message in `app/main.py`, commit and push. The pipeline builds a new image and commits its tag. Argo CD notices (within about 3 minutes, or press *Refresh*) and rolls out new pods. `curl.exe localhost:8080/` then shows the new commit SHA. Run `git pull` before your next push, because the pipeline commits too.
   Also try `kubectl scale deploy demo-app -n demo --replicas=5` and watch Argo CD **self-heal** it back to 2.
8. **Clean up:** `kind delete cluster --name gitops-demo`

Mac/Linux: use `./scripts/generate-traffic.sh http://localhost:8080 errors` for traffic, and `kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d` for the Argo CD password.

Run the tests locally:
```powershell
pip install -r app/requirements.txt -r app/requirements-dev.txt
pytest app/tests -v
```

## Design decisions

- **GitOps (pull) instead of the pipeline running `kubectl apply`:** CI never needs access to the cluster, no cluster credential is stored in GitHub, and Git history is the audit log.
- **One gunicorn worker with threads:** Prometheus metrics live in process memory, so several worker processes would each report different numbers.
- **Route patterns as metric labels** (not raw URLs): keeps the number of time series small.
- **Commit-SHA image tags:** every running pod can be traced to an exact commit, and rollback is a `git revert`.
- **Pinned versions** for Actions, the Helm chart and Argo CD, so builds are reproducible.
- **Low-memory monitoring settings:** unneeded components are switched off so the demo fits on an 8 GB laptop.

## Possible improvements

- Ingress with a real hostname and TLS (cert-manager)
- Horizontal Pod Autoscaler driven by Prometheus metrics
- Alertmanager with Slack or email notifications
- Separate dev and prod overlays with Kustomize
- Image signing and vulnerability scanning in the pipeline
- Deploy the same manifests to a managed cluster (EKS)

<!-- Add screenshots after your first run:
     1. Argo CD showing both apps Synced and Healthy
     2. Grafana "Demo App Overview" dashboard
     3. Prometheus Alerts page with an alert firing -->
