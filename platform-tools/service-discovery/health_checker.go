package main

import (
	"context"
	"fmt"
	"net/http"
	"sync"
	"time"
)

// HealthChecker performs health checks on services
type HealthChecker struct {
	interval    time.Duration
	timeout     time.Duration
	httpClient  *http.Client
	checks      map[string]*HealthCheckConfig
	mutex       sync.RWMutex
}

// HealthCheckConfig defines how to perform health checks for a service
type HealthCheckConfig struct {
	Type                string            `json:"type"`                  // http, tcp, grpc, custom
	Path                string            `json:"path"`                  // HTTP path for health check
	Port                int32             `json:"port"`                  // Port to check
	Headers             map[string]string `json:"headers"`               // HTTP headers
	ExpectedStatusCodes []int             `json:"expected_status_codes"` // Expected HTTP status codes
	Timeout             time.Duration     `json:"timeout"`               // Check timeout
	Interval            time.Duration     `json:"interval"`              // Check interval
	FailureThreshold    int               `json:"failure_threshold"`     // Failures before marking unhealthy
	SuccessThreshold    int               `json:"success_threshold"`     // Successes before marking healthy
	InitialDelay        time.Duration     `json:"initial_delay"`         // Initial delay before first check
}

// HealthCheckResult represents the result of a health check
type HealthCheckResult struct {
	Success     bool          `json:"success"`
	Message     string        `json:"message"`
	ResponseTime time.Duration `json:"response_time"`
	StatusCode   int           `json:"status_code,omitempty"`
	Timestamp    time.Time     `json:"timestamp"`
}

// NewHealthChecker creates a new health checker
func NewHealthChecker(interval time.Duration) *HealthChecker {
	return &HealthChecker{
		interval: interval,
		timeout:  10 * time.Second,
		httpClient: &http.Client{
			Timeout: 10 * time.Second,
		},
		checks: make(map[string]*HealthCheckConfig),
	}
}

// CheckService performs a health check on a service
func (hc *HealthChecker) CheckService(service *ServiceInfo) {
	hc.mutex.RLock()
	key := service.Namespace + "/" + service.Name
	config, exists := hc.checks[key]
	hc.mutex.RUnlock()
	
	if !exists {
		// Use default health check configuration
		config = hc.getDefaultHealthCheckConfig(service)
	}
	
	result := hc.performHealthCheck(service, config)
	hc.updateServiceHealth(service, result, config)
}

// RegisterHealthCheck registers a custom health check configuration for a service
func (hc *HealthChecker) RegisterHealthCheck(namespace, name string, config *HealthCheckConfig) {
	hc.mutex.Lock()
	defer hc.mutex.Unlock()
	
	key := namespace + "/" + name
	hc.checks[key] = config
}

// UnregisterHealthCheck removes a health check configuration
func (hc *HealthChecker) UnregisterHealthCheck(namespace, name string) {
	hc.mutex.Lock()
	defer hc.mutex.Unlock()
	
	key := namespace + "/" + name
	delete(hc.checks, key)
}

// GetHealthCheckConfig returns the health check configuration for a service
func (hc *HealthChecker) GetHealthCheckConfig(namespace, name string) *HealthCheckConfig {
	hc.mutex.RLock()
	defer hc.mutex.RUnlock()
	
	key := namespace + "/" + name
	if config, exists := hc.checks[key]; exists {
		return config
	}
	return nil
}

// performHealthCheck executes the actual health check
func (hc *HealthChecker) performHealthCheck(service *ServiceInfo, config *HealthCheckConfig) *HealthCheckResult {
	start := time.Now()
	
	switch config.Type {
	case "http", "https":
		return hc.performHTTPHealthCheck(service, config, start)
	case "tcp":
		return hc.performTCPHealthCheck(service, config, start)
	case "grpc":
		return hc.performGRPCHealthCheck(service, config, start)
	case "custom":
		return hc.performCustomHealthCheck(service, config, start)
	default:
		return &HealthCheckResult{
			Success:      false,
			Message:      fmt.Sprintf("Unknown health check type: %s", config.Type),
			ResponseTime: time.Since(start),
			Timestamp:    time.Now(),
		}
	}
}

// performHTTPHealthCheck performs an HTTP health check
func (hc *HealthChecker) performHTTPHealthCheck(service *ServiceInfo, config *HealthCheckConfig, start time.Time) *HealthCheckResult {
	// Find a healthy endpoint
	var endpoint *ServiceEndpoint
	for _, ep := range service.Endpoints {
		if ep.Ready {
			endpoint = &ep
			break
		}
	}
	
	if endpoint == nil {
		return &HealthCheckResult{
			Success:      false,
			Message:      "No ready endpoints available",
			ResponseTime: time.Since(start),
			Timestamp:    time.Now(),
		}
	}
	
	// Construct URL
	scheme := "http"
	if config.Type == "https" {
		scheme = "https"
	}
	
	port := config.Port
	if port == 0 {
		port = endpoint.Port
	}
	
	url := fmt.Sprintf("%s://%s:%d%s", scheme, endpoint.IP, port, config.Path)
	
	// Create request
	ctx, cancel := context.WithTimeout(context.Background(), config.Timeout)
	defer cancel()
	
	req, err := http.NewRequestWithContext(ctx, "GET", url, nil)
	if err != nil {
		return &HealthCheckResult{
			Success:      false,
			Message:      fmt.Sprintf("Failed to create request: %v", err),
			ResponseTime: time.Since(start),
			Timestamp:    time.Now(),
		}
	}
	
	// Add headers
	for key, value := range config.Headers {
		req.Header.Set(key, value)
	}
	
	// Perform request
	resp, err := hc.httpClient.Do(req)
	if err != nil {
		return &HealthCheckResult{
			Success:      false,
			Message:      fmt.Sprintf("HTTP request failed: %v", err),
			ResponseTime: time.Since(start),
			Timestamp:    time.Now(),
		}
	}
	defer resp.Body.Close()
	
	// Check status code
	success := hc.isExpectedStatusCode(resp.StatusCode, config.ExpectedStatusCodes)
	message := fmt.Sprintf("HTTP %d", resp.StatusCode)
	if !success {
		message = fmt.Sprintf("Unexpected status code: %d", resp.StatusCode)
	}
	
	return &HealthCheckResult{
		Success:      success,
		Message:      message,
		ResponseTime: time.Since(start),
		StatusCode:   resp.StatusCode,
		Timestamp:    time.Now(),
	}
}

// performTCPHealthCheck performs a TCP health check
func (hc *HealthChecker) performTCPHealthCheck(service *ServiceInfo, config *HealthCheckConfig, start time.Time) *HealthCheckResult {
	// Find a healthy endpoint
	var endpoint *ServiceEndpoint
	for _, ep := range service.Endpoints {
		if ep.Ready {
			endpoint = &ep
			break
		}
	}
	
	if endpoint == nil {
		return &HealthCheckResult{
			Success:      false,
			Message:      "No ready endpoints available",
			ResponseTime: time.Since(start),
			Timestamp:    time.Now(),
		}
	}
	
	port := config.Port
	if port == 0 {
		port = endpoint.Port
	}
	
	address := fmt.Sprintf("%s:%d", endpoint.IP, port)
	
	// Attempt TCP connection
	ctx, cancel := context.WithTimeout(context.Background(), config.Timeout)
	defer cancel()
	
	var d net.Dialer
	conn, err := d.DialContext(ctx, "tcp", address)
	if err != nil {
		return &HealthCheckResult{
			Success:      false,
			Message:      fmt.Sprintf("TCP connection failed: %v", err),
			ResponseTime: time.Since(start),
			Timestamp:    time.Now(),
		}
	}
	defer conn.Close()
	
	return &HealthCheckResult{
		Success:      true,
		Message:      "TCP connection successful",
		ResponseTime: time.Since(start),
		Timestamp:    time.Now(),
	}
}

// performGRPCHealthCheck performs a gRPC health check
func (hc *HealthChecker) performGRPCHealthCheck(service *ServiceInfo, config *HealthCheckConfig, start time.Time) *HealthCheckResult {
	// This would implement gRPC health checking protocol
	// For now, return a placeholder
	return &HealthCheckResult{
		Success:      false,
		Message:      "gRPC health check not implemented yet",
		ResponseTime: time.Since(start),
		Timestamp:    time.Now(),
	}
}

// performCustomHealthCheck performs a custom health check
func (hc *HealthChecker) performCustomHealthCheck(service *ServiceInfo, config *HealthCheckConfig, start time.Time) *HealthCheckResult {
	// This would allow for custom health check implementations
	// For now, return a placeholder
	return &HealthCheckResult{
		Success:      false,
		Message:      "Custom health check not implemented yet",
		ResponseTime: time.Since(start),
		Timestamp:    time.Now(),
	}
}

// updateServiceHealth updates the health status of a service based on check results
func (hc *HealthChecker) updateServiceHealth(service *ServiceInfo, result *HealthCheckResult, config *HealthCheckConfig) {
	currentHealth := &service.Health
	
	if result.Success {
		// Health check succeeded
		if currentHealth.Status == "healthy" {
			// Already healthy, just update timestamp
			currentHealth.LastChecked = result.Timestamp
		} else {
			// Check if we've had enough successes to mark as healthy
			if currentHealth.FailureCount > 0 {
				currentHealth.FailureCount--
			}
			
			if currentHealth.FailureCount == 0 {
				currentHealth.Status = "healthy"
				currentHealth.Message = result.Message
				currentHealth.LastChecked = result.Timestamp
			}
		}
	} else {
		// Health check failed
		currentHealth.FailureCount++
		currentHealth.LastChecked = result.Timestamp
		currentHealth.Message = result.Message
		
		// Check if we've exceeded the failure threshold
		if currentHealth.FailureCount >= config.FailureThreshold {
			currentHealth.Status = "unhealthy"
		}
	}
}

// getDefaultHealthCheckConfig returns a default health check configuration
func (hc *HealthChecker) getDefaultHealthCheckConfig(service *ServiceInfo) *HealthCheckConfig {
	// Try to determine the best default based on service annotations or ports
	config := &HealthCheckConfig{
		Type:                "http",
		Path:                "/health",
		Timeout:             5 * time.Second,
		Interval:            30 * time.Second,
		FailureThreshold:    3,
		SuccessThreshold:    1,
		InitialDelay:        10 * time.Second,
		ExpectedStatusCodes: []int{200, 204},
		Headers:             make(map[string]string),
	}
	
	// Check annotations for health check configuration
	if service.Annotations != nil {
		if path, exists := service.Annotations["health.microservices.io/path"]; exists {
			config.Path = path
		}
		if port, exists := service.Annotations["health.microservices.io/port"]; exists {
			if p, err := strconv.Atoi(port); err == nil {
				config.Port = int32(p)
			}
		}
		if checkType, exists := service.Annotations["health.microservices.io/type"]; exists {
			config.Type = checkType
		}
		if scheme, exists := service.Annotations["health.microservices.io/scheme"]; exists {
			if scheme == "https" {
				config.Type = "https"
			}
		}
	}
	
	// If no port specified, try to find a suitable port
	if config.Port == 0 && len(service.Ports) > 0 {
		// Prefer HTTP ports
		for _, port := range service.Ports {
			if port.Name == "http" || port.Name == "web" || port.Port == 80 || port.Port == 8080 {
				config.Port = port.Port
				break
			}
		}
		
		// If no HTTP port found, use the first port
		if config.Port == 0 {
			config.Port = service.Ports[0].Port
		}
	}
	
	return config
}

// isExpectedStatusCode checks if the status code is in the expected list
func (hc *HealthChecker) isExpectedStatusCode(statusCode int, expected []int) bool {
	if len(expected) == 0 {
		// Default to 2xx status codes
		return statusCode >= 200 && statusCode < 300
	}
	
	for _, code := range expected {
		if statusCode == code {
			return true
		}
	}
	
	return false
}

// GetHealthCheckStats returns statistics about health checks
func (hc *HealthChecker) GetHealthCheckStats() map[string]interface{} {
	hc.mutex.RLock()
	defer hc.mutex.RUnlock()
	
	return map[string]interface{}{
		"registered_checks": len(hc.checks),
		"check_interval":    hc.interval,
		"check_timeout":     hc.timeout,
	}
}
