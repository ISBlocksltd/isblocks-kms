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
- `kubectl` or MicroK8s
- `openssl`
- `envsubst`


The Kubernetes deployment files are under:
- `kubernetes/`

## Important assumptions
The manifests assume:
- namespace: `keycloak`
- ingress class: `public`
- images are available from GHCR
- a TLS secret named `keycloak-tls` is used by ingress and Keycloak
- PostgreSQL is used for both Keycloak and the Spring Boot application


## Verify or create namespace
Check whether the namespace already exists:

```bash
kubectl get namespace keycloak
```

Create it manually if needed:

```bash
kubectl create namespace keycloak
```

Note:
- `ca.sh` already applies `kubernetes/00-namespace.yaml`
- manual creation is only needed if you want to pre-create or verify it yourself

## Verify ingress class
Check available ingress classes:

```bash
kubectl get ingressclass
```

Check the `public` ingress class specifically:

```bash
kubectl get ingressclass public
```

If `public` does not exist, your manifests will not route traffic correctly unless you:
- create an ingress class named `public`, or
- change `kubernetes/10-ingress.yaml` to use the ingress class available in your cluster



Example common ingress classes you might see:
- `nginx`
- `traefik`
- `public`

If your cluster uses `nginx` instead of `public`, update the ingress manifest accordingly.

## Example: install an ingress controller and provide `public`
One common approach is to install the NGINX ingress controller and then create an ingress class named `public` that points to it.

### 1. Install ingress-nginx
```bash
kubectl apply -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/main/deploy/static/provider/cloud/deploy.yaml
```

Wait for the controller to become ready:

```bash
kubectl -n ingress-nginx rollout status deployment/ingress-nginx-controller --timeout=300s
```

### 2. Check the controller class name
```bash
kubectl get ingressclass
```

In many clusters you will see an ingress class such as:
- `nginx`

### 3. Create an ingress class named `public`
If your manifests require `public`, create it like this:

```bash
cat <<EOF | kubectl apply -f -
apiVersion: networking.k8s.io/v1
kind: IngressClass
metadata:
  name: public
spec:
  controller: k8s.io/ingress-nginx
EOF
```

Verify it exists:

```bash
kubectl get ingressclass public
```

### 4. Alternative: use the existing `nginx` class instead
Instead of creating `public`, you can change:
- `kubernetes/10-ingress.yaml`



from:
- `ingressClassName: public`

to:
- `ingressClassName: nginx`

and update any matching annotation usage if needed.



## Configure Kubernetes secrets
Edit:
- `kubernetes/08-app-secret.yaml`


Replace placeholder values:
- `REPLACE_ME_SENDGRID_PASSWORD`
- `REPLACE_ME_STRIPE_SECRET_KEY`

If your GHCR images are private, create an image pull secret and update the deployments accordingly.

## Generate certificates and deploy manifests
Use `ca.sh` from the repository root:

Note:
- `ca.sh` uses `kubectl` if it is available
- if `kubectl` is not installed but `microk8s` is available, it automatically uses `microk8s kubectl`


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

The Kubernetes deployment uses PostgreSQL only.
FerretDB and MongoDB are not part of this deployment flow.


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
- Kubernetes Secret: `kubernetes/08-app-secret.yaml`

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
# edit kubernetes/08-app-secret.yaml first

bash ca.sh isblocks-ca kms1.example.com
```
