# Testing Environment

This directory contains a comprehensive testing setup for the microservices platform using Docker Compose. It provides isolated testing environments with dedicated test databases, services, and automated test execution.

## Overview

The testing environment includes:
- **Isolated Infrastructure**: Separate PostgreSQL, Redis, and RabbitMQ instances for testing
- **Test Services**: All microservices built and configured for testing
- **Platform Tools**: Service discovery, circuit breaker, and load balancer for integration testing
- **Test Runner**: Automated test execution with comprehensive reporting
- **Performance Testing**: K6 integration for load testing
- **Monitoring**: Prometheus instance for test metrics collection

## Quick Start

### Prerequisites

- Docker and Docker Compose
- At least 4GB of available memory
- Available ports: 5433, 6380, 5673, 8180-8192, 9091, 1026, 8026

### Running All Tests

```bash
# Start the testing environment and run all tests
docker-compose -f docker-compose.test.yml up --build

# Run specific test suites
docker-compose -f docker-compose.test.yml run test-runner ./scripts/test-user-service.sh

# Run performance tests
docker-compose -f docker-compose.test.yml run k6-performance
```

### Running Tests Manually

```bash
# Start infrastructure and services
docker-compose -f docker-compose.test.yml up -d test-postgres test-redis test-rabbitmq
docker-compose -f docker-compose.test.yml up -d test-user-service test-product-service

# Wait for services to be ready
docker-compose -f docker-compose.test.yml run --rm test-runner ./scripts/wait-for-services.sh

# Run individual test scripts
docker-compose -f docker-compose.test.yml run --rm test-runner ./scripts/test-user-service.sh
docker-compose -f docker-compose.test.yml run --rm test-runner ./scripts/test-e2e-flows.sh
```

## Test Types

### 1. Health Checks
- Service availability and readiness
- Database connectivity
- Inter-service communication

### 2. Unit Tests
- Individual service functionality
- Business logic validation
- Error handling

### 3. Integration Tests
- Service-to-service communication
- Database operations
- External API interactions

### 4. End-to-End Tests
- Complete user journeys
- Cross-service workflows
- Real-world scenarios

### 5. Performance Tests
- Load testing with K6
- Response time measurements
- Throughput analysis

### 6. Security Tests
- Authentication and authorization
- Input validation
- Security headers

## Test Services

### Core Services
- **test-user-service**: Port 8180 - User management
- **test-product-service**: Port 8181 - Product catalog
- **test-order-service**: Port 8182 - Order processing
- **test-payment-service**: Port 8183 - Payment processing
- **test-notification-service**: Port 8184 - Notifications

### Platform Services
- **test-service-discovery**: Port 8190 - Service registry
- **test-circuit-breaker**: Port 8191 - Circuit breaker
- **test-load-balancer**: Port 8192 - Load balancing

### Infrastructure
- **test-postgres**: Port 5433 - Test database
- **test-redis**: Port 6380 - Test cache
- **test-rabbitmq**: Port 5673/15673 - Test message queue
- **test-prometheus**: Port 9091 - Test metrics
- **mailhog**: Port 1026/8026 - Test email server

## Test Data

### Database Setup
The testing environment includes:
- Separate test databases for each service
- Pre-populated test data
- Isolated test users and permissions

### Test Fixtures
Located in `/test-data/`:
- Sample users, products, orders
- Test scenarios and edge cases
- Performance test data

## Test Scripts

### Main Test Runner
- `run-tests.sh` - Orchestrates all test execution
- Comprehensive logging and reporting
- Cleanup and teardown

### Individual Service Tests
- `test-user-service.sh` - User service integration tests
- `test-product-service.sh` - Product service tests
- `test-order-service.sh` - Order service tests
- `test-payment-service.sh` - Payment service tests
- `test-notification-service.sh` - Notification service tests
- `test-platform-services.sh` - Platform services tests

### End-to-End Tests
- `test-e2e-flows.sh` - Complete user journey tests
- Cross-service integration scenarios
- Error handling and recovery

### Security Tests
- `test-security.sh` - Security validation
- Authentication and authorization tests
- Input validation and sanitization

## Test Results

### Output Locations
- `/app/results/` - Test execution results
- `test-run.log` - Comprehensive test log
- `test-report-TIMESTAMP.html` - HTML test report
- Service-specific result files

### Metrics and Monitoring
- Prometheus metrics during test execution
- Performance test results in JSON format
- Service health and availability metrics

## Configuration

### Environment Variables
```bash
# Service URLs (automatically configured)
USER_SERVICE_URL=http://test-user-service:8080
PRODUCT_SERVICE_URL=http://test-product-service:8080
ORDER_SERVICE_URL=http://test-order-service:8080
PAYMENT_SERVICE_URL=http://test-payment-service:8080
NOTIFICATION_SERVICE_URL=http://test-notification-service:8080

# Database
TEST_DATABASE_URL=postgres://testuser:testpass@test-postgres:5432/testdb

# Test configuration
RESULTS_DIR=/app/results
```

### Custom Test Configuration
- Modify `docker-compose.test.yml` for service configuration
- Update test scripts in `scripts/` directory
- Customize test data in database initialization

## Development Workflow

### Adding New Tests

1. **Create test script**:
   ```bash
   cp scripts/test-user-service.sh scripts/test-new-service.sh
   # Modify for your service
   ```

2. **Add to main test runner**:
   ```bash
   # Edit scripts/run-tests.sh
   # Add your test to the main() function
   ```

3. **Update Docker Compose**:
   ```yaml
   # Add your service to docker-compose.test.yml
   test-new-service:
     build: ../../applications/new-service
     # ... configuration
   ```

### Debugging Tests

1. **Run individual services**:
   ```bash
   docker-compose -f docker-compose.test.yml up test-user-service
   ```

2. **Interactive debugging**:
   ```bash
   docker-compose -f docker-compose.test.yml run --rm test-runner bash
   ```

3. **Check service logs**:
   ```bash
   docker-compose -f docker-compose.test.yml logs test-user-service
   ```

### Performance Testing

#### K6 Load Testing
```bash
# Run performance tests
docker-compose -f docker-compose.test.yml run k6-performance

# Custom K6 script
docker-compose -f docker-compose.test.yml run k6-performance run /scripts/custom-test.js
```

#### Performance Metrics
- Response times and throughput
- Resource utilization
- Error rates under load

## CI/CD Integration

### GitHub Actions Example
```yaml
- name: Run Integration Tests
  run: |
    docker-compose -f docker-compose/testing/docker-compose.test.yml up --build --abort-on-container-exit
    
- name: Collect Test Results
  if: always()
  run: |
    docker-compose -f docker-compose/testing/docker-compose.test.yml run --rm test-runner cat /app/results/test-report.html
```

### Test Automation
- Automated test execution on PR/merge
- Test result reporting and notifications
- Performance regression detection

## Troubleshooting

### Common Issues

1. **Port Conflicts**
   ```bash
   # Check for port usage
   netstat -tulpn | grep :5433
   
   # Modify ports in docker-compose.test.yml
   ```

2. **Service Startup Issues**
   ```bash
   # Check service health
   docker-compose -f docker-compose.test.yml ps
   
   # View service logs
   docker-compose -f docker-compose.test.yml logs test-user-service
   ```

3. **Database Connection Issues**
   ```bash
   # Test database connectivity
   docker-compose -f docker-compose.test.yml run --rm test-runner \
     psql postgres://testuser:testpass@test-postgres:5432/testdb -c "SELECT 1;"
   ```

4. **Test Failures**
   ```bash
   # Run tests in verbose mode
   docker-compose -f docker-compose.test.yml run --rm test-runner bash -x ./scripts/run-tests.sh
   ```

### Resource Requirements

- **Memory**: Minimum 4GB, recommended 8GB
- **CPU**: 2+ cores recommended
- **Disk**: 2GB for images and test data
- **Network**: All services run on isolated test network

### Cleanup

```bash
# Stop and remove all test containers
docker-compose -f docker-compose.test.yml down -v

# Remove test images
docker-compose -f docker-compose.test.yml down --rmi all

# Clean up test volumes
docker volume prune
```

## Best Practices

### Test Design
- **Isolation**: Each test should be independent
- **Cleanup**: Always clean up test data
- **Deterministic**: Tests should produce consistent results
- **Fast Feedback**: Keep tests fast and focused

### Data Management
- Use separate test databases
- Reset state between test runs
- Use realistic but minimal test data
- Handle edge cases and error scenarios

### Monitoring
- Track test execution metrics
- Monitor resource usage during tests
- Set up alerts for test failures
- Maintain test result history

## Contributing

When adding new tests:
1. Follow existing naming conventions
2. Include comprehensive error handling
3. Add appropriate logging and reporting
4. Update this documentation
5. Test in isolation and as part of the suite

For questions or issues, check the troubleshooting guides in `../docs/troubleshooting/`.
