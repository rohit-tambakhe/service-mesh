# Utility Scripts

This directory contains utility scripts for managing the microservices platform. These scripts help with common operational tasks, debugging, and maintenance.

## Available Scripts

### 🏥 Health & Monitoring

#### `cluster-health-check.sh`
Comprehensive health check script for the entire platform.

**Usage:**
```bash
./cluster-health-check.sh [namespace]
```

**Features:**
- Cluster connectivity and node status
- Pod health and resource usage
- Service connectivity testing
- Istio service mesh health
- Monitoring stack verification
- Storage and network policy checks
- Detailed health summary

**Examples:**
```bash
# Check default microservices namespace
./cluster-health-check.sh

# Check specific namespace
./cluster-health-check.sh monitoring

# Check with detailed output
./cluster-health-check.sh microservices 2>&1 | tee health-report.txt
```

---

### 📋 Log Management

#### `service-logs.sh`
Advanced log management and analysis tool.

**Usage:**
```bash
./service-logs.sh [command] [service] [options]
```

**Commands:**
- `tail` - Follow logs in real-time
- `get` - Get recent logs
- `search` - Search logs for patterns
- `export` - Export logs to file
- `errors` - Show only error logs
- `stats` - Show log statistics
- `all` - Show logs from all services

**Examples:**
```bash
# Follow logs from user-service
./service-logs.sh tail user-service

# Get last 50 lines from product-service
./service-logs.sh get product-service -n 50

# Search for errors in order-service
./service-logs.sh search order-service -p "ERROR|WARN"

# Export all service logs
./service-logs.sh export all -o /tmp/service-logs.txt

# Show error logs only
./service-logs.sh errors payment-service

# Show log statistics
./service-logs.sh stats
```

---

### 🔌 Port Forwarding

#### `port-forward-manager.sh`
Manage port forwarding for easy local access to services.

**Usage:**
```bash
./port-forward-manager.sh [action] [service] [options]
```

**Actions:**
- `start` - Start port forwarding
- `stop` - Stop port forwarding
- `restart` - Restart port forwarding
- `status` - Show current status
- `list` - List available services
- `cleanup` - Clean up stale forwards

**Service Groups:**
- `microservices` - All microservices
- `monitoring` - Prometheus, Grafana, Jaeger
- `istio` - Istio control plane services
- `all` - All services

**Examples:**
```bash
# Start port forwarding for all services
./port-forward-manager.sh start all

# Start only monitoring services
./port-forward-manager.sh start monitoring

# Check status
./port-forward-manager.sh status

# Stop specific service
./port-forward-manager.sh stop user-service

# Clean up stale port forwards
./port-forward-manager.sh cleanup
```

**Default Port Mappings:**
- **Microservices:**
  - user-service: localhost:8080
  - product-service: localhost:8081
  - order-service: localhost:8082
  - payment-service: localhost:8083
  - notification-service: localhost:8084
  - load-balancer: localhost:8085
  - circuit-breaker: localhost:8086
  - service-discovery: localhost:8087

- **Monitoring:**
  - prometheus: localhost:9090
  - grafana: localhost:3000
  - jaeger: localhost:16686
  - kiali: localhost:20001

---

### 💾 Backup & Restore

#### `backup-restore.sh`
Comprehensive backup and restore solution for the platform.

**Usage:**
```bash
./backup-restore.sh [action] [type/file] [options]
```

**Backup Types:**
- `full` - Complete platform backup
- `configs` - Configuration only (ConfigMaps, Secrets)
- `data` - Data only (PVCs, databases)
- `apps` - Applications only (Deployments, Services)
- `monitoring` - Monitoring stack only
- `istio` - Istio service mesh only

**Examples:**
```bash
# Full backup with compression
./backup-restore.sh backup full --compress

# Backup only configurations
./backup-restore.sh backup configs --exclude-secrets

# Backup with persistent volumes
./backup-restore.sh backup full --include-pvs

# List available backups
./backup-restore.sh list

# Restore from backup
./backup-restore.sh restore /tmp/k8s-backups/backup-full-20231201-120000.tar.gz

# Cleanup old backups (older than 30 days)
./backup-restore.sh cleanup --retention 30
```

**Backup Contents:**
- Kubernetes resources (YAML manifests)
- ConfigMaps and Secrets
- Database dumps (PostgreSQL)
- Persistent Volume configurations
- Istio service mesh configurations
- Monitoring stack configurations

---

## Setup & Permissions

### Making Scripts Executable

```bash
# Make all scripts executable
chmod +x *.sh

# Or individually
chmod +x cluster-health-check.sh
chmod +x service-logs.sh
chmod +x port-forward-manager.sh
chmod +x backup-restore.sh
```

### Prerequisites

All scripts require:
- `kubectl` configured and connected to your cluster
- Appropriate RBAC permissions for the target namespaces
- Bash shell (version 4.0+)

Additional tools (optional but recommended):
- `yq` - For YAML processing in backup script
- `jq` - For JSON processing
- `curl` - For HTTP connectivity testing
- `bc` - For mathematical calculations in log stats

### Environment Variables

You can customize behavior using environment variables:

```bash
# Set default namespace
export NAMESPACE=my-microservices

# Set custom backup directory
export BACKUP_DIR=/home/user/k8s-backups

# Set monitoring namespace
export MONITORING_NAMESPACE=observability
```

## Integration with CI/CD

These scripts can be integrated into your CI/CD pipelines:

### Health Checks in Pipeline
```yaml
# GitHub Actions example
- name: Health Check
  run: |
    ./scripts/utilities/cluster-health-check.sh
    if [ $? -ne 0 ]; then
      echo "Health check failed"
      exit 1
    fi
```

### Automated Backups
```bash
# Cron job for daily backups
0 2 * * * /path/to/backup-restore.sh backup full --compress --retention 7
```

### Log Analysis
```bash
# Extract errors for analysis
./service-logs.sh errors all --since 1h > /tmp/recent-errors.log
```

## Troubleshooting

### Common Issues

1. **Permission Denied**
   ```bash
   chmod +x script-name.sh
   ```

2. **kubectl Connection Issues**
   ```bash
   kubectl cluster-info
   kubectl config current-context
   ```

3. **Port Already in Use**
   ```bash
   ./port-forward-manager.sh cleanup
   lsof -i :8080  # Check what's using the port
   ```

4. **Backup Failures**
   ```bash
   # Check disk space
   df -h
   
   # Check permissions
   ls -la $BACKUP_DIR
   ```

### Getting Help

Each script includes detailed help:
```bash
./script-name.sh --help
```

For complex issues:
1. Check the script logs and error messages
2. Verify kubectl connectivity and permissions
3. Ensure all prerequisites are installed
4. Check the troubleshooting guides in `../docs/troubleshooting/`

## Contributing

To add new utility scripts:

1. Follow the existing naming convention
2. Include comprehensive help text (`--help` option)
3. Use consistent color coding for output
4. Add error handling and validation
5. Update this README with usage examples

### Script Template

```bash
#!/bin/bash
set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Functions
log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
log_warning() { echo -e "${YELLOW}[WARNING]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

show_usage() {
    echo "Script description"
    echo "Usage: $0 [options]"
    # ... help text
}

# Main logic here
```
