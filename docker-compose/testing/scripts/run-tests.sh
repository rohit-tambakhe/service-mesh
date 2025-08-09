#!/bin/bash

# Comprehensive Test Runner Script
# Runs all types of tests in the correct order

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuration
RESULTS_DIR="/app/results"
LOG_FILE="$RESULTS_DIR/test-run.log"
TIMESTAMP=$(date +%Y%m%d-%H%M%S)

# Create results directory
mkdir -p "$RESULTS_DIR"

# Functions
log_info() {
    echo -e "${BLUE}[INFO]${NC} $1" | tee -a "$LOG_FILE"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1" | tee -a "$LOG_FILE"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1" | tee -a "$LOG_FILE"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1" | tee -a "$LOG_FILE"
}

# Wait for services to be ready
wait_for_services() {
    log_info "Waiting for services to be ready..."
    
    local services=(
        "$USER_SERVICE_URL/health"
        "$PRODUCT_SERVICE_URL/health"
        "$ORDER_SERVICE_URL/health"
        "$PAYMENT_SERVICE_URL/health"
        "$NOTIFICATION_SERVICE_URL/health"
        "$SERVICE_DISCOVERY_URL/health"
        "$CIRCUIT_BREAKER_URL/health"
        "$LOAD_BALANCER_URL/health"
    )
    
    local max_attempts=60
    local attempt=1
    
    for service in "${services[@]}"; do
        log_info "Checking $service..."
        
        while [ $attempt -le $max_attempts ]; do
            if curl -f -s "$service" > /dev/null 2>&1; then
                log_success "Service $service is ready"
                break
            fi
            
            if [ $attempt -eq $max_attempts ]; then
                log_error "Service $service failed to become ready after $max_attempts attempts"
                return 1
            fi
            
            log_info "Attempt $attempt/$max_attempts: Service $service not ready, waiting..."
            sleep 5
            ((attempt++))
        done
        
        attempt=1
    done
    
    log_success "All services are ready!"
}

# Database connectivity test
test_database_connectivity() {
    log_info "Testing database connectivity..."
    
    if psql "$TEST_DATABASE_URL" -c "SELECT 1;" > /dev/null 2>&1; then
        log_success "Database connectivity test passed"
        return 0
    else
        log_error "Database connectivity test failed"
        return 1
    fi
}

# Health check tests
run_health_checks() {
    log_info "Running health check tests..."
    
    local services=(
        "user-service:$USER_SERVICE_URL"
        "product-service:$PRODUCT_SERVICE_URL"
        "order-service:$ORDER_SERVICE_URL"
        "payment-service:$PAYMENT_SERVICE_URL"
        "notification-service:$NOTIFICATION_SERVICE_URL"
        "service-discovery:$SERVICE_DISCOVERY_URL"
        "circuit-breaker:$CIRCUIT_BREAKER_URL"
        "load-balancer:$LOAD_BALANCER_URL"
    )
    
    local failed=0
    
    for service in "${services[@]}"; do
        local name=$(echo "$service" | cut -d: -f1)
        local url=$(echo "$service" | cut -d: -f2,3)
        
        log_info "Health check: $name"
        
        local response=$(curl -s -w "%{http_code}" "$url/health")
        local http_code="${response: -3}"
        
        if [ "$http_code" = "200" ]; then
            log_success "Health check passed: $name"
        else
            log_error "Health check failed: $name (HTTP $http_code)"
            ((failed++))
        fi
    done
    
    if [ $failed -eq 0 ]; then
        log_success "All health checks passed"
        return 0
    else
        log_error "$failed health checks failed"
        return 1
    fi
}

# Unit tests
run_unit_tests() {
    log_info "Running unit tests..."
    
    if [ -f "/app/test-runner" ]; then
        if /app/test-runner unit > "$RESULTS_DIR/unit-tests.log" 2>&1; then
            log_success "Unit tests passed"
            return 0
        else
            log_error "Unit tests failed"
            cat "$RESULTS_DIR/unit-tests.log"
            return 1
        fi
    else
        log_warning "Unit test runner not found, skipping unit tests"
        return 0
    fi
}

# Integration tests
run_integration_tests() {
    log_info "Running integration tests..."
    
    # User service integration tests
    log_info "Testing user service integration..."
    if ! ./scripts/test-user-service.sh; then
        log_error "User service integration tests failed"
        return 1
    fi
    
    # Product service integration tests
    log_info "Testing product service integration..."
    if ! ./scripts/test-product-service.sh; then
        log_error "Product service integration tests failed"
        return 1
    fi
    
    # Order service integration tests
    log_info "Testing order service integration..."
    if ! ./scripts/test-order-service.sh; then
        log_error "Order service integration tests failed"
        return 1
    fi
    
    # Payment service integration tests
    log_info "Testing payment service integration..."
    if ! ./scripts/test-payment-service.sh; then
        log_error "Payment service integration tests failed"
        return 1
    fi
    
    # Notification service integration tests
    log_info "Testing notification service integration..."
    if ! ./scripts/test-notification-service.sh; then
        log_error "Notification service integration tests failed"
        return 1
    fi
    
    # Platform services integration tests
    log_info "Testing platform services integration..."
    if ! ./scripts/test-platform-services.sh; then
        log_error "Platform services integration tests failed"
        return 1
    fi
    
    log_success "All integration tests passed"
    return 0
}

# End-to-end tests
run_e2e_tests() {
    log_info "Running end-to-end tests..."
    
    if ! ./scripts/test-e2e-flows.sh; then
        log_error "End-to-end tests failed"
        return 1
    fi
    
    log_success "End-to-end tests passed"
    return 0
}

# Performance tests
run_performance_tests() {
    log_info "Running performance tests..."
    
    if command -v k6 &> /dev/null; then
        if k6 run /app/tests/performance/load-test.js \
           --env BASE_URL="$USER_SERVICE_URL" \
           --out json="$RESULTS_DIR/performance-results.json"; then
            log_success "Performance tests completed"
            return 0
        else
            log_error "Performance tests failed"
            return 1
        fi
    else
        log_warning "k6 not available, skipping performance tests"
        return 0
    fi
}

# Security tests
run_security_tests() {
    log_info "Running security tests..."
    
    if ! ./scripts/test-security.sh; then
        log_error "Security tests failed"
        return 1
    fi
    
    log_success "Security tests passed"
    return 0
}

# Generate test report
generate_report() {
    log_info "Generating test report..."
    
    local report_file="$RESULTS_DIR/test-report-$TIMESTAMP.html"
    
    cat > "$report_file" << EOF
<!DOCTYPE html>
<html>
<head>
    <title>Test Report - $TIMESTAMP</title>
    <style>
        body { font-family: Arial, sans-serif; margin: 40px; }
        .header { background: #f4f4f4; padding: 20px; border-radius: 5px; }
        .success { color: green; }
        .error { color: red; }
        .warning { color: orange; }
        .section { margin: 20px 0; padding: 15px; border-left: 4px solid #ddd; }
        pre { background: #f8f8f8; padding: 10px; border-radius: 3px; overflow-x: auto; }
    </style>
</head>
<body>
    <div class="header">
        <h1>Microservices Platform Test Report</h1>
        <p><strong>Timestamp:</strong> $TIMESTAMP</p>
        <p><strong>Environment:</strong> Docker Compose Testing</p>
    </div>
    
    <div class="section">
        <h2>Test Summary</h2>
        <p>Test execution completed. Check individual test logs for detailed results.</p>
    </div>
    
    <div class="section">
        <h2>Test Logs</h2>
        <pre>$(cat "$LOG_FILE")</pre>
    </div>
    
    <div class="section">
        <h2>Service Health Status</h2>
        <p>All services were verified to be healthy before test execution.</p>
    </div>
</body>
</html>
EOF
    
    log_success "Test report generated: $report_file"
}

# Cleanup function
cleanup() {
    log_info "Cleaning up test environment..."
    
    # Clean up test data if needed
    if [ -n "$TEST_DATABASE_URL" ]; then
        psql "$TEST_DATABASE_URL" -c "
            DELETE FROM notifications WHERE user_id > 100;
            DELETE FROM payments WHERE user_id > 100;
            DELETE FROM order_items WHERE order_id IN (SELECT id FROM orders WHERE user_id > 100);
            DELETE FROM orders WHERE user_id > 100;
            DELETE FROM users WHERE id > 100;
            DELETE FROM products WHERE id > 100;
        " 2>/dev/null || true
    fi
    
    log_success "Cleanup completed"
}

# Main test execution
main() {
    log_info "Starting comprehensive test suite..."
    log_info "Timestamp: $TIMESTAMP"
    
    # Trap cleanup on exit
    trap cleanup EXIT
    
    local failed_tests=0
    
    # Pre-flight checks
    if ! wait_for_services; then
        log_error "Services are not ready, aborting tests"
        exit 1
    fi
    
    if ! test_database_connectivity; then
        log_error "Database connectivity failed, aborting tests"
        exit 1
    fi
    
    # Run health checks
    if ! run_health_checks; then
        log_error "Health checks failed"
        ((failed_tests++))
    fi
    
    # Run unit tests
    if ! run_unit_tests; then
        log_error "Unit tests failed"
        ((failed_tests++))
    fi
    
    # Run integration tests
    if ! run_integration_tests; then
        log_error "Integration tests failed"
        ((failed_tests++))
    fi
    
    # Run end-to-end tests
    if ! run_e2e_tests; then
        log_error "End-to-end tests failed"
        ((failed_tests++))
    fi
    
    # Run performance tests
    if ! run_performance_tests; then
        log_warning "Performance tests had issues"
    fi
    
    # Run security tests
    if ! run_security_tests; then
        log_error "Security tests failed"
        ((failed_tests++))
    fi
    
    # Generate report
    generate_report
    
    # Summary
    if [ $failed_tests -eq 0 ]; then
        log_success "All tests passed successfully!"
        exit 0
    else
        log_error "$failed_tests test suites failed"
        exit 1
    fi
}

# Run main function
main "$@"
