# Performance Troubleshooting Guide

## Table of Contents
- [Application Performance Issues](#application-performance-issues)
- [Database Performance Problems](#database-performance-problems)
- [Network and Service Mesh Performance](#network-and-service-mesh-performance)
- [Resource Utilization Issues](#resource-utilization-issues)
- [Load Balancing Performance](#load-balancing-performance)
- [Caching and Storage Performance](#caching-and-storage-performance)
- [Scaling and Capacity Issues](#scaling-and-capacity-issues)
- [Performance Testing and Profiling](#performance-testing-and-profiling)

## Application Performance Issues

### Problem: High Response Times

**Symptoms:**
- API endpoints responding slowly
- User complaints about sluggish performance
- SLA violations

**Diagnostic Commands:**
```bash
# Check current response times
kubectl port-forward svc/prometheus-operated 9090:9090 -n monitoring
# Query: histogram_quantile(0.95, rate(http_request_duration_seconds_bucket[5m]))

# Identify slowest endpoints
# Query: topk(10, histogram_quantile(0.95, rate(http_request_duration_seconds_bucket[5m])))

# Check service-to-service communication latency
istioctl proxy-config cluster <pod-name>.<namespace> --fqdn <service-fqdn>
```

**Solutions:**

1. **Application Code Optimization**
   ```bash
   # Profile Go applications
   kubectl exec -it deployment/user-service -n microservices -- curl http://localhost:8080/debug/pprof/profile?seconds=30 > profile.out
   go tool pprof profile.out
   
   # Check for memory leaks
   kubectl exec -it deployment/user-service -n microservices -- curl http://localhost:8080/debug/pprof/heap > heap.out
   go tool pprof heap.out
   ```

2. **Database Query Optimization**
   ```sql
   -- Check slow queries (PostgreSQL)
   SELECT query, mean_time, calls, total_time 
   FROM pg_stat_statements 
   ORDER BY mean_time DESC 
   LIMIT 10;
   
   -- Enable query logging
   ALTER SYSTEM SET log_min_duration_statement = 1000; -- Log queries > 1s
   SELECT pg_reload_conf();
   ```

3. **Caching Implementation**
   ```yaml
   # Add Redis caching
   apiVersion: apps/v1
   kind: Deployment
   metadata:
     name: redis
   spec:
     template:
       spec:
         containers:
         - name: redis
           image: redis:7-alpine
           resources:
             limits:
               memory: "256Mi"
               cpu: "200m"
   ```

### Problem: Memory Leaks and High Memory Usage

**Symptoms:**
- Pods being OOMKilled
- Memory usage continuously growing
- Performance degradation over time

**Diagnostic Steps:**
```bash
# Monitor memory usage trends
kubectl top pods -n microservices --containers
watch kubectl top pods -n microservices

# Check memory limits and requests
kubectl describe pod <pod-name> -n microservices | grep -A10 "Limits\|Requests"

# Analyze heap dumps (Go applications)
kubectl exec -it deployment/user-service -n microservices -- curl http://localhost:8080/debug/pprof/heap > heap.prof
go tool pprof heap.prof
```

**Solutions:**

1. **Adjust Memory Limits**
   ```yaml
   resources:
     limits:
       memory: "1Gi"  # Increase from 512Mi
       cpu: "500m"
     requests:
       memory: "512Mi"
       cpu: "250m"
   ```

2. **Fix Memory Leaks**
   ```go
   // Example: Proper connection pooling
   db, err := gorm.Open(postgres.Open(dsn), &gorm.Config{})
   if err != nil {
       return err
   }
   
   sqlDB, err := db.DB()
   if err != nil {
       return err
   }
   
   // Configure connection pool
   sqlDB.SetMaxIdleConns(10)
   sqlDB.SetMaxOpenConns(100)
   sqlDB.SetConnMaxLifetime(time.Hour)
   ```

3. **Enable Garbage Collection Tuning**
   ```yaml
   # Environment variables for Go applications
   env:
   - name: GOGC
     value: "100"  # Default GC target percentage
   - name: GOMEMLIMIT
     value: "800MiB"  # Set memory limit for GC
   ```

### Problem: CPU Throttling and High CPU Usage

**Symptoms:**
- Applications running slowly despite low load
- CPU throttling in container metrics
- High CPU wait times

**Solutions:**
```bash
# Check CPU throttling
kubectl exec -it <pod-name> -n microservices -- cat /sys/fs/cgroup/cpu/cpu.stat | grep throttled

# Monitor CPU usage patterns
kubectl top pods -n microservices --containers --use-protocol-buffers

# Increase CPU limits if needed
kubectl patch deployment user-service -n microservices -p='{"spec":{"template":{"spec":{"containers":[{"name":"user-service","resources":{"limits":{"cpu":"1000m"}}}]}}}}'
```

## Database Performance Problems

### Problem: Slow Database Queries

**Symptoms:**
- Database queries taking too long
- Connection pool exhaustion
- High database CPU usage

**Diagnostic Commands:**
```bash
# Connect to database
kubectl exec -it postgresql-0 -n microservices -- psql -U postgres -d userdb

# Check active connections
SELECT count(*) FROM pg_stat_activity WHERE state = 'active';

# Identify slow queries
SELECT query, mean_time, calls, total_time 
FROM pg_stat_statements 
ORDER BY mean_time DESC 
LIMIT 10;

# Check for blocking queries
SELECT blocked_locks.pid AS blocked_pid,
       blocked_activity.usename AS blocked_user,
       blocking_locks.pid AS blocking_pid,
       blocking_activity.usename AS blocking_user,
       blocked_activity.query AS blocked_statement,
       blocking_activity.query AS current_statement_in_blocking_process
FROM pg_catalog.pg_locks blocked_locks
JOIN pg_catalog.pg_stat_activity blocked_activity ON blocked_activity.pid = blocked_locks.pid
JOIN pg_catalog.pg_locks blocking_locks ON blocking_locks.locktype = blocked_locks.locktype
JOIN pg_catalog.pg_stat_activity blocking_activity ON blocking_activity.pid = blocking_locks.pid
WHERE NOT blocked_locks.granted;
```

**Solutions:**

1. **Query Optimization**
   ```sql
   -- Add missing indexes
   CREATE INDEX CONCURRENTLY idx_users_email ON users(email);
   CREATE INDEX CONCURRENTLY idx_orders_user_id_created_at ON orders(user_id, created_at);
   
   -- Analyze query execution plans
   EXPLAIN ANALYZE SELECT * FROM users WHERE email = 'user@example.com';
   
   -- Update table statistics
   ANALYZE users;
   ```

2. **Connection Pool Tuning**
   ```yaml
   # Update database connection settings
   env:
   - name: DATABASE_MAX_CONNECTIONS
     value: "50"
   - name: DATABASE_MAX_IDLE_CONNECTIONS
     value: "10"
   - name: DATABASE_CONNECTION_MAX_LIFETIME
     value: "1h"
   ```

3. **Database Configuration**
   ```sql
   -- PostgreSQL performance tuning
   ALTER SYSTEM SET shared_buffers = '256MB';
   ALTER SYSTEM SET effective_cache_size = '1GB';
   ALTER SYSTEM SET work_mem = '16MB';
   ALTER SYSTEM SET maintenance_work_mem = '64MB';
   SELECT pg_reload_conf();
   ```

### Problem: Database Connection Pool Exhaustion

**Symptoms:**
- "Too many connections" errors
- Application timeouts
- Database refusing new connections

**Solutions:**
```bash
# Check current connections
kubectl exec -it postgresql-0 -n microservices -- psql -U postgres -c "SELECT count(*) FROM pg_stat_activity;"

# Check connection limits
kubectl exec -it postgresql-0 -n microservices -- psql -U postgres -c "SHOW max_connections;"

# Identify connection sources
kubectl exec -it postgresql-0 -n microservices -- psql -U postgres -c "SELECT client_addr, count(*) FROM pg_stat_activity GROUP BY client_addr;"
```

**Configuration Fix:**
```yaml
# Increase database max connections
apiVersion: v1
kind: ConfigMap
metadata:
  name: postgresql-config
data:
  postgresql.conf: |
    max_connections = 200
    shared_buffers = 256MB
```

## Network and Service Mesh Performance

### Problem: High Network Latency

**Symptoms:**
- Slow service-to-service communication
- Increased response times
- Network timeouts

**Diagnostic Commands:**
```bash
# Check network latency between services
kubectl exec -it deployment/user-service -n microservices -- ping product-service

# Test HTTP latency
kubectl exec -it deployment/user-service -n microservices -- curl -w "@curl-format.txt" -o /dev/null -s http://product-service:8080/health

# Create curl-format.txt:
cat > curl-format.txt << EOF
     time_namelookup:  %{time_namelookup}s\n
        time_connect:  %{time_connect}s\n
     time_appconnect:  %{time_appconnect}s\n
    time_pretransfer:  %{time_pretransfer}s\n
       time_redirect:  %{time_redirect}s\n
  time_starttransfer:  %{time_starttransfer}s\n
                     ----------\n
          time_total:  %{time_total}s\n
EOF
```

**Solutions:**

1. **Optimize Service Mesh Configuration**
   ```yaml
   # Reduce Istio proxy overhead
   apiVersion: v1
   kind: ConfigMap
   metadata:
     name: istio
     namespace: istio-system
   data:
     mesh: |
       defaultConfig:
         concurrency: 2  # Reduce for low-traffic services
         proxyStatsMatcher:
           exclusionRegexps:
           - ".*circuit_breakers.*"
           - ".*upstream_rq_retry.*"
   ```

2. **Connection Pool Optimization**
   ```yaml
   # Optimize destination rule
   apiVersion: networking.istio.io/v1beta1
   kind: DestinationRule
   metadata:
     name: user-service
   spec:
     host: user-service
     trafficPolicy:
       connectionPool:
         tcp:
           maxConnections: 50
           connectTimeout: 10s
           keepAlive:
             time: 7200s
             interval: 75s
         http:
           http1MaxPendingRequests: 100
           http2MaxRequests: 1000
           maxRequestsPerConnection: 10
           maxRetries: 3
           consecutiveGatewayErrors: 5
           interval: 30s
           baseEjectionTime: 30s
   ```

### Problem: Service Mesh Overhead

**Symptoms:**
- Increased latency after Istio installation
- Higher resource usage
- Sidecar proxy consuming too much CPU/memory

**Solutions:**
```bash
# Check sidecar resource usage
kubectl top pods -n microservices --containers | grep istio-proxy

# Reduce sidecar resources for low-traffic services
kubectl patch deployment user-service -n microservices -p='{"spec":{"template":{"metadata":{"annotations":{"sidecar.istio.io/proxyCPU":"50m","sidecar.istio.io/proxyMemory":"64Mi"}}}}}'

# Disable unused features
kubectl annotate deployment user-service -n microservices sidecar.istio.io/inject=false  # Disable for specific services if needed
```

## Resource Utilization Issues

### Problem: Inefficient Resource Allocation

**Symptoms:**
- Pods using much less than allocated resources
- Resource waste across cluster
- Poor resource utilization ratios

**Analysis:**
```bash
# Check resource utilization
kubectl top pods -n microservices --containers
kubectl describe nodes | grep -A5 "Allocated resources"

# Calculate utilization ratios
kubectl get pods -n microservices -o custom-columns=NAME:.metadata.name,CPU_REQ:.spec.containers[0].resources.requests.cpu,CPU_LIM:.spec.containers[0].resources.limits.cpu,MEM_REQ:.spec.containers[0].resources.requests.memory,MEM_LIM:.spec.containers[0].resources.limits.memory
```

**Optimization:**
```yaml
# Right-size resource requests/limits
resources:
  requests:
    memory: "128Mi"  # Reduced from 256Mi
    cpu: "50m"       # Reduced from 100m
  limits:
    memory: "256Mi"  # Reduced from 512Mi
    cpu: "200m"      # Reduced from 500m
```

### Problem: Node Resource Pressure

**Symptoms:**
- Pods evicted due to resource pressure
- Node NotReady status
- Scheduling failures

**Solutions:**
```bash
# Check node conditions
kubectl describe nodes | grep -A10 Conditions

# Check resource pressure
kubectl top nodes
kubectl describe nodes | grep -A5 "Allocated resources"

# Add more nodes or increase instance sizes
# Update Terraform configuration
cd infrastructure/terraform/environments/dev
terraform plan -var="instance_types=[\"t3.large\", \"t3.xlarge\"]"
```

## Load Balancing Performance

### Problem: Uneven Load Distribution

**Symptoms:**
- Some service instances overloaded
- Others receiving no traffic
- Poor response time distribution

**Diagnostic Commands:**
```bash
# Check backend distribution
curl http://load-balancer:8080/api/v1/backends/user-service

# Monitor request distribution
kubectl logs -f deployment/load-balancer -n microservices | grep -E "(backend|request)"

# Check Istio load balancing
istioctl proxy-config endpoint <pod-name>.<namespace>
```

**Solutions:**

1. **Optimize Load Balancing Algorithm**
   ```bash
   # Switch to least connections
   curl -X POST http://load-balancer:8080/api/v1/strategy \
     -H "Content-Type: application/json" \
     -d '{"strategy": "least-connections"}'
   ```

2. **Adjust Istio Load Balancing**
   ```yaml
   apiVersion: networking.istio.io/v1beta1
   kind: DestinationRule
   metadata:
     name: user-service
   spec:
     host: user-service
     trafficPolicy:
       loadBalancer:
         simple: LEAST_CONN  # or ROUND_ROBIN, RANDOM
   ```

### Problem: Circuit Breaker Not Optimally Configured

**Symptoms:**
- False positives triggering circuit breaker
- Circuit breaker not opening when needed
- Poor fallback performance

**Solutions:**
```bash
# Check circuit breaker configuration
curl http://circuit-breaker:8080/api/v1/circuit-breakers/user-service

# Adjust thresholds
curl -X PUT http://circuit-breaker:8080/api/v1/circuit-breakers/user-service \
  -H "Content-Type: application/json" \
  -d '{
    "failure_threshold": 10,
    "success_threshold": 3,
    "timeout_seconds": 30,
    "request_volume_threshold": 20,
    "error_percentage_threshold": 50
  }'
```

## Caching and Storage Performance

### Problem: Cache Miss Rate Too High

**Symptoms:**
- High database load
- Slow response times
- Poor cache hit ratios

**Solutions:**

1. **Implement Application-Level Caching**
   ```go
   // Example Redis caching in Go
   func GetUser(id string) (*User, error) {
       // Try cache first
       cached, err := redisClient.Get(ctx, "user:"+id).Result()
       if err == nil {
           var user User
           json.Unmarshal([]byte(cached), &user)
           return &user, nil
       }
       
       // Fetch from database
       user, err := db.GetUser(id)
       if err != nil {
           return nil, err
       }
       
       // Cache the result
       userJSON, _ := json.Marshal(user)
       redisClient.Set(ctx, "user:"+id, userJSON, time.Hour)
       
       return user, nil
   }
   ```

2. **Optimize Cache Configuration**
   ```yaml
   # Redis configuration
   apiVersion: v1
   kind: ConfigMap
   metadata:
     name: redis-config
   data:
     redis.conf: |
       maxmemory 256mb
       maxmemory-policy allkeys-lru
       save 900 1
       save 300 10
   ```

### Problem: Storage I/O Bottlenecks

**Symptoms:**
- High disk I/O wait times
- Slow database writes
- Storage performance degradation

**Solutions:**
```bash
# Check I/O statistics
kubectl exec -it postgresql-0 -n microservices -- iostat -x 1

# Monitor disk usage
kubectl exec -it postgresql-0 -n microservices -- df -h

# Check for storage class performance
kubectl get storageclass
kubectl describe storageclass gp3  # Check IOPS and throughput settings
```

## Scaling and Capacity Issues

### Problem: Horizontal Pod Autoscaler Not Scaling

**Symptoms:**
- Pods not scaling under load
- HPA showing unknown metrics
- Manual scaling required

**Diagnostic Commands:**
```bash
# Check HPA status
kubectl get hpa -n microservices
kubectl describe hpa user-service-hpa -n microservices

# Check metrics server
kubectl get pods -n kube-system | grep metrics-server
kubectl logs -n kube-system deployment/metrics-server
```

**Solutions:**

1. **Fix HPA Configuration**
   ```yaml
   apiVersion: autoscaling/v2
   kind: HorizontalPodAutoscaler
   metadata:
     name: user-service-hpa
   spec:
     scaleTargetRef:
       apiVersion: apps/v1
       kind: Deployment
       name: user-service
     minReplicas: 2
     maxReplicas: 10
     metrics:
     - type: Resource
       resource:
         name: cpu
         target:
           type: Utilization
           averageUtilization: 70
     - type: Resource
       resource:
         name: memory
         target:
           type: Utilization
           averageUtilization: 80
   ```

2. **Custom Metrics Scaling**
   ```yaml
   # Scale based on request rate
   metrics:
   - type: Pods
     pods:
       metric:
         name: http_requests_per_second
       target:
         type: AverageValue
         averageValue: "100"
   ```

### Problem: Cluster Capacity Limits

**Symptoms:**
- Pods pending due to insufficient resources
- Node scaling not keeping up
- Resource quotas exceeded

**Solutions:**
```bash
# Check cluster autoscaler
kubectl get pods -n kube-system | grep cluster-autoscaler
kubectl logs -n kube-system deployment/cluster-autoscaler

# Check node group scaling
aws eks describe-nodegroup --cluster-name microservices-dev --nodegroup-name main

# Increase node group capacity
aws eks update-nodegroup-config --cluster-name microservices-dev --nodegroup-name main --scaling-config minSize=3,maxSize=20,desiredSize=5
```

## Performance Testing and Profiling

### Problem: Load Testing Setup

**Tools and Scripts:**

1. **K6 Load Testing**
   ```javascript
   // load-test.js
   import http from 'k6/http';
   import { check, sleep } from 'k6';
   
   export let options = {
     stages: [
       { duration: '2m', target: 100 },
       { duration: '5m', target: 100 },
       { duration: '2m', target: 200 },
       { duration: '5m', target: 200 },
       { duration: '2m', target: 0 },
     ],
   };
   
   export default function () {
     let response = http.get('http://api.example.com/users');
     check(response, {
       'status is 200': (r) => r.status === 200,
       'response time < 500ms': (r) => r.timings.duration < 500,
     });
     sleep(1);
   }
   ```

2. **Run Load Tests**
   ```bash
   # Install k6
   kubectl apply -f - <<EOF
   apiVersion: batch/v1
   kind: Job
   metadata:
     name: load-test
   spec:
     template:
       spec:
         containers:
         - name: k6
           image: grafana/k6:latest
           command: ["k6", "run", "--vus=50", "--duration=5m", "/scripts/load-test.js"]
           volumeMounts:
           - name: test-scripts
             mountPath: /scripts
         volumes:
         - name: test-scripts
           configMap:
             name: load-test-scripts
         restartPolicy: Never
   EOF
   ```

### Problem: Application Profiling

**Go Application Profiling:**
```bash
# Enable pprof endpoints
kubectl port-forward deployment/user-service 6060:6060 -n microservices

# CPU profiling
curl http://localhost:6060/debug/pprof/profile?seconds=30 > cpu.prof
go tool pprof cpu.prof

# Memory profiling
curl http://localhost:6060/debug/pprof/heap > mem.prof
go tool pprof mem.prof

# Goroutine analysis
curl http://localhost:6060/debug/pprof/goroutine > goroutine.prof
go tool pprof goroutine.prof
```

## Performance Monitoring Dashboard

### Key Metrics to Monitor
```promql
# Response time percentiles
histogram_quantile(0.95, rate(http_request_duration_seconds_bucket[5m]))

# Request rate
rate(http_requests_total[5m])

# Error rate
rate(http_requests_total{status=~"5.."}[5m]) / rate(http_requests_total[5m])

# Resource utilization
rate(container_cpu_usage_seconds_total[5m])
container_memory_usage_bytes / container_spec_memory_limit_bytes

# Database performance
rate(postgresql_queries_total[5m])
postgresql_connections_active / postgresql_connections_max

# Cache hit rate
redis_keyspace_hits_total / (redis_keyspace_hits_total + redis_keyspace_misses_total)
```

### Performance Alerting Rules
```yaml
apiVersion: monitoring.coreos.com/v1
kind: PrometheusRule
metadata:
  name: performance-alerts
spec:
  groups:
  - name: performance
    rules:
    - alert: HighResponseTime
      expr: histogram_quantile(0.95, rate(http_request_duration_seconds_bucket[5m])) > 1
      for: 2m
      labels:
        severity: warning
      annotations:
        summary: "High response time detected"
        
    - alert: HighErrorRate
      expr: rate(http_requests_total{status=~"5.."}[5m]) / rate(http_requests_total[5m]) > 0.05
      for: 1m
      labels:
        severity: critical
      annotations:
        summary: "High error rate detected"
        
    - alert: HighCPUUsage
      expr: rate(container_cpu_usage_seconds_total[5m]) > 0.8
      for: 5m
      labels:
        severity: warning
      annotations:
        summary: "High CPU usage detected"
```

For complex performance issues, use a systematic approach:
1. **Identify bottlenecks** using monitoring and profiling tools
2. **Measure baseline performance** before making changes
3. **Make incremental optimizations** and measure impact
4. **Load test changes** in staging environment
5. **Monitor production impact** after deployment

Remember that premature optimization can be counterproductive - focus on actual bottlenecks identified through monitoring and profiling rather than theoretical performance improvements.
