#!/bin/bash

# Port Forward Manager Script
# Usage: ./port-forward-manager.sh [action] [options]

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuration
NAMESPACE="microservices"
MONITORING_NAMESPACE="monitoring"
ISTIO_NAMESPACE="istio-system"
PID_FILE="/tmp/port-forwards.pid"

# Port forwarding configurations
declare -A SERVICES=(
    ["user-service"]="8080:8080"
    ["product-service"]="8081:8080"
    ["order-service"]="8082:8080"
    ["payment-service"]="8083:8080"
    ["notification-service"]="8084:8080"
    ["load-balancer"]="8085:8080"
    ["circuit-breaker"]="8086:8080"
    ["service-discovery"]="8087:8080"
)

declare -A MONITORING_SERVICES=(
    ["prometheus"]="9090:9090"
    ["grafana"]="3000:80"
    ["jaeger"]="16686:16686"
    ["kiali"]="20001:20001"
)

declare -A ISTIO_SERVICES=(
    ["istiod"]="15010:15010"
    ["istio-proxy"]="15000:15000"
)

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

show_usage() {
    echo "Port Forward Manager Script"
    echo ""
    echo "Usage: $0 [action] [options]"
    echo ""
    echo "Actions:"
    echo "  start [service]     Start port forwarding (default: all)"
    echo "  stop [service]      Stop port forwarding (default: all)"
    echo "  restart [service]   Restart port forwarding (default: all)"
    echo "  status              Show port forwarding status"
    echo "  list                List available services"
    echo "  cleanup             Clean up stale port forwards"
    echo ""
    echo "Services:"
    echo "  Microservices:"
    for service in "${!SERVICES[@]}"; do
        echo "    $service (${SERVICES[$service]})"
    done
    echo ""
    echo "  Monitoring:"
    for service in "${!MONITORING_SERVICES[@]}"; do
        echo "    $service (${MONITORING_SERVICES[$service]})"
    done
    echo ""
    echo "  Istio:"
    for service in "${!ISTIO_SERVICES[@]}"; do
        echo "    $service (${ISTIO_SERVICES[$service]})"
    done
    echo ""
    echo "  Special:"
    echo "    all                All services"
    echo "    microservices      All microservices"
    echo "    monitoring         All monitoring services"
    echo "    istio              All Istio services"
    echo ""
    echo "Options:"
    echo "  --namespace NS      Kubernetes namespace (default: $NAMESPACE)"
    echo "  --background        Run in background (default for start)"
    echo "  --foreground        Run in foreground"
    echo "  -h, --help          Show this help message"
    echo ""
    echo "Examples:"
    echo "  $0 start user-service"
    echo "  $0 start monitoring"
    echo "  $0 stop all"
    echo "  $0 status"
    echo "  $0 restart prometheus"
}

check_prerequisites() {
    if ! command -v kubectl &> /dev/null; then
        log_error "kubectl is not installed or not in PATH"
        exit 1
    fi
    
    if ! kubectl cluster-info &> /dev/null; then
        log_error "Cannot connect to Kubernetes cluster"
        exit 1
    fi
}

is_port_in_use() {
    local port=$1
    if command -v lsof &> /dev/null; then
        lsof -Pi :$port -sTCP:LISTEN -t &> /dev/null
    elif command -v netstat &> /dev/null; then
        netstat -ln | grep ":$port " &> /dev/null
    else
        # Fallback: try to bind to the port
        (echo >/dev/tcp/localhost/$port) &>/dev/null
    fi
}

get_pod_for_service() {
    local service=$1
    local namespace=$2
    
    # Try different label selectors
    local pod=""
    
    # Try app label
    pod=$(kubectl get pods -n $namespace -l app=$service --field-selector=status.phase=Running -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
    
    if [ -z "$pod" ]; then
        # Try app.kubernetes.io/name label
        pod=$(kubectl get pods -n $namespace -l app.kubernetes.io/name=$service --field-selector=status.phase=Running -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
    fi
    
    if [ -z "$pod" ]; then
        # Try service name directly
        pod=$(kubectl get pods -n $namespace $service --field-selector=status.phase=Running -o jsonpath='{.metadata.name}' 2>/dev/null || echo "")
    fi
    
    echo "$pod"
}

start_port_forward() {
    local service=$1
    local namespace=$2
    local port_config=$3
    local background=${4:-true}
    
    local local_port=$(echo $port_config | cut -d: -f1)
    local remote_port=$(echo $port_config | cut -d: -f2)
    
    # Check if port is already in use
    if is_port_in_use $local_port; then
        log_warning "Port $local_port is already in use, skipping $service"
        return 1
    fi
    
    # Get pod for service
    local pod=$(get_pod_for_service $service $namespace)
    if [ -z "$pod" ]; then
        log_error "No running pod found for service: $service in namespace: $namespace"
        return 1
    fi
    
    log_info "Starting port forward for $service: localhost:$local_port -> $pod:$remote_port"
    
    if [ "$background" = "true" ]; then
        kubectl port-forward -n $namespace $pod $port_config &> /dev/null &
        local pid=$!
        echo "$service:$pid:$local_port" >> $PID_FILE
        
        # Wait a moment to check if the port forward started successfully
        sleep 2
        if ! kill -0 $pid 2>/dev/null; then
            log_error "Failed to start port forward for $service"
            return 1
        fi
        
        log_success "Port forward started for $service (PID: $pid)"
    else
        kubectl port-forward -n $namespace $pod $port_config
    fi
}

stop_port_forward() {
    local service=$1
    
    if [ ! -f $PID_FILE ]; then
        log_warning "No active port forwards found"
        return 0
    fi
    
    if [ "$service" = "all" ]; then
        log_info "Stopping all port forwards..."
        while IFS=':' read -r svc pid port; do
            if kill $pid 2>/dev/null; then
                log_success "Stopped port forward for $svc (PID: $pid)"
            else
                log_warning "Process $pid for $svc not found (may have already stopped)"
            fi
        done < $PID_FILE
        rm -f $PID_FILE
    else
        local temp_file=$(mktemp)
        local found=false
        
        while IFS=':' read -r svc pid port; do
            if [ "$svc" = "$service" ]; then
                if kill $pid 2>/dev/null; then
                    log_success "Stopped port forward for $service (PID: $pid)"
                else
                    log_warning "Process $pid for $service not found (may have already stopped)"
                fi
                found=true
            else
                echo "$svc:$pid:$port" >> $temp_file
            fi
        done < $PID_FILE
        
        mv $temp_file $PID_FILE
        
        if [ "$found" = "false" ]; then
            log_warning "No active port forward found for service: $service"
        fi
    fi
}

show_status() {
    log_info "Port forwarding status:"
    echo ""
    
    if [ ! -f $PID_FILE ]; then
        log_info "No active port forwards"
        return 0
    fi
    
    echo "Active Port Forwards:"
    echo "====================="
    printf "%-20s %-8s %-12s %-10s\n" "SERVICE" "PID" "LOCAL_PORT" "STATUS"
    echo "--------------------------------------------------------"
    
    local temp_file=$(mktemp)
    
    while IFS=':' read -r service pid port; do
        local status="UNKNOWN"
        if kill -0 $pid 2>/dev/null; then
            status="RUNNING"
            echo "$service:$pid:$port" >> $temp_file
        else
            status="STOPPED"
        fi
        
        printf "%-20s %-8s %-12s %-10s\n" "$service" "$pid" "$port" "$status"
    done < $PID_FILE
    
    # Update PID file to remove stopped processes
    mv $temp_file $PID_FILE
    
    echo ""
    echo "To access services:"
    echo "==================="
    
    while IFS=':' read -r service pid port; do
        if kill -0 $pid 2>/dev/null; then
            echo "$service: http://localhost:$port"
        fi
    done < $PID_FILE 2>/dev/null || true
}

cleanup_port_forwards() {
    log_info "Cleaning up stale port forwards..."
    
    if [ ! -f $PID_FILE ]; then
        log_info "No PID file found, nothing to cleanup"
        return 0
    fi
    
    local temp_file=$(mktemp)
    local cleaned=0
    
    while IFS=':' read -r service pid port; do
        if kill -0 $pid 2>/dev/null; then
            echo "$service:$pid:$port" >> $temp_file
        else
            log_info "Cleaned up stale entry for $service (PID: $pid)"
            cleaned=$((cleaned + 1))
        fi
    done < $PID_FILE
    
    mv $temp_file $PID_FILE
    
    # Remove empty PID file
    if [ ! -s $PID_FILE ]; then
        rm -f $PID_FILE
    fi
    
    log_success "Cleanup complete. Removed $cleaned stale entries"
}

start_service_group() {
    local group=$1
    local background=${2:-true}
    
    case $group in
        "microservices")
            log_info "Starting port forwards for all microservices..."
            for service in "${!SERVICES[@]}"; do
                start_port_forward "$service" "$NAMESPACE" "${SERVICES[$service]}" "$background"
            done
            ;;
        "monitoring")
            log_info "Starting port forwards for monitoring services..."
            for service in "${!MONITORING_SERVICES[@]}"; do
                start_port_forward "$service" "$MONITORING_NAMESPACE" "${MONITORING_SERVICES[$service]}" "$background"
            done
            ;;
        "istio")
            log_info "Starting port forwards for Istio services..."
            for service in "${!ISTIO_SERVICES[@]}"; do
                start_port_forward "$service" "$ISTIO_NAMESPACE" "${ISTIO_SERVICES[$service]}" "$background"
            done
            ;;
        "all")
            start_service_group "microservices" "$background"
            start_service_group "monitoring" "$background"
            start_service_group "istio" "$background"
            ;;
    esac
}

stop_service_group() {
    local group=$1
    
    case $group in
        "microservices")
            log_info "Stopping port forwards for microservices..."
            for service in "${!SERVICES[@]}"; do
                stop_port_forward "$service"
            done
            ;;
        "monitoring")
            log_info "Stopping port forwards for monitoring services..."
            for service in "${!MONITORING_SERVICES[@]}"; do
                stop_port_forward "$service"
            done
            ;;
        "istio")
            log_info "Stopping port forwards for Istio services..."
            for service in "${!ISTIO_SERVICES[@]}"; do
                stop_port_forward "$service"
            done
            ;;
        "all")
            stop_port_forward "all"
            ;;
    esac
}

list_services() {
    echo "Available Services for Port Forwarding:"
    echo "========================================"
    echo ""
    
    echo "Microservices (namespace: $NAMESPACE):"
    for service in "${!SERVICES[@]}"; do
        echo "  $service -> localhost:$(echo ${SERVICES[$service]} | cut -d: -f1)"
    done
    echo ""
    
    echo "Monitoring Services (namespace: $MONITORING_NAMESPACE):"
    for service in "${!MONITORING_SERVICES[@]}"; do
        echo "  $service -> localhost:$(echo ${MONITORING_SERVICES[$service]} | cut -d: -f1)"
    done
    echo ""
    
    echo "Istio Services (namespace: $ISTIO_NAMESPACE):"
    for service in "${!ISTIO_SERVICES[@]}"; do
        echo "  $service -> localhost:$(echo ${ISTIO_SERVICES[$service]} | cut -d: -f1)"
    done
    echo ""
    
    echo "Service Groups:"
    echo "  microservices - All microservices"
    echo "  monitoring    - All monitoring services"
    echo "  istio         - All Istio services"
    echo "  all           - All services"
}

# Parse command line arguments
ACTION=""
SERVICE=""
BACKGROUND=true

while [[ $# -gt 0 ]]; do
    case $1 in
        start|stop|restart|status|list|cleanup)
            ACTION=$1
            shift
            ;;
        --namespace)
            NAMESPACE="$2"
            shift 2
            ;;
        --background)
            BACKGROUND=true
            shift
            ;;
        --foreground)
            BACKGROUND=false
            shift
            ;;
        -h|--help)
            show_usage
            exit 0
            ;;
        *)
            if [ -z "$SERVICE" ]; then
                SERVICE=$1
            else
                log_error "Unknown option: $1"
                show_usage
                exit 1
            fi
            shift
            ;;
    esac
done

# Default action
if [ -z "$ACTION" ]; then
    ACTION="status"
fi

# Default service
if [ -z "$SERVICE" ] && [ "$ACTION" != "status" ] && [ "$ACTION" != "list" ] && [ "$ACTION" != "cleanup" ]; then
    SERVICE="all"
fi

# Check prerequisites
check_prerequisites

# Execute action
case $ACTION in
    start)
        case $SERVICE in
            microservices|monitoring|istio|all)
                start_service_group "$SERVICE" "$BACKGROUND"
                ;;
            *)
                # Check if it's a specific service
                local found=false
                local namespace=""
                local port_config=""
                
                if [[ -v SERVICES[$SERVICE] ]]; then
                    namespace=$NAMESPACE
                    port_config=${SERVICES[$SERVICE]}
                    found=true
                elif [[ -v MONITORING_SERVICES[$SERVICE] ]]; then
                    namespace=$MONITORING_NAMESPACE
                    port_config=${MONITORING_SERVICES[$SERVICE]}
                    found=true
                elif [[ -v ISTIO_SERVICES[$SERVICE] ]]; then
                    namespace=$ISTIO_NAMESPACE
                    port_config=${ISTIO_SERVICES[$SERVICE]}
                    found=true
                fi
                
                if [ "$found" = "true" ]; then
                    start_port_forward "$SERVICE" "$namespace" "$port_config" "$BACKGROUND"
                else
                    log_error "Unknown service: $SERVICE"
                    echo "Use 'list' action to see available services"
                    exit 1
                fi
                ;;
        esac
        ;;
    stop)
        case $SERVICE in
            microservices|monitoring|istio|all)
                stop_service_group "$SERVICE"
                ;;
            *)
                stop_port_forward "$SERVICE"
                ;;
        esac
        ;;
    restart)
        log_info "Restarting port forwards for $SERVICE..."
        case $SERVICE in
            microservices|monitoring|istio|all)
                stop_service_group "$SERVICE"
                sleep 2
                start_service_group "$SERVICE" "$BACKGROUND"
                ;;
            *)
                stop_port_forward "$SERVICE"
                sleep 2
                
                # Find the service configuration
                local found=false
                local namespace=""
                local port_config=""
                
                if [[ -v SERVICES[$SERVICE] ]]; then
                    namespace=$NAMESPACE
                    port_config=${SERVICES[$SERVICE]}
                    found=true
                elif [[ -v MONITORING_SERVICES[$SERVICE] ]]; then
                    namespace=$MONITORING_NAMESPACE
                    port_config=${MONITORING_SERVICES[$SERVICE]}
                    found=true
                elif [[ -v ISTIO_SERVICES[$SERVICE] ]]; then
                    namespace=$ISTIO_NAMESPACE
                    port_config=${ISTIO_SERVICES[$SERVICE]}
                    found=true
                fi
                
                if [ "$found" = "true" ]; then
                    start_port_forward "$SERVICE" "$namespace" "$port_config" "$BACKGROUND"
                else
                    log_error "Unknown service: $SERVICE"
                    exit 1
                fi
                ;;
        esac
        ;;
    status)
        show_status
        ;;
    list)
        list_services
        ;;
    cleanup)
        cleanup_port_forwards
        ;;
    *)
        log_error "Unknown action: $ACTION"
        show_usage
        exit 1
        ;;
esac
