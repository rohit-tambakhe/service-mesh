package main

import (
	"context"
	"encoding/json"
	"fmt"
	"log"
	"math/rand"
	"net/http"
	"net/http/httputil"
	"net/url"
	"os"
	"os/signal"
	"sort"
	"strconv"
	"sync"
	"syscall"
	"time"

	"github.com/gorilla/mux"
	"github.com/prometheus/client_golang/prometheus"
	"github.com/prometheus/client_golang/prometheus/promhttp"
)

// LoadBalancerService represents the main load balancer service
type LoadBalancerService struct {
	strategies          map[string]LoadBalancingStrategy
	backends            map[string][]*Backend
	healthChecker       *HealthChecker
	circuitBreakers     map[string]*CircuitBreakerClient
	metrics             *Metrics
	config              *Config
	mutex               sync.RWMutex
	serviceDiscoveryURL string
}

// Config holds configuration for the load balancer service
type Config struct {
	Port                    string
	ServiceDiscoveryURL     string
	CircuitBreakerURL       string
	HealthCheckInterval     time.Duration
	MetricsEnabled          bool
	DefaultStrategy         string
	MaxRetries              int
	RetryDelay              time.Duration
	ConnectionTimeout       time.Duration
	ResponseHeaderTimeout   time.Duration
	IdleConnTimeout         time.Duration
	MaxIdleConns            int
	MaxIdleConnsPerHost     int
}

// Backend represents a backend server
type Backend struct {
	ID                string            `json:"id"`
	URL               *url.URL          `json:"url"`
	Weight            int               `json:"weight"`
	MaxConnections    int               `json:"max_connections"`
	CurrentConnections int              `json:"current_connections"`
	Health            HealthStatus      `json:"health"`
	Metadata          map[string]string `json:"metadata"`
	Zone              string            `json:"zone"`
	Region            string            `json:"region"`
	LastUsed          time.Time         `json:"last_used"`
	ResponseTime      time.Duration     `json:"response_time"`
	ErrorRate         float64           `json:"error_rate"`
	RequestCount      int64             `json:"request_count"`
	SuccessCount      int64             `json:"success_count"`
	FailureCount      int64             `json:"failure_count"`
	mutex             sync.RWMutex
}

// HealthStatus represents the health status of a backend
type HealthStatus struct {
	Status      string    `json:"status"` // healthy, unhealthy, unknown
	LastChecked time.Time `json:"last_checked"`
	FailureCount int      `json:"failure_count"`
	Message     string    `json:"message"`
}

// LoadBalancingStrategy defines the interface for load balancing strategies
type LoadBalancingStrategy interface {
	Select(backends []*Backend, request *http.Request) *Backend
	Name() string
	UpdateWeights(backends []*Backend, weights map[string]int)
}

// RoundRobinStrategy implements round-robin load balancing
type RoundRobinStrategy struct {
	current map[string]int
	mutex   sync.Mutex
}

// WeightedRoundRobinStrategy implements weighted round-robin load balancing
type WeightedRoundRobinStrategy struct {
	current map[string]int
	weights map[string][]int
	mutex   sync.Mutex
}

// LeastConnectionsStrategy implements least connections load balancing
type LeastConnectionsStrategy struct{}

// GeographicStrategy implements geographic-based load balancing
type GeographicStrategy struct {
	preferredZones   []string
	fallbackStrategy LoadBalancingStrategy
}

// ConsistentHashStrategy implements consistent hashing load balancing
type ConsistentHashStrategy struct {
	hashRing map[uint32]*Backend
	mutex    sync.RWMutex
}

// CircuitBreakerClient represents a circuit breaker client
type CircuitBreakerClient struct {
	baseURL    string
	httpClient *http.Client
}

// HealthChecker manages health checks for backends
type HealthChecker struct {
	interval   time.Duration
	timeout    time.Duration
	httpClient *http.Client
}

// Metrics holds Prometheus metrics
type Metrics struct {
	RequestsTotal       *prometheus.CounterVec
	RequestDuration     *prometheus.HistogramVec
	BackendConnections  *prometheus.GaugeVec
	BackendHealth       *prometheus.GaugeVec
	BackendResponseTime *prometheus.HistogramVec
	LoadBalancerErrors  *prometheus.CounterVec
	CircuitBreakerState *prometheus.GaugeVec
}

// NewLoadBalancerService creates a new load balancer service
func NewLoadBalancerService(config *Config) (*LoadBalancerService, error) {
	// Initialize strategies
	strategies := make(map[string]LoadBalancingStrategy)
	strategies["round-robin"] = &RoundRobinStrategy{
		current: make(map[string]int),
	}
	strategies["weighted-round-robin"] = &WeightedRoundRobinStrategy{
		current: make(map[string]int),
		weights: make(map[string][]int),
	}
	strategies["least-connections"] = &LeastConnectionsStrategy{}
	strategies["geographic"] = &GeographicStrategy{
		preferredZones:   []string{"us-west-1", "us-west-2", "us-east-1"},
		fallbackStrategy: strategies["round-robin"],
	}
	strategies["consistent-hash"] = &ConsistentHashStrategy{
		hashRing: make(map[uint32]*Backend),
	}

	// Initialize health checker
	healthChecker := &HealthChecker{
		interval: config.HealthCheckInterval,
		timeout:  30 * time.Second,
		httpClient: &http.Client{
			Timeout: 30 * time.Second,
		},
	}

	// Initialize circuit breaker clients
	circuitBreakers := make(map[string]*CircuitBreakerClient)

	// Initialize metrics
	metrics := &Metrics{
		RequestsTotal: prometheus.NewCounterVec(
			prometheus.CounterOpts{
				Name: "load_balancer_requests_total",
				Help: "Total number of requests processed by load balancer",
			},
			[]string{"service", "backend", "method", "status"},
		),
		RequestDuration: prometheus.NewHistogramVec(
			prometheus.HistogramOpts{
				Name: "load_balancer_request_duration_seconds",
				Help: "Request duration for load balancer",
			},
			[]string{"service", "backend", "method"},
		),
		BackendConnections: prometheus.NewGaugeVec(
			prometheus.GaugeOpts{
				Name: "load_balancer_backend_connections",
				Help: "Current connections to backends",
			},
			[]string{"service", "backend"},
		),
		BackendHealth: prometheus.NewGaugeVec(
			prometheus.GaugeOpts{
				Name: "load_balancer_backend_health",
				Help: "Backend health status (1=healthy, 0=unhealthy)",
			},
			[]string{"service", "backend"},
		),
		BackendResponseTime: prometheus.NewHistogramVec(
			prometheus.HistogramOpts{
				Name: "load_balancer_backend_response_time_seconds",
				Help: "Backend response time",
			},
			[]string{"service", "backend"},
		),
		LoadBalancerErrors: prometheus.NewCounterVec(
			prometheus.CounterOpts{
				Name: "load_balancer_errors_total",
				Help: "Total number of load balancer errors",
			},
			[]string{"service", "backend", "error_type"},
		),
		CircuitBreakerState: prometheus.NewGaugeVec(
			prometheus.GaugeOpts{
				Name: "load_balancer_circuit_breaker_state",
				Help: "Circuit breaker state (0=closed, 1=open, 2=half-open)",
			},
			[]string{"service", "backend"},
		),
	}

	// Register metrics
	if config.MetricsEnabled {
		prometheus.MustRegister(
			metrics.RequestsTotal,
			metrics.RequestDuration,
			metrics.BackendConnections,
			metrics.BackendHealth,
			metrics.BackendResponseTime,
			metrics.LoadBalancerErrors,
			metrics.CircuitBreakerState,
		)
	}

	return &LoadBalancerService{
		strategies:          strategies,
		backends:            make(map[string][]*Backend),
		healthChecker:       healthChecker,
		circuitBreakers:     circuitBreakers,
		metrics:             metrics,
		config:              config,
		serviceDiscoveryURL: config.ServiceDiscoveryURL,
	}, nil
}

// Start starts the load balancer service
func (lbs *LoadBalancerService) Start(ctx context.Context) error {
	log.Println("Starting Load Balancer Service...")

	// Start health checking
	go lbs.startHealthChecking(ctx)

	// Start service discovery sync
	go lbs.startServiceDiscoverySync(ctx)

	// Setup HTTP server
	router := lbs.setupRoutes()
	server := &http.Server{
		Addr:    ":" + lbs.config.Port,
		Handler: router,
	}

	// Start server
	go func() {
		log.Printf("Load Balancer Service listening on port %s", lbs.config.Port)
		if err := server.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			log.Printf("HTTP server error: %v", err)
		}
	}()

	// Wait for context cancellation
	<-ctx.Done()

	// Graceful shutdown
	log.Println("Shutting down Load Balancer Service...")
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()

	return server.Shutdown(shutdownCtx)
}

// setupRoutes sets up HTTP routes
func (lbs *LoadBalancerService) setupRoutes() *mux.Router {
	router := mux.NewRouter()

	// Middleware
	router.Use(lbs.loggingMiddleware)
	router.Use(lbs.metricsMiddleware)

	// API routes
	api := router.PathPrefix("/api/v1").Subrouter()

	// Load balancer management
	api.HandleFunc("/backends", lbs.handleGetBackends).Methods("GET")
	api.HandleFunc("/backends", lbs.handleAddBackend).Methods("POST")
	api.HandleFunc("/backends/{service}/{id}", lbs.handleGetBackend).Methods("GET")
	api.HandleFunc("/backends/{service}/{id}", lbs.handleUpdateBackend).Methods("PUT")
	api.HandleFunc("/backends/{service}/{id}", lbs.handleDeleteBackend).Methods("DELETE")
	api.HandleFunc("/backends/{service}/{id}/health", lbs.handleGetBackendHealth).Methods("GET")

	// Strategy management
	api.HandleFunc("/strategies", lbs.handleGetStrategies).Methods("GET")
	api.HandleFunc("/strategies/{service}", lbs.handleGetServiceStrategy).Methods("GET")
	api.HandleFunc("/strategies/{service}", lbs.handleSetServiceStrategy).Methods("PUT")
	api.HandleFunc("/strategies/{service}/weights", lbs.handleUpdateWeights).Methods("PUT")

	// Circuit breaker integration
	api.HandleFunc("/circuit-breakers/{service}", lbs.handleGetCircuitBreakerStatus).Methods("GET")
	api.HandleFunc("/circuit-breakers/{service}/reset", lbs.handleResetCircuitBreaker).Methods("POST")

	// Load balancing endpoints
	api.PathPrefix("/proxy/{service}").HandlerFunc(lbs.handleProxy)

	// Health endpoints
	router.HandleFunc("/health", lbs.handleHealth).Methods("GET")
	router.HandleFunc("/ready", lbs.handleReady).Methods("GET")
	router.HandleFunc("/metrics", promhttp.Handler().ServeHTTP).Methods("GET")

	return router
}

// Load Balancing Strategies Implementation

func (rr *RoundRobinStrategy) Select(backends []*Backend, request *http.Request) *Backend {
	if len(backends) == 0 {
		return nil
	}

	rr.mutex.Lock()
	defer rr.mutex.Unlock()

	service := extractServiceFromRequest(request)
	current := rr.current[service]
	
	// Filter healthy backends
	healthyBackends := make([]*Backend, 0, len(backends))
	for _, backend := range backends {
		if backend.Health.Status == "healthy" {
			healthyBackends = append(healthyBackends, backend)
		}
	}

	if len(healthyBackends) == 0 {
		return nil
	}

	selected := healthyBackends[current%len(healthyBackends)]
	rr.current[service] = (current + 1) % len(healthyBackends)
	
	return selected
}

func (rr *RoundRobinStrategy) Name() string {
	return "round-robin"
}

func (rr *RoundRobinStrategy) UpdateWeights(backends []*Backend, weights map[string]int) {
	// Round robin doesn't use weights
}

func (wrr *WeightedRoundRobinStrategy) Select(backends []*Backend, request *http.Request) *Backend {
	if len(backends) == 0 {
		return nil
	}

	wrr.mutex.Lock()
	defer wrr.mutex.Unlock()

	service := extractServiceFromRequest(request)
	
	// Filter healthy backends
	healthyBackends := make([]*Backend, 0, len(backends))
	for _, backend := range backends {
		if backend.Health.Status == "healthy" {
			healthyBackends = append(healthyBackends, backend)
		}
	}

	if len(healthyBackends) == 0 {
		return nil
	}

	// Build weighted list if not exists
	if _, exists := wrr.weights[service]; !exists {
		wrr.buildWeightedList(service, healthyBackends)
	}

	weightedList := wrr.weights[service]
	if len(weightedList) == 0 {
		return healthyBackends[0]
	}

	current := wrr.current[service]
	selectedIndex := weightedList[current%len(weightedList)]
	wrr.current[service] = (current + 1) % len(weightedList)

	if selectedIndex < len(healthyBackends) {
		return healthyBackends[selectedIndex]
	}

	return healthyBackends[0]
}

func (wrr *WeightedRoundRobinStrategy) buildWeightedList(service string, backends []*Backend) {
	var weightedList []int
	for i, backend := range backends {
		weight := backend.Weight
		if weight <= 0 {
			weight = 1
		}
		for j := 0; j < weight; j++ {
			weightedList = append(weightedList, i)
		}
	}
	wrr.weights[service] = weightedList
}

func (wrr *WeightedRoundRobinStrategy) Name() string {
	return "weighted-round-robin"
}

func (wrr *WeightedRoundRobinStrategy) UpdateWeights(backends []*Backend, weights map[string]int) {
	wrr.mutex.Lock()
	defer wrr.mutex.Unlock()

	for _, backend := range backends {
		if weight, exists := weights[backend.ID]; exists {
			backend.Weight = weight
		}
	}

	// Clear cached weighted lists to force rebuild
	wrr.weights = make(map[string][]int)
}

func (lc *LeastConnectionsStrategy) Select(backends []*Backend, request *http.Request) *Backend {
	if len(backends) == 0 {
		return nil
	}

	// Filter healthy backends
	healthyBackends := make([]*Backend, 0, len(backends))
	for _, backend := range backends {
		if backend.Health.Status == "healthy" {
			healthyBackends = append(healthyBackends, backend)
		}
	}

	if len(healthyBackends) == 0 {
		return nil
	}

	// Find backend with least connections
	var selected *Backend
	minConnections := int(^uint(0) >> 1) // Max int

	for _, backend := range healthyBackends {
		backend.mutex.RLock()
		connections := backend.CurrentConnections
		backend.mutex.RUnlock()

		if connections < minConnections {
			minConnections = connections
			selected = backend
		}
	}

	return selected
}

func (lc *LeastConnectionsStrategy) Name() string {
	return "least-connections"
}

func (lc *LeastConnectionsStrategy) UpdateWeights(backends []*Backend, weights map[string]int) {
	// Least connections doesn't use weights
}

func (gs *GeographicStrategy) Select(backends []*Backend, request *http.Request) *Backend {
	if len(backends) == 0 {
		return nil
	}

	// Filter healthy backends
	healthyBackends := make([]*Backend, 0, len(backends))
	for _, backend := range backends {
		if backend.Health.Status == "healthy" {
			healthyBackends = append(healthyBackends, backend)
		}
	}

	if len(healthyBackends) == 0 {
		return nil
	}

	// Extract client zone from request headers or IP
	clientZone := extractClientZone(request)

	// Try to find backend in preferred zones
	for _, zone := range gs.preferredZones {
		if zone == clientZone {
			for _, backend := range healthyBackends {
				if backend.Zone == zone {
					return backend
				}
			}
		}
	}

	// Fallback to other strategy
	return gs.fallbackStrategy.Select(healthyBackends, request)
}

func (gs *GeographicStrategy) Name() string {
	return "geographic"
}

func (gs *GeographicStrategy) UpdateWeights(backends []*Backend, weights map[string]int) {
	if gs.fallbackStrategy != nil {
		gs.fallbackStrategy.UpdateWeights(backends, weights)
	}
}

func (ch *ConsistentHashStrategy) Select(backends []*Backend, request *http.Request) *Backend {
	if len(backends) == 0 {
		return nil
	}

	ch.mutex.RLock()
	defer ch.mutex.RUnlock()

	// Filter healthy backends
	healthyBackends := make([]*Backend, 0, len(backends))
	for _, backend := range backends {
		if backend.Health.Status == "healthy" {
			healthyBackends = append(healthyBackends, backend)
		}
	}

	if len(healthyBackends) == 0 {
		return nil
	}

	// Rebuild hash ring if needed
	if len(ch.hashRing) != len(healthyBackends)*100 { // 100 virtual nodes per backend
		ch.rebuildHashRing(healthyBackends)
	}

	// Hash the request
	hash := hashRequest(request)

	// Find the closest backend
	var keys []uint32
	for k := range ch.hashRing {
		keys = append(keys, k)
	}
	sort.Slice(keys, func(i, j int) bool { return keys[i] < keys[j] })

	for _, key := range keys {
		if key >= hash {
			return ch.hashRing[key]
		}
	}

	// Wrap around to the first key
	if len(keys) > 0 {
		return ch.hashRing[keys[0]]
	}

	return healthyBackends[0]
}

func (ch *ConsistentHashStrategy) rebuildHashRing(backends []*Backend) {
	ch.hashRing = make(map[uint32]*Backend)
	
	for _, backend := range backends {
		for i := 0; i < 100; i++ { // 100 virtual nodes
			hash := hashString(fmt.Sprintf("%s-%d", backend.ID, i))
			ch.hashRing[hash] = backend
		}
	}
}

func (ch *ConsistentHashStrategy) Name() string {
	return "consistent-hash"
}

func (ch *ConsistentHashStrategy) UpdateWeights(backends []*Backend, weights map[string]int) {
	ch.mutex.Lock()
	defer ch.mutex.Unlock()
	
	// Rebuild hash ring with new weights
	ch.hashRing = make(map[uint32]*Backend)
	
	for _, backend := range backends {
		weight := backend.Weight
		if w, exists := weights[backend.ID]; exists {
			weight = w
			backend.Weight = w
		}
		if weight <= 0 {
			weight = 1
		}
		
		// More virtual nodes for higher weights
		virtualNodes := weight * 50
		for i := 0; i < virtualNodes; i++ {
			hash := hashString(fmt.Sprintf("%s-%d", backend.ID, i))
			ch.hashRing[hash] = backend
		}
	}
}

// HTTP Handlers

func (lbs *LoadBalancerService) handleGetBackends(w http.ResponseWriter, r *http.Request) {
	lbs.mutex.RLock()
	defer lbs.mutex.RUnlock()

	result := make(map[string][]*Backend)
	for service, backends := range lbs.backends {
		result[service] = backends
	}

	lbs.respondJSON(w, result, http.StatusOK)
}

func (lbs *LoadBalancerService) handleAddBackend(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Service string `json:"service"`
		Backend Backend `json:"backend"`
	}

	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		lbs.respondError(w, "Invalid JSON", http.StatusBadRequest)
		return
	}

	lbs.mutex.Lock()
	defer lbs.mutex.Unlock()

	if lbs.backends[req.Service] == nil {
		lbs.backends[req.Service] = make([]*Backend, 0)
	}

	lbs.backends[req.Service] = append(lbs.backends[req.Service], &req.Backend)
	
	w.WriteHeader(http.StatusCreated)
}

func (lbs *LoadBalancerService) handleProxy(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	service := vars["service"]

	lbs.mutex.RLock()
	backends := lbs.backends[service]
	lbs.mutex.RUnlock()

	if len(backends) == 0 {
		lbs.respondError(w, "No backends available", http.StatusServiceUnavailable)
		return
	}

	// Select backend using strategy
	strategy := lbs.strategies[lbs.config.DefaultStrategy]
	if strategy == nil {
		strategy = lbs.strategies["round-robin"]
	}

	backend := strategy.Select(backends, r)
	if backend == nil {
		lbs.respondError(w, "No healthy backends available", http.StatusServiceUnavailable)
		return
	}

	// Update connection count
	backend.mutex.Lock()
	backend.CurrentConnections++
	backend.mutex.Unlock()

	defer func() {
		backend.mutex.Lock()
		backend.CurrentConnections--
		backend.mutex.Unlock()
	}()

	// Create reverse proxy
	proxy := httputil.NewSingleHostReverseProxy(backend.URL)
	
	// Configure proxy
	proxy.ModifyResponse = func(resp *http.Response) error {
		// Update backend stats
		backend.mutex.Lock()
		backend.LastUsed = time.Now()
		backend.RequestCount++
		if resp.StatusCode >= 200 && resp.StatusCode < 400 {
			backend.SuccessCount++
		} else {
			backend.FailureCount++
		}
		backend.ErrorRate = float64(backend.FailureCount) / float64(backend.RequestCount)
		backend.mutex.Unlock()

		return nil
	}

	proxy.ErrorHandler = func(w http.ResponseWriter, r *http.Request, err error) {
		log.Printf("Proxy error for backend %s: %v", backend.ID, err)
		
		backend.mutex.Lock()
		backend.FailureCount++
		backend.ErrorRate = float64(backend.FailureCount) / float64(backend.RequestCount)
		backend.mutex.Unlock()

		lbs.metrics.LoadBalancerErrors.WithLabelValues(service, backend.ID, "proxy_error").Inc()
		
		http.Error(w, "Backend unavailable", http.StatusBadGateway)
	}

	// Record metrics
	start := time.Now()
	defer func() {
		duration := time.Since(start)
		lbs.metrics.RequestDuration.WithLabelValues(service, backend.ID, r.Method).Observe(duration.Seconds())
		lbs.metrics.RequestsTotal.WithLabelValues(service, backend.ID, r.Method, "200").Inc()
	}()

	// Proxy the request
	proxy.ServeHTTP(w, r)
}

func (lbs *LoadBalancerService) handleHealth(w http.ResponseWriter, r *http.Request) {
	w.WriteHeader(http.StatusOK)
	w.Write([]byte("OK"))
}

func (lbs *LoadBalancerService) handleReady(w http.ResponseWriter, r *http.Request) {
	// Check if we have at least one healthy backend
	lbs.mutex.RLock()
	hasHealthyBackend := false
	for _, backends := range lbs.backends {
		for _, backend := range backends {
			if backend.Health.Status == "healthy" {
				hasHealthyBackend = true
				break
			}
		}
		if hasHealthyBackend {
			break
		}
	}
	lbs.mutex.RUnlock()

	if !hasHealthyBackend {
		w.WriteHeader(http.StatusServiceUnavailable)
		w.Write([]byte("No healthy backends"))
		return
	}

	w.WriteHeader(http.StatusOK)
	w.Write([]byte("Ready"))
}

// Helper methods

func (lbs *LoadBalancerService) respondJSON(w http.ResponseWriter, data interface{}, status int) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	json.NewEncoder(w).Encode(data)
}

func (lbs *LoadBalancerService) respondError(w http.ResponseWriter, message string, status int) {
	error := map[string]interface{}{
		"error":   http.StatusText(status),
		"message": message,
		"code":    status,
	}
	lbs.respondJSON(w, error, status)
}

func (lbs *LoadBalancerService) startHealthChecking(ctx context.Context) {
	ticker := time.NewTicker(lbs.config.HealthCheckInterval)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			lbs.performHealthChecks()
		}
	}
}

func (lbs *LoadBalancerService) performHealthChecks() {
	lbs.mutex.RLock()
	defer lbs.mutex.RUnlock()

	for service, backends := range lbs.backends {
		for _, backend := range backends {
			go lbs.checkBackendHealth(service, backend)
		}
	}
}

func (lbs *LoadBalancerService) checkBackendHealth(service string, backend *Backend) {
	healthURL := backend.URL.String() + "/health"
	
	client := &http.Client{Timeout: lbs.healthChecker.timeout}
	resp, err := client.Get(healthURL)
	
	backend.mutex.Lock()
	defer backend.mutex.Unlock()

	if err != nil || resp.StatusCode != http.StatusOK {
		backend.Health.Status = "unhealthy"
		backend.Health.FailureCount++
		if err != nil {
			backend.Health.Message = err.Error()
		} else {
			backend.Health.Message = fmt.Sprintf("HTTP %d", resp.StatusCode)
			resp.Body.Close()
		}
		lbs.metrics.BackendHealth.WithLabelValues(service, backend.ID).Set(0)
	} else {
		backend.Health.Status = "healthy"
		backend.Health.FailureCount = 0
		backend.Health.Message = "OK"
		lbs.metrics.BackendHealth.WithLabelValues(service, backend.ID).Set(1)
		resp.Body.Close()
	}
	
	backend.Health.LastChecked = time.Now()
}

func (lbs *LoadBalancerService) startServiceDiscoverySync(ctx context.Context) {
	if lbs.serviceDiscoveryURL == "" {
		return
	}

	ticker := time.NewTicker(30 * time.Second)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			lbs.syncWithServiceDiscovery()
		}
	}
}

func (lbs *LoadBalancerService) syncWithServiceDiscovery() {
	// Implementation would fetch services from service discovery
	// and update backends accordingly
	log.Println("Syncing with service discovery...")
}

// Middleware

func (lbs *LoadBalancerService) loggingMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		next.ServeHTTP(w, r)
		log.Printf("%s %s %v", r.Method, r.URL.Path, time.Since(start))
	})
}

func (lbs *LoadBalancerService) metricsMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		next.ServeHTTP(w, r)
		duration := time.Since(start)
		
		// Record general metrics
		lbs.metrics.RequestDuration.WithLabelValues("load-balancer", "self", r.Method).Observe(duration.Seconds())
	})
}

// Utility functions

func extractServiceFromRequest(r *http.Request) string {
	vars := mux.Vars(r)
	if service, exists := vars["service"]; exists {
		return service
	}
	return "default"
}

func extractClientZone(r *http.Request) string {
	// Try to extract zone from headers
	if zone := r.Header.Get("X-Client-Zone"); zone != "" {
		return zone
	}
	
	// Could implement IP-based zone detection here
	return "unknown"
}

func hashRequest(r *http.Request) uint32 {
	// Hash based on client IP or session ID
	clientIP := r.RemoteAddr
	if forwarded := r.Header.Get("X-Forwarded-For"); forwarded != "" {
		clientIP = forwarded
	}
	
	return hashString(clientIP)
}

func hashString(s string) uint32 {
	h := uint32(0)
	for _, c := range s {
		h = h*31 + uint32(c)
	}
	return h
}

// Main function
func main() {
	config := &Config{
		Port:                    getEnv("PORT", "8092"),
		ServiceDiscoveryURL:     getEnv("SERVICE_DISCOVERY_URL", ""),
		CircuitBreakerURL:       getEnv("CIRCUIT_BREAKER_URL", ""),
		HealthCheckInterval:     getDurationEnv("HEALTH_CHECK_INTERVAL", 30*time.Second),
		MetricsEnabled:          getBoolEnv("METRICS_ENABLED", true),
		DefaultStrategy:         getEnv("DEFAULT_STRATEGY", "round-robin"),
		MaxRetries:              getIntEnv("MAX_RETRIES", 3),
		RetryDelay:              getDurationEnv("RETRY_DELAY", 1*time.Second),
		ConnectionTimeout:       getDurationEnv("CONNECTION_TIMEOUT", 30*time.Second),
		ResponseHeaderTimeout:   getDurationEnv("RESPONSE_HEADER_TIMEOUT", 30*time.Second),
		IdleConnTimeout:         getDurationEnv("IDLE_CONN_TIMEOUT", 90*time.Second),
		MaxIdleConns:            getIntEnv("MAX_IDLE_CONNS", 100),
		MaxIdleConnsPerHost:     getIntEnv("MAX_IDLE_CONNS_PER_HOST", 10),
	}

	service, err := NewLoadBalancerService(config)
	if err != nil {
		log.Fatalf("Failed to create load balancer service: %v", err)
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

	// Start service
	if err := service.Start(ctx); err != nil {
		log.Fatalf("Load balancer service failed: %v", err)
	}
}

func getEnv(key, defaultValue string) string {
	if value := os.Getenv(key); value != "" {
		return value
	}
	return defaultValue
}

func getBoolEnv(key string, defaultValue bool) bool {
	if value := os.Getenv(key); value != "" {
		if parsed, err := strconv.ParseBool(value); err == nil {
			return parsed
		}
	}
	return defaultValue
}

func getIntEnv(key string, defaultValue int) int {
	if value := os.Getenv(key); value != "" {
		if parsed, err := strconv.Atoi(value); err == nil {
			return parsed
		}
	}
	return defaultValue
}

func getDurationEnv(key string, defaultValue time.Duration) time.Duration {
	if value := os.Getenv(key); value != "" {
		if parsed, err := time.ParseDuration(value); err == nil {
			return parsed
		}
	}
	return defaultValue
}
