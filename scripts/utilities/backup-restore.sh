#!/bin/bash

# Backup and Restore Script for Microservices Platform
# Usage: ./backup-restore.sh [action] [options]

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
BACKUP_DIR="/tmp/k8s-backups"
TIMESTAMP=$(date +%Y%m%d-%H%M%S)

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
    echo "Backup and Restore Script for Microservices Platform"
    echo ""
    echo "Usage: $0 [action] [options]"
    echo ""
    echo "Actions:"
    echo "  backup [type]       Create backup (default: full)"
    echo "  restore [file]      Restore from backup file"
    echo "  list                List available backups"
    echo "  cleanup             Clean old backups"
    echo ""
    echo "Backup Types:"
    echo "  full               Complete platform backup (default)"
    echo "  configs            Configuration only (ConfigMaps, Secrets)"
    echo "  data               Data only (PVCs, databases)"
    echo "  apps               Applications only (Deployments, Services)"
    echo "  monitoring         Monitoring stack only"
    echo "  istio              Istio service mesh only"
    echo ""
    echo "Options:"
    echo "  --namespace NS      Kubernetes namespace (default: $NAMESPACE)"
    echo "  --backup-dir DIR    Backup directory (default: $BACKUP_DIR)"
    echo "  --include-pvs       Include Persistent Volumes in backup"
    echo "  --exclude-secrets   Exclude secrets from backup"
    echo "  --compress          Compress backup files"
    echo "  --retention DAYS    Retention period for cleanup (default: 7)"
    echo "  -h, --help          Show this help message"
    echo ""
    echo "Examples:"
    echo "  $0 backup full --compress"
    echo "  $0 backup configs --exclude-secrets"
    echo "  $0 restore /tmp/k8s-backups/backup-20231201-120000.tar.gz"
    echo "  $0 list"
    echo "  $0 cleanup --retention 30"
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
    
    if ! command -v yq &> /dev/null; then
        log_warning "yq is not installed. YAML processing will be limited"
    fi
}

create_backup_dir() {
    local backup_name=$1
    local backup_path="$BACKUP_DIR/$backup_name"
    
    mkdir -p "$backup_path"
    echo "$backup_path"
}

backup_namespace_resources() {
    local namespace=$1
    local backup_path=$2
    local resource_types=$3
    
    log_info "Backing up resources from namespace: $namespace"
    
    local ns_dir="$backup_path/namespaces/$namespace"
    mkdir -p "$ns_dir"
    
    # Backup namespace definition
    kubectl get namespace "$namespace" -o yaml > "$ns_dir/namespace.yaml" 2>/dev/null || true
    
    # Backup specified resource types
    for resource_type in $resource_types; do
        log_info "Backing up $resource_type from $namespace..."
        
        local resources=$(kubectl get "$resource_type" -n "$namespace" -o name 2>/dev/null || true)
        if [ ! -z "$resources" ]; then
            mkdir -p "$ns_dir/$resource_type"
            
            echo "$resources" | while read -r resource; do
                local resource_name=$(echo "$resource" | cut -d'/' -f2)
                kubectl get "$resource" -n "$namespace" -o yaml > "$ns_dir/$resource_type/$resource_name.yaml" 2>/dev/null || true
            done
            
            log_success "Backed up $resource_type from $namespace"
        else
            log_warning "No $resource_type found in $namespace"
        fi
    done
}

backup_persistent_volumes() {
    local backup_path=$1
    
    log_info "Backing up Persistent Volumes..."
    
    local pv_dir="$backup_path/persistent-volumes"
    mkdir -p "$pv_dir"
    
    # Backup PVs
    kubectl get pv -o yaml > "$pv_dir/persistent-volumes.yaml" 2>/dev/null || true
    
    # Backup PVCs for each namespace
    for ns in $NAMESPACE $MONITORING_NAMESPACE; do
        local pvcs=$(kubectl get pvc -n "$ns" -o name 2>/dev/null || true)
        if [ ! -z "$pvcs" ]; then
            mkdir -p "$pv_dir/$ns"
            kubectl get pvc -n "$ns" -o yaml > "$pv_dir/$ns/persistent-volume-claims.yaml" 2>/dev/null || true
        fi
    done
    
    log_success "Persistent Volumes backup completed"
}

backup_cluster_resources() {
    local backup_path=$1
    
    log_info "Backing up cluster-wide resources..."
    
    local cluster_dir="$backup_path/cluster"
    mkdir -p "$cluster_dir"
    
    # Cluster roles and bindings
    kubectl get clusterroles -o yaml > "$cluster_dir/clusterroles.yaml" 2>/dev/null || true
    kubectl get clusterrolebindings -o yaml > "$cluster_dir/clusterrolebindings.yaml" 2>/dev/null || true
    
    # Storage classes
    kubectl get storageclass -o yaml > "$cluster_dir/storageclasses.yaml" 2>/dev/null || true
    
    # Custom Resource Definitions
    kubectl get crd -o yaml > "$cluster_dir/crds.yaml" 2>/dev/null || true
    
    # Network policies (if any cluster-wide)
    kubectl get networkpolicy --all-namespaces -o yaml > "$cluster_dir/networkpolicies.yaml" 2>/dev/null || true
    
    log_success "Cluster resources backup completed"
}

backup_database_data() {
    local backup_path=$1
    
    log_info "Backing up database data..."
    
    local db_dir="$backup_path/databases"
    mkdir -p "$db_dir"
    
    # Find PostgreSQL pods
    local postgres_pods=$(kubectl get pods -n "$NAMESPACE" -l app=postgresql -o name 2>/dev/null || true)
    
    if [ ! -z "$postgres_pods" ]; then
        echo "$postgres_pods" | while read -r pod; do
            local pod_name=$(echo "$pod" | cut -d'/' -f2)
            log_info "Backing up database from $pod_name..."
            
            # Backup each database
            local databases=("userdb" "productdb" "orderdb" "paymentdb" "notificationdb")
            
            for db in "${databases[@]}"; do
                log_info "Backing up database: $db"
                kubectl exec "$pod_name" -n "$NAMESPACE" -- pg_dump -U postgres "$db" > "$db_dir/${db}-${pod_name}.sql" 2>/dev/null || true
            done
        done
        
        log_success "Database backup completed"
    else
        log_warning "No PostgreSQL pods found for database backup"
    fi
}

backup_configs() {
    local backup_path=$1
    local exclude_secrets=${2:-false}
    
    log_info "Backing up configurations..."
    
    local config_resources="configmaps"
    if [ "$exclude_secrets" = "false" ]; then
        config_resources="$config_resources secrets"
    fi
    
    # Backup from main namespaces
    backup_namespace_resources "$NAMESPACE" "$backup_path" "$config_resources"
    backup_namespace_resources "$MONITORING_NAMESPACE" "$backup_path" "$config_resources"
    backup_namespace_resources "$ISTIO_NAMESPACE" "$backup_path" "$config_resources"
    
    log_success "Configuration backup completed"
}

backup_applications() {
    local backup_path=$1
    
    log_info "Backing up applications..."
    
    local app_resources="deployments services ingresses serviceaccounts"
    
    backup_namespace_resources "$NAMESPACE" "$backup_path" "$app_resources"
    
    log_success "Application backup completed"
}

backup_monitoring() {
    local backup_path=$1
    
    log_info "Backing up monitoring stack..."
    
    local monitoring_resources="deployments services configmaps secrets serviceaccounts servicemonitors prometheusrules"
    
    backup_namespace_resources "$MONITORING_NAMESPACE" "$backup_path" "$monitoring_resources"
    
    log_success "Monitoring stack backup completed"
}

backup_istio() {
    local backup_path=$1
    
    log_info "Backing up Istio service mesh..."
    
    local istio_resources="deployments services configmaps secrets gateways virtualservices destinationrules peerauthentications authorizationpolicies"
    
    backup_namespace_resources "$ISTIO_NAMESPACE" "$backup_path" "$istio_resources"
    
    # Also backup Istio resources from application namespace
    backup_namespace_resources "$NAMESPACE" "$backup_path" "gateways virtualservices destinationrules peerauthentications authorizationpolicies"
    
    log_success "Istio service mesh backup completed"
}

create_backup_metadata() {
    local backup_path=$1
    local backup_type=$2
    
    local metadata_file="$backup_path/backup-metadata.yaml"
    
    cat > "$metadata_file" << EOF
apiVersion: v1
kind: ConfigMap
metadata:
  name: backup-metadata
  namespace: default
data:
  timestamp: "$TIMESTAMP"
  backup-type: "$backup_type"
  kubernetes-version: "$(kubectl version --client -o json | jq -r '.clientVersion.gitVersion' 2>/dev/null || echo 'unknown')"
  cluster-info: "$(kubectl cluster-info | head -1 || echo 'unknown')"
  namespaces: "$NAMESPACE,$MONITORING_NAMESPACE,$ISTIO_NAMESPACE"
  created-by: "backup-restore.sh"
EOF
    
    log_success "Backup metadata created"
}

compress_backup() {
    local backup_path=$1
    local backup_name=$(basename "$backup_path")
    
    log_info "Compressing backup..."
    
    cd "$(dirname "$backup_path")"
    tar -czf "${backup_name}.tar.gz" "$backup_name"
    
    if [ $? -eq 0 ]; then
        rm -rf "$backup_path"
        log_success "Backup compressed: ${backup_path}.tar.gz"
        echo "${backup_path}.tar.gz"
    else
        log_error "Failed to compress backup"
        echo "$backup_path"
    fi
}

perform_backup() {
    local backup_type=$1
    local include_pvs=$2
    local exclude_secrets=$3
    local compress=$4
    
    local backup_name="backup-${backup_type}-$TIMESTAMP"
    local backup_path=$(create_backup_dir "$backup_name")
    
    log_info "Starting $backup_type backup to: $backup_path"
    
    case $backup_type in
        "full")
            backup_configs "$backup_path" "$exclude_secrets"
            backup_applications "$backup_path"
            backup_monitoring "$backup_path"
            backup_istio "$backup_path"
            backup_cluster_resources "$backup_path"
            if [ "$include_pvs" = "true" ]; then
                backup_persistent_volumes "$backup_path"
            fi
            backup_database_data "$backup_path"
            ;;
        "configs")
            backup_configs "$backup_path" "$exclude_secrets"
            ;;
        "data")
            backup_persistent_volumes "$backup_path"
            backup_database_data "$backup_path"
            ;;
        "apps")
            backup_applications "$backup_path"
            ;;
        "monitoring")
            backup_monitoring "$backup_path"
            ;;
        "istio")
            backup_istio "$backup_path"
            ;;
        *)
            log_error "Unknown backup type: $backup_type"
            exit 1
            ;;
    esac
    
    create_backup_metadata "$backup_path" "$backup_type"
    
    if [ "$compress" = "true" ]; then
        backup_path=$(compress_backup "$backup_path")
    fi
    
    log_success "Backup completed: $backup_path"
    log_info "Backup size: $(du -sh "$backup_path" | cut -f1)"
}

restore_from_backup() {
    local backup_file=$1
    
    if [ ! -f "$backup_file" ]; then
        log_error "Backup file not found: $backup_file"
        exit 1
    fi
    
    log_info "Starting restore from: $backup_file"
    
    local restore_dir="/tmp/restore-$TIMESTAMP"
    mkdir -p "$restore_dir"
    
    # Extract if compressed
    if [[ "$backup_file" == *.tar.gz ]]; then
        log_info "Extracting compressed backup..."
        tar -xzf "$backup_file" -C "$restore_dir"
        backup_file="$restore_dir/$(ls "$restore_dir")"
    else
        backup_file="$backup_file"
    fi
    
    # Read backup metadata
    local metadata_file="$backup_file/backup-metadata.yaml"
    if [ -f "$metadata_file" ]; then
        log_info "Backup metadata:"
        cat "$metadata_file" | grep -E "(timestamp|backup-type|kubernetes-version)" | sed 's/^/  /'
        echo ""
    fi
    
    # Confirm restore
    log_warning "This will restore resources to the current cluster!"
    read -p "Are you sure you want to continue? (y/N): " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        log_info "Restore cancelled"
        exit 0
    fi
    
    # Restore namespaces first
    log_info "Restoring namespaces..."
    find "$backup_file/namespaces" -name "namespace.yaml" -exec kubectl apply -f {} \; 2>/dev/null || true
    
    # Restore cluster resources
    if [ -d "$backup_file/cluster" ]; then
        log_info "Restoring cluster resources..."
        kubectl apply -f "$backup_file/cluster/" 2>/dev/null || true
    fi
    
    # Restore namespace resources
    for namespace_dir in "$backup_file/namespaces"/*; do
        if [ -d "$namespace_dir" ]; then
            local namespace=$(basename "$namespace_dir")
            log_info "Restoring resources for namespace: $namespace"
            
            # Apply resources in order
            for resource_dir in "$namespace_dir"/*; do
                if [ -d "$resource_dir" ] && [ "$(basename "$resource_dir")" != "namespace.yaml" ]; then
                    log_info "Restoring $(basename "$resource_dir") in $namespace..."
                    kubectl apply -f "$resource_dir/" -n "$namespace" 2>/dev/null || true
                fi
            done
        fi
    done
    
    # Restore databases if available
    if [ -d "$backup_file/databases" ]; then
        log_info "Database restore requires manual intervention"
        log_info "Database backups are available in: $backup_file/databases"
        log_info "Use the following commands to restore:"
        
        for sql_file in "$backup_file/databases"/*.sql; do
            if [ -f "$sql_file" ]; then
                local db_name=$(basename "$sql_file" .sql | cut -d'-' -f1)
                echo "  kubectl exec <postgres-pod> -n $NAMESPACE -- psql -U postgres -d $db_name < $sql_file"
            fi
        done
    fi
    
    # Cleanup
    rm -rf "$restore_dir"
    
    log_success "Restore completed!"
    log_info "Please verify that all resources are working correctly"
}

list_backups() {
    log_info "Available backups in $BACKUP_DIR:"
    echo ""
    
    if [ ! -d "$BACKUP_DIR" ]; then
        log_warning "Backup directory does not exist: $BACKUP_DIR"
        return 0
    fi
    
    local backups=$(find "$BACKUP_DIR" -name "backup-*" -type d -o -name "backup-*.tar.gz" -type f | sort)
    
    if [ -z "$backups" ]; then
        log_info "No backups found"
        return 0
    fi
    
    printf "%-40s %-15s %-10s %s\n" "BACKUP" "TYPE" "SIZE" "DATE"
    echo "--------------------------------------------------------------------------------"
    
    echo "$backups" | while read -r backup; do
        local backup_name=$(basename "$backup")
        local backup_type="unknown"
        local backup_date="unknown"
        local backup_size="unknown"
        
        # Extract type from filename
        if [[ "$backup_name" =~ backup-([^-]+)- ]]; then
            backup_type="${BASH_REMATCH[1]}"
        fi
        
        # Extract date from filename
        if [[ "$backup_name" =~ ([0-9]{8}-[0-9]{6}) ]]; then
            backup_date="${BASH_REMATCH[1]}"
        fi
        
        # Get size
        backup_size=$(du -sh "$backup" 2>/dev/null | cut -f1 || echo "unknown")
        
        printf "%-40s %-15s %-10s %s\n" "$backup_name" "$backup_type" "$backup_size" "$backup_date"
    done
}

cleanup_backups() {
    local retention_days=$1
    
    log_info "Cleaning up backups older than $retention_days days..."
    
    if [ ! -d "$BACKUP_DIR" ]; then
        log_warning "Backup directory does not exist: $BACKUP_DIR"
        return 0
    fi
    
    local deleted=0
    local old_backups=$(find "$BACKUP_DIR" -name "backup-*" \( -type d -o -name "*.tar.gz" \) -mtime +$retention_days)
    
    if [ -z "$old_backups" ]; then
        log_info "No old backups to clean up"
        return 0
    fi
    
    echo "$old_backups" | while read -r backup; do
        log_info "Removing old backup: $(basename "$backup")"
        rm -rf "$backup"
        deleted=$((deleted + 1))
    done
    
    log_success "Cleaned up $deleted old backups"
}

# Parse command line arguments
ACTION=""
BACKUP_TYPE="full"
BACKUP_FILE=""
INCLUDE_PVS=false
EXCLUDE_SECRETS=false
COMPRESS=false
RETENTION_DAYS=7

while [[ $# -gt 0 ]]; do
    case $1 in
        backup|restore|list|cleanup)
            ACTION=$1
            shift
            ;;
        full|configs|data|apps|monitoring|istio)
            if [ "$ACTION" = "backup" ]; then
                BACKUP_TYPE=$1
            else
                BACKUP_FILE=$1
            fi
            shift
            ;;
        --namespace)
            NAMESPACE="$2"
            shift 2
            ;;
        --backup-dir)
            BACKUP_DIR="$2"
            shift 2
            ;;
        --include-pvs)
            INCLUDE_PVS=true
            shift
            ;;
        --exclude-secrets)
            EXCLUDE_SECRETS=true
            shift
            ;;
        --compress)
            COMPRESS=true
            shift
            ;;
        --retention)
            RETENTION_DAYS="$2"
            shift 2
            ;;
        -h|--help)
            show_usage
            exit 0
            ;;
        *)
            if [ "$ACTION" = "restore" ] && [ -z "$BACKUP_FILE" ]; then
                BACKUP_FILE=$1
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
    show_usage
    exit 1
fi

# Check prerequisites
check_prerequisites

# Execute action
case $ACTION in
    backup)
        perform_backup "$BACKUP_TYPE" "$INCLUDE_PVS" "$EXCLUDE_SECRETS" "$COMPRESS"
        ;;
    restore)
        if [ -z "$BACKUP_FILE" ]; then
            log_error "Backup file not specified"
            show_usage
            exit 1
        fi
        restore_from_backup "$BACKUP_FILE"
        ;;
    list)
        list_backups
        ;;
    cleanup)
        cleanup_backups "$RETENTION_DAYS"
        ;;
    *)
        log_error "Unknown action: $ACTION"
        show_usage
        exit 1
        ;;
esac
