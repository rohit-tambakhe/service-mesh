package main

import (
	"context"
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/gorilla/mux"
	"github.com/prometheus/client_golang/prometheus"
	"github.com/prometheus/client_golang/prometheus/promhttp"
	"k8s.io/client-go/kubernetes"
	"k8s.io/client-go/rest"
)

// ServiceDiscovery represents the main service discovery service
type ServiceDiscovery struct {
	kubeClient      kubernetes.Interface
	registry        *ServiceRegistry
	healthChecker   *HealthChecker
	metadataManager *MetadataManager
	metrics         *Metrics
	config          *Config
}

// Config holds configuration for the service discovery
type Config struct {
	Port                    string
	HealthCheckInterval     time.Duration
	ServiceSyncInterval     time.Duration
	MetricsEnabled          bool
	ConsulEnabled           bool
	ConsulAddress           string
	CrossClusterEnabled     bool
	FailoverEnabled         bool
	LoadBalancerIntegration bool
}

// ServiceInfo represents a discovered service
type ServiceInfo struct {
	Name        string            `json:"name"`
	Namespace   string            `json:"namespace"`
	ClusterIP   string            `json:"cluster_ip"`
	Ports       []ServicePort     `json:"ports"`
	Endpoints   []ServiceEndpoint `json:"endpoints"`
	Labels      map[string]string `json:"labels"`
	Annotations map[string]string `json:"annotations"`
	Health      HealthStatus      `json:"health"`
	Metadata    ServiceMetadata   `json:"metadata"`
	LastUpdated time.Time         `json:"last_updated"`
}

// ServicePort represents a service port
type ServicePort struct {
	Name       string `json:"name"`
	Port       int32  `json:"port"`
	TargetPort string `json:"target_port"`
	Protocol   string `json:"protocol"`
}

// ServiceEndpoint represents a service endpoint
type ServiceEndpoint struct {
	IP       string            `json:"ip"`
	Port     int32             `json:"port"`
	Ready    bool              `json:"ready"`
	NodeName string            `json:"node_name"`
	Zone     string            `json:"zone"`
	Metadata map[string]string `json:"metadata"`
}

// HealthStatus represents the health status of a service
type HealthStatus struct {
	Status      string    `json:"status"` // healthy, unhealthy, unknown
	LastChecked time.Time `json:"last_checked"`
	FailureCount int      `json:"failure_count"`
	Message     string    `json:"message"`
}

// ServiceMetadata represents additional service metadata
type ServiceMetadata struct {
	Version         string            `json:"version"`
	Environment     string            `json:"environment"`
	Owner           string            `json:"owner"`
	Dependencies    []string          `json:"dependencies"`
	LoadBalancing   LoadBalancingInfo `json:"load_balancing"`
	CircuitBreaker  CircuitBreakerInfo `json:"circuit_breaker"`
	CustomMetadata  map[string]string `json:"custom_metadata"`
}

// LoadBalancingInfo represents load balancing configuration
type LoadBalancingInfo struct {
	Strategy string            `json:"strategy"` // round-robin, weighted, least-connections, geographic
	Weights  map[string]int    `json:"weights"`
	Config   map[string]string `json:"config"`
}

// CircuitBreakerInfo represents circuit breaker configuration
type CircuitBreakerInfo struct {
	Enabled          bool   `json:"enabled"`
	FailureThreshold int    `json:"failure_threshold"`
	TimeoutSeconds   int    `json:"timeout_seconds"`
	FallbackService  string `json:"fallback_service"`
}

// Metrics holds Prometheus metrics
type Metrics struct {
	ServicesDiscovered prometheus.Gauge
	HealthChecks       prometheus.Counter
	FailedHealthChecks prometheus.Counter
	RegistryUpdates    prometheus.Counter
	APIRequests        *prometheus.CounterVec
	ResponseTime       *prometheus.HistogramVec
}

// NewServiceDiscovery creates a new service discovery instance
func NewServiceDiscovery(config *Config) (*ServiceDiscovery, error) {
	// Create Kubernetes client
	kubeConfig, err := rest.InClusterConfig()
	if err != nil {
		return nil, fmt.Errorf("failed to create kubernetes config: %w", err)
	}

	kubeClient, err := kubernetes.NewForConfig(kubeConfig)
	if err != nil {
		return nil, fmt.Errorf("failed to create kubernetes client: %w", err)
	}

	// Initialize components
	registry := NewServiceRegistry()
	healthChecker := NewHealthChecker(config.HealthCheckInterval)
	metadataManager := NewMetadataManager()
	metrics := NewMetrics()

	// Register Prometheus metrics
	if config.MetricsEnabled {
		prometheus.MustRegister(
			metrics.ServicesDiscovered,
			metrics.HealthChecks,
			metrics.FailedHealthChecks,
			metrics.RegistryUpdates,
			metrics.APIRequests,
			metrics.ResponseTime,
		)
	}

	return &ServiceDiscovery{
		kubeClient:      kubeClient,
		registry:        registry,
		healthChecker:   healthChecker,
		metadataManager: metadataManager,
		metrics:         metrics,
		config:          config,
	}, nil
}

// Start starts the service discovery service
func (sd *ServiceDiscovery) Start(ctx context.Context) error {
	log.Println("Starting Service Discovery service...")

	// Start background processes
	go sd.startServiceSync(ctx)
	go sd.startHealthChecking(ctx)
	go sd.startMetadataSync(ctx)

	// Setup HTTP server
	router := sd.setupRoutes()
	server := &http.Server{
		Addr:    ":" + sd.config.Port,
		Handler: router,
	}

	// Start server
	go func() {
		log.Printf("Service Discovery API listening on port %s", sd.config.Port)
		if err := server.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			log.Printf("HTTP server error: %v", err)
		}
	}()

	// Wait for context cancellation
	<-ctx.Done()

	// Graceful shutdown
	log.Println("Shutting down Service Discovery service...")
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()

	return server.Shutdown(shutdownCtx)
}

// setupRoutes sets up HTTP routes
func (sd *ServiceDiscovery) setupRoutes() *mux.Router {
	router := mux.NewRouter()

	// API routes
	api := router.PathPrefix("/api/v1").Subrouter()
	api.Use(sd.metricsMiddleware)

	// Service discovery endpoints
	api.HandleFunc("/services", sd.handleGetServices).Methods("GET")
	api.HandleFunc("/services/{namespace}", sd.handleGetServicesByNamespace).Methods("GET")
	api.HandleFunc("/services/{namespace}/{name}", sd.handleGetService).Methods("GET")
	api.HandleFunc("/services/{namespace}/{name}/endpoints", sd.handleGetServiceEndpoints).Methods("GET")
	api.HandleFunc("/services/{namespace}/{name}/health", sd.handleGetServiceHealth).Methods("GET")
	api.HandleFunc("/services/{namespace}/{name}/metadata", sd.handleGetServiceMetadata).Methods("GET")

	// Service registration (for external services)
	api.HandleFunc("/services/{namespace}/{name}", sd.handleRegisterService).Methods("POST")
	api.HandleFunc("/services/{namespace}/{name}", sd.handleUpdateService).Methods("PUT")
	api.HandleFunc("/services/{namespace}/{name}", sd.handleDeregisterService).Methods("DELETE")

	// Load balancer integration
	api.HandleFunc("/loadbalancer/endpoints/{namespace}/{name}", sd.handleGetLoadBalancerEndpoints).Methods("GET")
	api.HandleFunc("/loadbalancer/weights/{namespace}/{name}", sd.handleUpdateLoadBalancerWeights).Methods("PUT")

	// Health and status endpoints
	router.HandleFunc("/health", sd.handleHealth).Methods("GET")
	router.HandleFunc("/ready", sd.handleReady).Methods("GET")
	router.HandleFunc("/status", sd.handleStatus).Methods("GET")

	// Metrics endpoint
	if sd.config.MetricsEnabled {
		router.Handle("/metrics", promhttp.Handler())
	}

	return router
}

// HTTP Handlers

func (sd *ServiceDiscovery) handleGetServices(w http.ResponseWriter, r *http.Request) {
	services := sd.registry.GetAllServices()
	sd.respondJSON(w, services)
}

func (sd *ServiceDiscovery) handleGetServicesByNamespace(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	namespace := vars["namespace"]
	
	services := sd.registry.GetServicesByNamespace(namespace)
	sd.respondJSON(w, services)
}

func (sd *ServiceDiscovery) handleGetService(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	namespace := vars["namespace"]
	name := vars["name"]
	
	service := sd.registry.GetService(namespace, name)
	if service == nil {
		http.Error(w, "Service not found", http.StatusNotFound)
		return
	}
	
	sd.respondJSON(w, service)
}

func (sd *ServiceDiscovery) handleGetServiceEndpoints(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	namespace := vars["namespace"]
	name := vars["name"]
	
	service := sd.registry.GetService(namespace, name)
	if service == nil {
		http.Error(w, "Service not found", http.StatusNotFound)
		return
	}
	
	sd.respondJSON(w, service.Endpoints)
}

func (sd *ServiceDiscovery) handleGetServiceHealth(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	namespace := vars["namespace"]
	name := vars["name"]
	
	service := sd.registry.GetService(namespace, name)
	if service == nil {
		http.Error(w, "Service not found", http.StatusNotFound)
		return
	}
	
	sd.respondJSON(w, service.Health)
}

func (sd *ServiceDiscovery) handleGetServiceMetadata(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	namespace := vars["namespace"]
	name := vars["name"]
	
	service := sd.registry.GetService(namespace, name)
	if service == nil {
		http.Error(w, "Service not found", http.StatusNotFound)
		return
	}
	
	sd.respondJSON(w, service.Metadata)
}

func (sd *ServiceDiscovery) handleRegisterService(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	namespace := vars["namespace"]
	name := vars["name"]
	
	var service ServiceInfo
	if err := json.NewDecoder(r.Body).Decode(&service); err != nil {
		http.Error(w, "Invalid JSON", http.StatusBadRequest)
		return
	}
	
	service.Name = name
	service.Namespace = namespace
	service.LastUpdated = time.Now()
	
	sd.registry.RegisterService(&service)
	sd.metrics.RegistryUpdates.Inc()
	
	w.WriteHeader(http.StatusCreated)
	sd.respondJSON(w, service)
}

func (sd *ServiceDiscovery) handleUpdateService(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	namespace := vars["namespace"]
	name := vars["name"]
	
	var updates ServiceInfo
	if err := json.NewDecoder(r.Body).Decode(&updates); err != nil {
		http.Error(w, "Invalid JSON", http.StatusBadRequest)
		return
	}
	
	if sd.registry.UpdateService(namespace, name, &updates) {
		sd.metrics.RegistryUpdates.Inc()
		sd.respondJSON(w, updates)
	} else {
		http.Error(w, "Service not found", http.StatusNotFound)
	}
}

func (sd *ServiceDiscovery) handleDeregisterService(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	namespace := vars["namespace"]
	name := vars["name"]
	
	if sd.registry.DeregisterService(namespace, name) {
		sd.metrics.RegistryUpdates.Inc()
		w.WriteHeader(http.StatusNoContent)
	} else {
		http.Error(w, "Service not found", http.StatusNotFound)
	}
}

func (sd *ServiceDiscovery) handleGetLoadBalancerEndpoints(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	namespace := vars["namespace"]
	name := vars["name"]
	
	endpoints := sd.getLoadBalancerEndpoints(namespace, name)
	sd.respondJSON(w, endpoints)
}

func (sd *ServiceDiscovery) handleUpdateLoadBalancerWeights(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	namespace := vars["namespace"]
	name := vars["name"]
	
	var weights map[string]int
	if err := json.NewDecoder(r.Body).Decode(&weights); err != nil {
		http.Error(w, "Invalid JSON", http.StatusBadRequest)
		return
	}
	
	if sd.updateLoadBalancerWeights(namespace, name, weights) {
		w.WriteHeader(http.StatusOK)
	} else {
		http.Error(w, "Service not found", http.StatusNotFound)
	}
}

func (sd *ServiceDiscovery) handleHealth(w http.ResponseWriter, r *http.Request) {
	w.WriteHeader(http.StatusOK)
	w.Write([]byte("OK"))
}

func (sd *ServiceDiscovery) handleReady(w http.ResponseWriter, r *http.Request) {
	// Check if service is ready (can connect to Kubernetes API, etc.)
	if sd.isReady() {
		w.WriteHeader(http.StatusOK)
		w.Write([]byte("Ready"))
	} else {
		w.WriteHeader(http.StatusServiceUnavailable)
		w.Write([]byte("Not Ready"))
	}
}

func (sd *ServiceDiscovery) handleStatus(w http.ResponseWriter, r *http.Request) {
	status := map[string]interface{}{
		"status": "running",
		"services_count": sd.registry.GetServiceCount(),
		"healthy_services": sd.registry.GetHealthyServiceCount(),
		"last_sync": sd.registry.GetLastSyncTime(),
		"uptime": time.Since(sd.registry.GetStartTime()),
	}
	
	sd.respondJSON(w, status)
}

// Helper methods

func (sd *ServiceDiscovery) respondJSON(w http.ResponseWriter, data interface{}) {
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(data)
}

func (sd *ServiceDiscovery) metricsMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if sd.config.MetricsEnabled {
			start := time.Now()
			sd.metrics.APIRequests.WithLabelValues(r.Method, r.URL.Path).Inc()
			
			next.ServeHTTP(w, r)
			
			duration := time.Since(start)
			sd.metrics.ResponseTime.WithLabelValues(r.Method, r.URL.Path).Observe(duration.Seconds())
		} else {
			next.ServeHTTP(w, r)
		}
	})
}

func (sd *ServiceDiscovery) isReady() bool {
	// Check Kubernetes API connectivity
	_, err := sd.kubeClient.CoreV1().Namespaces().List(context.TODO(), metav1.ListOptions{Limit: 1})
	return err == nil
}

func (sd *ServiceDiscovery) getLoadBalancerEndpoints(namespace, name string) []ServiceEndpoint {
	service := sd.registry.GetService(namespace, name)
	if service == nil {
		return []ServiceEndpoint{}
	}
	
	// Filter healthy endpoints and apply load balancing logic
	var healthyEndpoints []ServiceEndpoint
	for _, endpoint := range service.Endpoints {
		if endpoint.Ready && service.Health.Status == "healthy" {
			healthyEndpoints = append(healthyEndpoints, endpoint)
		}
	}
	
	return healthyEndpoints
}

func (sd *ServiceDiscovery) updateLoadBalancerWeights(namespace, name string, weights map[string]int) bool {
	service := sd.registry.GetService(namespace, name)
	if service == nil {
		return false
	}
	
	service.Metadata.LoadBalancing.Weights = weights
	service.LastUpdated = time.Now()
	
	return true
}

// Background processes

func (sd *ServiceDiscovery) startServiceSync(ctx context.Context) {
	ticker := time.NewTicker(sd.config.ServiceSyncInterval)
	defer ticker.Stop()
	
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			sd.syncServices()
		}
	}
}

func (sd *ServiceDiscovery) startHealthChecking(ctx context.Context) {
	ticker := time.NewTicker(sd.config.HealthCheckInterval)
	defer ticker.Stop()
	
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			sd.performHealthChecks()
		}
	}
}

func (sd *ServiceDiscovery) startMetadataSync(ctx context.Context) {
	ticker := time.NewTicker(30 * time.Second) // Sync metadata every 30 seconds
	defer ticker.Stop()
	
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			sd.syncMetadata()
		}
	}
}

func (sd *ServiceDiscovery) syncServices() {
	// Implementation for syncing services from Kubernetes API
	log.Println("Syncing services from Kubernetes API...")
	
	// This would contain the actual logic to:
	// 1. List all services from Kubernetes
	// 2. Get endpoints for each service
	// 3. Update the service registry
	// 4. Handle cross-cluster discovery if enabled
	
	sd.metrics.RegistryUpdates.Inc()
}

func (sd *ServiceDiscovery) performHealthChecks() {
	// Implementation for performing health checks
	log.Println("Performing health checks...")
	
	services := sd.registry.GetAllServices()
	for _, service := range services {
		sd.healthChecker.CheckService(service)
		sd.metrics.HealthChecks.Inc()
	}
}

func (sd *ServiceDiscovery) syncMetadata() {
	// Implementation for syncing service metadata
	log.Println("Syncing service metadata...")
	
	// This would contain logic to:
	// 1. Read annotations and labels from Kubernetes services
	// 2. Parse and update service metadata
	// 3. Handle load balancing and circuit breaker configurations
}

// NewMetrics creates new Prometheus metrics
func NewMetrics() *Metrics {
	return &Metrics{
		ServicesDiscovered: prometheus.NewGauge(prometheus.GaugeOpts{
			Name: "service_discovery_services_total",
			Help: "Total number of discovered services",
		}),
		HealthChecks: prometheus.NewCounter(prometheus.CounterOpts{
			Name: "service_discovery_health_checks_total",
			Help: "Total number of health checks performed",
		}),
		FailedHealthChecks: prometheus.NewCounter(prometheus.CounterOpts{
			Name: "service_discovery_failed_health_checks_total",
			Help: "Total number of failed health checks",
		}),
		RegistryUpdates: prometheus.NewCounter(prometheus.CounterOpts{
			Name: "service_discovery_registry_updates_total",
			Help: "Total number of service registry updates",
		}),
		APIRequests: prometheus.NewCounterVec(
			prometheus.CounterOpts{
				Name: "service_discovery_api_requests_total",
				Help: "Total number of API requests",
			},
			[]string{"method", "path"},
		),
		ResponseTime: prometheus.NewHistogramVec(
			prometheus.HistogramOpts{
				Name: "service_discovery_api_response_time_seconds",
				Help: "API response time in seconds",
			},
			[]string{"method", "path"},
		),
	}
}

// Main function
func main() {
	config := &Config{
		Port:                    getEnv("PORT", "8080"),
		HealthCheckInterval:     getDurationEnv("HEALTH_CHECK_INTERVAL", 30*time.Second),
		ServiceSyncInterval:     getDurationEnv("SERVICE_SYNC_INTERVAL", 10*time.Second),
		MetricsEnabled:          getBoolEnv("METRICS_ENABLED", true),
		ConsulEnabled:           getBoolEnv("CONSUL_ENABLED", false),
		ConsulAddress:           getEnv("CONSUL_ADDRESS", "consul.consul.svc.cluster.local:8500"),
		CrossClusterEnabled:     getBoolEnv("CROSS_CLUSTER_ENABLED", false),
		FailoverEnabled:         getBoolEnv("FAILOVER_ENABLED", true),
		LoadBalancerIntegration: getBoolEnv("LOAD_BALANCER_INTEGRATION", true),
	}

	sd, err := NewServiceDiscovery(config)
	if err != nil {
		log.Fatalf("Failed to create service discovery: %v", err)
	}

	// Setup signal handling
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()

	sigChan := make(chan os.Signal, 1)
	signal.Notify(sigChan, syscall.SIGINT, syscall.SIGTERM)

	go func() {
		<-sigChan
		log.Println("Received shutdown signal")
		cancel()
	}()

	// Start service discovery
	if err := sd.Start(ctx); err != nil {
		log.Fatalf("Service discovery failed: %v", err)
	}
}

// Utility functions for environment variables
func getEnv(key, defaultValue string) string {
	if value := os.Getenv(key); value != "" {
		return value
	}
	return defaultValue
}

func getBoolEnv(key string, defaultValue bool) bool {
	if value := os.Getenv(key); value != "" {
		return value == "true"
	}
	return defaultValue
}

func getDurationEnv(key string, defaultValue time.Duration) time.Duration {
	if value := os.Getenv(key); value != "" {
		if duration, err := time.ParseDuration(value); err == nil {
			return duration
		}
	}
	return defaultValue
}
