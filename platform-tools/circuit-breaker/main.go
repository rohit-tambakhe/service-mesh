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
)

// CircuitBreakerService represents the main circuit breaker service
type CircuitBreakerService struct {
	manager *CircuitBreakerManager
	metrics *Metrics
	config  *Config
}

// Config holds configuration for the circuit breaker service
type Config struct {
	Port                    string
	MetricsEnabled          bool
	DefaultFailureThreshold int
	DefaultTimeoutSeconds   int
	DefaultRecoveryTimeout  time.Duration
	CleanupInterval         time.Duration
	StatsRetentionPeriod    time.Duration
}

// CircuitBreakerManager manages multiple circuit breakers
type CircuitBreakerManager struct {
	breakers map[string]*CircuitBreaker
	mutex    sync.RWMutex
	metrics  *Metrics
}

// CircuitBreaker implements the Hystrix pattern
type CircuitBreaker struct {
	Name                string                 `json:"name"`
	State               CircuitBreakerState    `json:"state"`
	Config              CircuitBreakerConfig   `json:"config"`
	Stats               CircuitBreakerStats    `json:"stats"`
	LastStateChange     time.Time              `json:"last_state_change"`
	NextAttemptTime     time.Time              `json:"next_attempt_time"`
	FallbackService     string                 `json:"fallback_service"`
	FallbackConfig      FallbackConfig         `json:"fallback_config"`
	mutex               sync.RWMutex
	requestChan         chan *Request
	responseChan        chan *Response
	stopChan            chan struct{}
}

// CircuitBreakerState represents the state of a circuit breaker
type CircuitBreakerState string

const (
	StateClosed     CircuitBreakerState = "CLOSED"
	StateOpen       CircuitBreakerState = "OPEN"
	StateHalfOpen   CircuitBreakerState = "HALF_OPEN"
)

// CircuitBreakerConfig holds configuration for a circuit breaker
type CircuitBreakerConfig struct {
	FailureThreshold    int           `json:"failure_threshold"`
	SuccessThreshold    int           `json:"success_threshold"`
	TimeoutSeconds      int           `json:"timeout_seconds"`
	RecoveryTimeout     time.Duration `json:"recovery_timeout"`
	RequestVolumeThreshold int        `json:"request_volume_threshold"`
	ErrorPercentageThreshold int      `json:"error_percentage_threshold"`
	SlidingWindowSize   int           `json:"sliding_window_size"`
	MaxConcurrentRequests int         `json:"max_concurrent_requests"`
}

// CircuitBreakerStats holds statistics for a circuit breaker
type CircuitBreakerStats struct {
	TotalRequests       int64     `json:"total_requests"`
	SuccessfulRequests  int64     `json:"successful_requests"`
	FailedRequests      int64     `json:"failed_requests"`
	TimeoutRequests     int64     `json:"timeout_requests"`
	RejectedRequests    int64     `json:"rejected_requests"`
	FallbackRequests    int64     `json:"fallback_requests"`
	ConcurrentRequests  int64     `json:"concurrent_requests"`
	LastSuccessTime     time.Time `json:"last_success_time"`
	LastFailureTime     time.Time `json:"last_failure_time"`
	AverageResponseTime time.Duration `json:"average_response_time"`
	ErrorPercentage     float64   `json:"error_percentage"`
	RecentRequests      []RequestRecord `json:"recent_requests"`
}

// RequestRecord represents a recent request record
type RequestRecord struct {
	Timestamp    time.Time     `json:"timestamp"`
	Success      bool          `json:"success"`
	ResponseTime time.Duration `json:"response_time"`
	Error        string        `json:"error,omitempty"`
}

// FallbackConfig defines fallback behavior
type FallbackConfig struct {
	Enabled         bool              `json:"enabled"`
	Type            string            `json:"type"` // service, static, cache
	ServiceEndpoint string            `json:"service_endpoint"`
	StaticResponse  interface{}       `json:"static_response"`
	CacheKey        string            `json:"cache_key"`
	Headers         map[string]string `json:"headers"`
	TimeoutSeconds  int               `json:"timeout_seconds"`
}

// Request represents an incoming request
type Request struct {
	ID          string                 `json:"id"`
	Service     string                 `json:"service"`
	Method      string                 `json:"method"`
	URL         string                 `json:"url"`
	Headers     map[string]string      `json:"headers"`
	Body        interface{}            `json:"body"`
	Timeout     time.Duration          `json:"timeout"`
	Context     context.Context        `json:"-"`
	StartTime   time.Time              `json:"start_time"`
	ResponseChan chan *Response        `json:"-"`
}

// Response represents a response
type Response struct {
	ID           string                 `json:"id"`
	StatusCode   int                    `json:"status_code"`
	Headers      map[string]string      `json:"headers"`
	Body         interface{}            `json:"body"`
	Error        error                  `json:"error,omitempty"`
	ResponseTime time.Duration          `json:"response_time"`
	FromFallback bool                   `json:"from_fallback"`
	Timestamp    time.Time              `json:"timestamp"`
}

// Metrics holds Prometheus metrics for circuit breakers
type Metrics struct {
	CircuitBreakerState  *prometheus.GaugeVec
	RequestsTotal        *prometheus.CounterVec
	RequestDuration      *prometheus.HistogramVec
	ConcurrentRequests   *prometheus.GaugeVec
	StateTransitions     *prometheus.CounterVec
	FallbackRequests     *prometheus.CounterVec
}

// NewCircuitBreakerService creates a new circuit breaker service
func NewCircuitBreakerService(config *Config) (*CircuitBreakerService, error) {
	metrics := NewMetrics()
	
	if config.MetricsEnabled {
		prometheus.MustRegister(
			metrics.CircuitBreakerState,
			metrics.RequestsTotal,
			metrics.RequestDuration,
			metrics.ConcurrentRequests,
			metrics.StateTransitions,
			metrics.FallbackRequests,
		)
	}
	
	manager := &CircuitBreakerManager{
		breakers: make(map[string]*CircuitBreaker),
		metrics:  metrics,
	}
	
	return &CircuitBreakerService{
		manager: manager,
		metrics: metrics,
		config:  config,
	}, nil
}

// Start starts the circuit breaker service
func (cbs *CircuitBreakerService) Start(ctx context.Context) error {
	log.Println("Starting Circuit Breaker service...")
	
	// Start background cleanup
	go cbs.startCleanup(ctx)
	
	// Setup HTTP server
	router := cbs.setupRoutes()
	server := &http.Server{
		Addr:    ":" + cbs.config.Port,
		Handler: router,
	}
	
	// Start server
	go func() {
		log.Printf("Circuit Breaker API listening on port %s", cbs.config.Port)
		if err := server.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			log.Printf("HTTP server error: %v", err)
		}
	}()
	
	// Wait for context cancellation
	<-ctx.Done()
	
	// Graceful shutdown
	log.Println("Shutting down Circuit Breaker service...")
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	
	return server.Shutdown(shutdownCtx)
}

// setupRoutes sets up HTTP routes
func (cbs *CircuitBreakerService) setupRoutes() *mux.Router {
	router := mux.NewRouter()
	
	// API routes
	api := router.PathPrefix("/api/v1").Subrouter()
	api.Use(cbs.metricsMiddleware)
	
	// Circuit breaker management
	api.HandleFunc("/circuit-breakers", cbs.handleGetCircuitBreakers).Methods("GET")
	api.HandleFunc("/circuit-breakers", cbs.handleCreateCircuitBreaker).Methods("POST")
	api.HandleFunc("/circuit-breakers/{name}", cbs.handleGetCircuitBreaker).Methods("GET")
	api.HandleFunc("/circuit-breakers/{name}", cbs.handleUpdateCircuitBreaker).Methods("PUT")
	api.HandleFunc("/circuit-breakers/{name}", cbs.handleDeleteCircuitBreaker).Methods("DELETE")
	
	// Circuit breaker operations
	api.HandleFunc("/circuit-breakers/{name}/state", cbs.handleGetCircuitBreakerState).Methods("GET")
	api.HandleFunc("/circuit-breakers/{name}/state", cbs.handleSetCircuitBreakerState).Methods("PUT")
	api.HandleFunc("/circuit-breakers/{name}/stats", cbs.handleGetCircuitBreakerStats).Methods("GET")
	api.HandleFunc("/circuit-breakers/{name}/reset", cbs.handleResetCircuitBreaker).Methods("POST")
	
	// Request execution
	api.HandleFunc("/circuit-breakers/{name}/execute", cbs.handleExecuteRequest).Methods("POST")
	
	// Fallback configuration
	api.HandleFunc("/circuit-breakers/{name}/fallback", cbs.handleGetFallbackConfig).Methods("GET")
	api.HandleFunc("/circuit-breakers/{name}/fallback", cbs.handleSetFallbackConfig).Methods("PUT")
	
	// Health and status endpoints
	router.HandleFunc("/health", cbs.handleHealth).Methods("GET")
	router.HandleFunc("/ready", cbs.handleReady).Methods("GET")
	router.HandleFunc("/status", cbs.handleStatus).Methods("GET")
	
	// Metrics endpoint
	if cbs.config.MetricsEnabled {
		router.Handle("/metrics", promhttp.Handler())
	}
	
	return router
}

// HTTP Handlers

func (cbs *CircuitBreakerService) handleGetCircuitBreakers(w http.ResponseWriter, r *http.Request) {
	breakers := cbs.manager.GetAllCircuitBreakers()
	cbs.respondJSON(w, breakers)
}

func (cbs *CircuitBreakerService) handleCreateCircuitBreaker(w http.ResponseWriter, r *http.Request) {
	var config CircuitBreakerConfig
	if err := json.NewDecoder(r.Body).Decode(&config); err != nil {
		http.Error(w, "Invalid JSON", http.StatusBadRequest)
		return
	}
	
	name := r.URL.Query().Get("name")
	if name == "" {
		http.Error(w, "Name parameter required", http.StatusBadRequest)
		return
	}
	
	breaker, err := cbs.manager.CreateCircuitBreaker(name, config)
	if err != nil {
		http.Error(w, err.Error(), http.StatusConflict)
		return
	}
	
	w.WriteHeader(http.StatusCreated)
	cbs.respondJSON(w, breaker)
}

func (cbs *CircuitBreakerService) handleGetCircuitBreaker(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	name := vars["name"]
	
	breaker := cbs.manager.GetCircuitBreaker(name)
	if breaker == nil {
		http.Error(w, "Circuit breaker not found", http.StatusNotFound)
		return
	}
	
	cbs.respondJSON(w, breaker)
}

func (cbs *CircuitBreakerService) handleUpdateCircuitBreaker(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	name := vars["name"]
	
	var config CircuitBreakerConfig
	if err := json.NewDecoder(r.Body).Decode(&config); err != nil {
		http.Error(w, "Invalid JSON", http.StatusBadRequest)
		return
	}
	
	if err := cbs.manager.UpdateCircuitBreaker(name, config); err != nil {
		http.Error(w, err.Error(), http.StatusNotFound)
		return
	}
	
	w.WriteHeader(http.StatusOK)
}

func (cbs *CircuitBreakerService) handleDeleteCircuitBreaker(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	name := vars["name"]
	
	if err := cbs.manager.DeleteCircuitBreaker(name); err != nil {
		http.Error(w, err.Error(), http.StatusNotFound)
		return
	}
	
	w.WriteHeader(http.StatusNoContent)
}

func (cbs *CircuitBreakerService) handleGetCircuitBreakerState(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	name := vars["name"]
	
	breaker := cbs.manager.GetCircuitBreaker(name)
	if breaker == nil {
		http.Error(w, "Circuit breaker not found", http.StatusNotFound)
		return
	}
	
	response := map[string]interface{}{
		"name":  name,
		"state": breaker.GetState(),
		"last_state_change": breaker.LastStateChange,
		"next_attempt_time": breaker.NextAttemptTime,
	}
	
	cbs.respondJSON(w, response)
}

func (cbs *CircuitBreakerService) handleSetCircuitBreakerState(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	name := vars["name"]
	
	var request struct {
		State string `json:"state"`
	}
	
	if err := json.NewDecoder(r.Body).Decode(&request); err != nil {
		http.Error(w, "Invalid JSON", http.StatusBadRequest)
		return
	}
	
	breaker := cbs.manager.GetCircuitBreaker(name)
	if breaker == nil {
		http.Error(w, "Circuit breaker not found", http.StatusNotFound)
		return
	}
	
	state := CircuitBreakerState(request.State)
	if err := breaker.SetState(state); err != nil {
		http.Error(w, err.Error(), http.StatusBadRequest)
		return
	}
	
	w.WriteHeader(http.StatusOK)
}

func (cbs *CircuitBreakerService) handleGetCircuitBreakerStats(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	name := vars["name"]
	
	breaker := cbs.manager.GetCircuitBreaker(name)
	if breaker == nil {
		http.Error(w, "Circuit breaker not found", http.StatusNotFound)
		return
	}
	
	cbs.respondJSON(w, breaker.GetStats())
}

func (cbs *CircuitBreakerService) handleResetCircuitBreaker(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	name := vars["name"]
	
	breaker := cbs.manager.GetCircuitBreaker(name)
	if breaker == nil {
		http.Error(w, "Circuit breaker not found", http.StatusNotFound)
		return
	}
	
	breaker.Reset()
	w.WriteHeader(http.StatusOK)
}

func (cbs *CircuitBreakerService) handleExecuteRequest(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	name := vars["name"]
	
	var request Request
	if err := json.NewDecoder(r.Body).Decode(&request); err != nil {
		http.Error(w, "Invalid JSON", http.StatusBadRequest)
		return
	}
	
	breaker := cbs.manager.GetCircuitBreaker(name)
	if breaker == nil {
		http.Error(w, "Circuit breaker not found", http.StatusNotFound)
		return
	}
	
	request.Service = name
	request.Context = r.Context()
	
	response, err := breaker.Execute(&request)
	if err != nil {
		http.Error(w, err.Error(), http.StatusInternalServerError)
		return
	}
	
	// Set response headers
	for key, value := range response.Headers {
		w.Header().Set(key, value)
	}
	
	w.WriteHeader(response.StatusCode)
	cbs.respondJSON(w, response)
}

func (cbs *CircuitBreakerService) handleGetFallbackConfig(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	name := vars["name"]
	
	breaker := cbs.manager.GetCircuitBreaker(name)
	if breaker == nil {
		http.Error(w, "Circuit breaker not found", http.StatusNotFound)
		return
	}
	
	cbs.respondJSON(w, breaker.FallbackConfig)
}

func (cbs *CircuitBreakerService) handleSetFallbackConfig(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	name := vars["name"]
	
	var config FallbackConfig
	if err := json.NewDecoder(r.Body).Decode(&config); err != nil {
		http.Error(w, "Invalid JSON", http.StatusBadRequest)
		return
	}
	
	breaker := cbs.manager.GetCircuitBreaker(name)
	if breaker == nil {
		http.Error(w, "Circuit breaker not found", http.StatusNotFound)
		return
	}
	
	breaker.SetFallbackConfig(config)
	w.WriteHeader(http.StatusOK)
}

func (cbs *CircuitBreakerService) handleHealth(w http.ResponseWriter, r *http.Request) {
	w.WriteHeader(http.StatusOK)
	w.Write([]byte("OK"))
}

func (cbs *CircuitBreakerService) handleReady(w http.ResponseWriter, r *http.Request) {
	w.WriteHeader(http.StatusOK)
	w.Write([]byte("Ready"))
}

func (cbs *CircuitBreakerService) handleStatus(w http.ResponseWriter, r *http.Request) {
	status := map[string]interface{}{
		"status": "running",
		"circuit_breakers_count": len(cbs.manager.breakers),
		"uptime": time.Since(time.Now()), // This should be tracked properly
	}
	
	cbs.respondJSON(w, status)
}

// Helper methods

func (cbs *CircuitBreakerService) respondJSON(w http.ResponseWriter, data interface{}) {
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(data)
}

func (cbs *CircuitBreakerService) metricsMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if cbs.config.MetricsEnabled {
			start := time.Now()
			next.ServeHTTP(w, r)
			duration := time.Since(start)
			
			// Record metrics
			cbs.metrics.RequestDuration.WithLabelValues(r.Method, r.URL.Path).Observe(duration.Seconds())
		} else {
			next.ServeHTTP(w, r)
		}
	})
}

func (cbs *CircuitBreakerService) startCleanup(ctx context.Context) {
	ticker := time.NewTicker(cbs.config.CleanupInterval)
	defer ticker.Stop()
	
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			cbs.manager.CleanupOldStats(cbs.config.StatsRetentionPeriod)
		}
	}
}

// NewMetrics creates new Prometheus metrics
func NewMetrics() *Metrics {
	return &Metrics{
		CircuitBreakerState: prometheus.NewGaugeVec(
			prometheus.GaugeOpts{
				Name: "circuit_breaker_state",
				Help: "Current state of circuit breakers (0=CLOSED, 1=OPEN, 2=HALF_OPEN)",
			},
			[]string{"name"},
		),
		RequestsTotal: prometheus.NewCounterVec(
			prometheus.CounterOpts{
				Name: "circuit_breaker_requests_total",
				Help: "Total number of requests through circuit breakers",
			},
			[]string{"name", "result"},
		),
		RequestDuration: prometheus.NewHistogramVec(
			prometheus.HistogramOpts{
				Name: "circuit_breaker_request_duration_seconds",
				Help: "Request duration through circuit breakers",
			},
			[]string{"name"},
		),
		ConcurrentRequests: prometheus.NewGaugeVec(
			prometheus.GaugeOpts{
				Name: "circuit_breaker_concurrent_requests",
				Help: "Current number of concurrent requests",
			},
			[]string{"name"},
		),
		StateTransitions: prometheus.NewCounterVec(
			prometheus.CounterOpts{
				Name: "circuit_breaker_state_transitions_total",
				Help: "Total number of state transitions",
			},
			[]string{"name", "from_state", "to_state"},
		),
		FallbackRequests: prometheus.NewCounterVec(
			prometheus.CounterOpts{
				Name: "circuit_breaker_fallback_requests_total",
				Help: "Total number of fallback requests",
			},
			[]string{"name", "fallback_type"},
		),
	}
}

// Main function
func main() {
	config := &Config{
		Port:                    getEnv("PORT", "8081"),
		MetricsEnabled:          getBoolEnv("METRICS_ENABLED", true),
		DefaultFailureThreshold: getIntEnv("DEFAULT_FAILURE_THRESHOLD", 5),
		DefaultTimeoutSeconds:   getIntEnv("DEFAULT_TIMEOUT_SECONDS", 30),
		DefaultRecoveryTimeout:  getDurationEnv("DEFAULT_RECOVERY_TIMEOUT", 60*time.Second),
		CleanupInterval:         getDurationEnv("CLEANUP_INTERVAL", 5*time.Minute),
		StatsRetentionPeriod:    getDurationEnv("STATS_RETENTION_PERIOD", 24*time.Hour),
	}

	service, err := NewCircuitBreakerService(config)
	if err != nil {
		log.Fatalf("Failed to create circuit breaker service: %v", err)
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
		log.Fatalf("Circuit breaker service failed: %v", err)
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

func getIntEnv(key string, defaultValue int) int {
	if value := os.Getenv(key); value != "" {
		if i, err := strconv.Atoi(value); err == nil {
			return i
		}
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
