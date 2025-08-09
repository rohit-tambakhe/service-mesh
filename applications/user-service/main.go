package main

import (
	"context"
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"os"
	"os/signal"
	"strconv"
	"syscall"
	"time"

	"github.com/gorilla/mux"
	"github.com/prometheus/client_golang/prometheus"
	"github.com/prometheus/client_golang/prometheus/promhttp"
	"gorm.io/driver/postgres"
	"gorm.io/gorm"
)

// User represents a user in the system
type User struct {
	ID        uint      `json:"id" gorm:"primaryKey"`
	Username  string    `json:"username" gorm:"uniqueIndex;not null"`
	Email     string    `json:"email" gorm:"uniqueIndex;not null"`
	FirstName string    `json:"first_name"`
	LastName  string    `json:"last_name"`
	CreatedAt time.Time `json:"created_at"`
	UpdatedAt time.Time `json:"updated_at"`
	Active    bool      `json:"active" gorm:"default:true"`
}

// UserService represents the user service
type UserService struct {
	db      *gorm.DB
	metrics *Metrics
	config  *Config
}

// Config holds configuration for the user service
type Config struct {
	Port        string
	DatabaseURL string
	JWTSecret   string
	Environment string
}

// Metrics holds Prometheus metrics
type Metrics struct {
	RequestsTotal    *prometheus.CounterVec
	RequestDuration  *prometheus.HistogramVec
	DatabaseQueries  *prometheus.CounterVec
	ActiveUsers      prometheus.Gauge
	UsersCreated     prometheus.Counter
}

// CreateUserRequest represents a request to create a user
type CreateUserRequest struct {
	Username  string `json:"username" validate:"required,min=3,max=50"`
	Email     string `json:"email" validate:"required,email"`
	FirstName string `json:"first_name" validate:"required,min=1,max=100"`
	LastName  string `json:"last_name" validate:"required,min=1,max=100"`
}

// UpdateUserRequest represents a request to update a user
type UpdateUserRequest struct {
	FirstName *string `json:"first_name,omitempty"`
	LastName  *string `json:"last_name,omitempty"`
	Email     *string `json:"email,omitempty"`
	Active    *bool   `json:"active,omitempty"`
}

// UserResponse represents a user response
type UserResponse struct {
	ID        uint      `json:"id"`
	Username  string    `json:"username"`
	Email     string    `json:"email"`
	FirstName string    `json:"first_name"`
	LastName  string    `json:"last_name"`
	CreatedAt time.Time `json:"created_at"`
	UpdatedAt time.Time `json:"updated_at"`
	Active    bool      `json:"active"`
}

// ErrorResponse represents an error response
type ErrorResponse struct {
	Error   string `json:"error"`
	Message string `json:"message"`
	Code    int    `json:"code"`
}

// NewUserService creates a new user service
func NewUserService(config *Config) (*UserService, error) {
	// Connect to database
	db, err := gorm.Open(postgres.Open(config.DatabaseURL), &gorm.Config{})
	if err != nil {
		return nil, fmt.Errorf("failed to connect to database: %w", err)
	}

	// Auto-migrate the schema
	if err := db.AutoMigrate(&User{}); err != nil {
		return nil, fmt.Errorf("failed to migrate database: %w", err)
	}

	// Initialize metrics
	metrics := &Metrics{
		RequestsTotal: prometheus.NewCounterVec(
			prometheus.CounterOpts{
				Name: "user_service_requests_total",
				Help: "Total number of requests to user service",
			},
			[]string{"method", "endpoint", "status"},
		),
		RequestDuration: prometheus.NewHistogramVec(
			prometheus.HistogramOpts{
				Name: "user_service_request_duration_seconds",
				Help: "Request duration for user service",
			},
			[]string{"method", "endpoint"},
		),
		DatabaseQueries: prometheus.NewCounterVec(
			prometheus.CounterOpts{
				Name: "user_service_database_queries_total",
				Help: "Total number of database queries",
			},
			[]string{"operation", "table"},
		),
		ActiveUsers: prometheus.NewGauge(
			prometheus.GaugeOpts{
				Name: "user_service_active_users",
				Help: "Number of active users",
			},
		),
		UsersCreated: prometheus.NewCounter(
			prometheus.CounterOpts{
				Name: "user_service_users_created_total",
				Help: "Total number of users created",
			},
		),
	}

	// Register metrics
	prometheus.MustRegister(
		metrics.RequestsTotal,
		metrics.RequestDuration,
		metrics.DatabaseQueries,
		metrics.ActiveUsers,
		metrics.UsersCreated,
	)

	return &UserService{
		db:      db,
		metrics: metrics,
		config:  config,
	}, nil
}

// Start starts the user service
func (us *UserService) Start(ctx context.Context) error {
	log.Println("Starting User Service...")

	// Update active users count periodically
	go us.updateActiveUsersCount(ctx)

	// Setup HTTP server
	router := us.setupRoutes()
	server := &http.Server{
		Addr:    ":" + us.config.Port,
		Handler: router,
	}

	// Start server
	go func() {
		log.Printf("User Service listening on port %s", us.config.Port)
		if err := server.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			log.Printf("HTTP server error: %v", err)
		}
	}()

	// Wait for context cancellation
	<-ctx.Done()

	// Graceful shutdown
	log.Println("Shutting down User Service...")
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()

	return server.Shutdown(shutdownCtx)
}

// setupRoutes sets up HTTP routes
func (us *UserService) setupRoutes() *mux.Router {
	router := mux.NewRouter()

	// Middleware
	router.Use(us.loggingMiddleware)
	router.Use(us.metricsMiddleware)
	router.Use(us.corsMiddleware)

	// API routes
	api := router.PathPrefix("/api/v1").Subrouter()

	// User endpoints
	api.HandleFunc("/users", us.handleCreateUser).Methods("POST")
	api.HandleFunc("/users", us.handleGetUsers).Methods("GET")
	api.HandleFunc("/users/{id:[0-9]+}", us.handleGetUser).Methods("GET")
	api.HandleFunc("/users/{id:[0-9]+}", us.handleUpdateUser).Methods("PUT")
	api.HandleFunc("/users/{id:[0-9]+}", us.handleDeleteUser).Methods("DELETE")
	api.HandleFunc("/users/search", us.handleSearchUsers).Methods("GET")
	api.HandleFunc("/users/{id:[0-9]+}/activate", us.handleActivateUser).Methods("POST")
	api.HandleFunc("/users/{id:[0-9]+}/deactivate", us.handleDeactivateUser).Methods("POST")

	// Authentication endpoints
	api.HandleFunc("/auth/login", us.handleLogin).Methods("POST")
	api.HandleFunc("/auth/logout", us.handleLogout).Methods("POST")
	api.HandleFunc("/auth/validate", us.handleValidateToken).Methods("POST")

	// Health endpoints
	router.HandleFunc("/health", us.handleHealth).Methods("GET")
	router.HandleFunc("/ready", us.handleReady).Methods("GET")
	router.HandleFunc("/metrics", promhttp.Handler().ServeHTTP).Methods("GET")

	return router
}

// HTTP Handlers

func (us *UserService) handleCreateUser(w http.ResponseWriter, r *http.Request) {
	var req CreateUserRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		us.respondError(w, "Invalid JSON", http.StatusBadRequest)
		return
	}

	// Validate request
	if err := us.validateCreateUserRequest(&req); err != nil {
		us.respondError(w, err.Error(), http.StatusBadRequest)
		return
	}

	// Create user
	user := User{
		Username:  req.Username,
		Email:     req.Email,
		FirstName: req.FirstName,
		LastName:  req.LastName,
		Active:    true,
	}

	us.metrics.DatabaseQueries.WithLabelValues("create", "users").Inc()
	if err := us.db.Create(&user).Error; err != nil {
		us.respondError(w, "Failed to create user", http.StatusInternalServerError)
		return
	}

	us.metrics.UsersCreated.Inc()

	response := us.userToResponse(&user)
	us.respondJSON(w, response, http.StatusCreated)
}

func (us *UserService) handleGetUsers(w http.ResponseWriter, r *http.Request) {
	// Parse query parameters
	page, _ := strconv.Atoi(r.URL.Query().Get("page"))
	if page < 1 {
		page = 1
	}

	limit, _ := strconv.Atoi(r.URL.Query().Get("limit"))
	if limit < 1 || limit > 100 {
		limit = 20
	}

	offset := (page - 1) * limit

	var users []User
	us.metrics.DatabaseQueries.WithLabelValues("select", "users").Inc()
	if err := us.db.Offset(offset).Limit(limit).Find(&users).Error; err != nil {
		us.respondError(w, "Failed to fetch users", http.StatusInternalServerError)
		return
	}

	// Convert to response format
	responses := make([]UserResponse, len(users))
	for i, user := range users {
		responses[i] = us.userToResponse(&user)
	}

	result := map[string]interface{}{
		"users": responses,
		"page":  page,
		"limit": limit,
		"total": len(responses),
	}

	us.respondJSON(w, result, http.StatusOK)
}

func (us *UserService) handleGetUser(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	id, err := strconv.ParseUint(vars["id"], 10, 32)
	if err != nil {
		us.respondError(w, "Invalid user ID", http.StatusBadRequest)
		return
	}

	var user User
	us.metrics.DatabaseQueries.WithLabelValues("select", "users").Inc()
	if err := us.db.First(&user, id).Error; err != nil {
		if err == gorm.ErrRecordNotFound {
			us.respondError(w, "User not found", http.StatusNotFound)
		} else {
			us.respondError(w, "Failed to fetch user", http.StatusInternalServerError)
		}
		return
	}

	response := us.userToResponse(&user)
	us.respondJSON(w, response, http.StatusOK)
}

func (us *UserService) handleUpdateUser(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	id, err := strconv.ParseUint(vars["id"], 10, 32)
	if err != nil {
		us.respondError(w, "Invalid user ID", http.StatusBadRequest)
		return
	}

	var req UpdateUserRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		us.respondError(w, "Invalid JSON", http.StatusBadRequest)
		return
	}

	var user User
	us.metrics.DatabaseQueries.WithLabelValues("select", "users").Inc()
	if err := us.db.First(&user, id).Error; err != nil {
		if err == gorm.ErrRecordNotFound {
			us.respondError(w, "User not found", http.StatusNotFound)
		} else {
			us.respondError(w, "Failed to fetch user", http.StatusInternalServerError)
		}
		return
	}

	// Update fields
	if req.FirstName != nil {
		user.FirstName = *req.FirstName
	}
	if req.LastName != nil {
		user.LastName = *req.LastName
	}
	if req.Email != nil {
		user.Email = *req.Email
	}
	if req.Active != nil {
		user.Active = *req.Active
	}

	us.metrics.DatabaseQueries.WithLabelValues("update", "users").Inc()
	if err := us.db.Save(&user).Error; err != nil {
		us.respondError(w, "Failed to update user", http.StatusInternalServerError)
		return
	}

	response := us.userToResponse(&user)
	us.respondJSON(w, response, http.StatusOK)
}

func (us *UserService) handleDeleteUser(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	id, err := strconv.ParseUint(vars["id"], 10, 32)
	if err != nil {
		us.respondError(w, "Invalid user ID", http.StatusBadRequest)
		return
	}

	us.metrics.DatabaseQueries.WithLabelValues("delete", "users").Inc()
	if err := us.db.Delete(&User{}, id).Error; err != nil {
		us.respondError(w, "Failed to delete user", http.StatusInternalServerError)
		return
	}

	w.WriteHeader(http.StatusNoContent)
}

func (us *UserService) handleSearchUsers(w http.ResponseWriter, r *http.Request) {
	query := r.URL.Query().Get("q")
	if query == "" {
		us.respondError(w, "Query parameter 'q' is required", http.StatusBadRequest)
		return
	}

	var users []User
	us.metrics.DatabaseQueries.WithLabelValues("search", "users").Inc()
	searchQuery := "%" + query + "%"
	if err := us.db.Where("username ILIKE ? OR email ILIKE ? OR first_name ILIKE ? OR last_name ILIKE ?",
		searchQuery, searchQuery, searchQuery, searchQuery).Find(&users).Error; err != nil {
		us.respondError(w, "Failed to search users", http.StatusInternalServerError)
		return
	}

	responses := make([]UserResponse, len(users))
	for i, user := range users {
		responses[i] = us.userToResponse(&user)
	}

	us.respondJSON(w, responses, http.StatusOK)
}

func (us *UserService) handleActivateUser(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	id, err := strconv.ParseUint(vars["id"], 10, 32)
	if err != nil {
		us.respondError(w, "Invalid user ID", http.StatusBadRequest)
		return
	}

	us.metrics.DatabaseQueries.WithLabelValues("update", "users").Inc()
	if err := us.db.Model(&User{}).Where("id = ?", id).Update("active", true).Error; err != nil {
		us.respondError(w, "Failed to activate user", http.StatusInternalServerError)
		return
	}

	w.WriteHeader(http.StatusOK)
}

func (us *UserService) handleDeactivateUser(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	id, err := strconv.ParseUint(vars["id"], 10, 32)
	if err != nil {
		us.respondError(w, "Invalid user ID", http.StatusBadRequest)
		return
	}

	us.metrics.DatabaseQueries.WithLabelValues("update", "users").Inc()
	if err := us.db.Model(&User{}).Where("id = ?", id).Update("active", false).Error; err != nil {
		us.respondError(w, "Failed to deactivate user", http.StatusInternalServerError)
		return
	}

	w.WriteHeader(http.StatusOK)
}

func (us *UserService) handleLogin(w http.ResponseWriter, r *http.Request) {
	// Placeholder for authentication logic
	response := map[string]string{
		"token": "mock-jwt-token",
		"type":  "Bearer",
	}
	us.respondJSON(w, response, http.StatusOK)
}

func (us *UserService) handleLogout(w http.ResponseWriter, r *http.Request) {
	w.WriteHeader(http.StatusOK)
}

func (us *UserService) handleValidateToken(w http.ResponseWriter, r *http.Request) {
	// Placeholder for token validation logic
	response := map[string]bool{
		"valid": true,
	}
	us.respondJSON(w, response, http.StatusOK)
}

func (us *UserService) handleHealth(w http.ResponseWriter, r *http.Request) {
	w.WriteHeader(http.StatusOK)
	w.Write([]byte("OK"))
}

func (us *UserService) handleReady(w http.ResponseWriter, r *http.Request) {
	// Check database connectivity
	sqlDB, err := us.db.DB()
	if err != nil {
		w.WriteHeader(http.StatusServiceUnavailable)
		w.Write([]byte("Database connection error"))
		return
	}

	if err := sqlDB.Ping(); err != nil {
		w.WriteHeader(http.StatusServiceUnavailable)
		w.Write([]byte("Database ping failed"))
		return
	}

	w.WriteHeader(http.StatusOK)
	w.Write([]byte("Ready"))
}

// Helper methods

func (us *UserService) userToResponse(user *User) UserResponse {
	return UserResponse{
		ID:        user.ID,
		Username:  user.Username,
		Email:     user.Email,
		FirstName: user.FirstName,
		LastName:  user.LastName,
		CreatedAt: user.CreatedAt,
		UpdatedAt: user.UpdatedAt,
		Active:    user.Active,
	}
}

func (us *UserService) validateCreateUserRequest(req *CreateUserRequest) error {
	if req.Username == "" || len(req.Username) < 3 {
		return fmt.Errorf("username must be at least 3 characters")
	}
	if req.Email == "" {
		return fmt.Errorf("email is required")
	}
	if req.FirstName == "" {
		return fmt.Errorf("first name is required")
	}
	if req.LastName == "" {
		return fmt.Errorf("last name is required")
	}
	return nil
}

func (us *UserService) respondJSON(w http.ResponseWriter, data interface{}, status int) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	json.NewEncoder(w).Encode(data)
}

func (us *UserService) respondError(w http.ResponseWriter, message string, status int) {
	error := ErrorResponse{
		Error:   http.StatusText(status),
		Message: message,
		Code:    status,
	}
	us.respondJSON(w, error, status)
}

func (us *UserService) updateActiveUsersCount(ctx context.Context) {
	ticker := time.NewTicker(30 * time.Second)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			var count int64
			us.db.Model(&User{}).Where("active = ?", true).Count(&count)
			us.metrics.ActiveUsers.Set(float64(count))
		}
	}
}

// Middleware

func (us *UserService) loggingMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		next.ServeHTTP(w, r)
		log.Printf("%s %s %v", r.Method, r.URL.Path, time.Since(start))
	})
}

func (us *UserService) metricsMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		
		// Wrap response writer to capture status code
		wrapped := &responseWriter{ResponseWriter: w, statusCode: 200}
		
		next.ServeHTTP(wrapped, r)
		
		duration := time.Since(start)
		status := strconv.Itoa(wrapped.statusCode)
		
		us.metrics.RequestsTotal.WithLabelValues(r.Method, r.URL.Path, status).Inc()
		us.metrics.RequestDuration.WithLabelValues(r.Method, r.URL.Path).Observe(duration.Seconds())
	})
}

func (us *UserService) corsMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, PUT, DELETE, OPTIONS")
		w.Header().Set("Access-Control-Allow-Headers", "Content-Type, Authorization")

		if r.Method == "OPTIONS" {
			w.WriteHeader(http.StatusOK)
			return
		}

		next.ServeHTTP(w, r)
	})
}

type responseWriter struct {
	http.ResponseWriter
	statusCode int
}

func (rw *responseWriter) WriteHeader(code int) {
	rw.statusCode = code
	rw.ResponseWriter.WriteHeader(code)
}

// Main function
func main() {
	config := &Config{
		Port:        getEnv("PORT", "8080"),
		DatabaseURL: getEnv("DATABASE_URL", "postgres://user:password@localhost:5432/userdb?sslmode=disable"),
		JWTSecret:   getEnv("JWT_SECRET", "your-secret-key"),
		Environment: getEnv("ENVIRONMENT", "development"),
	}

	service, err := NewUserService(config)
	if err != nil {
		log.Fatalf("Failed to create user service: %v", err)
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
		log.Fatalf("User service failed: %v", err)
	}
}

func getEnv(key, defaultValue string) string {
	if value := os.Getenv(key); value != "" {
		return value
	}
	return defaultValue
}
