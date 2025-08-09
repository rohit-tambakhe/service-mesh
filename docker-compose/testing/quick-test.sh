#!/bin/bash

# Quick Test Runner for Docker Compose Testing Environment
# Usage: ./quick-test.sh [test-type]

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m'

log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }
log_warning() { echo -e "${YELLOW}[WARNING]${NC} $1"; }

show_usage() {
    echo "Quick Test Runner for Microservices Platform"
    echo ""
    echo "Usage: $0 [test-type]"
    echo ""
    echo "Test Types:"
    echo "  all          Run all tests (default)"
    echo "  health       Run health checks only"
    echo "  integration  Run integration tests"
    echo "  e2e          Run end-to-end tests"
    echo "  performance  Run performance tests"
    echo "  security     Run security tests"
    echo "  cleanup      Clean up test environment"
    echo ""
    echo "Examples:"
    echo "  $0                    # Run all tests"
    echo "  $0 health            # Run health checks"
    echo "  $0 integration       # Run integration tests"
    echo "  $0 cleanup           # Clean up environment"
}

# Check if Docker Compose is available
check_prerequisites() {
    if ! command -v docker-compose &> /dev/null; then
        log_error "docker-compose is not installed or not in PATH"
        exit 1
    fi
    
    if ! docker info &> /dev/null; then
        log_error "Docker is not running"
        exit 1
    fi
    
    log_success "Prerequisites check passed"
}

# Start test environment
start_environment() {
    log_info "Starting test environment..."
    
    # Start infrastructure first
    docker-compose -f docker-compose.test.yml up -d test-postgres test-redis test-rabbitmq mailhog
    
    # Wait for infrastructure to be ready
    log_info "Waiting for infrastructure to be ready..."
    sleep 10
    
    # Start services
    docker-compose -f docker-compose.test.yml up -d \
        test-user-service \
        test-product-service \
        test-order-service \
        test-payment-service \
        test-notification-service \
        test-service-discovery \
        test-circuit-breaker \
        test-load-balancer
    
    # Wait for services to be ready
    log_info "Waiting for services to be ready..."
    sleep 20
    
    log_success "Test environment started"
}

# Run health checks
run_health_checks() {
    log_info "Running health checks..."
    
    docker-compose -f docker-compose.test.yml run --rm test-runner bash -c "
        ./scripts/run-tests.sh 2>&1 | grep -E 'Health|SUCCESS|ERROR|WARNING' || true
    "
    
    return $?
}

# Run integration tests
run_integration_tests() {
    log_info "Running integration tests..."
    
    docker-compose -f docker-compose.test.yml run --rm test-runner ./scripts/test-user-service.sh
    docker-compose -f docker-compose.test.yml run --rm test-runner ./scripts/test-e2e-flows.sh
    
    return $?
}

# Run end-to-end tests
run_e2e_tests() {
    log_info "Running end-to-end tests..."
    
    docker-compose -f docker-compose.test.yml run --rm test-runner ./scripts/test-e2e-flows.sh
    
    return $?
}

# Run performance tests
run_performance_tests() {
    log_info "Running performance tests..."
    
    docker-compose -f docker-compose.test.yml run --rm k6-performance
    
    return $?
}

# Run security tests
run_security_tests() {
    log_info "Running security tests..."
    
    docker-compose -f docker-compose.test.yml run --rm test-runner ./scripts/test-security.sh
    
    return $?
}

# Run all tests
run_all_tests() {
    log_info "Running comprehensive test suite..."
    
    docker-compose -f docker-compose.test.yml run --rm test-runner ./scripts/run-tests.sh
    
    return $?
}

# Clean up environment
cleanup_environment() {
    log_info "Cleaning up test environment..."
    
    docker-compose -f docker-compose.test.yml down -v
    docker-compose -f docker-compose.test.yml rm -f
    
    # Clean up any dangling volumes
    docker volume prune -f
    
    log_success "Test environment cleaned up"
}

# Show test results
show_results() {
    log_info "Test execution completed"
    
    # Try to show results if available
    if docker-compose -f docker-compose.test.yml ps test-runner &> /dev/null; then
        log_info "Collecting test results..."
        
        # Copy results from container if it exists
        docker-compose -f docker-compose.test.yml run --rm test-runner bash -c "
            if [ -d /app/results ]; then
                echo '=== Test Results ==='
                ls -la /app/results/
                echo ''
                if [ -f /app/results/test-run.log ]; then
                    echo '=== Last 20 lines of test log ==='
                    tail -20 /app/results/test-run.log
                fi
            fi
        " 2>/dev/null || log_info "No test results container found"
    fi
}

# Main execution
main() {
    local test_type="${1:-all}"
    
    case "$test_type" in
        -h|--help)
            show_usage
            exit 0
            ;;
        cleanup)
            cleanup_environment
            exit 0
            ;;
        *)
            ;;
    esac
    
    log_info "Starting quick test execution: $test_type"
    
    # Check prerequisites
    check_prerequisites
    
    # Start environment
    start_environment
    
    # Trap cleanup on exit
    trap cleanup_environment EXIT
    
    local exit_code=0
    
    # Run requested tests
    case "$test_type" in
        health)
            run_health_checks || exit_code=$?
            ;;
        integration)
            run_integration_tests || exit_code=$?
            ;;
        e2e)
            run_e2e_tests || exit_code=$?
            ;;
        performance)
            run_performance_tests || exit_code=$?
            ;;
        security)
            run_security_tests || exit_code=$?
            ;;
        all)
            run_all_tests || exit_code=$?
            ;;
        *)
            log_error "Unknown test type: $test_type"
            show_usage
            exit 1
            ;;
    esac
    
    # Show results
    show_results
    
    # Final status
    if [ $exit_code -eq 0 ]; then
        log_success "Tests completed successfully!"
    else
        log_error "Some tests failed (exit code: $exit_code)"
    fi
    
    exit $exit_code
}

# Run main function
main "$@"
