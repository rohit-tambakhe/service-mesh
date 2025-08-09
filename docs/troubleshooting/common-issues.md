# Common Issues Troubleshooting Guide

## Table of Contents
- [Service Communication Issues](#service-communication-issues)
- [Database Connection Problems](#database-connection-problems)
- [Authentication & Authorization Issues](#authentication--authorization-issues)
- [Container & Kubernetes Issues](#container--kubernetes-issues)
- [Environment Configuration Issues](#environment-configuration-issues)
- [Health Check Failures](#health-check-failures)
- [Resource Constraints](#resource-constraints)

## Service Communication Issues

### Problem: Services Cannot Connect to Each Other

**Symptoms:**
- HTTP 503/504 errors between services
- Connection timeouts
- DNS resolution failures

**Common Causes & Solutions:**

1. **Service Discovery Issues**
   ```bash
   # Check service registration
   kubectl get services -n microservices
   kubectl get endpoints -n microservices
   
   # Verify service discovery service
   kubectl logs -f deployment/service-discovery -n microservices
   ```

2. **Network Policies Blocking Traffic**
   ```bash
   # Check network policies
   kubectl get networkpolicies -n microservices
   
   # Test connectivity between pods
   kubectl exec -it <pod-name> -n microservices -- curl http://service-name:port/health
   ```

3. **Istio Service Mesh Configuration**
   ```bash
   # Check Istio sidecar injection
   kubectl get pods -n microservices -o jsonpath='{.items[*].spec.containers[*].name}'
   
   # Verify destination rules and virtual services
   kubectl get destinationrules,virtualservices -n microservices
   ```

### Problem: Load Balancer Not Distributing Traffic

**Symptoms:**
- All requests going to single backend
- Uneven load distribution
- Backend overload

**Solutions:**
```bash
# Check load balancer configuration
curl http://load-balancer:8080/api/v1/backends

# Verify backend health status
curl http://load-balancer:8080/api/v1/health

# Check load balancing strategy
kubectl logs -f deployment/load-balancer -n microservices
```

## Database Connection Problems

### Problem: Database Connection Pool Exhaustion

**Symptoms:**
- "Too many connections" errors
- Slow database queries
- Service timeouts

**Solutions:**

1. **Check Connection Pool Settings**
   ```yaml
   # Update database configuration
   DATABASE_MAX_CONNECTIONS: "50"
   DATABASE_MAX_IDLE_CONNECTIONS: "10"
   DATABASE_CONNECTION_MAX_LIFETIME: "1h"
   ```

2. **Monitor Active Connections**
   ```sql
   -- PostgreSQL
   SELECT count(*) FROM pg_stat_activity WHERE state = 'active';
   
   -- Check for long-running queries
   SELECT pid, now() - pg_stat_activity.query_start AS duration, query 
   FROM pg_stat_activity 
   WHERE (now() - pg_stat_activity.query_start) > interval '5 minutes';
   ```

### Problem: Database Migration Failures

**Symptoms:**
- Services failing to start
- Schema mismatch errors
- Migration lock timeouts

**Solutions:**
```bash
# Check migration status
kubectl logs -f deployment/user-service -n microservices | grep migration

# Manual migration reset (use carefully)
kubectl exec -it deployment/postgresql -- psql -U postgres -d userdb -c "DELETE FROM schema_migrations WHERE dirty=true;"

# Verify database schema
kubectl exec -it deployment/postgresql -- psql -U postgres -d userdb -c "\dt"
```

## Authentication & Authorization Issues

### Problem: JWT Token Validation Failures

**Symptoms:**
- 401 Unauthorized errors
- Token expired messages
- Invalid signature errors

**Solutions:**

1. **Check JWT Secret Configuration**
   ```bash
   # Verify JWT secret is consistent across services
   kubectl get secret jwt-secret -n microservices -o yaml
   
   # Check service environment variables
   kubectl describe deployment user-service -n microservices | grep JWT
   ```

2. **Validate Token Format**
   ```bash
   # Decode JWT token (without verification)
   echo "YOUR_JWT_TOKEN" | cut -d. -f2 | base64 -d | jq
   ```

### Problem: Service-to-Service Authentication

**Symptoms:**
- mTLS handshake failures
- Certificate validation errors
- Service mesh authentication issues

**Solutions:**
```bash
# Check Istio mTLS configuration
kubectl get peerauthentication -n microservices
kubectl get authorizationpolicy -n microservices

# Verify certificates
istioctl proxy-config secret <pod-name> -n microservices

# Check mTLS status
istioctl authn tls-check <pod-name>.<namespace>.svc.cluster.local
```

## Container & Kubernetes Issues

### Problem: Pod Startup Failures

**Symptoms:**
- CrashLoopBackOff status
- ImagePullBackOff errors
- Init container failures

**Diagnostic Commands:**
```bash
# Check pod status and events
kubectl describe pod <pod-name> -n microservices
kubectl get events --sort-by=.metadata.creationTimestamp -n microservices

# Check container logs
kubectl logs <pod-name> -n microservices --previous
kubectl logs <pod-name> -c <container-name> -n microservices

# Check resource constraints
kubectl top pods -n microservices
kubectl describe nodes
```

### Problem: Persistent Volume Issues

**Symptoms:**
- Pods stuck in Pending state
- Volume mount failures
- Data persistence issues

**Solutions:**
```bash
# Check PV and PVC status
kubectl get pv,pvc -n microservices
kubectl describe pvc <pvc-name> -n microservices

# Verify storage class
kubectl get storageclass
kubectl describe storageclass <storage-class-name>

# Check node storage capacity
kubectl describe nodes | grep -A5 "Allocated resources"
```

## Environment Configuration Issues

### Problem: Environment Variables Not Loading

**Symptoms:**
- Services using default values
- Configuration mismatches
- Feature flags not working

**Solutions:**

1. **Check ConfigMaps and Secrets**
   ```bash
   # List all config resources
   kubectl get configmaps,secrets -n microservices
   
   # Verify configuration content
   kubectl describe configmap app-config -n microservices
   kubectl get secret app-secrets -n microservices -o yaml
   ```

2. **Validate Environment Variable Injection**
   ```bash
   # Check pod environment variables
   kubectl exec -it <pod-name> -n microservices -- env | grep -E "(DATABASE|JWT|SERVICE)"
   
   # Verify deployment configuration
   kubectl get deployment <service-name> -n microservices -o yaml | grep -A10 env:
   ```

## Health Check Failures

### Problem: Kubernetes Readiness/Liveness Probes Failing

**Symptoms:**
- Pods not receiving traffic
- Frequent pod restarts
- Service unavailable errors

**Solutions:**

1. **Check Health Endpoints**
   ```bash
   # Test health endpoints directly
   kubectl exec -it <pod-name> -n microservices -- curl http://localhost:8080/health
   kubectl exec -it <pod-name> -n microservices -- curl http://localhost:8080/ready
   ```

2. **Adjust Probe Configuration**
   ```yaml
   livenessProbe:
     httpGet:
       path: /health
       port: 8080
     initialDelaySeconds: 30  # Increase if slow startup
     periodSeconds: 10
     timeoutSeconds: 5
     failureThreshold: 3
   
   readinessProbe:
     httpGet:
       path: /ready
       port: 8080
     initialDelaySeconds: 10
     periodSeconds: 5
     timeoutSeconds: 3
     failureThreshold: 3
   ```

## Resource Constraints

### Problem: Memory/CPU Limits Exceeded

**Symptoms:**
- OOMKilled pod status
- CPU throttling
- Performance degradation

**Solutions:**

1. **Monitor Resource Usage**
   ```bash
   # Check current resource usage
   kubectl top pods -n microservices --containers
   kubectl top nodes
   
   # Check resource limits and requests
   kubectl describe pod <pod-name> -n microservices | grep -A10 "Limits\|Requests"
   ```

2. **Adjust Resource Allocation**
   ```yaml
   resources:
     limits:
       memory: "512Mi"  # Increase if needed
       cpu: "500m"
     requests:
       memory: "256Mi"
       cpu: "250m"
   ```

3. **Enable Horizontal Pod Autoscaling**
   ```bash
   # Check HPA status
   kubectl get hpa -n microservices
   kubectl describe hpa <hpa-name> -n microservices
   
   # Create HPA if not exists
   kubectl autoscale deployment <service-name> --cpu-percent=70 --min=2 --max=10 -n microservices
   ```

## Quick Diagnostic Commands

### Service Health Check Script
```bash
#!/bin/bash
# save as check-services.sh

NAMESPACE="microservices"
SERVICES=("user-service" "product-service" "order-service" "payment-service" "notification-service")

for service in "${SERVICES[@]}"; do
    echo "=== Checking $service ==="
    kubectl get pods -l app=$service -n $NAMESPACE
    kubectl logs -l app=$service -n $NAMESPACE --tail=10
    echo ""
done
```

### Network Connectivity Test
```bash
#!/bin/bash
# save as test-connectivity.sh

NAMESPACE="microservices"
TEST_POD=$(kubectl get pods -n $NAMESPACE -o jsonpath='{.items[0].metadata.name}')

echo "Testing connectivity from $TEST_POD"
kubectl exec -it $TEST_POD -n $NAMESPACE -- nslookup user-service
kubectl exec -it $TEST_POD -n $NAMESPACE -- curl -s -o /dev/null -w "%{http_code}" http://user-service:8080/health
```

## Getting Help

### Log Collection
```bash
# Collect all service logs
kubectl logs -l app.kubernetes.io/part-of=microservices -n microservices --since=1h > service-logs.txt

# Collect system events
kubectl get events --sort-by=.metadata.creationTimestamp -n microservices > events.txt

# Export resource definitions
kubectl get all -n microservices -o yaml > resources.yaml
```

### Monitoring Dashboards
- **Grafana**: Access microservices overview dashboard
- **Jaeger**: Check distributed tracing for request flows
- **Kiali**: Visualize service mesh topology and traffic
- **Prometheus**: Query custom metrics and alerts

For complex issues, gather the above information and consult with the platform team or create a support ticket with detailed logs and symptoms.
