#!/bin/bash

# Service Logs Management Script
# Usage: ./service-logs.sh [command] [service] [options]

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuration
NAMESPACE="microservices"
DEFAULT_LINES=100
DEFAULT_SINCE="1h"

# Available services
SERVICES=("user-service" "product-service" "order-service" "payment-service" "notification-service" "load-balancer" "circuit-breaker" "service-discovery")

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
    echo "Service Logs Management Script"
    echo ""
    echo "Usage: $0 [command] [service] [options]"
    echo ""
    echo "Commands:"
    echo "  tail       Follow logs in real-time (default)"
    echo "  get        Get recent logs"
    echo "  search     Search logs for patterns"
    echo "  export     Export logs to file"
    echo "  errors     Show only error logs"
    echo "  stats      Show log statistics"
    echo "  all        Show logs from all services"
    echo ""
    echo "Services:"
    for service in "${SERVICES[@]}"; do
        echo "  $service"
    done
    echo "  all        All services"
    echo ""
    echo "Options:"
    echo "  -n, --lines NUM       Number of lines to show (default: $DEFAULT_LINES)"
    echo "  -s, --since TIME      Show logs since time (default: $DEFAULT_SINCE)"
    echo "  -f, --follow          Follow logs (for get command)"
    echo "  -c, --container NAME  Specific container name"
    echo "  -p, --pattern REGEX   Search pattern (for search command)"
    echo "  -o, --output FILE     Output file (for export command)"
    echo "  --namespace NS        Kubernetes namespace (default: $NAMESPACE)"
    echo "  --no-color            Disable colored output"
    echo "  -h, --help            Show this help message"
    echo ""
    echo "Examples:"
    echo "  $0 tail user-service"
    echo "  $0 get product-service -n 50 -s 30m"
    echo "  $0 search order-service -p \"ERROR|WARN\""
    echo "  $0 export all -o /tmp/service-logs.txt"
    echo "  $0 errors payment-service"
    echo "  $0 stats"
}

validate_service() {
    local service=$1
    if [ "$service" = "all" ]; then
        return 0
    fi
    
    for s in "${SERVICES[@]}"; do
        if [ "$s" = "$service" ]; then
            return 0
        fi
    done
    
    log_error "Invalid service: $service"
    echo "Available services: ${SERVICES[*]} all"
    exit 1
}

get_pods() {
    local service=$1
    if [ "$service" = "all" ]; then
        kubectl get pods -n $NAMESPACE -l app.kubernetes.io/part-of=microservices -o name | sed 's/pod\///'
    else
        kubectl get pods -n $NAMESPACE -l app=$service -o name | sed 's/pod\///' 2>/dev/null
    fi
}

tail_logs() {
    local service=$1
    local lines=$2
    local since=$3
    local container=$4
    
    log_info "Following logs for $service (last $lines lines, since $since)"
    
    if [ "$service" = "all" ]; then
        local label_selector="app.kubernetes.io/part-of=microservices"
        kubectl logs -f -n $NAMESPACE -l $label_selector --tail=$lines --since=$since ${container:+--container=$container}
    else
        local pods=$(get_pods $service)
        if [ -z "$pods" ]; then
            log_error "No pods found for service: $service"
            exit 1
        fi
        
        local pod_count=$(echo "$pods" | wc -l)
        if [ $pod_count -eq 1 ]; then
            kubectl logs -f -n $NAMESPACE $pods --tail=$lines --since=$since ${container:+--container=$container}
        else
            log_info "Multiple pods found, following logs from all:"
            kubectl logs -f -n $NAMESPACE -l app=$service --tail=$lines --since=$since ${container:+--container=$container}
        fi
    fi
}

get_logs() {
    local service=$1
    local lines=$2
    local since=$3
    local follow=$4
    local container=$5
    
    local follow_flag=""
    if [ "$follow" = "true" ]; then
        follow_flag="-f"
    fi
    
    if [ "$service" = "all" ]; then
        local label_selector="app.kubernetes.io/part-of=microservices"
        kubectl logs $follow_flag -n $NAMESPACE -l $label_selector --tail=$lines --since=$since ${container:+--container=$container}
    else
        local pods=$(get_pods $service)
        if [ -z "$pods" ]; then
            log_error "No pods found for service: $service"
            exit 1
        fi
        
        for pod in $pods; do
            echo "=== Logs from $pod ==="
            kubectl logs -n $NAMESPACE $pod --tail=$lines --since=$since ${container:+--container=$container}
            echo ""
        done
    fi
}

search_logs() {
    local service=$1
    local pattern=$2
    local lines=$3
    local since=$4
    local container=$5
    
    log_info "Searching logs for pattern: $pattern in $service"
    
    if [ "$service" = "all" ]; then
        local label_selector="app.kubernetes.io/part-of=microservices"
        kubectl logs -n $NAMESPACE -l $label_selector --tail=$lines --since=$since ${container:+--container=$container} | grep -E "$pattern" --color=always
    else
        local pods=$(get_pods $service)
        if [ -z "$pods" ]; then
            log_error "No pods found for service: $service"
            exit 1
        fi
        
        for pod in $pods; do
            echo "=== Searching in $pod ==="
            kubectl logs -n $NAMESPACE $pod --tail=$lines --since=$since ${container:+--container=$container} | grep -E "$pattern" --color=always || true
            echo ""
        done
    fi
}

export_logs() {
    local service=$1
    local output_file=$2
    local lines=$3
    local since=$4
    local container=$5
    
    log_info "Exporting logs for $service to $output_file"
    
    # Create output directory if it doesn't exist
    mkdir -p "$(dirname "$output_file")"
    
    # Add header to file
    echo "# Service Logs Export" > "$output_file"
    echo "# Service: $service" >> "$output_file"
    echo "# Namespace: $NAMESPACE" >> "$output_file"
    echo "# Timestamp: $(date)" >> "$output_file"
    echo "# Lines: $lines" >> "$output_file"
    echo "# Since: $since" >> "$output_file"
    echo "================================" >> "$output_file"
    echo "" >> "$output_file"
    
    if [ "$service" = "all" ]; then
        local label_selector="app.kubernetes.io/part-of=microservices"
        kubectl logs -n $NAMESPACE -l $label_selector --tail=$lines --since=$since ${container:+--container=$container} >> "$output_file"
    else
        local pods=$(get_pods $service)
        if [ -z "$pods" ]; then
            log_error "No pods found for service: $service"
            exit 1
        fi
        
        for pod in $pods; do
            echo "=== Logs from $pod ===" >> "$output_file"
            kubectl logs -n $NAMESPACE $pod --tail=$lines --since=$since ${container:+--container=$container} >> "$output_file"
            echo "" >> "$output_file"
        done
    fi
    
    log_success "Logs exported to: $output_file"
    log_info "File size: $(du -h "$output_file" | cut -f1)"
}

show_errors() {
    local service=$1
    local lines=$2
    local since=$3
    local container=$4
    
    log_info "Showing error logs for $service"
    
    local error_patterns="ERROR|FATAL|PANIC|Exception|exception|Error|error.*failed|WARN.*error|fail"
    
    if [ "$service" = "all" ]; then
        local label_selector="app.kubernetes.io/part-of=microservices"
        kubectl logs -n $NAMESPACE -l $label_selector --tail=$lines --since=$since ${container:+--container=$container} | grep -E "$error_patterns" --color=always || log_info "No errors found"
    else
        local pods=$(get_pods $service)
        if [ -z "$pods" ]; then
            log_error "No pods found for service: $service"
            exit 1
        fi
        
        local found_errors=false
        for pod in $pods; do
            local pod_errors=$(kubectl logs -n $NAMESPACE $pod --tail=$lines --since=$since ${container:+--container=$container} | grep -E "$error_patterns" || true)
            if [ ! -z "$pod_errors" ]; then
                echo "=== Errors from $pod ==="
                echo "$pod_errors" | grep -E "$error_patterns" --color=always
                echo ""
                found_errors=true
            fi
        done
        
        if [ "$found_errors" = "false" ]; then
            log_success "No errors found in $service logs"
        fi
    fi
}

show_stats() {
    log_info "Collecting log statistics..."
    
    echo "Service Log Statistics"
    echo "======================"
    echo ""
    
    for service in "${SERVICES[@]}"; do
        local pods=$(get_pods $service)
        local pod_count=$(echo "$pods" | grep -v '^$' | wc -l)
        
        if [ $pod_count -gt 0 ]; then
            echo "Service: $service"
            echo "  Pods: $pod_count"
            
            # Get log volume for last hour
            local total_lines=0
            local error_lines=0
            
            for pod in $pods; do
                if kubectl get pod $pod -n $NAMESPACE &>/dev/null; then
                    local pod_lines=$(kubectl logs -n $NAMESPACE $pod --since=1h 2>/dev/null | wc -l || echo "0")
                    local pod_errors=$(kubectl logs -n $NAMESPACE $pod --since=1h 2>/dev/null | grep -E "ERROR|FATAL|PANIC|Exception" | wc -l || echo "0")
                    
                    total_lines=$((total_lines + pod_lines))
                    error_lines=$((error_lines + pod_errors))
                fi
            done
            
            echo "  Log lines (last hour): $total_lines"
            echo "  Error lines (last hour): $error_lines"
            
            # Calculate error rate
            if [ $total_lines -gt 0 ]; then
                local error_rate=$(echo "scale=2; $error_lines * 100 / $total_lines" | bc -l 2>/dev/null || echo "0")
                echo "  Error rate: ${error_rate}%"
            fi
            
            echo ""
        fi
    done
    
    # Overall cluster log statistics
    echo "Cluster Overview:"
    local total_pods=$(kubectl get pods -n $NAMESPACE --no-headers | wc -l)
    local running_pods=$(kubectl get pods -n $NAMESPACE --field-selector=status.phase=Running --no-headers | wc -l)
    local restart_count=$(kubectl get pods -n $NAMESPACE -o jsonpath='{.items[*].status.containerStatuses[*].restartCount}' | tr ' ' '\n' | awk '{sum += $1} END {print sum}' || echo "0")
    
    echo "  Total pods: $total_pods"
    echo "  Running pods: $running_pods"
    echo "  Total restarts: $restart_count"
    echo ""
}

# Parse command line arguments
COMMAND="tail"
SERVICE=""
LINES=$DEFAULT_LINES
SINCE=$DEFAULT_SINCE
FOLLOW=false
CONTAINER=""
PATTERN=""
OUTPUT_FILE=""
NO_COLOR=false

while [[ $# -gt 0 ]]; do
    case $1 in
        tail|get|search|export|errors|stats|all)
            if [ -z "$COMMAND" ] || [ "$COMMAND" = "tail" ]; then
                COMMAND=$1
            elif [ -z "$SERVICE" ]; then
                SERVICE=$1
            fi
            shift
            ;;
        -n|--lines)
            LINES="$2"
            shift 2
            ;;
        -s|--since)
            SINCE="$2"
            shift 2
            ;;
        -f|--follow)
            FOLLOW=true
            shift
            ;;
        -c|--container)
            CONTAINER="$2"
            shift 2
            ;;
        -p|--pattern)
            PATTERN="$2"
            shift 2
            ;;
        -o|--output)
            OUTPUT_FILE="$2"
            shift 2
            ;;
        --namespace)
            NAMESPACE="$2"
            shift 2
            ;;
        --no-color)
            NO_COLOR=true
            RED=""
            GREEN=""
            YELLOW=""
            BLUE=""
            NC=""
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

# If command is one of the service names, treat it as service
if [ -z "$SERVICE" ]; then
    for s in "${SERVICES[@]}"; do
        if [ "$s" = "$COMMAND" ]; then
            SERVICE=$COMMAND
            COMMAND="tail"
            break
        fi
    done
fi

# Default service if not specified
if [ -z "$SERVICE" ] && [ "$COMMAND" != "stats" ]; then
    log_error "Service not specified"
    show_usage
    exit 1
fi

# Validate service
if [ "$COMMAND" != "stats" ]; then
    validate_service "$SERVICE"
fi

# Check kubectl connection
if ! kubectl cluster-info &> /dev/null; then
    log_error "Cannot connect to Kubernetes cluster"
    exit 1
fi

# Execute command
case $COMMAND in
    tail)
        tail_logs "$SERVICE" "$LINES" "$SINCE" "$CONTAINER"
        ;;
    get)
        get_logs "$SERVICE" "$LINES" "$SINCE" "$FOLLOW" "$CONTAINER"
        ;;
    search)
        if [ -z "$PATTERN" ]; then
            log_error "Pattern not specified for search command"
            echo "Use -p or --pattern to specify search pattern"
            exit 1
        fi
        search_logs "$SERVICE" "$PATTERN" "$LINES" "$SINCE" "$CONTAINER"
        ;;
    export)
        if [ -z "$OUTPUT_FILE" ]; then
            OUTPUT_FILE="/tmp/service-logs-$(date +%Y%m%d-%H%M%S).txt"
            log_info "Output file not specified, using: $OUTPUT_FILE"
        fi
        export_logs "$SERVICE" "$OUTPUT_FILE" "$LINES" "$SINCE" "$CONTAINER"
        ;;
    errors)
        show_errors "$SERVICE" "$LINES" "$SINCE" "$CONTAINER"
        ;;
    stats)
        show_stats
        ;;
    all)
        SERVICE="all"
        tail_logs "$SERVICE" "$LINES" "$SINCE" "$CONTAINER"
        ;;
    *)
        log_error "Unknown command: $COMMAND"
        show_usage
        exit 1
        ;;
esac
