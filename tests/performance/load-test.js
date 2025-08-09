import http from 'k6/http';
import { check, sleep } from 'k6';
import { Rate, Trend, Counter } from 'k6/metrics';

// Custom metrics
const errorRate = new Rate('error_rate');
const responseTime = new Trend('response_time');
const requestCount = new Counter('request_count');

// Test configuration
export let options = {
  stages: [
    { duration: '2m', target: 100 }, // Ramp up to 100 users
    { duration: '5m', target: 100 }, // Stay at 100 users
    { duration: '2m', target: 200 }, // Ramp up to 200 users
    { duration: '5m', target: 200 }, // Stay at 200 users
    { duration: '2m', target: 300 }, // Ramp up to 300 users
    { duration: '5m', target: 300 }, // Stay at 300 users
    { duration: '2m', target: 0 },   // Ramp down to 0 users
  ],
  thresholds: {
    http_req_duration: ['p(95)<100'], // 95% of requests must be below 100ms
    http_req_failed: ['rate<0.01'],   // Error rate must be below 1%
    error_rate: ['rate<0.01'],
    response_time: ['p(95)<100'],
  },
};

// Test data
const testUsers = [
  { username: 'loadtest1', email: 'load1@test.com', first_name: 'Load', last_name: 'Test1' },
  { username: 'loadtest2', email: 'load2@test.com', first_name: 'Load', last_name: 'Test2' },
  { username: 'loadtest3', email: 'load3@test.com', first_name: 'Load', last_name: 'Test3' },
];

const testProducts = [
  { name: 'Load Test Product 1', sku: 'LOAD-001', price: 99.99, currency: 'USD', category: 'Test', stock: 1000 },
  { name: 'Load Test Product 2', sku: 'LOAD-002', price: 149.99, currency: 'USD', category: 'Test', stock: 1000 },
  { name: 'Load Test Product 3', sku: 'LOAD-003', price: 199.99, currency: 'USD', category: 'Test', stock: 1000 },
];

// Base URLs
const USER_SERVICE_URL = __ENV.USER_SERVICE_URL || 'http://localhost:8080';
const PRODUCT_SERVICE_URL = __ENV.PRODUCT_SERVICE_URL || 'http://localhost:8081';
const SERVICE_DISCOVERY_URL = __ENV.SERVICE_DISCOVERY_URL || 'http://localhost:8090';
const LOAD_BALANCER_URL = __ENV.LOAD_BALANCER_URL || 'http://localhost:8092';
const CIRCUIT_BREAKER_URL = __ENV.CIRCUIT_BREAKER_URL || 'http://localhost:8091';

export default function () {
  const scenario = Math.random();
  
  if (scenario < 0.4) {
    // 40% - User service operations
    testUserService();
  } else if (scenario < 0.8) {
    // 40% - Product service operations
    testProductService();
  } else {
    // 20% - Platform services
    testPlatformServices();
  }
  
  sleep(1); // Wait 1 second between iterations
}

function testUserService() {
  const group = 'User Service';
  
  // Health check
  let response = http.get(`${USER_SERVICE_URL}/health`);
  check(response, {
    [`${group} - Health check status is 200`]: (r) => r.status === 200,
  });
  recordMetrics(response, `${group} - Health`);

  // Get users list
  response = http.get(`${USER_SERVICE_URL}/api/v1/users`);
  check(response, {
    [`${group} - Get users status is 200`]: (r) => r.status === 200,
    [`${group} - Get users has users array`]: (r) => JSON.parse(r.body).users !== undefined,
  });
  recordMetrics(response, `${group} - Get Users`);

  // Create user (10% of the time)
  if (Math.random() < 0.1) {
    const user = testUsers[Math.floor(Math.random() * testUsers.length)];
    const testUser = {
      ...user,
      username: `${user.username}_${__VU}_${__ITER}`,
      email: `${__VU}_${__ITER}_${user.email}`,
    };

    response = http.post(
      `${USER_SERVICE_URL}/api/v1/users`,
      JSON.stringify(testUser),
      { headers: { 'Content-Type': 'application/json' } }
    );
    
    check(response, {
      [`${group} - Create user status is 201`]: (r) => r.status === 201,
      [`${group} - Create user returns ID`]: (r) => JSON.parse(r.body).id !== undefined,
    });
    recordMetrics(response, `${group} - Create User`);

    // If user created successfully, test update and delete
    if (response.status === 201) {
      const userId = JSON.parse(response.body).id;
      
      // Update user
      response = http.put(
        `${USER_SERVICE_URL}/api/v1/users/${userId}`,
        JSON.stringify({ first_name: 'Updated' }),
        { headers: { 'Content-Type': 'application/json' } }
      );
      
      check(response, {
        [`${group} - Update user status is 200`]: (r) => r.status === 200,
      });
      recordMetrics(response, `${group} - Update User`);

      // Get specific user
      response = http.get(`${USER_SERVICE_URL}/api/v1/users/${userId}`);
      check(response, {
        [`${group} - Get user status is 200`]: (r) => r.status === 200,
        [`${group} - Get user returns correct data`]: (r) => JSON.parse(r.body).id == userId,
      });
      recordMetrics(response, `${group} - Get User`);

      // Delete user
      response = http.del(`${USER_SERVICE_URL}/api/v1/users/${userId}`);
      check(response, {
        [`${group} - Delete user status is 204`]: (r) => r.status === 204,
      });
      recordMetrics(response, `${group} - Delete User`);
    }
  }
}

function testProductService() {
  const group = 'Product Service';
  
  // Health check
  let response = http.get(`${PRODUCT_SERVICE_URL}/health`);
  check(response, {
    [`${group} - Health check status is 200`]: (r) => r.status === 200,
  });
  recordMetrics(response, `${group} - Health`);

  // Get products list
  response = http.get(`${PRODUCT_SERVICE_URL}/api/v1/products`);
  check(response, {
    [`${group} - Get products status is 200`]: (r) => r.status === 200,
    [`${group} - Get products has products array`]: (r) => JSON.parse(r.body).products !== undefined,
  });
  recordMetrics(response, `${group} - Get Products`);

  // Search products
  response = http.get(`${PRODUCT_SERVICE_URL}/api/v1/products/search?q=test`);
  check(response, {
    [`${group} - Search products status is 200`]: (r) => r.status === 200,
  });
  recordMetrics(response, `${group} - Search Products`);

  // Create product (5% of the time)
  if (Math.random() < 0.05) {
    const product = testProducts[Math.floor(Math.random() * testProducts.length)];
    const testProduct = {
      ...product,
      name: `${product.name} ${__VU}_${__ITER}`,
      sku: `${product.sku}_${__VU}_${__ITER}`,
    };

    response = http.post(
      `${PRODUCT_SERVICE_URL}/api/v1/products`,
      JSON.stringify(testProduct),
      { headers: { 'Content-Type': 'application/json' } }
    );
    
    check(response, {
      [`${group} - Create product status is 201`]: (r) => r.status === 201,
      [`${group} - Create product returns ID`]: (r) => JSON.parse(r.body).id !== undefined,
    });
    recordMetrics(response, `${group} - Create Product`);

    if (response.status === 201) {
      const productId = JSON.parse(response.body).id;
      
      // Check inventory
      response = http.post(
        `${PRODUCT_SERVICE_URL}/api/v1/inventory/check`,
        JSON.stringify({ product_ids: [productId] }),
        { headers: { 'Content-Type': 'application/json' } }
      );
      
      check(response, {
        [`${group} - Check inventory status is 200`]: (r) => r.status === 200,
      });
      recordMetrics(response, `${group} - Check Inventory`);

      // Reserve stock
      response = http.post(
        `${PRODUCT_SERVICE_URL}/api/v1/inventory/reserve`,
        JSON.stringify({ product_id: productId, quantity: 1 }),
        { headers: { 'Content-Type': 'application/json' } }
      );
      
      check(response, {
        [`${group} - Reserve stock status is 200`]: (r) => r.status === 200,
      });
      recordMetrics(response, `${group} - Reserve Stock`);

      // Update stock
      response = http.put(
        `${PRODUCT_SERVICE_URL}/api/v1/products/${productId}/stock`,
        JSON.stringify({ stock: 500 }),
        { headers: { 'Content-Type': 'application/json' } }
      );
      
      check(response, {
        [`${group} - Update stock status is 200`]: (r) => r.status === 200,
      });
      recordMetrics(response, `${group} - Update Stock`);

      // Delete product
      response = http.del(`${PRODUCT_SERVICE_URL}/api/v1/products/${productId}`);
      check(response, {
        [`${group} - Delete product status is 204`]: (r) => r.status === 204,
      });
      recordMetrics(response, `${group} - Delete Product`);
    }
  }
}

function testPlatformServices() {
  const group = 'Platform Services';
  
  // Service Discovery
  let response = http.get(`${SERVICE_DISCOVERY_URL}/health`);
  check(response, {
    [`${group} - Service Discovery health status is 200`]: (r) => r.status === 200,
  });
  recordMetrics(response, `${group} - Service Discovery Health`);

  response = http.get(`${SERVICE_DISCOVERY_URL}/api/v1/services`);
  check(response, {
    [`${group} - Get services status is 200`]: (r) => r.status === 200,
  });
  recordMetrics(response, `${group} - Get Services`);

  // Load Balancer
  response = http.get(`${LOAD_BALANCER_URL}/health`);
  check(response, {
    [`${group} - Load Balancer health status is 200`]: (r) => r.status === 200,
  });
  recordMetrics(response, `${group} - Load Balancer Health`);

  response = http.get(`${LOAD_BALANCER_URL}/api/v1/backends`);
  check(response, {
    [`${group} - Get backends status is 200`]: (r) => r.status === 200,
  });
  recordMetrics(response, `${group} - Get Backends`);

  // Circuit Breaker
  response = http.get(`${CIRCUIT_BREAKER_URL}/health`);
  check(response, {
    [`${group} - Circuit Breaker health status is 200`]: (r) => r.status === 200,
  });
  recordMetrics(response, `${group} - Circuit Breaker Health`);

  response = http.get(`${CIRCUIT_BREAKER_URL}/api/v1/circuit-breakers`);
  check(response, {
    [`${group} - Get circuit breakers status is 200`]: (r) => r.status === 200,
  });
  recordMetrics(response, `${group} - Get Circuit Breakers`);
}

function recordMetrics(response, operation) {
  requestCount.add(1);
  responseTime.add(response.timings.duration);
  errorRate.add(response.status >= 400);
  
  console.log(`${operation}: ${response.status} (${response.timings.duration.toFixed(2)}ms)`);
}
