#!/bin/bash

# Deploy Sample Applications
# This script deploys all sample microservices to the cluster

set -e

ENVIRONMENT=${1:-dev}
NAMESPACE=${NAMESPACE:-default}
IMAGE_TAG=${IMAGE_TAG:-latest}
REGISTRY=${REGISTRY:-""}

echo "Deploying applications for environment: ${ENVIRONMENT}"
echo "Namespace: ${NAMESPACE}"
echo "Image tag: ${IMAGE_TAG}"

# Function to deploy a service
deploy_service() {
    local service_name=$1
    local port=$2
    local replicas=${3:-2}
    
    echo "Deploying ${service_name}..."
    
    # Create deployment
    cat <<EOF | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: ${service_name}
  namespace: ${NAMESPACE}
  labels:
    app: ${service_name}
    version: v1
    environment: ${ENVIRONMENT}
spec:
  replicas: ${replicas}
  selector:
    matchLabels:
      app: ${service_name}
      version: v1
  template:
    metadata:
      labels:
        app: ${service_name}
        version: v1
        environment: ${ENVIRONMENT}
      annotations:
        sidecar.istio.io/inject: "true"
        prometheus.io/scrape: "true"
        prometheus.io/port: "${port}"
        prometheus.io/path: "/metrics"
    spec:
      containers:
      - name: ${service_name}
        image: ${REGISTRY}${service_name}:${IMAGE_TAG}
        ports:
        - containerPort: ${port}
          name: http
        env:
        - name: PORT
          value: "${port}"
        - name: ENVIRONMENT
          value: "${ENVIRONMENT}"
        - name: SERVICE_NAME
          value: "${service_name}"
        - name: METRICS_ENABLED
          value: "true"
        livenessProbe:
          httpGet:
            path: /health
            port: ${port}
          initialDelaySeconds: 30
          periodSeconds: 10
        readinessProbe:
          httpGet:
            path: /ready
            port: ${port}
          initialDelaySeconds: 5
          periodSeconds: 5
        resources:
          requests:
            cpu: 100m
            memory: 128Mi
          limits:
            cpu: 500m
            memory: 512Mi
---
apiVersion: v1
kind: Service
metadata:
  name: ${service_name}
  namespace: ${NAMESPACE}
  labels:
    app: ${service_name}
    service: ${service_name}
spec:
  ports:
  - port: ${port}
    name: http
    targetPort: ${port}
  selector:
    app: ${service_name}
---
apiVersion: networking.istio.io/v1beta1
kind: VirtualService
metadata:
  name: ${service_name}
  namespace: ${NAMESPACE}
spec:
  hosts:
  - ${service_name}
  http:
  - match:
    - uri:
        prefix: /
    route:
    - destination:
        host: ${service_name}
        port:
          number: ${port}
    fault:
      delay:
        percentage:
          value: 0.1
        fixedDelay: 5s
    retries:
      attempts: 3
      perTryTimeout: 2s
---
apiVersion: networking.istio.io/v1beta1
kind: DestinationRule
metadata:
  name: ${service_name}
  namespace: ${NAMESPACE}
spec:
  host: ${service_name}
  trafficPolicy:
    tls:
      mode: ISTIO_MUTUAL
    connectionPool:
      tcp:
        maxConnections: 10
      http:
        http1MaxPendingRequests: 10
        maxRequestsPerConnection: 2
    circuitBreaker:
      consecutiveGatewayErrors: 5
      interval: 30s
      baseEjectionTime: 30s
      maxEjectionPercent: 50
    loadBalancer:
      simple: LEAST_CONN
  subsets:
  - name: v1
    labels:
      version: v1
EOF
    
    echo "${service_name} deployed successfully!"
}

# Deploy services
echo "Deploying microservices..."

deploy_service "user-service" 8080 2
deploy_service "product-service" 8081 2
deploy_service "order-service" 8082 2
deploy_service "payment-service" 8083 2
deploy_service "notification-service" 8084 1

# Deploy API Gateway configuration
echo "Configuring API Gateway..."
cat <<EOF | kubectl apply -f -
apiVersion: networking.istio.io/v1beta1
kind: Gateway
metadata:
  name: microservices-gateway
  namespace: ${NAMESPACE}
spec:
  selector:
    istio: ingressgateway
  servers:
  - port:
      number: 80
      name: http
      protocol: HTTP
    hosts:
    - "api.microservices.local"
    - "*.microservices.local"
  - port:
      number: 443
      name: https
      protocol: HTTPS
    tls:
      mode: SIMPLE
      credentialName: microservices-tls
    hosts:
    - "api.microservices.local"
    - "*.microservices.local"
---
apiVersion: networking.istio.io/v1beta1
kind: VirtualService
metadata:
  name: microservices-api
  namespace: ${NAMESPACE}
spec:
  hosts:
  - "api.microservices.local"
  gateways:
  - microservices-gateway
  http:
  - match:
    - uri:
        prefix: /api/v1/users
    route:
    - destination:
        host: user-service
        port:
          number: 8080
  - match:
    - uri:
        prefix: /api/v1/products
    route:
    - destination:
        host: product-service
        port:
          number: 8081
  - match:
    - uri:
        prefix: /api/v1/orders
    route:
    - destination:
        host: order-service
        port:
          number: 8082
  - match:
    - uri:
        prefix: /api/v1/payments
    route:
    - destination:
        host: payment-service
        port:
          number: 8083
  - match:
    - uri:
        prefix: /api/v1/notifications
    route:
    - destination:
        host: notification-service
        port:
          number: 8084
EOF

# Deploy platform tools
echo "Deploying platform tools..."

# Service Discovery
cat <<EOF | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: service-discovery
  namespace: ${NAMESPACE}
  labels:
    app: service-discovery
    component: platform
spec:
  replicas: 2
  selector:
    matchLabels:
      app: service-discovery
  template:
    metadata:
      labels:
        app: service-discovery
        component: platform
      annotations:
        sidecar.istio.io/inject: "true"
    spec:
      containers:
      - name: service-discovery
        image: ${REGISTRY}service-discovery:${IMAGE_TAG}
        ports:
        - containerPort: 8080
        env:
        - name: PORT
          value: "8080"
        - name: METRICS_ENABLED
          value: "true"
        resources:
          requests:
            cpu: 100m
            memory: 128Mi
          limits:
            cpu: 500m
            memory: 512Mi
---
apiVersion: v1
kind: Service
metadata:
  name: service-discovery
  namespace: ${NAMESPACE}
spec:
  ports:
  - port: 8080
    name: http
  selector:
    app: service-discovery
EOF

# Circuit Breaker
cat <<EOF | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: circuit-breaker
  namespace: ${NAMESPACE}
  labels:
    app: circuit-breaker
    component: platform
spec:
  replicas: 2
  selector:
    matchLabels:
      app: circuit-breaker
  template:
    metadata:
      labels:
        app: circuit-breaker
        component: platform
      annotations:
        sidecar.istio.io/inject: "true"
    spec:
      containers:
      - name: circuit-breaker
        image: ${REGISTRY}circuit-breaker:${IMAGE_TAG}
        ports:
        - containerPort: 8081
        env:
        - name: PORT
          value: "8081"
        - name: METRICS_ENABLED
          value: "true"
        resources:
          requests:
            cpu: 100m
            memory: 128Mi
          limits:
            cpu: 500m
            memory: 512Mi
---
apiVersion: v1
kind: Service
metadata:
  name: circuit-breaker
  namespace: ${NAMESPACE}
spec:
  ports:
  - port: 8081
    name: http
  selector:
    app: circuit-breaker
EOF

# Wait for deployments to be ready
echo "Waiting for deployments to be ready..."
kubectl wait --for=condition=available --timeout=300s deployment/user-service -n ${NAMESPACE}
kubectl wait --for=condition=available --timeout=300s deployment/product-service -n ${NAMESPACE}
kubectl wait --for=condition=available --timeout=300s deployment/order-service -n ${NAMESPACE}
kubectl wait --for=condition=available --timeout=300s deployment/payment-service -n ${NAMESPACE}
kubectl wait --for=condition=available --timeout=300s deployment/notification-service -n ${NAMESPACE}
kubectl wait --for=condition=available --timeout=300s deployment/service-discovery -n ${NAMESPACE}
kubectl wait --for=condition=available --timeout=300s deployment/circuit-breaker -n ${NAMESPACE}

# Show deployment status
echo "Deployment status:"
kubectl get pods -n ${NAMESPACE} -l environment=${ENVIRONMENT}
kubectl get svc -n ${NAMESPACE}

# Get ingress gateway external IP
echo ""
echo "Getting ingress gateway external IP..."
EXTERNAL_IP=$(kubectl get svc istio-ingressgateway -n istio-system -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
if [ -z "$EXTERNAL_IP" ]; then
    EXTERNAL_IP=$(kubectl get svc istio-ingressgateway -n istio-system -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
fi

if [ -n "$EXTERNAL_IP" ]; then
    echo "External IP/Hostname: $EXTERNAL_IP"
    echo ""
    echo "You can access the APIs using:"
    echo "  curl -H 'Host: api.microservices.local' http://$EXTERNAL_IP/api/v1/users"
    echo "  curl -H 'Host: api.microservices.local' http://$EXTERNAL_IP/api/v1/products"
    echo ""
    echo "Or add to your /etc/hosts file:"
    echo "  $EXTERNAL_IP api.microservices.local"
else
    echo "External IP not yet assigned. Check later with:"
    echo "  kubectl get svc istio-ingressgateway -n istio-system"
fi

echo ""
echo "Application deployment completed successfully!"
echo ""
echo "To access the services locally, use port-forwarding:"
echo "  kubectl port-forward svc/user-service 8080:8080"
echo "  kubectl port-forward svc/product-service 8081:8081"
echo "  kubectl port-forward svc/order-service 8082:8082"
echo "  kubectl port-forward svc/payment-service 8083:8083"
echo "  kubectl port-forward svc/notification-service 8084:8084"
