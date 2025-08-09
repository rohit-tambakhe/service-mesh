# Operations Runbooks

This document provides step-by-step procedures for common operational tasks and incident response scenarios.

## Table of Contents

1. [Service Health Monitoring](#service-health-monitoring)
2. [Incident Response](#incident-response)
3. [Performance Troubleshooting](#performance-troubleshooting)
4. [Scaling Operations](#scaling-operations)
5. [Backup and Recovery](#backup-and-recovery)
6. [Security Incident Response](#security-incident-response)
7. [Maintenance Procedures](#maintenance-procedures)

## Service Health Monitoring

### Daily Health Checks

**Frequency:** Daily at 9:00 AM  
**Owner:** On-call engineer  
**Duration:** 15 minutes

#### Checklist

1. **Service Availability Check**
   ```bash
   # Check all service health endpoints
   kubectl get pods -n microservices
   kubectl get pods -n platform-tools
   kubectl get pods -n monitoring
   
   # Verify service responses
   curl -f http://user-service.microservices.local/health
   curl -f http://product-service.microservices.local/health
   curl -f http://order-service.microservices.local/health
   curl -f http://payment-service.microservices.local/health
   curl -f http://notification-service.microservices.local/health
   ```

2. **Monitoring Stack Health**
   ```bash
   # Check Prometheus targets
   curl -s http://prometheus.monitoring.local/api/v1/targets | jq '.data.activeTargets[] | select(.health != "up")'
   
   # Check Grafana access
   curl -f http://grafana.monitoring.local/api/health
   
   # Check Jaeger query service
   curl -f http://jaeger.monitoring.local/api/services
   ```

3. **Key Metrics Review**
   - Service response times (p95 < 100ms)
   - Error rates (< 1%)
   - Resource utilization (CPU < 70%, Memory < 80%)
   - Circuit breaker states

#### Escalation

If any check fails:
1. Create incident ticket
2. Page on-call engineer if critical
3. Follow incident response procedures

### Weekly Health Review

**Frequency:** Weekly on Mondays at 10:00 AM  
**Owner:** Platform team lead  
**Duration:** 30 minutes

#### Review Items

1. **Trend Analysis**
   - Service performance trends
   - Resource utilization patterns
   - Error rate trends
   - Capacity planning metrics

2. **Alert Review**
   - False positive alerts
   - Alert fatigue assessment
   - Threshold adjustments needed

3. **Capacity Planning**
   - Resource usage projections
   - Scaling recommendations
   - Cost optimization opportunities

## Incident Response

### Severity Levels

| Severity | Description | Response Time | Examples |
|----------|-------------|---------------|----------|
| P0 - Critical | Complete service outage | 15 minutes | All services down, data loss |
| P1 - High | Major functionality impacted | 30 minutes | Payment service down, high error rates |
| P2 - Medium | Minor functionality impacted | 2 hours | Single microservice degraded |
| P3 - Low | No immediate impact | Next business day | Documentation updates, minor bugs |

### P0 - Critical Incident Response

#### Immediate Actions (0-15 minutes)

1. **Acknowledge and Assess**
   ```bash
   # Quick health check
   kubectl get pods --all-namespaces | grep -v Running
   kubectl get nodes
   kubectl top nodes
   ```

2. **Notify Stakeholders**
   - Page incident commander
   - Notify engineering team
   - Update status page

3. **Initial Triage**
   ```bash
   # Check recent deployments
   kubectl rollout history deployment -n microservices
   kubectl rollout history deployment -n platform-tools
   
   # Check resource constraints
   kubectl describe nodes | grep -A 5 "Allocated resources"
   kubectl get events --sort-by='.lastTimestamp' | tail -20
   ```

#### Investigation Phase (15-60 minutes)

1. **Deep Dive Analysis**
   ```bash
   # Service logs analysis
   kubectl logs -n microservices deployment/user-service --tail=100
   kubectl logs -n microservices deployment/product-service --tail=100
   
   # Check Istio sidecar logs
   kubectl logs -n microservices deployment/user-service -c istio-proxy --tail=50
   
   # Database connectivity
   kubectl exec -n microservices deployment/user-service -- nc -zv postgres.microservices.svc.cluster.local 5432
   ```

2. **Metrics Analysis**
   - Check Grafana dashboards
   - Review Prometheus alerts
   - Analyze Jaeger traces

#### Resolution Actions

1. **Common Fixes**
   ```bash
   # Restart problematic services
   kubectl rollout restart deployment/user-service -n microservices
   
   # Scale up if resource constrained
   kubectl scale deployment user-service --replicas=5 -n microservices
   
   # Rollback recent deployment
   kubectl rollout undo deployment/user-service -n microservices
   ```

2. **Emergency Procedures**
   ```bash
   # Enable maintenance mode
   kubectl patch virtualservice user-service -n microservices --type='merge' -p='{"spec":{"http":[{"match":[{"uri":{"prefix":"/"}}],"directResponse":{"status":503,"body":{"string":"Service temporarily unavailable"}}}]}}'
   
   # Failover to backup region (if configured)
   kubectl patch service user-service -n microservices --type='merge' -p='{"spec":{"selector":{"region":"backup"}}}'
   ```

### P1 - High Priority Incident Response

#### Response Procedure (0-30 minutes)

1. **Assessment**
   ```bash
   # Identify affected services
   kubectl get pods -n microservices -o wide | grep -E "(Error|CrashLoopBackOff|Pending)"
   
   # Check service dependencies
   kubectl get virtualservices -n microservices
   kubectl get destinationrules -n microservices
   ```

2. **Containment**
   ```bash
   # Isolate problematic service
   kubectl patch destinationrule payment-service -n microservices --type='merge' -p='{"spec":{"trafficPolicy":{"connectionPool":{"tcp":{"maxConnections":1}}}}}'
   
   # Enable circuit breaker
   curl -X POST http://circuit-breaker.platform-tools.local/api/v1/circuit-breakers \
     -H "Content-Type: application/json" \
     -d '{"name":"payment-service","config":{"failureThreshold":1}}'
   ```

## Performance Troubleshooting

### High Latency Investigation

#### Step 1: Identify Bottlenecks

```bash
# Check service response times
kubectl exec -n monitoring deployment/prometheus -- promtool query instant 'histogram_quantile(0.95, rate(http_request_duration_seconds_bucket[5m]))'

# Identify slow services
kubectl exec -n monitoring deployment/prometheus -- promtool query instant 'rate(http_requests_total{status=~"2.."}[5m]) > 0' | sort -k2 -nr
```

#### Step 2: Database Performance

```bash
# Check database connections
kubectl exec -n microservices deployment/user-service -- netstat -an | grep 5432 | wc -l

# Database query analysis
kubectl logs -n microservices deployment/user-service | grep "slow query"

# Connection pool status
curl http://user-service.microservices.local/debug/db/stats
```

#### Step 3: Resource Analysis

```bash
# CPU and memory usage
kubectl top pods -n microservices --sort-by=cpu
kubectl top pods -n microservices --sort-by=memory

# Network analysis
kubectl exec -n microservices deployment/user-service -- ss -tuln
```

### High Error Rate Investigation

#### Step 1: Error Pattern Analysis

```bash
# Check error distribution
kubectl exec -n monitoring deployment/prometheus -- promtool query instant 'sum(rate(http_requests_total{status=~"5.."}[5m])) by (service, status)'

# Recent error logs
kubectl logs -n microservices deployment/user-service --since=10m | grep ERROR
```

#### Step 2: Dependency Health

```bash
# Check downstream services
for service in user-service product-service order-service payment-service; do
  echo "=== $service ==="
  curl -s http://$service.microservices.local/health | jq .
done

# Circuit breaker status
curl http://circuit-breaker.platform-tools.local/api/v1/circuit-breakers | jq '.[] | select(.state != "CLOSED")'
```

## Scaling Operations

### Manual Scaling

#### Scale Up Services

```bash
# Scale microservices
kubectl scale deployment user-service --replicas=5 -n microservices
kubectl scale deployment product-service --replicas=5 -n microservices

# Scale platform tools
kubectl scale deployment service-discovery --replicas=5 -n platform-tools
kubectl scale deployment load-balancer --replicas=5 -n platform-tools

# Verify scaling
kubectl get hpa -n microservices
kubectl get hpa -n platform-tools
```

#### Scale Down Services

```bash
# Gradual scale down to prevent service disruption
kubectl scale deployment user-service --replicas=3 -n microservices
sleep 60
kubectl scale deployment user-service --replicas=2 -n microservices
```

### Auto-scaling Tuning

#### HPA Configuration

```bash
# Check current HPA status
kubectl describe hpa user-service-hpa -n microservices

# Update HPA thresholds
kubectl patch hpa user-service-hpa -n microservices --type='merge' -p='{"spec":{"targetCPUUtilizationPercentage":60}}'

# Custom metrics HPA
kubectl apply -f - <<EOF
apiVersion: autoscaling/v2
kind: HorizontalPodAutoscaler
metadata:
  name: user-service-custom-hpa
  namespace: microservices
spec:
  scaleTargetRef:
    apiVersion: apps/v1
    kind: Deployment
    name: user-service
  minReplicas: 2
  maxReplicas: 20
  metrics:
  - type: Pods
    pods:
      metric:
        name: http_requests_per_second
      target:
        type: AverageValue
        averageValue: "1000"
EOF
```

## Backup and Recovery

### Database Backup

#### Daily Backup Procedure

```bash
# PostgreSQL backup
kubectl exec -n microservices deployment/postgres -- pg_dump -U admin microservices > backup-$(date +%Y%m%d).sql

# Verify backup
kubectl exec -n microservices deployment/postgres -- pg_dump -U admin microservices --schema-only | head -20
```

#### Point-in-Time Recovery

```bash
# Stop application services
kubectl scale deployment user-service --replicas=0 -n microservices
kubectl scale deployment product-service --replicas=0 -n microservices

# Restore database
kubectl exec -n microservices deployment/postgres -- psql -U admin -d microservices < backup-20231201.sql

# Restart services
kubectl scale deployment user-service --replicas=3 -n microservices
kubectl scale deployment product-service --replicas=3 -n microservices
```

### Configuration Backup

#### Kubernetes Resources

```bash
# Backup all configurations
kubectl get all,configmaps,secrets,pvc -n microservices -o yaml > microservices-backup-$(date +%Y%m%d).yaml
kubectl get all,configmaps,secrets,pvc -n platform-tools -o yaml > platform-tools-backup-$(date +%Y%m%d).yaml
kubectl get all,configmaps,secrets,pvc -n monitoring -o yaml > monitoring-backup-$(date +%Y%m%d).yaml

# Backup Istio configurations
kubectl get gateway,virtualservice,destinationrule,peerauthentication,authorizationpolicy --all-namespaces -o yaml > istio-backup-$(date +%Y%m%d).yaml
```

## Security Incident Response

### Security Alert Investigation

#### Step 1: Immediate Assessment

```bash
# Check for suspicious activities
kubectl get events --sort-by='.lastTimestamp' | grep -i "security\|auth\|unauthorized"

# Review recent logins
kubectl logs -n kube-system deployment/kubernetes-dashboard | grep "login"

# Check network policies
kubectl get networkpolicies --all-namespaces
```

#### Step 2: Containment

```bash
# Isolate suspicious pods
kubectl label pod suspicious-pod-name quarantine=true -n microservices

# Apply restrictive network policy
kubectl apply -f - <<EOF
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: quarantine-policy
  namespace: microservices
spec:
  podSelector:
    matchLabels:
      quarantine: "true"
  policyTypes:
  - Ingress
  - Egress
  ingress: []
  egress: []
EOF
```

#### Step 3: Investigation

```bash
# Collect forensic data
kubectl exec suspicious-pod-name -n microservices -- ps aux > forensic-ps-$(date +%Y%m%d-%H%M).txt
kubectl exec suspicious-pod-name -n microservices -- netstat -tuln > forensic-netstat-$(date +%Y%m%d-%H%M).txt
kubectl logs suspicious-pod-name -n microservices --previous > forensic-logs-$(date +%Y%m%d-%H%M).txt
```

### Certificate Rotation

#### TLS Certificate Update

```bash
# Generate new certificates
openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
  -keyout tls.key -out tls.crt \
  -subj "/CN=*.microservices.local"

# Update Kubernetes secret
kubectl create secret tls microservices-tls-secret \
  --cert=tls.crt --key=tls.key \
  --dry-run=client -o yaml | kubectl apply -f -

# Restart ingress gateway
kubectl rollout restart deployment/istio-ingressgateway -n istio-system
```

## Maintenance Procedures

### Rolling Updates

#### Application Deployment

```bash
# Update application image
kubectl set image deployment/user-service user-service=user-service:v1.2.0 -n microservices

# Monitor rollout
kubectl rollout status deployment/user-service -n microservices

# Verify deployment
kubectl get pods -n microservices -l app=user-service
curl http://user-service.microservices.local/health
```

#### Platform Component Updates

```bash
# Update Istio
istioctl upgrade --set values.pilot.image=pilot:1.18.2

# Update Kong
helm upgrade kong kong/kong -n kong --set image.tag=3.3.1

# Update monitoring stack
helm upgrade prometheus-stack prometheus-community/kube-prometheus-stack -n monitoring
```

### Cluster Maintenance

#### Node Maintenance

```bash
# Drain node for maintenance
kubectl drain node-name --ignore-daemonsets --delete-emptydir-data

# Perform maintenance (OS updates, hardware replacement, etc.)

# Uncordon node
kubectl uncordon node-name

# Verify node health
kubectl get nodes
kubectl describe node node-name
```

#### Cluster Backup

```bash
# Backup etcd
kubectl exec -n kube-system etcd-master -- etcdctl \
  --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/healthcheck-client.crt \
  --key=/etc/kubernetes/pki/etcd/healthcheck-client.key \
  snapshot save /tmp/etcd-backup-$(date +%Y%m%d).db

# Copy backup to safe location
kubectl cp kube-system/etcd-master:/tmp/etcd-backup-$(date +%Y%m%d).db ./etcd-backup-$(date +%Y%m%d).db
```

## Emergency Contacts

| Role | Name | Phone | Email | Escalation |
|------|------|-------|--------|------------|
| Incident Commander | John Smith | +1-555-0101 | john.smith@company.com | Primary |
| Platform Team Lead | Jane Doe | +1-555-0102 | jane.doe@company.com | Secondary |
| Security Team Lead | Bob Wilson | +1-555-0103 | bob.wilson@company.com | Security incidents |
| Database Admin | Alice Brown | +1-555-0104 | alice.brown@company.com | Database issues |

## Useful Commands Reference

### Quick Diagnostics

```bash
# Cluster overview
kubectl get nodes,pods --all-namespaces | grep -v Running

# Resource usage
kubectl top nodes
kubectl top pods --all-namespaces --sort-by=cpu | head -20

# Recent events
kubectl get events --sort-by='.lastTimestamp' --all-namespaces | tail -20

# Service connectivity test
kubectl run debug-pod --image=nicolaka/netshoot -it --rm -- /bin/bash
```

### Log Collection

```bash
# Collect logs from all microservices
for service in user-service product-service order-service payment-service notification-service; do
  kubectl logs -n microservices deployment/$service --tail=1000 > $service-$(date +%Y%m%d-%H%M).log
done

# Collect platform tool logs
for tool in service-discovery circuit-breaker load-balancer; do
  kubectl logs -n platform-tools deployment/$tool --tail=1000 > $tool-$(date +%Y%m%d-%H%M).log
done
```

### Performance Monitoring

```bash
# Check service response times
kubectl exec -n monitoring deployment/prometheus -- promtool query instant \
  'histogram_quantile(0.95, rate(http_request_duration_seconds_bucket[5m]))'

# Check error rates
kubectl exec -n monitoring deployment/prometheus -- promtool query instant \
  'sum(rate(http_requests_total{status=~"5.."}[5m])) / sum(rate(http_requests_total[5m]))'

# Resource utilization
kubectl exec -n monitoring deployment/prometheus -- promtool query instant \
  'avg(rate(container_cpu_usage_seconds_total[5m])) by (pod)'
```

---

**Note**: This runbook should be regularly updated based on operational experience and system changes. Review and update quarterly or after major incidents.
