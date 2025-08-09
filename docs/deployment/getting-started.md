# Getting Started Guide

This guide will help you get the Microservices Deployment Platform up and running in different environments.

## Prerequisites

### Required Tools

| Tool | Version | Purpose |
|------|---------|---------|
| Docker | 20.10+ | Container runtime |
| Docker Compose | 2.0+ | Local development |
| Kubernetes | 1.25+ | Container orchestration |
| kubectl | 1.25+ | Kubernetes CLI |
| Helm | 3.8+ | Package manager |
| Terraform | 1.0+ | Infrastructure as Code |
| Go | 1.21+ | Development (optional) |

### Cloud Provider Setup

Choose one of the following cloud providers:

#### AWS
```bash
# Install AWS CLI
curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "awscliv2.zip"
unzip awscliv2.zip
sudo ./aws/install

# Configure AWS credentials
aws configure
```

#### GCP
```bash
# Install gcloud CLI
curl https://sdk.cloud.google.com | bash
exec -l $SHELL

# Initialize gcloud
gcloud init
gcloud auth application-default login
```

#### Azure
```bash
# Install Azure CLI
curl -sL https://aka.ms/InstallAzureCLIDeb | sudo bash

# Login to Azure
az login
```

## Quick Start Options

### Option 1: Local Development (Fastest)

Perfect for development, testing, and learning the platform.

#### Step 1: Clone and Setup
```bash
git clone <repository-url>
cd service-mesh

# Make scripts executable
chmod +x scripts/setup/setup-local.sh
```

#### Step 2: Start the Platform
```bash
# Start everything with one command
./scripts/setup/setup-local.sh start

# Alternative: Use Docker Compose directly
cd docker-compose/local-dev
docker-compose up -d
```

#### Step 3: Verify Installation
```bash
# Check service status
./scripts/setup/setup-local.sh status

# Test the APIs
curl http://localhost:8080/health
curl http://localhost:8081/health
curl http://localhost:8090/health
```

#### Step 4: Access Services

| Service | URL | Credentials |
|---------|-----|-------------|
| User Service | http://localhost:8080 | - |
| Product Service | http://localhost:8081 | - |
| Service Discovery | http://localhost:8090 | - |
| Load Balancer | http://localhost:8092 | - |
| Circuit Breaker | http://localhost:8091 | - |
| Grafana | http://localhost:3000 | admin/admin |
| Prometheus | http://localhost:9090 | - |
| Jaeger | http://localhost:16686 | - |
| Kong Admin | http://localhost:8001 | - |
| RabbitMQ | http://localhost:15672 | admin/password |

### Option 2: Cloud Deployment (Production)

Deploy to AWS, GCP, or Azure for production workloads.

#### Step 1: Infrastructure Deployment
```bash
# Set environment variables
export ENVIRONMENT=dev  # or staging, prod
export AWS_REGION=us-west-2
export CLUSTER_NAME=microservices-${ENVIRONMENT}

# Deploy infrastructure
cd infrastructure/terraform/environments/${ENVIRONMENT}
terraform init
terraform plan
terraform apply
```

#### Step 2: Configure kubectl
```bash
# AWS EKS
aws eks update-kubeconfig --region ${AWS_REGION} --name ${CLUSTER_NAME}

# GCP GKE
gcloud container clusters get-credentials ${CLUSTER_NAME} --region ${AWS_REGION}

# Azure AKS
az aks get-credentials --resource-group ${RESOURCE_GROUP} --name ${CLUSTER_NAME}
```

#### Step 3: Install Platform Components
```bash
# Install Istio
./scripts/setup/install-istio.sh

# Install monitoring stack
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo add grafana https://grafana.github.io/helm-charts
helm repo update

kubectl create namespace monitoring
helm install prometheus prometheus-community/kube-prometheus-stack -n monitoring
helm install grafana grafana/grafana -n monitoring
```

#### Step 4: Deploy Applications
```bash
# Deploy all applications
./scripts/deploy/deploy-apps.sh

# Or deploy individually using Helm
helm install user-service ./helm-charts/microservice-template \
  --set deployment.image.repository=user-service \
  --set service.port=8080 \
  --namespace microservices
```

#### Step 5: Verify Deployment
```bash
# Check pod status
kubectl get pods -n microservices
kubectl get pods -n platform-tools
kubectl get pods -n monitoring

# Run validation script
./scripts/deploy/validate-deployment.sh
```

### Option 3: Kubernetes in Docker (Kind)

For local Kubernetes testing without cloud resources.

#### Step 1: Install Kind
```bash
# Install kind
curl -Lo ./kind https://kind.sigs.k8s.io/dl/v0.20.0/kind-linux-amd64
chmod +x ./kind
sudo mv ./kind /usr/local/bin/kind
```

#### Step 2: Create Cluster
```bash
# Create cluster with custom config
cat <<EOF | kind create cluster --config=-
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
name: microservices
nodes:
- role: control-plane
  kubeadmConfigPatches:
  - |
    kind: InitConfiguration
    nodeRegistration:
      kubeletExtraArgs:
        node-labels: "ingress-ready=true"
  extraPortMappings:
  - containerPort: 80
    hostPort: 80
    protocol: TCP
  - containerPort: 443
    hostPort: 443
    protocol: TCP
- role: worker
- role: worker
EOF
```

#### Step 3: Deploy Platform
```bash
# Set kubeconfig
export KUBECONFIG="$(kind get kubeconfig-path --name="microservices")"

# Deploy using Helm charts
./scripts/deploy/deploy-to-kind.sh
```

## Configuration

### Environment Variables

Create a `.env` file for local development:

```bash
# Service URLs
USER_SERVICE_URL=http://localhost:8080
PRODUCT_SERVICE_URL=http://localhost:8081
SERVICE_DISCOVERY_URL=http://localhost:8090
LOAD_BALANCER_URL=http://localhost:8092
CIRCUIT_BREAKER_URL=http://localhost:8091

# Database Configuration
DATABASE_URL=postgres://admin:password@localhost:5432/microservices
REDIS_URL=redis://localhost:6379
RABBITMQ_URL=amqp://admin:password@localhost:5672/

# Monitoring
PROMETHEUS_URL=http://localhost:9090
GRAFANA_URL=http://localhost:3000
JAEGER_URL=http://localhost:16686

# Security
JWT_SECRET=your-super-secret-jwt-key
ENCRYPTION_KEY=your-32-char-encryption-key

# Feature Flags
METRICS_ENABLED=true
TRACING_ENABLED=true
CIRCUIT_BREAKER_ENABLED=true
```

### Customization

#### Modify Service Configuration
```bash
# Edit service configuration
vim docker-compose/local-dev/docker-compose.yml

# Update environment variables
vim docker-compose/local-dev/.env
```

#### Adjust Resource Limits
```bash
# Edit Kubernetes manifests
vim infrastructure/k8s-manifests/sample-apps/user-service.yaml

# Update Helm values
vim helm-charts/microservice-template/values.yaml
```

## Testing the Platform

### API Testing
```bash
# Test User Service
curl -X POST http://localhost:8080/api/v1/users \
  -H "Content-Type: application/json" \
  -d '{
    "username": "testuser",
    "email": "test@example.com",
    "first_name": "Test",
    "last_name": "User"
  }'

# Test Product Service
curl -X POST http://localhost:8081/api/v1/products \
  -H "Content-Type: application/json" \
  -d '{
    "name": "Test Product",
    "sku": "TEST-001",
    "price": 99.99,
    "currency": "USD",
    "category": "Test"
  }'

# Test Service Discovery
curl http://localhost:8090/api/v1/services

# Test Load Balancer
curl http://localhost:8092/api/v1/backends

# Test Circuit Breaker
curl http://localhost:8091/api/v1/circuit-breakers
```

### Health Checks
```bash
# Check all service health
for port in 8080 8081 8090 8091 8092; do
  echo "Checking service on port $port:"
  curl -s http://localhost:$port/health && echo " ✓" || echo " ✗"
done
```

### Load Testing
```bash
# Install k6
sudo apt update
sudo apt install k6

# Run load tests
k6 run tests/performance/load-test.js

# Run stress tests
k6 run tests/performance/stress-test.js
```

### Integration Testing
```bash
# Run integration tests
cd tests/integration
go test -v ./...

# Run with specific environment
API_BASE_URL=http://localhost:8080 go test -v ./...
```

## Monitoring and Observability

### Access Dashboards

#### Grafana
1. Open http://localhost:3000
2. Login with `admin/admin`
3. Import dashboards from `observability/grafana/dashboards/`
4. View microservices overview dashboard

#### Prometheus
1. Open http://localhost:9090
2. Explore metrics and create queries
3. View targets and service discovery

#### Jaeger
1. Open http://localhost:16686
2. Search for traces by service
3. Analyze request flows and performance

### Key Metrics to Monitor

#### Golden Signals
- **Latency**: Response time percentiles (p50, p95, p99)
- **Traffic**: Requests per second
- **Errors**: Error rate percentage
- **Saturation**: Resource utilization

#### Business Metrics
- **User Operations**: Registration, login, profile updates
- **Product Operations**: Catalog views, searches, purchases
- **System Health**: Service availability, circuit breaker states

#### Infrastructure Metrics
- **CPU/Memory**: Resource utilization
- **Network**: Bandwidth, connection counts
- **Storage**: Disk usage, I/O operations

## Troubleshooting

### Common Issues

#### Services Not Starting
```bash
# Check Docker daemon
sudo systemctl status docker

# Check container logs
docker-compose logs -f [service-name]

# Check resource usage
docker stats
```

#### Database Connection Issues
```bash
# Check PostgreSQL status
docker-compose exec postgres psql -U admin -d microservices -c '\l'

# Check Redis connectivity
docker-compose exec redis redis-cli ping

# Verify connection strings
echo $DATABASE_URL
```

#### Network Connectivity Issues
```bash
# Check port availability
netstat -tlnp | grep :8080

# Test service connectivity
curl -v http://localhost:8080/health

# Check Docker network
docker network ls
docker network inspect service-mesh_default
```

#### Kubernetes Issues
```bash
# Check cluster status
kubectl cluster-info

# Check node status
kubectl get nodes

# Check pod status
kubectl get pods --all-namespaces

# Describe problematic pods
kubectl describe pod <pod-name> -n <namespace>

# Check logs
kubectl logs <pod-name> -n <namespace>
```

### Getting Help

#### Log Analysis
```bash
# View aggregated logs
./scripts/setup/setup-local.sh logs

# View specific service logs
docker-compose logs -f user-service

# Follow logs in real-time
kubectl logs -f deployment/user-service -n microservices
```

#### Debug Mode
```bash
# Start services in debug mode
DEBUG=true ./scripts/setup/setup-local.sh start

# Enable verbose logging
LOG_LEVEL=debug docker-compose up
```

#### Performance Analysis
```bash
# Check resource usage
kubectl top pods -n microservices
kubectl top nodes

# Analyze slow queries
# Check Grafana dashboards for performance metrics
```

## Next Steps

### Development
- Explore the [Development Guide](./development.md)
- Learn about [API Documentation](../api/)
- Understand [Testing Strategies](../testing/)

### Operations
- Read the [Operations Guide](../operations/)
- Set up [Monitoring and Alerting](../monitoring/)
- Plan [Disaster Recovery](../disaster-recovery/)

### Advanced Topics
- [Security Hardening](../security/)
- [Performance Tuning](../performance/)
- [Multi-cluster Deployment](../advanced/multi-cluster.md)

## Support

- **Documentation**: Check the `docs/` directory
- **Issues**: Create GitHub issues for bugs
- **Discussions**: Use GitHub discussions for questions
- **Contributing**: See [CONTRIBUTING.md](../../CONTRIBUTING.md)

---

**Congratulations!** You now have a fully functional microservices platform running. Explore the services, check the monitoring dashboards, and start building your applications on this solid foundation.
