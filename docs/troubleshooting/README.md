# Troubleshooting Documentation

This directory contains comprehensive troubleshooting guides for the microservices platform. Each guide focuses on specific aspects of the system and provides practical solutions for common issues.

## Quick Navigation

### 🚨 Emergency Issues
- **Service Down**: Start with [Common Issues](./common-issues.md#service-communication-issues)
- **Deployment Failed**: Check [Deployment Guide](./deployment.md#rollback-and-recovery)
- **Performance Crisis**: See [Performance Guide](./performance.md#application-performance-issues)

### 📚 Troubleshooting Guides

| Guide | Focus Area | When to Use |
|-------|------------|-------------|
| [**Common Issues**](./common-issues.md) | General platform problems | First stop for most issues |
| [**Service Mesh**](./service-mesh.md) | Istio, mTLS, traffic management | Service communication problems |
| [**Monitoring & Observability**](./monitoring-observability.md) | Prometheus, Grafana, Jaeger | Missing metrics or traces |
| [**Deployment**](./deployment.md) | CI/CD, Terraform, K8s deployments | Build or deployment failures |
| [**Performance**](./performance.md) | Latency, scaling, optimization | Slow response times or resource issues |

## Getting Started

### 1. Identify the Problem Category

**Service Communication Issues:**
```bash
# Quick health check
kubectl get pods -n microservices
curl http://service-name:port/health
```
→ See [Common Issues](./common-issues.md) or [Service Mesh](./service-mesh.md)

**Deployment Problems:**
```bash
# Check deployment status
kubectl rollout status deployment/service-name -n microservices
kubectl describe pod <pod-name> -n microservices
```
→ See [Deployment Guide](./deployment.md)

**Performance Issues:**
```bash
# Check resource usage
kubectl top pods -n microservices
kubectl top nodes
```
→ See [Performance Guide](./performance.md)

**Missing Metrics/Logs:**
```bash
# Check monitoring stack
kubectl get pods -n monitoring
kubectl port-forward svc/prometheus-operated 9090:9090 -n monitoring
```
→ See [Monitoring Guide](./monitoring-observability.md)

### 2. Use the Diagnostic Scripts

Each guide includes ready-to-use diagnostic scripts. Common ones include:

**Overall System Health:**
```bash
#!/bin/bash
# Quick system health check
echo "=== Cluster Status ==="
kubectl cluster-info
echo ""

echo "=== Pod Status ==="
kubectl get pods -n microservices
echo ""

echo "=== Service Status ==="
kubectl get services -n microservices
echo ""

echo "=== Ingress Status ==="
kubectl get ingress -n microservices
```

**Service Connectivity Test:**
```bash
#!/bin/bash
# Test service connectivity
SERVICES=("user-service" "product-service" "order-service" "payment-service")
TEST_POD=$(kubectl get pods -n microservices -o jsonpath='{.items[0].metadata.name}')

for service in "${SERVICES[@]}"; do
    echo "Testing $service..."
    kubectl exec -it $TEST_POD -n microservices -- curl -f http://$service:8080/health
    echo ""
done
```

## Common Troubleshooting Workflow

### Step 1: Gather Information
```bash
# Basic information gathering
kubectl get pods -n microservices
kubectl get services -n microservices
kubectl get ingress -n microservices
kubectl get events --sort-by=.metadata.creationTimestamp -n microservices
```

### Step 2: Check Logs
```bash
# Application logs
kubectl logs -f deployment/service-name -n microservices

# System logs
kubectl logs -f deployment/istiod -n istio-system
kubectl logs -f deployment/prometheus-operator -n monitoring
```

### Step 3: Test Connectivity
```bash
# Internal connectivity
kubectl exec -it <pod-name> -n microservices -- curl http://target-service:port/health

# External connectivity
curl -H "Host: api.example.com" http://external-ip/health
```

### Step 4: Check Resources
```bash
# Resource usage
kubectl top pods -n microservices
kubectl describe nodes

# Resource limits
kubectl describe pod <pod-name> -n microservices | grep -A10 "Limits\|Requests"
```

## Emergency Procedures

### Service Down Emergency
1. **Immediate Response:**
   ```bash
   kubectl get pods -l app=service-name -n microservices
   kubectl describe pod <failing-pod> -n microservices
   ```

2. **Quick Fixes:**
   ```bash
   # Restart deployment
   kubectl rollout restart deployment/service-name -n microservices
   
   # Scale up replicas
   kubectl scale deployment service-name --replicas=3 -n microservices
   
   # Check for recent changes
   kubectl rollout history deployment/service-name -n microservices
   ```

3. **Rollback if Needed:**
   ```bash
   kubectl rollout undo deployment/service-name -n microservices
   ```

### Performance Emergency
1. **Immediate Assessment:**
   ```bash
   kubectl top pods -n microservices --containers
   kubectl top nodes
   ```

2. **Quick Scaling:**
   ```bash
   kubectl scale deployment service-name --replicas=5 -n microservices
   ```

3. **Resource Adjustment:**
   ```bash
   kubectl patch deployment service-name -n microservices -p='{"spec":{"template":{"spec":{"containers":[{"name":"service-name","resources":{"limits":{"memory":"1Gi","cpu":"1000m"}}}]}}}}'
   ```

## Monitoring and Alerting

### Key Dashboards
- **Grafana**: Microservices Overview Dashboard
- **Kiali**: Service Mesh Topology
- **Jaeger**: Distributed Tracing
- **Prometheus**: Metrics and Alerts

### Important Metrics to Watch
```promql
# Service health
up{job="microservices"}

# Response times
histogram_quantile(0.95, rate(http_request_duration_seconds_bucket[5m]))

# Error rates
rate(http_requests_total{status=~"5.."}[5m]) / rate(http_requests_total[5m])

# Resource usage
rate(container_cpu_usage_seconds_total[5m])
container_memory_usage_bytes / container_spec_memory_limit_bytes
```

## Getting Help

### Internal Escalation
1. **Level 1**: Use troubleshooting guides and common fixes
2. **Level 2**: Engage platform team with diagnostic information
3. **Level 3**: Involve vendor support with comprehensive logs

### Information to Collect
Before escalating, gather:
- **Symptoms**: What is not working and when did it start?
- **Logs**: Application, system, and infrastructure logs
- **Metrics**: Performance and resource usage data
- **Configuration**: Recent changes or deployments
- **Environment**: Which environment (dev/staging/prod)?

### Log Collection Script
```bash
#!/bin/bash
# Comprehensive log collection
TIMESTAMP=$(date +%Y%m%d-%H%M%S)
LOGDIR="troubleshooting-$TIMESTAMP"
mkdir -p $LOGDIR

# Cluster information
kubectl cluster-info > $LOGDIR/cluster-info.txt
kubectl get nodes -o wide > $LOGDIR/nodes.txt

# Application logs
kubectl get pods -n microservices > $LOGDIR/pods.txt
kubectl logs -l app.kubernetes.io/part-of=microservices -n microservices --since=1h > $LOGDIR/app-logs.txt

# System events
kubectl get events --sort-by=.metadata.creationTimestamp -n microservices > $LOGDIR/events.txt

# Resource definitions
kubectl get all -n microservices -o yaml > $LOGDIR/resources.yaml

# Monitoring stack
kubectl get pods -n monitoring > $LOGDIR/monitoring-pods.txt
kubectl get pods -n istio-system > $LOGDIR/istio-pods.txt

echo "Logs collected in $LOGDIR/"
tar -czf $LOGDIR.tar.gz $LOGDIR/
echo "Archive created: $LOGDIR.tar.gz"
```

## Best Practices

### Proactive Monitoring
- Set up alerts for key metrics
- Regularly review dashboard trends
- Perform health checks during deployments
- Monitor resource usage patterns

### Documentation
- Keep runbooks updated
- Document known issues and solutions
- Share lessons learned from incidents
- Maintain architecture diagrams

### Testing
- Test disaster recovery procedures
- Validate monitoring and alerting
- Perform regular load testing
- Practice incident response scenarios

## Contributing

To improve these troubleshooting guides:

1. **Add new issues** you encounter with their solutions
2. **Update existing procedures** based on new learnings
3. **Improve diagnostic scripts** for better automation
4. **Share performance optimizations** that work

Each guide follows this structure:
- **Problem description** with clear symptoms
- **Diagnostic commands** to identify root cause
- **Step-by-step solutions** with code examples
- **Prevention strategies** to avoid recurrence

Remember: The goal is to resolve issues quickly and prevent them from happening again.
