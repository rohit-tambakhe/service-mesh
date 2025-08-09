#!/bin/bash

# Install Istio Service Mesh
# This script installs Istio using the official installation method

set -e

ISTIO_VERSION=${ISTIO_VERSION:-"1.20.1"}
INSTALL_DIR=${INSTALL_DIR:-"/tmp/istio-install"}

echo "Installing Istio ${ISTIO_VERSION}..."

# Create installation directory
mkdir -p "${INSTALL_DIR}"
cd "${INSTALL_DIR}"

# Download Istio
if [ ! -f "istio-${ISTIO_VERSION}-linux-amd64.tar.gz" ]; then
    echo "Downloading Istio ${ISTIO_VERSION}..."
    curl -L https://istio.io/downloadIstio | ISTIO_VERSION=${ISTIO_VERSION} sh -
fi

# Add istioctl to PATH
export PATH="${INSTALL_DIR}/istio-${ISTIO_VERSION}/bin:$PATH"

# Verify installation
echo "Verifying Istio installation..."
istioctl version --remote=false

# Pre-check cluster
echo "Checking cluster compatibility..."
istioctl x precheck

# Install Istio with demo profile (can be customized)
echo "Installing Istio control plane..."
istioctl install --set values.defaultRevision=default -y

# Enable automatic sidecar injection for default namespace
echo "Enabling automatic sidecar injection..."
kubectl label namespace default istio-injection=enabled --overwrite

# Verify installation
echo "Verifying Istio installation..."
kubectl get pods -n istio-system

# Wait for Istio to be ready
echo "Waiting for Istio to be ready..."
kubectl wait --for=condition=available --timeout=600s deployment/istiod -n istio-system

echo "Istio installation completed successfully!"

# Install Istio addons (optional)
if [ "${INSTALL_ADDONS:-true}" = "true" ]; then
    echo "Installing Istio addons..."
    
    # Apply addons
    kubectl apply -f https://raw.githubusercontent.com/istio/istio/release-${ISTIO_VERSION}/samples/addons/prometheus.yaml
    kubectl apply -f https://raw.githubusercontent.com/istio/istio/release-${ISTIO_VERSION}/samples/addons/grafana.yaml
    kubectl apply -f https://raw.githubusercontent.com/istio/istio/release-${ISTIO_VERSION}/samples/addons/jaeger.yaml
    kubectl apply -f https://raw.githubusercontent.com/istio/istio/release-${ISTIO_VERSION}/samples/addons/kiali.yaml
    
    echo "Waiting for addons to be ready..."
    kubectl wait --for=condition=available --timeout=300s deployment/prometheus -n istio-system || true
    kubectl wait --for=condition=available --timeout=300s deployment/grafana -n istio-system || true
    kubectl wait --for=condition=available --timeout=300s deployment/jaeger -n istio-system || true
    kubectl wait --for=condition=available --timeout=300s deployment/kiali -n istio-system || true
    
    echo "Istio addons installed successfully!"
fi

# Create Istio gateway
echo "Creating default Istio gateway..."
cat <<EOF | kubectl apply -f -
apiVersion: networking.istio.io/v1beta1
kind: Gateway
metadata:
  name: default-gateway
  namespace: istio-system
spec:
  selector:
    istio: ingressgateway
  servers:
  - port:
      number: 80
      name: http
      protocol: HTTP
    hosts:
    - "*"
  - port:
      number: 443
      name: https
      protocol: HTTPS
    tls:
      mode: SIMPLE
      credentialName: default-tls-secret
    hosts:
    - "*"
EOF

echo "Default Istio gateway created!"

# Show status
echo "Istio installation status:"
kubectl get pods -n istio-system
kubectl get svc -n istio-system

echo ""
echo "Istio installation completed!"
echo "You can access the services using:"
echo "  Kiali: kubectl port-forward -n istio-system svc/kiali 20001:20001"
echo "  Grafana: kubectl port-forward -n istio-system svc/grafana 3000:3000"
echo "  Jaeger: kubectl port-forward -n istio-system svc/jaeger 16686:16686"
