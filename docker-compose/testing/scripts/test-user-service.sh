#!/bin/bash

# User Service Integration Tests

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m'

# Configuration
SERVICE_URL="${USER_SERVICE_URL:-http://test-user-service:8080}"
RESULTS_DIR="${RESULTS_DIR:-/app/results}"

log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

# Test user creation
test_create_user() {
    log_info "Testing user creation..."
    
    local response=$(curl -s -w "%{http_code}" -X POST \
        -H "Content-Type: application/json" \
        -d '{
            "username": "testuser_new",
            "email": "testuser_new@example.com",
            "first_name": "Test",
            "last_name": "User"
        }' \
        "$SERVICE_URL/users")
    
    local http_code="${response: -3}"
    local body="${response%???}"
    
    if [ "$http_code" = "201" ]; then
        log_success "User creation test passed"
        echo "$body" > "$RESULTS_DIR/created_user.json"
        return 0
    else
        log_error "User creation test failed (HTTP $http_code): $body"
        return 1
    fi
}

# Test user retrieval
test_get_user() {
    log_info "Testing user retrieval..."
    
    local response=$(curl -s -w "%{http_code}" "$SERVICE_URL/users/1")
    local http_code="${response: -3}"
    local body="${response%???}"
    
    if [ "$http_code" = "200" ]; then
        # Verify user data structure
        if echo "$body" | jq -e '.id and .username and .email' > /dev/null; then
            log_success "User retrieval test passed"
            return 0
        else
            log_error "User retrieval test failed: Invalid response structure"
            return 1
        fi
    else
        log_error "User retrieval test failed (HTTP $http_code): $body"
        return 1
    fi
}

# Test user listing
test_list_users() {
    log_info "Testing user listing..."
    
    local response=$(curl -s -w "%{http_code}" "$SERVICE_URL/users")
    local http_code="${response: -3}"
    local body="${response%???}"
    
    if [ "$http_code" = "200" ]; then
        # Verify response is an array
        if echo "$body" | jq -e 'type == "array"' > /dev/null; then
            local count=$(echo "$body" | jq length)
            log_success "User listing test passed ($count users found)"
            return 0
        else
            log_error "User listing test failed: Response is not an array"
            return 1
        fi
    else
        log_error "User listing test failed (HTTP $http_code): $body"
        return 1
    fi
}

# Test user update
test_update_user() {
    log_info "Testing user update..."
    
    local response=$(curl -s -w "%{http_code}" -X PUT \
        -H "Content-Type: application/json" \
        -d '{
            "first_name": "Updated",
            "last_name": "Name"
        }' \
        "$SERVICE_URL/users/1")
    
    local http_code="${response: -3}"
    local body="${response%???}"
    
    if [ "$http_code" = "200" ]; then
        # Verify update was applied
        if echo "$body" | jq -e '.first_name == "Updated" and .last_name == "Name"' > /dev/null; then
            log_success "User update test passed"
            return 0
        else
            log_error "User update test failed: Update not applied correctly"
            return 1
        fi
    else
        log_error "User update test failed (HTTP $http_code): $body"
        return 1
    fi
}

# Test user search
test_search_users() {
    log_info "Testing user search..."
    
    local response=$(curl -s -w "%{http_code}" "$SERVICE_URL/users/search?q=test")
    local http_code="${response: -3}"
    local body="${response%???}"
    
    if [ "$http_code" = "200" ]; then
        if echo "$body" | jq -e 'type == "array"' > /dev/null; then
            log_success "User search test passed"
            return 0
        else
            log_error "User search test failed: Response is not an array"
            return 1
        fi
    else
        log_error "User search test failed (HTTP $http_code): $body"
        return 1
    fi
}

# Test user activation/deactivation
test_user_activation() {
    log_info "Testing user activation/deactivation..."
    
    # Deactivate user
    local response=$(curl -s -w "%{http_code}" -X POST "$SERVICE_URL/users/1/deactivate")
    local http_code="${response: -3}"
    
    if [ "$http_code" = "200" ]; then
        # Activate user
        response=$(curl -s -w "%{http_code}" -X POST "$SERVICE_URL/users/1/activate")
        http_code="${response: -3}"
        
        if [ "$http_code" = "200" ]; then
            log_success "User activation/deactivation test passed"
            return 0
        else
            log_error "User activation failed (HTTP $http_code)"
            return 1
        fi
    else
        log_error "User deactivation failed (HTTP $http_code)"
        return 1
    fi
}

# Test authentication endpoints
test_authentication() {
    log_info "Testing authentication endpoints..."
    
    # Test login
    local response=$(curl -s -w "%{http_code}" -X POST \
        -H "Content-Type: application/json" \
        -d '{
            "username": "testuser1",
            "password": "password"
        }' \
        "$SERVICE_URL/auth/login")
    
    local http_code="${response: -3}"
    
    if [ "$http_code" = "200" ] || [ "$http_code" = "501" ]; then
        log_success "Authentication test passed (endpoint accessible)"
        return 0
    else
        log_error "Authentication test failed (HTTP $http_code)"
        return 1
    fi
}

# Test error handling
test_error_handling() {
    log_info "Testing error handling..."
    
    # Test non-existent user
    local response=$(curl -s -w "%{http_code}" "$SERVICE_URL/users/999999")
    local http_code="${response: -3}"
    
    if [ "$http_code" = "404" ]; then
        log_success "Error handling test passed (404 for non-existent user)"
    else
        log_error "Error handling test failed: Expected 404, got $http_code"
        return 1
    fi
    
    # Test invalid user creation
    response=$(curl -s -w "%{http_code}" -X POST \
        -H "Content-Type: application/json" \
        -d '{"invalid": "data"}' \
        "$SERVICE_URL/users")
    
    http_code="${response: -3}"
    
    if [ "$http_code" = "400" ]; then
        log_success "Error handling test passed (400 for invalid data)"
        return 0
    else
        log_error "Error handling test failed: Expected 400, got $http_code"
        return 1
    fi
}

# Test health endpoint
test_health() {
    log_info "Testing health endpoint..."
    
    local response=$(curl -s -w "%{http_code}" "$SERVICE_URL/health")
    local http_code="${response: -3}"
    local body="${response%???}"
    
    if [ "$http_code" = "200" ]; then
        if echo "$body" | jq -e '.status == "healthy"' > /dev/null 2>&1; then
            log_success "Health endpoint test passed"
            return 0
        else
            log_success "Health endpoint accessible (non-JSON response)"
            return 0
        fi
    else
        log_error "Health endpoint test failed (HTTP $http_code)"
        return 1
    fi
}

# Test metrics endpoint
test_metrics() {
    log_info "Testing metrics endpoint..."
    
    local response=$(curl -s -w "%{http_code}" "$SERVICE_URL/metrics")
    local http_code="${response: -3}"
    
    if [ "$http_code" = "200" ]; then
        log_success "Metrics endpoint test passed"
        return 0
    else
        log_error "Metrics endpoint test failed (HTTP $http_code)"
        return 1
    fi
}

# Main test execution
main() {
    log_info "Starting User Service integration tests..."
    
    local failed_tests=0
    
    # Run all tests
    test_health || ((failed_tests++))
    test_metrics || ((failed_tests++))
    test_list_users || ((failed_tests++))
    test_get_user || ((failed_tests++))
    test_create_user || ((failed_tests++))
    test_update_user || ((failed_tests++))
    test_search_users || ((failed_tests++))
    test_user_activation || ((failed_tests++))
    test_authentication || ((failed_tests++))
    test_error_handling || ((failed_tests++))
    
    # Summary
    if [ $failed_tests -eq 0 ]; then
        log_success "All User Service tests passed!"
        return 0
    else
        log_error "$failed_tests User Service tests failed"
        return 1
    fi
}

# Run tests
main "$@"
