#!/bin/bash

# Comprehensive Cluster Health Check Script
# Usage: ./cluster-health-check.sh [namespace]

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuration
NAMESPACE=${1:-microservices}
MONITORING_NAMESPACE="monitoring"
ISTIO_NAMESPACE="istio-system"
TIMEOUT=60

# Functions
log_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

check_prerequisites() {
    log_info "Checking prerequisites..."
    
    if ! command -v kubectl &> /dev/null; then
        log_error "kubectl is not installed or not in PATH"
        exit 1
    fi
    
    if ! kubectl cluster-info &> /dev/null; then
        log_error "Cannot connect to Kubernetes cluster"
        exit 1
    fi
    
    log_success "Prerequisites check passed"
}

check_cluster_info() {
    log_info "Checking cluster information..."
    
    echo "Cluster Info:"
    kubectl cluster-info --request-timeout=10s
    echo ""
    
    echo "Node Status:"
    kubectl get nodes -o wide
    echo ""
    
    echo "Node Resource Usage:"
    kubectl top nodes 2>/dev/null || log_warning "Metrics server not available for node metrics"
    echo ""
}

check_namespace_health() {
    local ns=$1
    log_info "Checking namespace: $ns"
    
    if ! kubectl get namespace $ns &> /dev/null; then
        log_error "Namespace $ns does not exist"
        return 1
    fi
    
    # Check pods
    echo "Pod Status in $ns:"
    kubectl get pods -n $ns -o wide
    echo ""
    
    # Check for unhealthy pods
    local unhealthy_pods=$(kubectl get pods -n $ns --field-selector=status.phase!=Running --no-headers 2>/dev/null | wc -l)
    if [ $unhealthy_pods -gt 0 ]; then
        log_warning "$unhealthy_pods unhealthy pods found in $ns"
        kubectl get pods -n $ns --field-selector=status.phase!=Running
        echo ""
    else
        log_success "All pods are healthy in $ns"
    fi
    
    # Check services
    echo "Services in $ns:"
    kubectl get services -n $ns
    echo ""
    
    # Check ingresses
    local ingresses=$(kubectl get ingress -n $ns --no-headers 2>/dev/null | wc -l)
    if [ $ingresses -gt 0 ]; then
        echo "Ingresses in $ns:"
        kubectl get ingress -n $ns
        echo ""
    fi
    
    # Check recent events
    echo "Recent events in $ns:"
    kubectl get events -n $ns --sort-by='.lastTimestamp' | tail -10
    echo ""
}

check_service_connectivity() {
    log_info "Checking service connectivity..."
    
    local services=("user-service" "product-service" "order-service" "payment-service" "notification-service")
    local test_pod=""
    
    # Find a running pod to use for testing
    for service in "${services[@]}"; do
        test_pod=$(kubectl get pods -n $NAMESPACE -l app=$service --field-selector=status.phase=Running -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
        if [ ! -z "$test_pod" ]; then
            break
        fi
    done
    
    if [ -z "$test_pod" ]; then
        log_error "No running pods found for connectivity testing"
        return 1
    fi
    
    log_info "Using pod $test_pod for connectivity testing"
    
    for service in "${services[@]}"; do
        log_info "Testing connectivity to $service..."
        
        # Test DNS resolution
        if kubectl exec $test_pod -n $NAMESPACE -- nslookup $service &> /dev/null; then
            log_success "DNS resolution for $service: OK"
        else
            log_error "DNS resolution for $service: FAILED"
            continue
        fi
        
        # Test HTTP connectivity
        local http_code=$(kubectl exec $test_pod -n $NAMESPACE -- curl -s -o /dev/null -w "%{http_code}" --max-time 10 http://$service:8080/health 2>/dev/null || echo "000")
        
        if [ "$http_code" = "200" ]; then
            log_success "HTTP connectivity to $service: OK ($http_code)"
        else
            log_error "HTTP connectivity to $service: FAILED ($http_code)"
        fi
    done
}

check_istio_health() {
    log_info "Checking Istio service mesh health..."
    
    if ! kubectl get namespace $ISTIO_NAMESPACE &> /dev/null; then
        log_warning "Istio namespace not found, skipping Istio checks"
        return 0
    fi
    
    echo "Istio Control Plane Status:"
    kubectl get pods -n $ISTIO_NAMESPACE
    echo ""
    
    # Check Istio proxy injection
    local injected_pods=$(kubectl get pods -n $NAMESPACE -o jsonpath='{.items[*].spec.containers[*].name}' | grep -o istio-proxy | wc -l)
    local total_pods=$(kubectl get pods -n $NAMESPACE --no-headers | wc -l)
    
    log_info "Istio sidecar injection: $injected_pods/$total_pods pods have sidecars"
    
    # Check Istio configuration
    if command -v istioctl &> /dev/null; then
        log_info "Running Istio configuration analysis..."
        istioctl analyze -n $NAMESPACE || log_warning "Istio configuration analysis found issues"
    else
        log_warning "istioctl not available, skipping configuration analysis"
    fi
}

check_monitoring_stack() {
    log_info "Checking monitoring stack health..."
    
    if ! kubectl get namespace $MONITORING_NAMESPACE &> /dev/null; then
        log_warning "Monitoring namespace not found, skipping monitoring checks"
        return 0
    fi
    
    echo "Monitoring Stack Status:"
    kubectl get pods -n $MONITORING_NAMESPACE
    echo ""
    
    # Check Prometheus
    local prometheus_pods=$(kubectl get pods -n $MONITORING_NAMESPACE -l app.kubernetes.io/name=prometheus --no-headers 2>/dev/null | wc -l)
    if [ $prometheus_pods -gt 0 ]; then
        log_success "Prometheus is deployed"
        
        # Test Prometheus API
        local prom_pod=$(kubectl get pods -n $MONITORING_NAMESPACE -l app.kubernetes.io/name=prometheus -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
        if [ ! -z "$prom_pod" ]; then
            if kubectl exec $prom_pod -n $MONITORING_NAMESPACE -- wget -q --timeout=5 --tries=1 -O- http://localhost:9090/-/healthy &> /dev/null; then
                log_success "Prometheus health check: OK"
            else
                log_error "Prometheus health check: FAILED"
            fi
        fi
    else
        log_error "Prometheus not found"
    fi
    
    # Check Grafana
    local grafana_pods=$(kubectl get pods -n $MONITORING_NAMESPACE -l app.kubernetes.io/name=grafana --no-headers 2>/dev/null | wc -l)
    if [ $grafana_pods -gt 0 ]; then
        log_success "Grafana is deployed"
    else
        log_error "Grafana not found"
    fi
    
    # Check Jaeger
    local jaeger_pods=$(kubectl get pods -n $MONITORING_NAMESPACE -l app=jaeger --no-headers 2>/dev/null | wc -l)
    if [ $jaeger_pods -gt 0 ]; then
        log_success "Jaeger is deployed"
    else
        log_warning "Jaeger not found"
    fi
}

check_resource_usage() {
    log_info "Checking resource usage..."
    
    echo "Pod Resource Usage:"
    kubectl top pods -n $NAMESPACE --containers 2>/dev/null || log_warning "Metrics server not available for pod metrics"
    echo ""
    
    # Check for pods with high resource usage
    local high_cpu_pods=$(kubectl top pods -n $NAMESPACE --no-headers 2>/dev/null | awk '$2 ~ /[0-9]+m/ && $2+0 > 500 {print $1}' || true)
    if [ ! -z "$high_cpu_pods" ]; then
        log_warning "Pods with high CPU usage (>500m):"
        echo "$high_cpu_pods"
        echo ""
    fi
    
    local high_mem_pods=$(kubectl top pods -n $NAMESPACE --no-headers 2>/dev/null | awk '$3 ~ /[0-9]+Mi/ && $3+0 > 512 {print $1}' || true)
    if [ ! -z "$high_mem_pods" ]; then
        log_warning "Pods with high memory usage (>512Mi):"
        echo "$high_mem_pods"
        echo ""
    fi
}

check_storage() {
    log_info "Checking storage..."
    
    echo "Persistent Volumes:"
    kubectl get pv
    echo ""
    
    echo "Persistent Volume Claims:"
    kubectl get pvc -n $NAMESPACE
    echo ""
    
    # Check for failed PVCs
    local failed_pvcs=$(kubectl get pvc -n $NAMESPACE --no-headers | grep -v Bound | wc -l)
    if [ $failed_pvcs -gt 0 ]; then
        log_error "$failed_pvcs PVCs are not bound"
        kubectl get pvc -n $NAMESPACE | grep -v Bound
    else
        log_success "All PVCs are bound"
    fi
}

check_network_policies() {
    log_info "Checking network policies..."
    
    local netpols=$(kubectl get networkpolicy -n $NAMESPACE --no-headers 2>/dev/null | wc -l)
    if [ $netpols -gt 0 ]; then
        echo "Network Policies in $NAMESPACE:"
        kubectl get networkpolicy -n $NAMESPACE
        echo ""
        log_success "$netpols network policies found"
    else
        log_warning "No network policies found in $NAMESPACE"
    fi
}

generate_summary() {
    log_info "Generating health check summary..."
    
    echo "=================================="
    echo "CLUSTER HEALTH CHECK SUMMARY"
    echo "=================================="
    echo "Timestamp: $(date)"
    echo "Namespace: $NAMESPACE"
    echo ""
    
    # Count healthy vs unhealthy pods
    local total_pods=$(kubectl get pods -n $NAMESPACE --no-headers | wc -l)
    local running_pods=$(kubectl get pods -n $NAMESPACE --field-selector=status.phase=Running --no-headers | wc -l)
    local unhealthy_pods=$((total_pods - running_pods))
    
    echo "Pod Health: $running_pods/$total_pods running"
    if [ $unhealthy_pods -eq 0 ]; then
        log_success "All pods are healthy"
    else
        log_warning "$unhealthy_pods pods are not running"
    fi
    
    # Service endpoints
    local services=$(kubectl get services -n $NAMESPACE --no-headers | wc -l)
    echo "Services: $services deployed"
    
    # Recent restarts
    local recent_restarts=$(kubectl get pods -n $NAMESPACE -o jsonpath='{.items[*].status.containerStatuses[*].restartCount}' | tr ' ' '\n' | awk '{sum += $1} END {print sum}')
    if [ "$recent_restarts" -gt 0 ]; then
        log_warning "Total container restarts: $recent_restarts"
    else
        log_success "No recent container restarts"
    fi
    
    echo ""
    echo "Health check completed at $(date)"
}

# Main execution
main() {
    echo "========================================"
    echo "KUBERNETES CLUSTER HEALTH CHECK"
    echo "========================================"
    echo "Starting health check for namespace: $NAMESPACE"
    echo ""
    
    check_prerequisites
    check_cluster_info
    check_namespace_health $NAMESPACE
    check_service_connectivity
    check_istio_health
    check_monitoring_stack
    check_resource_usage
    check_storage
    check_network_policies
    generate_summary
    
    log_success "Health check completed successfully!"
}

# Run main function
main "$@"
