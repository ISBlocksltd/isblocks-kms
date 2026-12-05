#!/usr/bin/env bash
set -euo pipefail

CANAME="$1"
DOMAIN="$2"
SCRIPT_DIR="$(cd -- "$(dirname -- "$0")" && pwd)"
KUBERNETES_DIR="$SCRIPT_DIR/kubernetes"
NAMESPACE="keycloak"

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

openssl pkcs12 -export -in "$DOMAIN.chain.crt" -inkey "$DOMAIN.key" -passout pass:serverpwd -out "$DOMAIN.p12"
keytool -storepass changeit -importcert -file "$CANAME.crt" -keystore "$CANAME.jks" -alias "$CANAME" -noprompt
keytool -importkeystore -srckeystore "$CANAME.jks" -srcstorepass changeit -destkeystore "$CANAME.p12" -srcstoretype JKS -deststoretype PKCS12 -deststorepass changeit
keytool -importkeystore -srckeystore "$DOMAIN.p12" -srcstoretype pkcs12 -srcstorepass serverpwd -destkeystore "$DOMAIN.jks" -deststoretype jks -deststorepass serverpwd -noprompt

export DOMAIN

echo "Creating namespace and TLS secret for $DOMAIN..."
kubectl apply -f "$KUBERNETES_DIR/00-namespace.yaml"
kubectl -n "$NAMESPACE" create secret tls keycloak-tls \
    --cert=tls.crt \
    --key=tls.key \
    --dry-run=client -o yaml | kubectl apply -f -

echo "Applying Kubernetes manifests for $DOMAIN..."
for f in "$KUBERNETES_DIR"/*.yaml; do
    if [ "$f" = "$KUBERNETES_DIR/00-namespace.yaml" ]; then
        continue
    fi
    envsubst '${DOMAIN}' < "$f" | kubectl apply -f -
done

echo "Waiting for deployments to roll out..."
kubectl -n "$NAMESPACE" rollout status deployment/keycloak-postgresql --timeout=300s
kubectl -n "$NAMESPACE" rollout status deployment/keycloak --timeout=300s
kubectl -n "$NAMESPACE" rollout status deployment/spring-boot-app --timeout=300s
kubectl -n "$NAMESPACE" rollout status deployment/isblocks-react-dashboard --timeout=300s

echo "Current pods:"
kubectl -n "$NAMESPACE" get pods -o wide

echo "Current services:"
kubectl -n "$NAMESPACE" get svc

echo "Current ingresses:"
kubectl -n "$NAMESPACE" get ingress

echo "Kubernetes deployment completed successfully for $DOMAIN."