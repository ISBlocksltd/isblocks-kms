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