#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "$0")" && pwd)"
NAMESPACE="keycloak"

if command -v kubectl >/dev/null 2>&1; then
    KUBECTL="kubectl"
elif command -v microk8s >/dev/null 2>&1; then
    KUBECTL="microk8s kubectl"
else
    echo "Error: neither kubectl nor microk8s is available in PATH"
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

echo "This will remove ISBlocks KMS Kubernetes resources from namespace '$NAMESPACE'."
echo "kubectl command: $KUBECTL"

if ! confirm "Proceed with uninstall?"; then
    echo "Uninstall cancelled."
    exit 0
fi

echo "Deleting applied manifest resources from namespace '$NAMESPACE'..."
for f in "$SCRIPT_DIR"/*.yaml; do
    if [ "$f" = "$SCRIPT_DIR/uninstall.sh" ]; then
        continue
    fi
    $KUBECTL delete -f "$f" --ignore-not-found=true || true
done

echo "Deleting TLS secret if present..."
$KUBECTL -n "$NAMESPACE" delete secret keycloak-tls --ignore-not-found=true || true

if confirm "Delete persistent volume claim 'keycloak-pvc' and all stored PostgreSQL data?"; then
    $KUBECTL -n "$NAMESPACE" delete pvc keycloak-pvc --ignore-not-found=true || true
else
    echo "Keeping PVC 'keycloak-pvc'."
fi

if confirm "Delete namespace '$NAMESPACE'? This removes any remaining namespaced resources in it."; then
    $KUBECTL delete namespace "$NAMESPACE" --ignore-not-found=true || true
else
    echo "Keeping namespace '$NAMESPACE'."
fi

rm -rf /opt/isblocks/ca/isblocks-ca

echo "Uninstall completed."
