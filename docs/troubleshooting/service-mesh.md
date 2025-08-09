# Service Mesh Troubleshooting Guide

## Table of Contents
- [Istio Control Plane Issues](#istio-control-plane-issues)
- [Sidecar Proxy Problems](#sidecar-proxy-problems)
- [mTLS and Security Issues](#mtls-and-security-issues)
- [Traffic Management Issues](#traffic-management-issues)
- [Gateway and Ingress Problems](#gateway-and-ingress-problems)
- [Circuit Breaker Issues](#circuit-breaker-issues)
- [Load Balancer Problems](#load-balancer-problems)
- [Service Discovery Issues](#service-discovery-issues)

## Istio Control Plane Issues

### Problem: Istiod Pod Not Starting

**Symptoms:**
- Istiod pod in CrashLoopBackOff
- Control plane components failing
- Sidecar injection not working

**Diagnostic Commands:**
```bash
# Check Istio control plane status
kubectl get pods -n istio-system
kubectl describe pod -l app=istiod -n istio-system

# Check Istio configuration
istioctl analyze -n istio-system

# Verify Istio installation
istioctl verify-install
```

**Common Solutions:**

1. **Resource Constraints**
   ```bash
   # Check resource usage
   kubectl top pods -n istio-system
   
   # Increase Istiod resources if needed
   kubectl patch deployment istiod -n istio-system -p '{"spec":{"template":{"spec":{"containers":[{"name":"discovery","resources":{"limits":{"memory":"2Gi","cpu":"1000m"}}}]}}}}'
   ```

2. **Configuration Issues**
   ```bash
   # Check Istio configuration for errors
   istioctl analyze --all-namespaces
   
   # Validate webhook configuration
   kubectl get validatingwebhookconfiguration istio-validator-istio-system -o yaml
   ```

### Problem: Pilot Discovery Service Issues

**Symptoms:**
- Configuration not propagating to proxies
- Envoy proxy configuration errors
- Service discovery failures

**Solutions:**
```bash
# Check pilot logs
kubectl logs -f deployment/istiod -n istio-system

# Force configuration sync
istioctl proxy-config cluster <pod-name>.<namespace> --fqdn <service-fqdn>

# Check proxy status
istioctl proxy-status
```

## Sidecar Proxy Problems

### Problem: Sidecar Injection Not Working

**Symptoms:**
- Pods only have one container (no istio-proxy)
- Services not visible in service mesh
- No traffic interception

**Diagnostic Steps:**
```bash
# Check namespace labeling
kubectl get namespace microservices --show-labels

# Verify injection configuration
kubectl get mutatingwebhookconfiguration istio-sidecar-injector -o yaml

# Check pod annotations
kubectl describe pod <pod-name> -n microservices | grep -A5 annotations
```

**Solutions:**

1. **Enable Automatic Injection**
   ```bash
   # Label namespace for automatic injection
   kubectl label namespace microservices istio-injection=enabled
   
   # Restart deployments to trigger injection
   kubectl rollout restart deployment -n microservices
   ```

2. **Manual Injection**
   ```bash
   # Inject sidecar manually
   istioctl kube-inject -f deployment.yaml | kubectl apply -f -
   ```

### Problem: Envoy Proxy Configuration Issues

**Symptoms:**
- HTTP 503 errors
- Connection refused errors
- Traffic not following expected routes

**Diagnostic Commands:**
```bash
# Check Envoy configuration
istioctl proxy-config bootstrap <pod-name>.<namespace>
istioctl proxy-config cluster <pod-name>.<namespace>
istioctl proxy-config endpoint <pod-name>.<namespace>
istioctl proxy-config listener <pod-name>.<namespace>
istioctl proxy-config route <pod-name>.<namespace>

# Check proxy logs
kubectl logs <pod-name> -c istio-proxy -n microservices
```

**Solutions:**

1. **Configuration Sync Issues**
   ```bash
   # Force proxy configuration update
   istioctl proxy-config bootstrap <pod-name>.<namespace> -o json > bootstrap.json
   
   # Check for configuration conflicts
   istioctl analyze -n microservices
   ```

2. **Resource Limits for Sidecar**
   ```yaml
   # Increase sidecar resources
   metadata:
     annotations:
       sidecar.istio.io/proxyCPU: "100m"
       sidecar.istio.io/proxyMemory: "128Mi"
       sidecar.istio.io/proxyCPULimit: "200m"
       sidecar.istio.io/proxyMemoryLimit: "256Mi"
   ```

## mTLS and Security Issues

### Problem: mTLS Handshake Failures

**Symptoms:**
- TLS handshake errors in logs
- Connection timeouts between services
- Authentication failures

**Diagnostic Commands:**
```bash
# Check mTLS status
istioctl authn tls-check <pod-name>.<namespace>.svc.cluster.local

# Verify certificates
istioctl proxy-config secret <pod-name>.<namespace>

# Check authentication policies
kubectl get peerauthentication -A
kubectl get authorizationpolicy -A
```

**Solutions:**

1. **Fix mTLS Configuration**
   ```yaml
   # Ensure consistent mTLS mode
   apiVersion: security.istio.io/v1beta1
   kind: PeerAuthentication
   metadata:
     name: default
     namespace: microservices
   spec:
     mtls:
       mode: STRICT  # or PERMISSIVE during migration
   ```

2. **Certificate Issues**
   ```bash
   # Check certificate validity
   kubectl exec <pod-name> -c istio-proxy -n microservices -- openssl x509 -in /etc/ssl/certs/cert-chain.pem -text -noout
   
   # Restart proxy to refresh certificates
   kubectl delete pod <pod-name> -n microservices
   ```

### Problem: Authorization Policy Blocking Traffic

**Symptoms:**
- HTTP 403 Forbidden errors
- Legitimate traffic being blocked
- Services unable to communicate

**Solutions:**
```bash
# List all authorization policies
kubectl get authorizationpolicy -A

# Check policy details
kubectl describe authorizationpolicy <policy-name> -n microservices

# Temporarily disable policies for testing
kubectl patch authorizationpolicy <policy-name> -n microservices --type='merge' -p='{"spec":{"action":"ALLOW"}}'
```

## Traffic Management Issues

### Problem: Virtual Service Not Working

**Symptoms:**
- Traffic not following routing rules
- Load balancing not working as expected
- Canary deployments failing

**Diagnostic Steps:**
```bash
# Check virtual service configuration
kubectl get virtualservice -n microservices
kubectl describe virtualservice <vs-name> -n microservices

# Verify destination rule
kubectl get destinationrule -n microservices
kubectl describe destinationrule <dr-name> -n microservices

# Check route configuration in proxy
istioctl proxy-config route <pod-name>.<namespace>
```

**Solutions:**

1. **Fix Virtual Service Configuration**
   ```yaml
   apiVersion: networking.istio.io/v1beta1
   kind: VirtualService
   metadata:
     name: user-service
     namespace: microservices
   spec:
     hosts:
     - user-service
     http:
     - match:
       - headers:
           version:
             exact: v2
       route:
       - destination:
           host: user-service
           subset: v2
       weight: 100
     - route:
       - destination:
           host: user-service
           subset: v1
       weight: 100
   ```

2. **Validate Destination Rule**
   ```yaml
   apiVersion: networking.istio.io/v1beta1
   kind: DestinationRule
   metadata:
     name: user-service
     namespace: microservices
   spec:
     host: user-service
     trafficPolicy:
       tls:
         mode: ISTIO_MUTUAL
     subsets:
     - name: v1
       labels:
         version: v1
     - name: v2
       labels:
         version: v2
   ```

### Problem: Circuit Breaker Not Triggering

**Symptoms:**
- Failing services not being isolated
- No traffic shedding during overload
- Cascade failures occurring

**Solutions:**
```bash
# Check circuit breaker configuration
curl http://circuit-breaker:8080/api/v1/circuit-breakers

# Verify circuit breaker state
curl http://circuit-breaker:8080/api/v1/circuit-breakers/user-service/state

# Check circuit breaker logs
kubectl logs -f deployment/circuit-breaker -n microservices
```

**Configuration Fix:**
```yaml
# Update destination rule with circuit breaker
apiVersion: networking.istio.io/v1beta1
kind: DestinationRule
metadata:
  name: user-service
spec:
  host: user-service
  trafficPolicy:
    outlierDetection:
      consecutiveErrors: 3
      interval: 30s
      baseEjectionTime: 30s
      maxEjectionPercent: 50
    connectionPool:
      tcp:
        maxConnections: 10
      http:
        http1MaxPendingRequests: 10
        maxRequestsPerConnection: 2
```

## Gateway and Ingress Problems

### Problem: Istio Gateway Not Receiving Traffic

**Symptoms:**
- External traffic not reaching services
- 404 errors from gateway
- DNS resolution issues

**Diagnostic Commands:**
```bash
# Check gateway configuration
kubectl get gateway -n microservices
kubectl describe gateway <gateway-name> -n microservices

# Check gateway pod status
kubectl get pods -l istio=ingressgateway -n istio-ingress

# Test gateway connectivity
kubectl exec -it <gateway-pod> -n istio-ingress -- curl -H "Host: api.example.com" http://localhost:8080/health
```

**Solutions:**

1. **Fix Gateway Configuration**
   ```yaml
   apiVersion: networking.istio.io/v1beta1
   kind: Gateway
   metadata:
     name: microservices-gateway
     namespace: microservices
   spec:
     selector:
       istio: ingressgateway
     servers:
     - port:
         number: 80
         name: http
         protocol: HTTP
       hosts:
       - "*"  # or specific domain
   ```

2. **Check Load Balancer Service**
   ```bash
   # Check external IP assignment
   kubectl get service istio-ingressgateway -n istio-ingress
   
   # If using NodePort, check node accessibility
   kubectl get nodes -o wide
   ```

### Problem: SSL/TLS Certificate Issues

**Symptoms:**
- HTTPS connections failing
- Certificate validation errors
- Mixed content warnings

**Solutions:**
```bash
# Check certificate secret
kubectl get secret -n istio-ingress | grep tls

# Verify certificate details
kubectl get secret <cert-secret> -n istio-ingress -o yaml

# Test SSL configuration
openssl s_client -connect <your-domain>:443 -servername <your-domain>
```

## Circuit Breaker Issues

### Problem: Circuit Breaker Service Unavailable

**Symptoms:**
- Circuit breaker API not responding
- Services not registering with circuit breaker
- No fallback behavior

**Diagnostic Steps:**
```bash
# Check circuit breaker service status
kubectl get pods -l app=circuit-breaker -n microservices
kubectl logs -f deployment/circuit-breaker -n microservices

# Test circuit breaker API
kubectl port-forward deployment/circuit-breaker 8080:8080 -n microservices
curl http://localhost:8080/health
```

**Solutions:**

1. **Service Registration Issues**
   ```bash
   # Check service discovery integration
   curl http://service-discovery:8080/api/v1/services
   
   # Manually register service with circuit breaker
   curl -X POST http://circuit-breaker:8080/api/v1/circuit-breakers \
     -H "Content-Type: application/json" \
     -d '{"name":"user-service","config":{"failure_threshold":5,"timeout_seconds":30}}'
   ```

2. **Configuration Problems**
   ```bash
   # Check environment variables
   kubectl describe deployment circuit-breaker -n microservices | grep -A10 Environment
   
   # Update configuration if needed
   kubectl set env deployment/circuit-breaker FAILURE_THRESHOLD=5 -n microservices
   ```

## Load Balancer Problems

### Problem: Uneven Traffic Distribution

**Symptoms:**
- Some backends receiving no traffic
- Other backends overloaded
- Poor response times

**Solutions:**
```bash
# Check backend registration
curl http://load-balancer:8080/api/v1/backends

# Verify health check configuration
curl http://load-balancer:8080/api/v1/health

# Check load balancing strategy
kubectl logs -f deployment/load-balancer -n microservices | grep strategy
```

**Configuration Fix:**
```bash
# Update load balancing strategy
curl -X POST http://load-balancer:8080/api/v1/backends/user-service \
  -H "Content-Type: application/json" \
  -d '{"url":"http://user-service:8080","weight":10,"health_check_path":"/health"}'
```

## Service Discovery Issues

### Problem: Services Not Being Discovered

**Symptoms:**
- New services not appearing in registry
- Stale service entries
- Load balancer cannot find backends

**Diagnostic Steps:**
```bash
# Check service discovery logs
kubectl logs -f deployment/service-discovery -n microservices

# Verify Kubernetes service registration
kubectl get services -n microservices

# Check service discovery API
curl http://service-discovery:8080/api/v1/services
```

**Solutions:**

1. **Sync Issues**
   ```bash
   # Force service sync
   kubectl delete pod -l app=service-discovery -n microservices
   
   # Check sync interval configuration
   kubectl describe deployment service-discovery -n microservices | grep SYNC_INTERVAL
   ```

2. **Permission Issues**
   ```bash
   # Check RBAC permissions
   kubectl get clusterrole,clusterrolebinding | grep service-discovery
   
   # Verify service account
   kubectl describe serviceaccount service-discovery -n microservices
   ```

## Troubleshooting Tools and Commands

### Istio Debugging Commands
```bash
# Check overall mesh status
istioctl analyze --all-namespaces

# Get proxy configuration
istioctl proxy-config all <pod-name>.<namespace>

# Check authentication policies
istioctl authn tls-check <service>.<namespace>.svc.cluster.local

# Trace request flow
istioctl experimental describe pod <pod-name>.<namespace>
```

### Service Mesh Health Check Script
```bash
#!/bin/bash
# save as check-mesh-health.sh

echo "=== Istio Control Plane ==="
kubectl get pods -n istio-system
echo ""

echo "=== Sidecar Injection Status ==="
kubectl get pods -n microservices -o jsonpath='{.items[*].spec.containers[*].name}' | tr ' ' '\n' | grep -c istio-proxy
echo ""

echo "=== mTLS Status ==="
for service in user-service product-service order-service; do
  echo "Checking $service..."
  istioctl authn tls-check $service.microservices.svc.cluster.local
done
echo ""

echo "=== Gateway Status ==="
kubectl get gateway,virtualservice -n microservices
```

### Performance Impact Check
```bash
# Check sidecar resource usage
kubectl top pods -n microservices --containers | grep istio-proxy

# Compare with and without sidecar
kubectl exec <pod-name> -c <app-container> -n microservices -- curl -w "@curl-format.txt" -o /dev/null -s http://target-service/endpoint
```

For complex service mesh issues, use `istioctl bug-report` to collect comprehensive diagnostic information:

```bash
istioctl bug-report --include ns1,ns2 --exclude-ns kube-system
```
