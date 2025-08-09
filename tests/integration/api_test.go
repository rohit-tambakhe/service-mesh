package integration

import (
	"bytes"
	"encoding/json"
	"fmt"
	"net/http"
	"os"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/suite"
)

// APITestSuite defines the test suite for API integration tests
type APITestSuite struct {
	suite.Suite
	baseURL    string
	httpClient *http.Client
}

// SetupSuite runs before all tests in the suite
func (suite *APITestSuite) SetupSuite() {
	suite.baseURL = getEnv("API_BASE_URL", "http://localhost:8080")
	suite.httpClient = &http.Client{
		Timeout: 30 * time.Second,
	}
	
	// Wait for services to be ready
	suite.waitForServices()
}

// TestUserServiceAPIs tests user service endpoints
func (suite *APITestSuite) TestUserServiceAPIs() {
	// Test health endpoint
	suite.Run("Health Check", func() {
		resp, err := suite.httpClient.Get(suite.baseURL + "/health")
		assert.NoError(suite.T(), err)
		assert.Equal(suite.T(), http.StatusOK, resp.StatusCode)
		resp.Body.Close()
	})

	// Test ready endpoint
	suite.Run("Ready Check", func() {
		resp, err := suite.httpClient.Get(suite.baseURL + "/ready")
		assert.NoError(suite.T(), err)
		assert.Equal(suite.T(), http.StatusOK, resp.StatusCode)
		resp.Body.Close()
	})

	// Test metrics endpoint
	suite.Run("Metrics Endpoint", func() {
		resp, err := suite.httpClient.Get(suite.baseURL + "/metrics")
		assert.NoError(suite.T(), err)
		assert.Equal(suite.T(), http.StatusOK, resp.StatusCode)
		resp.Body.Close()
	})

	// Test user CRUD operations
	var userID string
	
	suite.Run("Create User", func() {
		user := map[string]interface{}{
			"username":   "testuser",
			"email":      "test@example.com",
			"first_name": "Test",
			"last_name":  "User",
		}
		
		jsonData, _ := json.Marshal(user)
		resp, err := suite.httpClient.Post(
			suite.baseURL+"/api/v1/users",
			"application/json",
			bytes.NewBuffer(jsonData),
		)
		
		assert.NoError(suite.T(), err)
		assert.Equal(suite.T(), http.StatusCreated, resp.StatusCode)
		
		var response map[string]interface{}
		json.NewDecoder(resp.Body).Decode(&response)
		userID = fmt.Sprintf("%.0f", response["id"].(float64))
		resp.Body.Close()
	})

	suite.Run("Get User", func() {
		if userID == "" {
			suite.T().Skip("User creation failed")
		}
		
		resp, err := suite.httpClient.Get(suite.baseURL + "/api/v1/users/" + userID)
		assert.NoError(suite.T(), err)
		assert.Equal(suite.T(), http.StatusOK, resp.StatusCode)
		
		var user map[string]interface{}
		json.NewDecoder(resp.Body).Decode(&user)
		assert.Equal(suite.T(), "testuser", user["username"])
		resp.Body.Close()
	})

	suite.Run("Update User", func() {
		if userID == "" {
			suite.T().Skip("User creation failed")
		}
		
		updates := map[string]interface{}{
			"first_name": "Updated",
		}
		
		jsonData, _ := json.Marshal(updates)
		req, _ := http.NewRequest("PUT", suite.baseURL+"/api/v1/users/"+userID, bytes.NewBuffer(jsonData))
		req.Header.Set("Content-Type", "application/json")
		
		resp, err := suite.httpClient.Do(req)
		assert.NoError(suite.T(), err)
		assert.Equal(suite.T(), http.StatusOK, resp.StatusCode)
		resp.Body.Close()
	})

	suite.Run("List Users", func() {
		resp, err := suite.httpClient.Get(suite.baseURL + "/api/v1/users")
		assert.NoError(suite.T(), err)
		assert.Equal(suite.T(), http.StatusOK, resp.StatusCode)
		
		var response map[string]interface{}
		json.NewDecoder(resp.Body).Decode(&response)
		assert.Contains(suite.T(), response, "users")
		resp.Body.Close()
	})

	suite.Run("Delete User", func() {
		if userID == "" {
			suite.T().Skip("User creation failed")
		}
		
		req, _ := http.NewRequest("DELETE", suite.baseURL+"/api/v1/users/"+userID, nil)
		resp, err := suite.httpClient.Do(req)
		assert.NoError(suite.T(), err)
		assert.Equal(suite.T(), http.StatusNoContent, resp.StatusCode)
		resp.Body.Close()
	})
}

// TestProductServiceAPIs tests product service endpoints
func (suite *APITestSuite) TestProductServiceAPIs() {
	productBaseURL := getEnv("PRODUCT_SERVICE_URL", "http://localhost:8081")
	
	// Test health endpoint
	suite.Run("Product Health Check", func() {
		resp, err := suite.httpClient.Get(productBaseURL + "/health")
		assert.NoError(suite.T(), err)
		assert.Equal(suite.T(), http.StatusOK, resp.StatusCode)
		resp.Body.Close()
	})

	var productID string
	
	suite.Run("Create Product", func() {
		product := map[string]interface{}{
			"name":        "Test Product",
			"description": "A test product",
			"sku":         "TEST-001",
			"price":       99.99,
			"currency":    "USD",
			"category":    "Test",
			"stock":       100,
		}
		
		jsonData, _ := json.Marshal(product)
		resp, err := suite.httpClient.Post(
			productBaseURL+"/api/v1/products",
			"application/json",
			bytes.NewBuffer(jsonData),
		)
		
		assert.NoError(suite.T(), err)
		assert.Equal(suite.T(), http.StatusCreated, resp.StatusCode)
		
		var response map[string]interface{}
		json.NewDecoder(resp.Body).Decode(&response)
		productID = fmt.Sprintf("%.0f", response["id"].(float64))
		resp.Body.Close()
	})

	suite.Run("Get Product", func() {
		if productID == "" {
			suite.T().Skip("Product creation failed")
		}
		
		resp, err := suite.httpClient.Get(productBaseURL + "/api/v1/products/" + productID)
		assert.NoError(suite.T(), err)
		assert.Equal(suite.T(), http.StatusOK, resp.StatusCode)
		
		var product map[string]interface{}
		json.NewDecoder(resp.Body).Decode(&product)
		assert.Equal(suite.T(), "Test Product", product["name"])
		resp.Body.Close()
	})

	suite.Run("Update Product Stock", func() {
		if productID == "" {
			suite.T().Skip("Product creation failed")
		}
		
		stockUpdate := map[string]interface{}{
			"stock": 150,
		}
		
		jsonData, _ := json.Marshal(stockUpdate)
		req, _ := http.NewRequest("PUT", productBaseURL+"/api/v1/products/"+productID+"/stock", bytes.NewBuffer(jsonData))
		req.Header.Set("Content-Type", "application/json")
		
		resp, err := suite.httpClient.Do(req)
		assert.NoError(suite.T(), err)
		assert.Equal(suite.T(), http.StatusOK, resp.StatusCode)
		resp.Body.Close()
	})

	suite.Run("Check Inventory", func() {
		if productID == "" {
			suite.T().Skip("Product creation failed")
		}
		
		inventoryCheck := map[string]interface{}{
			"product_ids": []interface{}{productID},
		}
		
		jsonData, _ := json.Marshal(inventoryCheck)
		resp, err := suite.httpClient.Post(
			productBaseURL+"/api/v1/inventory/check",
			"application/json",
			bytes.NewBuffer(jsonData),
		)
		
		assert.NoError(suite.T(), err)
		assert.Equal(suite.T(), http.StatusOK, resp.StatusCode)
		
		var inventory map[string]interface{}
		json.NewDecoder(resp.Body).Decode(&inventory)
		assert.Contains(suite.T(), inventory, productID)
		resp.Body.Close()
	})
}

// TestServiceDiscovery tests service discovery functionality
func (suite *APITestSuite) TestServiceDiscovery() {
	sdBaseURL := getEnv("SERVICE_DISCOVERY_URL", "http://localhost:8090")
	
	suite.Run("Service Discovery Health", func() {
		resp, err := suite.httpClient.Get(sdBaseURL + "/health")
		assert.NoError(suite.T(), err)
		assert.Equal(suite.T(), http.StatusOK, resp.StatusCode)
		resp.Body.Close()
	})

	suite.Run("List Services", func() {
		resp, err := suite.httpClient.Get(sdBaseURL + "/api/v1/services")
		assert.NoError(suite.T(), err)
		assert.Equal(suite.T(), http.StatusOK, resp.StatusCode)
		resp.Body.Close()
	})
}

// TestLoadBalancer tests load balancer functionality
func (suite *APITestSuite) TestLoadBalancer() {
	lbBaseURL := getEnv("LOAD_BALANCER_URL", "http://localhost:8092")
	
	suite.Run("Load Balancer Health", func() {
		resp, err := suite.httpClient.Get(lbBaseURL + "/health")
		assert.NoError(suite.T(), err)
		assert.Equal(suite.T(), http.StatusOK, resp.StatusCode)
		resp.Body.Close()
	})

	suite.Run("Get Backends", func() {
		resp, err := suite.httpClient.Get(lbBaseURL + "/api/v1/backends")
		assert.NoError(suite.T(), err)
		assert.Equal(suite.T(), http.StatusOK, resp.StatusCode)
		resp.Body.Close()
	})
}

// TestCircuitBreaker tests circuit breaker functionality
func (suite *APITestSuite) TestCircuitBreaker() {
	cbBaseURL := getEnv("CIRCUIT_BREAKER_URL", "http://localhost:8091")
	
	suite.Run("Circuit Breaker Health", func() {
		resp, err := suite.httpClient.Get(cbBaseURL + "/health")
		assert.NoError(suite.T(), err)
		assert.Equal(suite.T(), http.StatusOK, resp.StatusCode)
		resp.Body.Close()
	})

	suite.Run("Get Circuit Breakers", func() {
		resp, err := suite.httpClient.Get(cbBaseURL + "/api/v1/circuit-breakers")
		assert.NoError(suite.T(), err)
		assert.Equal(suite.T(), http.StatusOK, resp.StatusCode)
		resp.Body.Close()
	})
}

// TestEndToEndFlow tests complete user journey
func (suite *APITestSuite) TestEndToEndFlow() {
	suite.Run("Complete User Journey", func() {
		// 1. Create a user
		user := map[string]interface{}{
			"username":   "e2euser",
			"email":      "e2e@example.com",
			"first_name": "E2E",
			"last_name":  "Test",
		}
		
		jsonData, _ := json.Marshal(user)
		userResp, err := suite.httpClient.Post(
			suite.baseURL+"/api/v1/users",
			"application/json",
			bytes.NewBuffer(jsonData),
		)
		
		assert.NoError(suite.T(), err)
		assert.Equal(suite.T(), http.StatusCreated, userResp.StatusCode)
		
		var userResponse map[string]interface{}
		json.NewDecoder(userResp.Body).Decode(&userResponse)
		userID := fmt.Sprintf("%.0f", userResponse["id"].(float64))
		userResp.Body.Close()

		// 2. Create a product
		productBaseURL := getEnv("PRODUCT_SERVICE_URL", "http://localhost:8081")
		product := map[string]interface{}{
			"name":        "E2E Product",
			"description": "End-to-end test product",
			"sku":         "E2E-001",
			"price":       49.99,
			"currency":    "USD",
			"category":    "E2E",
			"stock":       50,
		}
		
		jsonData, _ = json.Marshal(product)
		productResp, err := suite.httpClient.Post(
			productBaseURL+"/api/v1/products",
			"application/json",
			bytes.NewBuffer(jsonData),
		)
		
		assert.NoError(suite.T(), err)
		assert.Equal(suite.T(), http.StatusCreated, productResp.StatusCode)
		
		var productResponse map[string]interface{}
		json.NewDecoder(productResp.Body).Decode(&productResponse)
		productID := fmt.Sprintf("%.0f", productResponse["id"].(float64))
		productResp.Body.Close()

		// 3. Check inventory
		inventoryCheck := map[string]interface{}{
			"product_ids": []interface{}{productID},
		}
		
		jsonData, _ = json.Marshal(inventoryCheck)
		invResp, err := suite.httpClient.Post(
			productBaseURL+"/api/v1/inventory/check",
			"application/json",
			bytes.NewBuffer(jsonData),
		)
		
		assert.NoError(suite.T(), err)
		assert.Equal(suite.T(), http.StatusOK, invResp.StatusCode)
		invResp.Body.Close()

		// 4. Reserve stock
		reservation := map[string]interface{}{
			"product_id": productID,
			"quantity":   2,
		}
		
		jsonData, _ = json.Marshal(reservation)
		resResp, err := suite.httpClient.Post(
			productBaseURL+"/api/v1/inventory/reserve",
			"application/json",
			bytes.NewBuffer(jsonData),
		)
		
		assert.NoError(suite.T(), err)
		assert.Equal(suite.T(), http.StatusOK, resResp.StatusCode)
		resResp.Body.Close()

		// 5. Verify stock was reduced
		productGetResp, err := suite.httpClient.Get(productBaseURL + "/api/v1/products/" + productID)
		assert.NoError(suite.T(), err)
		assert.Equal(suite.T(), http.StatusOK, productGetResp.StatusCode)
		
		var updatedProduct map[string]interface{}
		json.NewDecoder(productGetResp.Body).Decode(&updatedProduct)
		assert.Equal(suite.T(), float64(48), updatedProduct["stock"].(float64))
		productGetResp.Body.Close()

		// Cleanup
		suite.cleanupTestData(userID, productID)
	})
}

// waitForServices waits for all services to be ready
func (suite *APITestSuite) waitForServices() {
	services := []string{
		suite.baseURL,
		getEnv("PRODUCT_SERVICE_URL", "http://localhost:8081"),
		getEnv("SERVICE_DISCOVERY_URL", "http://localhost:8090"),
		getEnv("LOAD_BALANCER_URL", "http://localhost:8092"),
		getEnv("CIRCUIT_BREAKER_URL", "http://localhost:8091"),
	}

	for _, serviceURL := range services {
		suite.waitForService(serviceURL)
	}
}

// waitForService waits for a specific service to be ready
func (suite *APITestSuite) waitForService(serviceURL string) {
	maxRetries := 30
	for i := 0; i < maxRetries; i++ {
		resp, err := suite.httpClient.Get(serviceURL + "/health")
		if err == nil && resp.StatusCode == http.StatusOK {
			resp.Body.Close()
			return
		}
		if resp != nil {
			resp.Body.Close()
		}
		time.Sleep(2 * time.Second)
	}
	suite.T().Fatalf("Service %s did not become ready within timeout", serviceURL)
}

// cleanupTestData cleans up test data
func (suite *APITestSuite) cleanupTestData(userID, productID string) {
	// Delete user
	if userID != "" {
		req, _ := http.NewRequest("DELETE", suite.baseURL+"/api/v1/users/"+userID, nil)
		suite.httpClient.Do(req)
	}

	// Delete product
	if productID != "" {
		productBaseURL := getEnv("PRODUCT_SERVICE_URL", "http://localhost:8081")
		req, _ := http.NewRequest("DELETE", productBaseURL+"/api/v1/products/"+productID, nil)
		suite.httpClient.Do(req)
	}
}

// TestAPIIntegration runs the API integration test suite
func TestAPIIntegration(t *testing.T) {
	suite.Run(t, new(APITestSuite))
}

// getEnv gets environment variable with default value
func getEnv(key, defaultValue string) string {
	if value := os.Getenv(key); value != "" {
		return value
	}
	return defaultValue
}
