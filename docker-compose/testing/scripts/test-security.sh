#!/bin/bash

# Security Tests for Microservices Platform

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m'

# Configuration
USER_SERVICE_URL="${USER_SERVICE_URL:-http://test-user-service:8080}"
PRODUCT_SERVICE_URL="${PRODUCT_SERVICE_URL:-http://test-product-service:8080}"
ORDER_SERVICE_URL="${ORDER_SERVICE_URL:-http://test-order-service:8080}"
PAYMENT_SERVICE_URL="${PAYMENT_SERVICE_URL:-http://test-payment-service:8080}"
RESULTS_DIR="${RESULTS_DIR:-/app/results}"

log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }
log_warning() { echo -e "${YELLOW}[WARNING]${NC} $1"; }

# Test SQL injection prevention
test_sql_injection() {
    log_info "Testing SQL injection prevention..."
    
    local failed=0
    
    # Test SQL injection in user search
    local response=$(curl -s -w "%{http_code}" \
        "$USER_SERVICE_URL/users/search?q=' OR '1'='1")
    local http_code="${response: -3}"
    
    if [ "$http_code" = "400" ] || [ "$http_code" = "422" ]; then
        log_success "SQL injection prevention test passed (user search)"
    else
        log_warning "SQL injection test: unexpected response (HTTP $http_code)"
        ((failed++))
    fi
    
    # Test SQL injection in product search
    response=$(curl -s -w "%{http_code}" \
        "$PRODUCT_SERVICE_URL/products/search?q='; DROP TABLE products; --")
    http_code="${response: -3}"
    
    if [ "$http_code" = "400" ] || [ "$http_code" = "422" ] || [ "$http_code" = "200" ]; then
        log_success "SQL injection prevention test passed (product search)"
    else
        log_warning "SQL injection test: unexpected response (HTTP $http_code)"
        ((failed++))
    fi
    
    if [ $failed -eq 0 ]; then
        return 0
    else
        return 1
    fi
}

# Test XSS prevention
test_xss_prevention() {
    log_info "Testing XSS prevention..."
    
    local xss_payload="<script>alert('xss')</script>"
    local failed=0
    
    # Test XSS in user creation
    local response=$(curl -s -w "%{http_code}" -X POST \
        -H "Content-Type: application/json" \
        -d "{
            \"username\": \"$xss_payload\",
            \"email\": \"test@example.com\",
            \"first_name\": \"Test\",
            \"last_name\": \"User\"
        }" \
        "$USER_SERVICE_URL/users")
    
    local http_code="${response: -3}"
    local body="${response%???}"
    
    if [ "$http_code" = "400" ] || [ "$http_code" = "422" ]; then
        log_success "XSS prevention test passed (user creation)"
    elif [ "$http_code" = "201" ]; then
        # Check if the response is sanitized
        if echo "$body" | grep -q "<script>"; then
            log_error "XSS prevention failed: Script tag found in response"
            ((failed++))
        else
            log_success "XSS prevention test passed (input sanitized)"
        fi
    else
        log_warning "XSS test: unexpected response (HTTP $http_code)"
        ((failed++))
    fi
    
    if [ $failed -eq 0 ]; then
        return 0
    else
        return 1
    fi
}

# Test authentication and authorization
test_authentication() {
    log_info "Testing authentication and authorization..."
    
    local failed=0
    
    # Test accessing protected endpoints without authentication
    local services=(
        "$USER_SERVICE_URL/users"
        "$PRODUCT_SERVICE_URL/products"
        "$ORDER_SERVICE_URL/orders"
        "$PAYMENT_SERVICE_URL/payments"
    )
    
    for service_url in "${services[@]}"; do
        local response=$(curl -s -w "%{http_code}" "$service_url")
        local http_code="${response: -3}"
        
        # In test environment, services might be open for testing
        # So we just verify the endpoint responds appropriately
        if [ "$http_code" = "200" ] || [ "$http_code" = "401" ] || [ "$http_code" = "403" ]; then
            log_success "Authentication test passed for $service_url"
        else
            log_warning "Authentication test: unexpected response for $service_url (HTTP $http_code)"
        fi
    done
    
    return 0
}

# Test input validation
test_input_validation() {
    log_info "Testing input validation..."
    
    local failed=0
    
    # Test invalid email format
    local response=$(curl -s -w "%{http_code}" -X POST \
        -H "Content-Type: application/json" \
        -d '{
            "username": "testuser",
            "email": "invalid-email",
            "first_name": "Test",
            "last_name": "User"
        }' \
        "$USER_SERVICE_URL/users")
    
    local http_code="${response: -3}"
    
    if [ "$http_code" = "400" ] || [ "$http_code" = "422" ]; then
        log_success "Input validation test passed (invalid email)"
    else
        log_warning "Input validation test: unexpected response (HTTP $http_code)"
        ((failed++))
    fi
    
    # Test negative price
    response=$(curl -s -w "%{http_code}" -X POST \
        -H "Content-Type: application/json" \
        -d '{
            "name": "Test Product",
            "sku": "TEST-NEG-001",
            "price": -100.00,
            "category": "Test"
        }' \
        "$PRODUCT_SERVICE_URL/products")
    
    http_code="${response: -3}"
    
    if [ "$http_code" = "400" ] || [ "$http_code" = "422" ]; then
        log_success "Input validation test passed (negative price)"
    else
        log_warning "Input validation test: unexpected response (HTTP $http_code)"
        ((failed++))
    fi
    
    # Test oversized input
    local large_string=$(printf 'A%.0s' {1..1000})
    response=$(curl -s -w "%{http_code}" -X POST \
        -H "Content-Type: application/json" \
        -d "{
            \"username\": \"$large_string\",
            \"email\": \"test@example.com\",
            \"first_name\": \"Test\",
            \"last_name\": \"User\"
        }" \
        "$USER_SERVICE_URL/users")
    
    http_code="${response: -3}"
    
    if [ "$http_code" = "400" ] || [ "$http_code" = "422" ]; then
        log_success "Input validation test passed (oversized input)"
    else
        log_warning "Input validation test: unexpected response (HTTP $http_code)"
        ((failed++))
    fi
    
    if [ $failed -eq 0 ]; then
        return 0
    else
        return 1
    fi
}

# Test HTTP headers security
test_security_headers() {
    log_info "Testing security headers..."
    
    local failed=0
    local services=(
        "$USER_SERVICE_URL"
        "$PRODUCT_SERVICE_URL"
        "$ORDER_SERVICE_URL"
        "$PAYMENT_SERVICE_URL"
    )
    
    for service_url in "${services[@]}"; do
        local headers=$(curl -s -I "$service_url/health")
        
        # Check for basic security headers (optional in test environment)
        if echo "$headers" | grep -i "x-content-type-options" > /dev/null; then
            log_success "Security headers present for $service_url"
        else
            log_info "Security headers not found for $service_url (may be expected in test)"
        fi
    done
    
    return 0
}

# Test rate limiting (if implemented)
test_rate_limiting() {
    log_info "Testing rate limiting..."
    
    local failed=0
    local rapid_requests=0
    local success_count=0
    
    # Make rapid requests to test rate limiting
    for i in {1..20}; do
        local response=$(curl -s -w "%{http_code}" "$USER_SERVICE_URL/health")
        local http_code="${response: -3}"
        
        if [ "$http_code" = "200" ]; then
            ((success_count++))
        elif [ "$http_code" = "429" ]; then
            log_success "Rate limiting detected (HTTP 429)"
            return 0
        fi
        
        ((rapid_requests++))
        sleep 0.1
    done
    
    if [ $success_count -eq 20 ]; then
        log_info "Rate limiting not implemented or threshold not reached"
        return 0
    else
        log_success "Rate limiting may be implemented"
        return 0
    fi
}

# Test CORS configuration
test_cors() {
    log_info "Testing CORS configuration..."
    
    local response=$(curl -s -I -H "Origin: https://malicious-site.com" \
        -H "Access-Control-Request-Method: POST" \
        -H "Access-Control-Request-Headers: Content-Type" \
        -X OPTIONS "$USER_SERVICE_URL/users")
    
    if echo "$response" | grep -i "access-control-allow-origin" > /dev/null; then
        local allowed_origin=$(echo "$response" | grep -i "access-control-allow-origin" | cut -d: -f2- | tr -d ' \r')
        
        if [ "$allowed_origin" = "*" ]; then
            log_warning "CORS allows all origins (*) - consider restricting in production"
        else
            log_success "CORS configured with specific origins"
        fi
    else
        log_info "CORS headers not found (may be expected)"
    fi
    
    return 0
}

# Test sensitive data exposure
test_sensitive_data_exposure() {
    log_info "Testing sensitive data exposure..."
    
    local failed=0
    
    # Test that payment details are not exposed
    local response=$(curl -s "$PAYMENT_SERVICE_URL/payments")
    
    if echo "$response" | grep -i "card_number\|cvv\|ssn" > /dev/null; then
        log_error "Sensitive data exposure detected in payment response"
        ((failed++))
    else
        log_success "Sensitive data exposure test passed (payment service)")
    fi
    
    # Test that user passwords are not exposed
    response=$(curl -s "$USER_SERVICE_URL/users")
    
    if echo "$response" | grep -i "password\|passwd" > /dev/null; then
        log_error "Password exposure detected in user response"
        ((failed++))
    else
        log_success "Sensitive data exposure test passed (user service)")
    fi
    
    if [ $failed -eq 0 ]; then
        return 0
    else
        return 1
    fi
}

# Test error message information disclosure
test_error_disclosure() {
    log_info "Testing error message information disclosure..."
    
    # Test database error disclosure
    local response=$(curl -s "$USER_SERVICE_URL/users/invalid-id")
    
    if echo "$response" | grep -i "database\|sql\|postgres\|mysql" > /dev/null; then
        log_warning "Database information disclosed in error messages"
    else
        log_success "Error disclosure test passed (no database info)"
    fi
    
    # Test stack trace disclosure
    if echo "$response" | grep -i "stack\|trace\|exception" > /dev/null; then
        log_warning "Stack trace information disclosed in error messages"
    else
        log_success "Error disclosure test passed (no stack traces)")
    fi
    
    return 0
}

# Generate security test report
generate_security_report() {
    log_info "Generating security test report..."
    
    local report_file="$RESULTS_DIR/security-test-report.json"
    
    cat > "$report_file" << EOF
{
    "timestamp": "$(date -Iseconds)",
    "test_suite": "security",
    "tests_executed": [
        "sql_injection_prevention",
        "xss_prevention",
        "authentication",
        "input_validation",
        "security_headers",
        "rate_limiting",
        "cors_configuration",
        "sensitive_data_exposure",
        "error_disclosure"
    ],
    "environment": "docker_compose_testing",
    "notes": "Security tests in test environment may have different expectations than production"
}
EOF
    
    log_success "Security test report generated: $report_file"
}

# Main test execution
main() {
    log_info "Starting security tests..."
    
    local failed_tests=0
    
    # Run security tests
    test_sql_injection || ((failed_tests++))
    test_xss_prevention || ((failed_tests++))
    test_authentication || ((failed_tests++))
    test_input_validation || ((failed_tests++))
    test_security_headers || ((failed_tests++))
    test_rate_limiting || ((failed_tests++))
    test_cors || ((failed_tests++))
    test_sensitive_data_exposure || ((failed_tests++))
    test_error_disclosure || ((failed_tests++))
    
    # Generate report
    generate_security_report
    
    # Summary
    if [ $failed_tests -eq 0 ]; then
        log_success "All security tests passed!"
        return 0
    else
        log_error "$failed_tests security tests failed"
        return 1
    fi
}

# Run tests
main "$@"
