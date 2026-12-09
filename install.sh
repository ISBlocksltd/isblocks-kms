#!/usr/bin/env bash
set -euo pipefail

CANAME="$1"
DOMAIN="$2"
SCRIPT_DIR="$(cd -- "$(dirname -- "$0")" && pwd)"
KUBERNETES_DIR="$SCRIPT_DIR/kubernetes"
NAMESPACE="keycloak"

if command -v kubectl >/dev/null 2>&1; then
    KUBECTL="kubectl"
elif command -v microk8s >/dev/null 2>&1; then
    KUBECTL="microk8s kubectl"
else
    echo "Error: neither kubectl nor microk8s is available in PATH"
    exit 1
fi

if [ -z "$CANAME" ] || [ -z "$DOMAIN" ]; then
    echo "Usage: $0 <CANAME> <DOMAIN NAME>"
    exit 1
fi

confirm() {
    local prompt="$1"
    local response
    read -r -p "$prompt [y/N]: " response
    case "$response" in
        [yY]|[yY][eE][sS])
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

mkdir -p "/opt/isblocks/ca/$CANAME"
cd "/opt/isblocks/ca/$CANAME"

openssl genrsa -out "$CANAME.key" 4096
openssl req -x509 -new -nodes -key "$CANAME.key" -sha256 -days 1826 -out "$CANAME.crt" -subj '/CN=Root CA/C=UK/ST=England/L=London/O=IS Blocks'

openssl req -new -nodes -out "$DOMAIN.csr" -newkey rsa:4096 -keyout "$DOMAIN.key" -subj "/CN=$DOMAIN/C=UK/ST=England/L=London/O=IS Blocks"
cat > "$DOMAIN.v3.ext" << EOF
authorityKeyIdentifier=keyid,issuer
basicConstraints=CA:FALSE
keyUsage = digitalSignature, nonRepudiation, keyEncipherment, dataEncipherment
subjectAltName = @alt_names
extendedKeyUsage = serverAuth,clientAuth
[alt_names]
DNS.1 = $DOMAIN
EOF
openssl x509 -req -in "$DOMAIN.csr" -CA "$CANAME.crt" -CAkey "$CANAME.key" -CAcreateserial -out "$DOMAIN.crt" -days 730 -sha256 -extfile "$DOMAIN.v3.ext"

touch "$DOMAIN.chain.crt"
cat "$DOMAIN.crt" >> "$DOMAIN.chain.crt"
cat "$CANAME.crt" >> "$DOMAIN.chain.crt"
cp "$DOMAIN.chain.crt" tls.crt
cp "$DOMAIN.key" tls.key

export DOMAIN


echo "Creating namespace and TLS secret for $DOMAIN..."
$KUBECTL apply -f "$KUBERNETES_DIR/00-namespace.yaml"
$KUBECTL -n "$NAMESPACE" create secret tls keycloak-tls \
    --cert=tls.crt \
    --key=tls.key \
    --dry-run=client -o yaml | $KUBECTL apply -f -

echo "Applying Kubernetes manifests for $DOMAIN..."

# Database bootstrap only runs on a fresh PostgreSQL data directory.
if $KUBECTL -n "$NAMESPACE" get pvc keycloak-pvc >/dev/null 2>&1; then
    echo "PersistentVolumeClaim 'keycloak-pvc' already exists."
    echo "PostgreSQL init scripts in /docker-entrypoint-initdb.d only run on first initialization of an empty data directory."
    echo "If you changed database bootstrap logic (databases/users/passwords), you must recreate the PVC for those changes to take effect."
    if confirm "Delete PVC 'keycloak-pvc' and reinitialize PostgreSQL data? This will destroy existing database data"; then
        $KUBECTL -n "$NAMESPACE" scale deployment/keycloak --replicas=0 --ignore-not-found=true || true
        $KUBECTL -n "$NAMESPACE" scale deployment/spring-boot-app --replicas=0 --ignore-not-found=true || true
        $KUBECTL -n "$NAMESPACE" scale deployment/keycloak-postgresql --replicas=0 --ignore-not-found=true || true
        $KUBECTL -n "$NAMESPACE" delete pvc keycloak-pvc --ignore-not-found=true
    else
        echo "Keeping existing PVC. Database bootstrap scripts may not run if PostgreSQL was already initialized."
    fi
fi

# Apply database bootstrap resources first
$KUBECTL apply -f "$KUBERNETES_DIR/01-pvc.yaml"
$KUBECTL apply -f "$KUBERNETES_DIR/04-postgresql-secret.yaml"
$KUBECTL apply -f "$KUBERNETES_DIR/04-keycloak-postgresql-deployment.yaml"
$KUBECTL -n "$NAMESPACE" rollout status deployment/keycloak-postgresql --timeout=300s

# Apply remaining manifests
for f in "$KUBERNETES_DIR"/*.yaml; do
    case "$f" in
        "$KUBERNETES_DIR/00-namespace.yaml"|"$KUBERNETES_DIR/01-pvc.yaml"|"$KUBERNETES_DIR/04-postgresql-secret.yaml"|"$KUBERNETES_DIR/04-keycloak-postgresql-deployment.yaml")
            continue
            ;;
    esac
    envsubst '${DOMAIN}' < "$f" | $KUBECTL apply -f -
done

echo "Waiting for deployments to roll out..."
$KUBECTL -n "$NAMESPACE" rollout status deployment/keycloak-postgresql --timeout=300s
$KUBECTL -n "$NAMESPACE" rollout status deployment/keycloak --timeout=300s
$KUBECTL -n "$NAMESPACE" rollout status deployment/spring-boot-app --timeout=300s
$KUBECTL -n "$NAMESPACE" rollout status deployment/isblocks-react-dashboard --timeout=300s

echo "Current pods:"
$KUBECTL -n "$NAMESPACE" get pods -o wide

echo "Current services:"
$KUBECTL -n "$NAMESPACE" get svc

echo "Current ingresses:"
$KUBECTL -n "$NAMESPACE" get ingress

echo "Kubernetes deployment completed successfully for $DOMAIN."