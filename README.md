# isblocks-kms

IS Blocks KMS deployment assets for Docker Compose and Kubernetes.

## Contents
- `docker/` - local or single-host Docker Compose deployment
- `kubernetes/` - Kubernetes manifests
- `ca.sh` - generates TLS materials and applies Kubernetes manifests

## Deployment options
- Use **Docker Compose** for a simpler single-host deployment
- Use **Kubernetes** for cluster-based deployment

---

# Docker installation

## Prerequisites
Install:
- Docker Engine or Podman with Compose support
- OpenSSL if you want to generate TLS certificates externally

The Docker deployment files are under:
- `docker/`

## Files used
- `docker/docker-compose.yml`
- `docker/application.properties`
- `docker/nginx.conf`
- `docker/app-secrets.env.example`

## Configure secrets
Copy the example secrets file:

```bash
cd docker
cp app-secrets.env.example app-secrets.env
```

Edit:
- `docker/app-secrets.env`

and replace:
- `REPLACE_ME_SENDGRID_PASSWORD`
- `REPLACE_ME_STRIPE_SECRET_KEY`

with real values.

## TLS certificates
The nginx proxy expects:
- `docker/certs/tls.crt`
- `docker/certs/tls.key`

Create the directory if needed:

```bash
mkdir -p docker/certs
```

Place your TLS certificate and key there.

## Update hostnames if required
The Docker configuration currently uses:
- `kms1.isblocks`

If your hostname is different, update these files:
- `docker/docker-compose.yml`
- `docker/application.properties`
- `docker/nginx.conf`

## Start Docker deployment
From the `docker/` directory:

```bash
cd docker
docker compose up -d
```

Or with Podman:

```bash
cd docker
podman-compose up -d
```

## Verify Docker deployment
Check containers:

```bash
docker compose ps
```

Check logs:

```bash
docker compose logs -f
```

Expected services:
- `keycloak-postgresql`
- `keycloak`
- `spring-boot-app`
- `dashboard`
- `proxy`

---

# Kubernetes installation

## Prerequisites
Install and configure:
- Kubernetes cluster
- `kubectl`
- `openssl`
- `keytool`
- `envsubst`

The Kubernetes deployment files are under:
- `kubernetes/`

## Important assumptions
The manifests assume:
- namespace: `keycloak`
- ingress class: `public`
- images are available from GHCR
- a TLS secret named `keycloak-tls` is used by ingress and Keycloak

Check ingress classes:

```bash
kubectl get ingressclass
```

Make sure `public` exists, or update:
- `kubernetes/06-ingress.yaml`

## Configure Kubernetes secrets
Edit:
- `kubernetes/07-app-secret.yaml`

Replace placeholder values:
- `REPLACE_ME_SENDGRID_PASSWORD`
- `REPLACE_ME_STRIPE_SECRET_KEY`

If your GHCR images are private, create an image pull secret and update the deployments accordingly.

## Generate certificates and deploy manifests
Use `ca.sh` from the repository root:

```bash
bash ca.sh <CA_NAME> <DOMAIN>
```

Example:

```bash
bash ca.sh isblocks-ca kms1.example.com
```

What `ca.sh` does:
1. generates CA and server certificates
2. creates `tls.crt` and `tls.key`
3. creates or updates Kubernetes TLS secret:
   - `keycloak-tls`
4. applies `kubernetes/*.yaml` relative to the script
5. waits for deployment rollout
6. prints pods, services, and ingress resources

## TLS artifacts generated
Certificates are created under:
- `/opt/isblocks/ca/<CA_NAME>`

Including:
- `<CA_NAME>.crt`
- `<CA_NAME>.key`
- `<DOMAIN>.crt`
- `<DOMAIN>.key`
- `tls.crt`
- `tls.key`
- PKCS12/JKS files

## Verify Kubernetes deployment
After the script completes, you can also run:

```bash
kubectl -n keycloak get pods -o wide
kubectl -n keycloak get svc
kubectl -n keycloak get ingress
```

To inspect rollout problems:

```bash
kubectl -n keycloak describe pods
kubectl -n keycloak logs deployment/keycloak
kubectl -n keycloak logs deployment/spring-boot-app
kubectl -n keycloak logs deployment/isblocks-react-dashboard
```

---

# Notes

## Sensitive configuration
Sensitive values have been moved out of the Kubernetes ConfigMap and Docker application properties into:
- Kubernetes Secret: `kubernetes/07-app-secret.yaml`
- Docker env file: `docker/app-secrets.env`

Do not commit real secrets into source control.

## Image versions
Some manifests and compose definitions still use `latest` for ISBlocks images. For production, pin explicit versions/tags.

## Ingress and DNS
Make sure your domain resolves to the ingress or proxy endpoint before testing browser access.

---

# Quick start summary

## Docker
```bash
cd docker
cp app-secrets.env.example app-secrets.env
mkdir -p certs
# add tls.crt and tls.key into certs/
docker compose up -d
```

## Kubernetes
```bash
# edit kubernetes/07-app-secret.yaml first
bash ca.sh isblocks-ca kms1.example.com
```
