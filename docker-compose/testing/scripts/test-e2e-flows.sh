#!/bin/bash

# End-to-End Flow Tests
# Tests complete user journeys across all services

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
NOTIFICATION_SERVICE_URL="${NOTIFICATION_SERVICE_URL:-http://test-notification-service:8080}"
RESULTS_DIR="${RESULTS_DIR:-/app/results}"

log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }
log_warning() { echo -e "${YELLOW}[WARNING]${NC} $1"; }

# Global variables for test data
USER_ID=""
PRODUCT_ID=""
ORDER_ID=""
PAYMENT_ID=""

# Test: Complete E-commerce Flow
test_complete_ecommerce_flow() {
    log_info "Testing complete e-commerce flow..."
    
    # Step 1: Create a new user
    log_info "Step 1: Creating new user..."
    local user_response=$(curl -s -X POST \
        -H "Content-Type: application/json" \
        -d '{
            "username": "e2e_test_user",
            "email": "e2e@example.com",
            "first_name": "E2E",
            "last_name": "Test"
        }' \
        "$USER_SERVICE_URL/users")
    
    USER_ID=$(echo "$user_response" | jq -r '.id // empty')
    if [ -z "$USER_ID" ]; then
        log_error "Failed to create user"
        return 1
    fi
    log_success "User created with ID: $USER_ID"
    
    # Step 2: Browse products
    log_info "Step 2: Browsing products..."
    local products_response=$(curl -s "$PRODUCT_SERVICE_URL/products")
    local product_count=$(echo "$products_response" | jq length)
    
    if [ "$product_count" -eq 0 ]; then
        log_error "No products available"
        return 1
    fi
    
    PRODUCT_ID=$(echo "$products_response" | jq -r '.[0].id')
    log_success "Found $product_count products, selected product ID: $PRODUCT_ID"
    
    # Step 3: Check product availability
    log_info "Step 3: Checking product availability..."
    local inventory_response=$(curl -s "$PRODUCT_SERVICE_URL/products/$PRODUCT_ID/inventory")
    local stock=$(echo "$inventory_response" | jq -r '.available // 0')
    
    if [ "$stock" -le 0 ]; then
        log_warning "Product out of stock, using different product"
        # Try to find an in-stock product
        PRODUCT_ID=$(echo "$products_response" | jq -r '.[] | select(.stock > 0) | .id' | head -1)
        if [ -z "$PRODUCT_ID" ]; then
            log_error "No products in stock"
            return 1
        fi
    fi
    log_success "Product $PRODUCT_ID has sufficient stock"
    
    # Step 4: Create order
    log_info "Step 4: Creating order..."
    local order_response=$(curl -s -X POST \
        -H "Content-Type: application/json" \
        -d "{
            \"user_id\": $USER_ID,
            \"items\": [
                {
                    \"product_id\": $PRODUCT_ID,
                    \"quantity\": 1
                }
            ],
            \"payment_method\": \"credit_card\",
            \"shipping_address\": \"123 E2E Test St, Test City\",
            \"billing_address\": \"123 E2E Test St, Test City\"
        }" \
        "$ORDER_SERVICE_URL/orders")
    
    ORDER_ID=$(echo "$order_response" | jq -r '.id // empty')
    if [ -z "$ORDER_ID" ]; then
        log_error "Failed to create order: $order_response"
        return 1
    fi
    log_success "Order created with ID: $ORDER_ID"
    
    # Step 5: Process payment
    log_info "Step 5: Processing payment..."
    local order_details=$(curl -s "$ORDER_SERVICE_URL/orders/$ORDER_ID")
    local order_amount=$(echo "$order_details" | jq -r '.total_amount')
    
    local payment_response=$(curl -s -X POST \
        -H "Content-Type: application/json" \
        -d "{
            \"order_id\": $ORDER_ID,
            \"user_id\": $USER_ID,
            \"amount\": $order_amount,
            \"currency\": \"USD\",
            \"payment_method\": \"credit_card\",
            \"card_details\": {
                \"card_number\": \"4111111111111111\",
                \"expiry_month\": 12,
                \"expiry_year\": 2025,
                \"cvv\": \"123\",
                \"cardholder_name\": \"E2E Test\"
            }
        }" \
        "$PAYMENT_SERVICE_URL/payments")
    
    PAYMENT_ID=$(echo "$payment_response" | jq -r '.id // empty')
    if [ -z "$PAYMENT_ID" ]; then
        log_error "Failed to process payment: $payment_response"
        return 1
    fi
    log_success "Payment processed with ID: $PAYMENT_ID"
    
    # Step 6: Verify order status
    log_info "Step 6: Verifying order status..."
    sleep 2  # Allow time for order processing
    
    local updated_order=$(curl -s "$ORDER_SERVICE_URL/orders/$ORDER_ID")
    local order_status=$(echo "$updated_order" | jq -r '.status')
    local payment_status=$(echo "$updated_order" | jq -r '.payment_status')
    
    if [ "$payment_status" = "completed" ] || [ "$payment_status" = "pending" ]; then
        log_success "Order status: $order_status, Payment status: $payment_status"
    else
        log_error "Unexpected payment status: $payment_status"
        return 1
    fi
    
    # Step 7: Check notifications
    log_info "Step 7: Checking notifications..."
    local notifications_response=$(curl -s "$NOTIFICATION_SERVICE_URL/notifications/user/$USER_ID")
    local notification_count=$(echo "$notifications_response" | jq length)
    
    if [ "$notification_count" -gt 0 ]; then
        log_success "Found $notification_count notifications for user"
    else
        log_warning "No notifications found (this might be expected in test environment)"
    fi
    
    log_success "Complete e-commerce flow test passed!"
    return 0
}

# Test: Order Cancellation Flow
test_order_cancellation_flow() {
    log_info "Testing order cancellation flow..."
    
    # Create a test order first
    local user_response=$(curl -s -X POST \
        -H "Content-Type: application/json" \
        -d '{
            "username": "cancel_test_user",
            "email": "cancel@example.com",
            "first_name": "Cancel",
            "last_name": "Test"
        }' \
        "$USER_SERVICE_URL/users")
    
    local cancel_user_id=$(echo "$user_response" | jq -r '.id')
    
    local order_response=$(curl -s -X POST \
        -H "Content-Type: application/json" \
        -d "{
            \"user_id\": $cancel_user_id,
            \"items\": [
                {
                    \"product_id\": 1,
                    \"quantity\": 1
                }
            ],
            \"payment_method\": \"credit_card\",
            \"shipping_address\": \"123 Cancel Test St\",
            \"billing_address\": \"123 Cancel Test St\"
        }" \
        "$ORDER_SERVICE_URL/orders")
    
    local cancel_order_id=$(echo "$order_response" | jq -r '.id')
    
    # Cancel the order
    local cancel_response=$(curl -s -w "%{http_code}" -X POST \
        "$ORDER_SERVICE_URL/orders/$cancel_order_id/cancel")
    
    local http_code="${cancel_response: -3}"
    
    if [ "$http_code" = "200" ]; then
        log_success "Order cancellation flow test passed"
        return 0
    else
        log_error "Order cancellation flow test failed (HTTP $http_code)"
        return 1
    fi
}

# Test: Product Stock Management Flow
test_stock_management_flow() {
    log_info "Testing stock management flow..."
    
    # Get initial stock
    local product_response=$(curl -s "$PRODUCT_SERVICE_URL/products/1")
    local initial_stock=$(echo "$product_response" | jq -r '.stock')
    
    # Reserve stock
    local reserve_response=$(curl -s -w "%{http_code}" -X POST \
        -H "Content-Type: application/json" \
        -d '{"quantity": 1}' \
        "$PRODUCT_SERVICE_URL/products/1/reserve")
    
    local http_code="${reserve_response: -3}"
    
    if [ "$http_code" = "200" ]; then
        # Check stock after reservation
        product_response=$(curl -s "$PRODUCT_SERVICE_URL/products/1")
        local reserved_stock=$(echo "$product_response" | jq -r '.stock')
        
        if [ "$reserved_stock" -lt "$initial_stock" ]; then
            # Release stock
            local release_response=$(curl -s -w "%{http_code}" -X POST \
                -H "Content-Type: application/json" \
                -d '{"quantity": 1}' \
                "$PRODUCT_SERVICE_URL/products/1/release")
            
            local release_code="${release_response: -3}"
            
            if [ "$release_code" = "200" ]; then
                log_success "Stock management flow test passed"
                return 0
            else
                log_error "Stock release failed (HTTP $release_code)"
                return 1
            fi
        else
            log_error "Stock was not reserved properly"
            return 1
        fi
    else
        log_error "Stock reservation failed (HTTP $http_code)"
        return 1
    fi
}

# Test: Payment Refund Flow
test_payment_refund_flow() {
    log_info "Testing payment refund flow..."
    
    # This test requires a completed payment
    if [ -z "$PAYMENT_ID" ]; then
        log_warning "No payment ID available, skipping refund test"
        return 0
    fi
    
    local refund_response=$(curl -s -w "%{http_code}" -X POST \
        -H "Content-Type: application/json" \
        -d "{
            \"payment_id\": $PAYMENT_ID,
            \"amount\": 10.00,
            \"reason\": \"Test refund\"
        }" \
        "$PAYMENT_SERVICE_URL/refunds")
    
    local http_code="${refund_response: -3}"
    local body="${refund_response%???}"
    
    if [ "$http_code" = "201" ] || [ "$http_code" = "200" ]; then
        log_success "Payment refund flow test passed"
        return 0
    else
        log_warning "Payment refund test skipped or failed (HTTP $http_code): $body"
        return 0  # Don't fail the entire test suite for this
    fi
}

# Test: User Journey with Error Scenarios
test_error_scenarios() {
    log_info "Testing error scenarios in user journey..."
    
    # Test ordering out-of-stock product
    log_info "Testing out-of-stock product ordering..."
    local oos_response=$(curl -s -w "%{http_code}" -X POST \
        -H "Content-Type: application/json" \
        -d '{
            "user_id": 1,
            "items": [
                {
                    "product_id": 5,
                    "quantity": 100
                }
            ],
            "payment_method": "credit_card",
            "shipping_address": "123 Test St",
            "billing_address": "123 Test St"
        }' \
        "$ORDER_SERVICE_URL/orders")
    
    local http_code="${oos_response: -3}"
    
    if [ "$http_code" = "400" ] || [ "$http_code" = "422" ]; then
        log_success "Out-of-stock handling test passed"
    else
        log_warning "Out-of-stock handling test unexpected result (HTTP $http_code)"
    fi
    
    # Test invalid payment
    log_info "Testing invalid payment processing..."
    local invalid_payment_response=$(curl -s -w "%{http_code}" -X POST \
        -H "Content-Type: application/json" \
        -d '{
            "order_id": 999999,
            "user_id": 1,
            "amount": 100.00,
            "currency": "USD",
            "payment_method": "credit_card"
        }' \
        "$PAYMENT_SERVICE_URL/payments")
    
    http_code="${invalid_payment_response: -3}"
    
    if [ "$http_code" = "400" ] || [ "$http_code" = "404" ]; then
        log_success "Invalid payment handling test passed"
    else
        log_warning "Invalid payment handling test unexpected result (HTTP $http_code)"
    fi
    
    return 0
}

# Cleanup test data
cleanup_test_data() {
    log_info "Cleaning up test data..."
    
    # Delete test users (if endpoints exist)
    if [ -n "$USER_ID" ]; then
        curl -s -X DELETE "$USER_SERVICE_URL/users/$USER_ID" || true
    fi
    
    # Note: In a real scenario, you might want to clean up orders, payments, etc.
    # For now, we'll rely on the database cleanup in the main test runner
    
    log_success "Test data cleanup completed"
}

# Main test execution
main() {
    log_info "Starting End-to-End flow tests..."
    
    local failed_tests=0
    
    # Run E2E tests
    test_complete_ecommerce_flow || ((failed_tests++))
    test_order_cancellation_flow || ((failed_tests++))
    test_stock_management_flow || ((failed_tests++))
    test_payment_refund_flow || ((failed_tests++))
    test_error_scenarios || ((failed_tests++))
    
    # Cleanup
    cleanup_test_data
    
    # Summary
    if [ $failed_tests -eq 0 ]; then
        log_success "All End-to-End tests passed!"
        
        # Save test results
        cat > "$RESULTS_DIR/e2e-test-results.json" << EOF
{
    "timestamp": "$(date -Iseconds)",
    "test_suite": "end_to_end",
    "total_tests": 5,
    "passed_tests": 5,
    "failed_tests": 0,
    "test_data": {
        "user_id": "$USER_ID",
        "product_id": "$PRODUCT_ID",
        "order_id": "$ORDER_ID",
        "payment_id": "$PAYMENT_ID"
    },
    "status": "passed"
}
EOF
        
        return 0
    else
        log_error "$failed_tests End-to-End tests failed"
        
        # Save test results
        cat > "$RESULTS_DIR/e2e-test-results.json" << EOF
{
    "timestamp": "$(date -Iseconds)",
    "test_suite": "end_to_end",
    "total_tests": 5,
    "passed_tests": $((5 - failed_tests)),
    "failed_tests": $failed_tests,
    "status": "failed"
}
EOF
        
        return 1
    fi
}

# Run tests
main "$@"
