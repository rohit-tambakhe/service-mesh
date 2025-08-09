# Deployment Troubleshooting Guide

## Table of Contents
- [CI/CD Pipeline Issues](#cicd-pipeline-issues)
- [Terraform Infrastructure Problems](#terraform-infrastructure-problems)
- [Kubernetes Deployment Issues](#kubernetes-deployment-issues)
- [Helm Chart Problems](#helm-chart-problems)
- [Container Registry Issues](#container-registry-issues)
- [Environment-Specific Problems](#environment-specific-problems)
- [Rollback and Recovery](#rollback-and-recovery)
- [Blue-Green Deployment Issues](#blue-green-deployment-issues)

## CI/CD Pipeline Issues

### Problem: GitHub Actions Workflow Failures

**Symptoms:**
- Pipeline failing at specific stages
- Build timeouts
- Test failures blocking deployment

**Diagnostic Steps:**
```bash
# Check workflow run details in GitHub Actions UI
# Or use GitHub CLI
gh run list --repo <your-repo>
gh run view <run-id> --log

# Check workflow file syntax
yamllint .github/workflows/ci-cd.yml
```

**Common Solutions:**

1. **Build Stage Failures**
   ```yaml
   # Increase timeout for slow builds
   - name: Build and push Docker image
     uses: docker/build-push-action@v5
     timeout-minutes: 30  # Add timeout
     with:
       context: applications/${{ matrix.service }}
       platforms: linux/amd64,linux/arm64
       push: true
   ```

2. **Test Stage Issues**
   ```bash
   # Run tests locally to debug
   cd applications/user-service
   go test -v ./... -coverprofile=coverage.out
   
   # Check test dependencies
   go mod tidy
   go mod verify
   ```

3. **Docker Build Problems**
   ```bash
   # Test Docker build locally
   docker build -t test-image applications/user-service/
   
   # Check multi-platform build
   docker buildx build --platform linux/amd64,linux/arm64 applications/user-service/
   ```

### Problem: Security Scanning Failures

**Symptoms:**
- Trivy scanner finding vulnerabilities
- Security gates blocking deployment
- SARIF upload failures

**Solutions:**
```bash
# Run Trivy scan locally
trivy fs --format sarif --output trivy-results.sarif .

# Check specific vulnerabilities
trivy image --severity HIGH,CRITICAL your-image:tag

# Update base images to fix vulnerabilities
# In Dockerfile:
FROM golang:1.21-alpine AS builder  # Use latest patch version
FROM alpine:3.18  # Update to latest Alpine
```

### Problem: Deployment Stage Authorization

**Symptoms:**
- AWS credential failures
- Kubernetes access denied
- Registry push failures

**Solutions:**
```bash
# Verify AWS credentials
aws sts get-caller-identity

# Check Kubernetes access
kubectl auth can-i create deployments --namespace microservices

# Test registry authentication
docker login ghcr.io -u $GITHUB_ACTOR -p $GITHUB_TOKEN
```

## Terraform Infrastructure Problems

### Problem: Terraform State Lock Issues

**Symptoms:**
- "Error acquiring the state lock" messages
- Concurrent runs failing
- State corruption

**Solutions:**
```bash
# Force unlock (use carefully)
cd infrastructure/terraform/environments/dev
terraform force-unlock <lock-id>

# Check state backend configuration
terraform init -backend-config="bucket=your-state-bucket"

# Verify state file integrity
terraform validate
terraform plan -detailed-exitcode
```

### Problem: Resource Creation Failures

**Symptoms:**
- AWS resource limits exceeded
- IAM permission errors
- Network configuration issues

**Diagnostic Commands:**
```bash
# Check AWS limits
aws service-quotas get-service-quota --service-code eks --quota-code L-1194D53C

# Verify IAM permissions
aws iam simulate-principal-policy --policy-source-arn arn:aws:iam::account:user/terraform --action-names eks:CreateCluster --resource-arns "*"

# Check VPC and subnet availability
aws ec2 describe-vpcs --filters "Name=tag:Name,Values=microservices-vpc"
aws ec2 describe-subnets --filters "Name=vpc-id,Values=vpc-xxxxx"
```

**Solutions:**

1. **EKS Cluster Creation Issues**
   ```bash
   # Check cluster status
   aws eks describe-cluster --name microservices-dev --region us-west-2
   
   # Verify node group creation
   aws eks describe-nodegroup --cluster-name microservices-dev --nodegroup-name main --region us-west-2
   ```

2. **Network Configuration Problems**
   ```bash
   # Check security group rules
   aws ec2 describe-security-groups --group-ids sg-xxxxx
   
   # Verify route table configuration
   aws ec2 describe-route-tables --filters "Name=vpc-id,Values=vpc-xxxxx"
   ```

### Problem: Module Dependency Issues

**Symptoms:**
- Module not found errors
- Version conflicts
- Circular dependencies

**Solutions:**
```bash
# Reinitialize Terraform
terraform init -upgrade

# Check module sources
terraform get -update

# Validate module configuration
terraform validate

# Check for circular dependencies
terraform graph | dot -Tsvg > graph.svg
```

## Kubernetes Deployment Issues

### Problem: Pod Startup Failures

**Symptoms:**
- Pods stuck in Pending state
- ImagePullBackOff errors
- Init container failures

**Diagnostic Commands:**
```bash
# Check pod status and events
kubectl describe pod <pod-name> -n microservices
kubectl get events --sort-by=.metadata.creationTimestamp -n microservices

# Check node resources
kubectl describe nodes
kubectl top nodes

# Verify image availability
docker pull ghcr.io/your-org/user-service:latest
```

**Solutions:**

1. **Resource Constraints**
   ```yaml
   # Adjust resource requests/limits
   resources:
     requests:
       memory: "128Mi"  # Reduce if nodes are resource-constrained
       cpu: "100m"
     limits:
       memory: "512Mi"
       cpu: "500m"
   ```

2. **Image Pull Issues**
   ```bash
   # Check image pull secrets
   kubectl get secret -n microservices | grep regcred
   
   # Create image pull secret if missing
   kubectl create secret docker-registry regcred \
     --docker-server=ghcr.io \
     --docker-username=$GITHUB_ACTOR \
     --docker-password=$GITHUB_TOKEN \
     -n microservices
   ```

3. **Node Affinity Problems**
   ```bash
   # Check node labels
   kubectl get nodes --show-labels
   
   # Remove strict node affinity if needed
   kubectl patch deployment user-service -n microservices -p '{"spec":{"template":{"spec":{"affinity":null}}}}'
   ```

### Problem: Service Mesh Injection Issues

**Symptoms:**
- Sidecar containers not injected
- Service mesh features not working
- Traffic not being intercepted

**Solutions:**
```bash
# Check namespace injection label
kubectl get namespace microservices --show-labels

# Enable automatic injection
kubectl label namespace microservices istio-injection=enabled

# Force pod recreation
kubectl rollout restart deployment -n microservices

# Verify sidecar injection
kubectl get pods -n microservices -o jsonpath='{.items[*].spec.containers[*].name}' | grep istio-proxy
```

## Helm Chart Problems

### Problem: Helm Release Failures

**Symptoms:**
- Helm install/upgrade failures
- Template rendering errors
- Hook execution failures

**Diagnostic Commands:**
```bash
# Check Helm release status
helm list -n microservices
helm status user-service -n microservices

# Debug template rendering
helm template user-service helm-charts/microservice-template/ --values values.yaml --debug

# Check release history
helm history user-service -n microservices
```

**Solutions:**

1. **Template Syntax Errors**
   ```bash
   # Validate chart
   helm lint helm-charts/microservice-template/
   
   # Test with different values
   helm template test helm-charts/microservice-template/ --set image.tag=test
   ```

2. **Dependency Issues**
   ```bash
   # Update chart dependencies
   cd helm-charts/microservice-template/
   helm dependency update
   
   # Check Chart.yaml dependencies
   cat Chart.yaml | grep -A5 dependencies
   ```

3. **Values Override Problems**
   ```yaml
   # Check values precedence
   # values.yaml (lowest)
   # --values file (medium)
   # --set flag (highest)
   
   # Debug final values
   helm get values user-service -n microservices
   ```

### Problem: Chart Version Conflicts

**Symptoms:**
- Incompatible chart versions
- API version mismatches
- Resource conflicts

**Solutions:**
```bash
# Check Kubernetes API versions
kubectl api-versions | grep apps

# Update chart API versions
# In templates/deployment.yaml:
apiVersion: apps/v1  # Update from apps/v1beta1 if needed

# Check deprecated APIs
kubectl api-resources --verbs=list --namespaced -o name | xargs -n 1 kubectl get --show-kind --ignore-not-found -n microservices
```

## Container Registry Issues

### Problem: Image Push/Pull Failures

**Symptoms:**
- Authentication failures
- Rate limiting errors
- Network connectivity issues

**Solutions:**

1. **Authentication Problems**
   ```bash
   # Test registry authentication
   echo $GITHUB_TOKEN | docker login ghcr.io -u $GITHUB_ACTOR --password-stdin
   
   # Check token permissions
   curl -H "Authorization: token $GITHUB_TOKEN" https://api.github.com/user
   ```

2. **Rate Limiting**
   ```bash
   # Check rate limit status
   curl -I https://ghcr.io/v2/
   
   # Use authenticated requests
   docker pull ghcr.io/your-org/user-service:latest
   ```

3. **Network Issues**
   ```bash
   # Test connectivity
   curl -I https://ghcr.io/v2/
   
   # Check proxy settings
   docker info | grep -i proxy
   ```

### Problem: Image Vulnerability Scanning

**Symptoms:**
- High/critical vulnerabilities found
- Deployment blocked by security policies
- Base image issues

**Solutions:**
```bash
# Scan image locally
trivy image ghcr.io/your-org/user-service:latest

# Update base images
# Use distroless or minimal images
FROM gcr.io/distroless/base-debian11
FROM alpine:3.18

# Multi-stage builds to reduce attack surface
FROM golang:1.21-alpine AS builder
# ... build steps ...
FROM alpine:3.18
COPY --from=builder /app/main /app/main
```

## Environment-Specific Problems

### Problem: Development Environment Issues

**Symptoms:**
- Local services not starting
- Docker Compose failures
- Port conflicts

**Solutions:**
```bash
# Check port usage
netstat -tulpn | grep :8080

# Restart Docker Compose services
cd docker-compose/local-dev
docker-compose down
docker-compose up -d

# Check service logs
docker-compose logs user-service
```

### Problem: Staging Environment Sync

**Symptoms:**
- Configuration drift
- Data inconsistencies
- Environment-specific failures

**Solutions:**
```bash
# Compare configurations
kubectl diff -f infrastructure/k8s-manifests/sample-apps/ -n microservices-staging

# Sync configurations
kubectl apply -f infrastructure/k8s-manifests/sample-apps/ -n microservices-staging

# Check environment variables
kubectl get configmap app-config -n microservices-staging -o yaml
```

### Problem: Production Deployment Issues

**Symptoms:**
- Blue-green deployment failures
- Traffic routing problems
- Rollback issues

**Solutions:**
```bash
# Check deployment strategy
kubectl get deployment user-service -n microservices -o yaml | grep -A5 strategy

# Monitor rollout status
kubectl rollout status deployment/user-service -n microservices --timeout=600s

# Check traffic distribution
kubectl get virtualservice -n microservices
istioctl proxy-config route <pod-name>.<namespace>
```

## Rollback and Recovery

### Problem: Failed Deployment Recovery

**Symptoms:**
- Services down after deployment
- Database migration failures
- Configuration corruption

**Immediate Actions:**
```bash
# Quick rollback
kubectl rollout undo deployment/user-service -n microservices

# Check rollback status
kubectl rollout status deployment/user-service -n microservices

# Verify service health
kubectl exec deployment/user-service -n microservices -- curl http://localhost:8080/health
```

### Problem: Database Migration Rollback

**Symptoms:**
- Schema changes breaking application
- Data corruption
- Migration lock issues

**Solutions:**
```bash
# Check migration status
kubectl exec -it deployment/user-service -n microservices -- ./migrate -database "$DATABASE_URL" -path ./migrations version

# Rollback to previous version
kubectl exec -it deployment/user-service -n microservices -- ./migrate -database "$DATABASE_URL" -path ./migrations down 1

# Force unlock if needed
kubectl exec -it postgresql-0 -n microservices -- psql -U postgres -d userdb -c "UPDATE schema_migrations SET dirty=false WHERE version=<version>;"
```

### Problem: Terraform State Recovery

**Symptoms:**
- State file corruption
- Resource drift
- Inconsistent state

**Recovery Steps:**
```bash
# Import existing resources
terraform import aws_eks_cluster.main microservices-dev

# Refresh state
terraform refresh

# Plan and apply to fix drift
terraform plan -out=tfplan
terraform apply tfplan
```

## Blue-Green Deployment Issues

### Problem: Traffic Switching Failures

**Symptoms:**
- Traffic not switching to new version
- Both versions receiving traffic
- Rollback not working

**Solutions:**
```bash
# Check Istio virtual service
kubectl get virtualservice -n microservices -o yaml

# Verify destination rules
kubectl get destinationrule -n microservices -o yaml

# Update traffic weights
kubectl patch virtualservice user-service -n microservices --type='merge' -p='{"spec":{"http":[{"route":[{"destination":{"host":"user-service","subset":"v2"},"weight":100}]}]}}'
```

### Problem: Health Check Failures

**Symptoms:**
- New version not passing health checks
- Deployment stuck in progress
- Automatic rollback triggered

**Solutions:**
```bash
# Check health endpoint
kubectl exec deployment/user-service -n microservices -- curl http://localhost:8080/health

# Adjust health check parameters
kubectl patch deployment user-service -n microservices -p='{"spec":{"template":{"spec":{"containers":[{"name":"user-service","readinessProbe":{"initialDelaySeconds":30,"periodSeconds":10}}]}}}}'

# Monitor deployment progress
watch kubectl get pods -l app=user-service -n microservices
```

## Deployment Automation Scripts

### Pre-deployment Checks
```bash
#!/bin/bash
# save as pre-deploy-check.sh

echo "=== Pre-deployment Checks ==="

# Check cluster connectivity
kubectl cluster-info

# Verify namespace exists
kubectl get namespace microservices

# Check resource quotas
kubectl describe resourcequota -n microservices

# Verify secrets exist
kubectl get secrets -n microservices | grep -E "(regcred|app-secrets)"

# Check node resources
kubectl top nodes

# Verify Istio is healthy
kubectl get pods -n istio-system | grep -v Running && echo "Istio issues detected"

echo "Pre-deployment checks complete"
```

### Post-deployment Validation
```bash
#!/bin/bash
# save as post-deploy-validate.sh

NAMESPACE="microservices"
SERVICES=("user-service" "product-service" "order-service" "payment-service")

echo "=== Post-deployment Validation ==="

for service in "${SERVICES[@]}"; do
    echo "Checking $service..."
    
    # Check pod status
    kubectl get pods -l app=$service -n $NAMESPACE
    
    # Verify health endpoint
    kubectl exec deployment/$service -n $NAMESPACE -- curl -f http://localhost:8080/health
    
    # Check service endpoint
    kubectl exec deployment/$service -n $NAMESPACE -- curl -f http://$service:8080/health
    
    echo "$service validation complete"
    echo ""
done

# Check overall system health
echo "=== System Health Check ==="
kubectl get pods -n $NAMESPACE | grep -v Running && echo "Some pods not running"
kubectl get services -n $NAMESPACE
kubectl get ingress -n $NAMESPACE

echo "Post-deployment validation complete"
```

### Emergency Rollback Script
```bash
#!/bin/bash
# save as emergency-rollback.sh

NAMESPACE="microservices"
SERVICE=$1

if [ -z "$SERVICE" ]; then
    echo "Usage: $0 <service-name>"
    exit 1
fi

echo "=== Emergency Rollback for $SERVICE ==="

# Rollback deployment
kubectl rollout undo deployment/$SERVICE -n $NAMESPACE

# Wait for rollback
kubectl rollout status deployment/$SERVICE -n $NAMESPACE --timeout=300s

# Verify health
kubectl exec deployment/$SERVICE -n $NAMESPACE -- curl -f http://localhost:8080/health

# Check traffic routing
kubectl get virtualservice $SERVICE -n $NAMESPACE -o yaml | grep -A5 route

echo "Emergency rollback complete for $SERVICE"
```

For complex deployment issues, gather the following diagnostic information:
- Complete pipeline logs from CI/CD system
- Terraform plan output and state file
- Kubernetes events and resource descriptions
- Container logs from failed deployments
- Network connectivity test results
- Resource usage and capacity information
