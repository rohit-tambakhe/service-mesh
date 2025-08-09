# Monitoring & Observability Troubleshooting Guide

## Table of Contents
- [Prometheus Issues](#prometheus-issues)
- [Grafana Dashboard Problems](#grafana-dashboard-problems)
- [Jaeger Tracing Issues](#jaeger-tracing-issues)
- [Kiali Service Mesh Observability](#kiali-service-mesh-observability)
- [Metrics Collection Problems](#metrics-collection-problems)
- [Alerting Issues](#alerting-issues)
- [Log Aggregation Problems](#log-aggregation-problems)
- [Performance Monitoring](#performance-monitoring)

## Prometheus Issues

### Problem: Prometheus Not Scraping Metrics

**Symptoms:**
- Missing metrics in Prometheus UI
- Targets showing as down
- No data in Grafana dashboards

**Diagnostic Commands:**
```bash
# Check Prometheus pod status
kubectl get pods -l app.kubernetes.io/name=prometheus -n monitoring

# Check Prometheus configuration
kubectl get prometheus -n monitoring -o yaml

# View Prometheus targets
kubectl port-forward svc/prometheus-operated 9090:9090 -n monitoring
# Then visit http://localhost:9090/targets
```

**Common Solutions:**

1. **Service Monitor Configuration**
   ```bash
   # Check ServiceMonitor resources
   kubectl get servicemonitor -n monitoring
   kubectl describe servicemonitor microservices-monitor -n monitoring
   
   # Verify service labels match ServiceMonitor selector
   kubectl get services -n microservices --show-labels
   ```

2. **Network Connectivity Issues**
   ```bash
   # Test connectivity from Prometheus to service
   kubectl exec -it prometheus-prometheus-kube-prometheus-prometheus-0 -n monitoring -- wget -qO- http://user-service.microservices.svc.cluster.local:8080/metrics
   
   # Check network policies
   kubectl get networkpolicy -n microservices
   ```

3. **Service Discovery Problems**
   ```yaml
   # Fix ServiceMonitor configuration
   apiVersion: monitoring.coreos.com/v1
   kind: ServiceMonitor
   metadata:
     name: microservices-monitor
     namespace: monitoring
   spec:
     selector:
       matchLabels:
         app.kubernetes.io/part-of: microservices
     endpoints:
     - port: metrics
       path: /metrics
       interval: 30s
   ```

### Problem: High Memory Usage in Prometheus

**Symptoms:**
- Prometheus pod being OOMKilled
- Slow query performance
- High memory consumption

**Solutions:**
```bash
# Check current resource usage
kubectl top pod -l app.kubernetes.io/name=prometheus -n monitoring

# Increase memory limits
kubectl patch prometheus prometheus-kube-prometheus-prometheus -n monitoring --type='merge' -p='{"spec":{"resources":{"limits":{"memory":"4Gi"},"requests":{"memory":"2Gi"}}}}'

# Configure retention policies
kubectl patch prometheus prometheus-kube-prometheus-prometheus -n monitoring --type='merge' -p='{"spec":{"retention":"7d","retentionSize":"10GB"}}'
```

### Problem: Prometheus Storage Issues

**Symptoms:**
- Prometheus unable to start
- Data loss after pod restart
- Storage full warnings

**Solutions:**
```bash
# Check PVC status
kubectl get pvc -l app.kubernetes.io/name=prometheus -n monitoring

# Increase storage size
kubectl patch pvc prometheus-prometheus-kube-prometheus-prometheus-db-prometheus-prometheus-kube-prometheus-prometheus-0 -n monitoring -p='{"spec":{"resources":{"requests":{"storage":"50Gi"}}}}'

# Check storage class
kubectl describe storageclass
```

## Grafana Dashboard Problems

### Problem: Grafana Dashboards Not Loading Data

**Symptoms:**
- Empty graphs in dashboards
- "No data" messages
- Query errors in panel

**Diagnostic Steps:**
```bash
# Check Grafana pod status
kubectl get pods -l app.kubernetes.io/name=grafana -n monitoring

# Access Grafana logs
kubectl logs -f deployment/grafana -n monitoring

# Test Prometheus data source
kubectl port-forward svc/grafana 3000:80 -n monitoring
# Visit http://localhost:3000 and test data source connection
```

**Solutions:**

1. **Data Source Configuration**
   ```bash
   # Check Prometheus service URL
   kubectl get svc -l app.kubernetes.io/name=prometheus -n monitoring
   
   # Update data source URL in Grafana
   # URL should be: http://prometheus-operated:9090
   ```

2. **Query Issues**
   ```bash
   # Test queries directly in Prometheus
   kubectl port-forward svc/prometheus-operated 9090:9090 -n monitoring
   
   # Example queries to test:
   # up{job="microservices"}
   # rate(http_requests_total[5m])
   ```

3. **Dashboard Import Problems**
   ```bash
   # Check if dashboards are imported
   kubectl get configmap -l grafana_dashboard=1 -n monitoring
   
   # Re-import dashboard
   kubectl delete configmap microservices-dashboard -n monitoring
   kubectl create configmap microservices-dashboard --from-file=dashboard.json -n monitoring
   kubectl label configmap microservices-dashboard grafana_dashboard=1 -n monitoring
   ```

### Problem: Grafana Authentication Issues

**Symptoms:**
- Cannot login to Grafana
- Permission denied errors
- LDAP/OAuth integration failing

**Solutions:**
```bash
# Reset admin password
kubectl get secret grafana -n monitoring -o jsonpath="{.data.admin-password}" | base64 --decode

# Check Grafana configuration
kubectl get configmap grafana -n monitoring -o yaml

# Update authentication configuration
kubectl patch configmap grafana -n monitoring --type='merge' -p='{"data":{"grafana.ini":"[auth]\ndisable_login_form = false\n[auth.anonymous]\nenabled = false"}}'
```

## Jaeger Tracing Issues

### Problem: Traces Not Appearing in Jaeger

**Symptoms:**
- No traces in Jaeger UI
- Services not showing in service map
- Incomplete trace spans

**Diagnostic Commands:**
```bash
# Check Jaeger components
kubectl get pods -l app.kubernetes.io/instance=jaeger -n monitoring

# Check Jaeger collector logs
kubectl logs -f deployment/jaeger-collector -n monitoring

# Verify trace collection endpoint
kubectl port-forward svc/jaeger-collector 14268:14268 -n monitoring
curl http://localhost:14268/api/traces
```

**Solutions:**

1. **Istio Tracing Configuration**
   ```bash
   # Check Istio tracing configuration
   kubectl get telemetry -n istio-system
   
   # Verify sampling rate
   istioctl proxy-config bootstrap <pod-name>.<namespace> | grep -A10 tracing
   ```

2. **Application Instrumentation**
   ```bash
   # Check if services are sending traces
   kubectl logs <service-pod> -n microservices | grep -i trace
   
   # Verify trace headers in requests
   kubectl exec -it <pod-name> -n microservices -- curl -H "x-trace-id: test-123" http://user-service:8080/users
   ```

3. **Storage Backend Issues**
   ```bash
   # Check Elasticsearch (if using)
   kubectl get pods -l app=elasticsearch -n monitoring
   kubectl logs -f deployment/elasticsearch -n monitoring
   
   # Check Jaeger storage configuration
   kubectl describe deployment jaeger-collector -n monitoring | grep -A5 SPAN_STORAGE_TYPE
   ```

### Problem: Jaeger Query Service Errors

**Symptoms:**
- Jaeger UI not accessible
- Query timeouts
- Service dependency errors

**Solutions:**
```bash
# Check Jaeger query service
kubectl get svc jaeger-query -n monitoring
kubectl logs -f deployment/jaeger-query -n monitoring

# Test query API directly
kubectl port-forward svc/jaeger-query 16686:16686 -n monitoring
curl http://localhost:16686/api/services
```

## Kiali Service Mesh Observability

### Problem: Kiali Not Showing Service Topology

**Symptoms:**
- Empty service graph
- Services not discovered
- Missing traffic flows

**Diagnostic Steps:**
```bash
# Check Kiali pod status
kubectl get pods -l app.kubernetes.io/name=kiali -n istio-system

# Check Kiali configuration
kubectl get kiali kiali -n istio-system -o yaml

# Access Kiali logs
kubectl logs -f deployment/kiali -n istio-system
```

**Solutions:**

1. **Prometheus Integration**
   ```bash
   # Verify Kiali can reach Prometheus
   kubectl exec -it deployment/kiali -n istio-system -- curl http://prometheus.monitoring.svc.cluster.local:9090/api/v1/query?query=up
   
   # Update Kiali configuration
   kubectl patch kiali kiali -n istio-system --type='merge' -p='{"spec":{"external_services":{"prometheus":{"url":"http://prometheus-operated.monitoring.svc.cluster.local:9090"}}}}'
   ```

2. **Service Mesh Configuration**
   ```bash
   # Check if services have Istio sidecars
   kubectl get pods -n microservices -o jsonpath='{.items[*].spec.containers[*].name}' | grep istio-proxy
   
   # Verify traffic is flowing
   kubectl exec -it <pod-name> -n microservices -- curl http://user-service:8080/health
   ```

### Problem: Kiali Authentication Issues

**Symptoms:**
- Cannot access Kiali dashboard
- Login failures
- Token authentication errors

**Solutions:**
```bash
# Check Kiali auth strategy
kubectl get kiali kiali -n istio-system -o jsonpath='{.spec.auth.strategy}'

# For token strategy, get token
kubectl create token kiali-service-account -n istio-system

# For anonymous access (development only)
kubectl patch kiali kiali -n istio-system --type='merge' -p='{"spec":{"auth":{"strategy":"anonymous"}}}'
```

## Metrics Collection Problems

### Problem: Custom Metrics Not Being Collected

**Symptoms:**
- Application metrics missing
- Custom Prometheus metrics not appearing
- Instrumentation not working

**Solutions:**

1. **Verify Metrics Endpoint**
   ```bash
   # Test metrics endpoint directly
   kubectl exec -it <pod-name> -n microservices -- curl http://localhost:8080/metrics
   
   # Check metrics format
   kubectl exec -it <pod-name> -n microservices -- curl http://localhost:8080/metrics | grep -E "^# (HELP|TYPE)"
   ```

2. **Service and ServiceMonitor Configuration**
   ```yaml
   # Ensure service exposes metrics port
   apiVersion: v1
   kind: Service
   metadata:
     name: user-service
     labels:
       app.kubernetes.io/name: user-service
       app.kubernetes.io/part-of: microservices
   spec:
     ports:
     - name: http
       port: 8080
       targetPort: 8080
     - name: metrics  # Add metrics port
       port: 8080
       targetPort: 8080
   ```

3. **Application Instrumentation**
   ```go
   // Example Go metrics instrumentation
   import "github.com/prometheus/client_golang/prometheus/promhttp"
   
   // Register metrics endpoint
   http.Handle("/metrics", promhttp.Handler())
   ```

### Problem: High Cardinality Metrics

**Symptoms:**
- Prometheus memory usage growing rapidly
- Query performance degradation
- Storage space issues

**Solutions:**
```bash
# Identify high cardinality metrics
kubectl port-forward svc/prometheus-operated 9090:9090 -n monitoring
# Query: topk(10, count by (__name__)({__name__=~".+"}))

# Check series count
curl -s http://localhost:9090/api/v1/label/__name__/values | jq '.data | length'

# Configure metric relabeling to drop high cardinality labels
kubectl patch servicemonitor microservices-monitor -n monitoring --type='json' -p='[{"op":"add","path":"/spec/endpoints/0/metricRelabelings","value":[{"sourceLabels":["__name__"],"regex":"high_cardinality_metric.*","action":"drop"}]}]'
```

## Alerting Issues

### Problem: Alerts Not Firing

**Symptoms:**
- Expected alerts not triggering
- No notifications received
- Alert rules not evaluating

**Diagnostic Steps:**
```bash
# Check AlertManager status
kubectl get pods -l app.kubernetes.io/name=alertmanager -n monitoring

# Check PrometheusRule resources
kubectl get prometheusrule -n monitoring

# View alert status in Prometheus
kubectl port-forward svc/prometheus-operated 9090:9090 -n monitoring
# Visit http://localhost:9090/alerts
```

**Solutions:**

1. **Alert Rule Configuration**
   ```yaml
   # Example alert rule
   apiVersion: monitoring.coreos.com/v1
   kind: PrometheusRule
   metadata:
     name: microservices-alerts
     namespace: monitoring
   spec:
     groups:
     - name: microservices
       rules:
       - alert: ServiceDown
         expr: up{job="microservices"} == 0
         for: 1m
         labels:
           severity: critical
         annotations:
           summary: "Service {{ $labels.instance }} is down"
   ```

2. **AlertManager Configuration**
   ```bash
   # Check AlertManager configuration
   kubectl get secret alertmanager-main -n monitoring -o yaml
   
   # Test AlertManager API
   kubectl port-forward svc/alertmanager-main 9093:9093 -n monitoring
   curl http://localhost:9093/api/v1/alerts
   ```

### Problem: Alert Notification Failures

**Symptoms:**
- Alerts firing but no notifications
- Webhook/email delivery failures
- Slack/Teams integration not working

**Solutions:**
```bash
# Check AlertManager logs
kubectl logs -f alertmanager-main-0 -n monitoring

# Test notification channels
kubectl exec -it alertmanager-main-0 -n monitoring -- amtool config show

# Verify webhook endpoints
kubectl exec -it alertmanager-main-0 -n monitoring -- curl -X POST https://hooks.slack.com/your/webhook/url -d '{"text":"test"}'
```

## Log Aggregation Problems

### Problem: Logs Not Being Collected

**Symptoms:**
- Missing logs in aggregation system
- Log shipping failures
- Incomplete log data

**Solutions:**

1. **Check Log Collection Agents**
   ```bash
   # If using Fluentd
   kubectl get pods -l app=fluentd -n kube-system
   kubectl logs -f daemonset/fluentd -n kube-system
   
   # If using Fluent Bit
   kubectl get pods -l app=fluent-bit -n logging
   kubectl logs -f daemonset/fluent-bit -n logging
   ```

2. **Verify Log Parsing**
   ```bash
   # Check log format configuration
   kubectl get configmap fluentd-config -n kube-system -o yaml
   
   # Test log parsing
   kubectl exec -it <fluentd-pod> -n kube-system -- fluentd --dry-run -c /fluentd/etc/fluent.conf
   ```

### Problem: Log Storage Issues

**Symptoms:**
- Elasticsearch/Loki storage full
- Old logs not being rotated
- Query performance issues

**Solutions:**
```bash
# Check Elasticsearch cluster health
kubectl exec -it elasticsearch-0 -n monitoring -- curl -X GET "localhost:9200/_cluster/health?pretty"

# Configure index lifecycle management
kubectl exec -it elasticsearch-0 -n monitoring -- curl -X PUT "localhost:9200/_ilm/policy/logs-policy" -H 'Content-Type: application/json' -d'
{
  "policy": {
    "phases": {
      "delete": {
        "min_age": "7d"
      }
    }
  }
}'
```

## Performance Monitoring

### Problem: High Latency Detection

**Symptoms:**
- Slow response times
- Performance degradation
- SLA violations

**Monitoring Setup:**
```bash
# Check response time metrics
kubectl port-forward svc/prometheus-operated 9090:9090 -n monitoring
# Query: histogram_quantile(0.95, rate(http_request_duration_seconds_bucket[5m]))

# Set up SLI/SLO monitoring
kubectl apply -f - <<EOF
apiVersion: monitoring.coreos.com/v1
kind: PrometheusRule
metadata:
  name: slo-alerts
  namespace: monitoring
spec:
  groups:
  - name: slo
    rules:
    - alert: HighLatency
      expr: histogram_quantile(0.95, rate(http_request_duration_seconds_bucket[5m])) > 0.5
      for: 2m
      labels:
        severity: warning
      annotations:
        summary: "High latency detected"
EOF
```

### Problem: Resource Usage Monitoring

**Symptoms:**
- Memory leaks
- CPU spikes
- Resource exhaustion

**Solutions:**
```bash
# Monitor resource usage trends
kubectl top pods -n microservices --containers

# Set up resource usage alerts
kubectl apply -f - <<EOF
apiVersion: monitoring.coreos.com/v1
kind: PrometheusRule
metadata:
  name: resource-alerts
  namespace: monitoring
spec:
  groups:
  - name: resources
    rules:
    - alert: HighMemoryUsage
      expr: container_memory_usage_bytes / container_spec_memory_limit_bytes > 0.8
      for: 5m
      labels:
        severity: warning
      annotations:
        summary: "High memory usage: {{ $labels.container }} in {{ $labels.pod }}"
EOF
```

## Troubleshooting Toolkit

### Monitoring Health Check Script
```bash
#!/bin/bash
# save as check-monitoring.sh

echo "=== Prometheus Status ==="
kubectl get pods -l app.kubernetes.io/name=prometheus -n monitoring
echo ""

echo "=== Grafana Status ==="
kubectl get pods -l app.kubernetes.io/name=grafana -n monitoring
echo ""

echo "=== Jaeger Status ==="
kubectl get pods -l app.kubernetes.io/instance=jaeger -n monitoring
echo ""

echo "=== ServiceMonitors ==="
kubectl get servicemonitor -n monitoring
echo ""

echo "=== Metrics Endpoints Test ==="
for service in user-service product-service order-service; do
  echo "Testing $service metrics..."
  kubectl exec -it deployment/$service -n microservices -- curl -s http://localhost:8080/metrics | head -5
  echo ""
done
```

### Performance Debugging Queries
```promql
# Top 10 slowest endpoints
topk(10, histogram_quantile(0.95, rate(http_request_duration_seconds_bucket[5m])))

# Error rate by service
rate(http_requests_total{status=~"5.."}[5m]) / rate(http_requests_total[5m])

# Memory usage by container
topk(10, container_memory_usage_bytes / container_spec_memory_limit_bytes)

# CPU usage by container
topk(10, rate(container_cpu_usage_seconds_total[5m]))

# Network traffic by service
rate(container_network_receive_bytes_total[5m])
```

For complex observability issues, collect the following diagnostic information:
- Prometheus configuration and targets status
- Grafana data source connectivity
- Jaeger trace samples and service dependencies
- Application logs with trace correlation IDs
- Resource usage patterns and trends
