package main

import (
	"context"
	"crypto/rand"
	"encoding/hex"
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

// Payment represents a payment transaction
type Payment struct {
	ID              uint      `json:"id" gorm:"primaryKey"`
	OrderID         uint      `json:"order_id" gorm:"not null"`
	UserID          uint      `json:"user_id" gorm:"not null"`
	Amount          float64   `json:"amount" gorm:"not null"`
	Currency        string    `json:"currency" gorm:"default:'USD'"`
	PaymentMethod   string    `json:"payment_method" gorm:"not null"`
	Status          string    `json:"status" gorm:"default:'pending'"`
	TransactionID   string    `json:"transaction_id" gorm:"uniqueIndex"`
	ProviderTxnID   string    `json:"provider_txn_id"`
	ProviderName    string    `json:"provider_name"`
	FailureReason   string    `json:"failure_reason"`
	ProcessedAt     *time.Time `json:"processed_at,omitempty"`
	CreatedAt       time.Time `json:"created_at"`
	UpdatedAt       time.Time `json:"updated_at"`
	Metadata        string    `json:"metadata" gorm:"type:jsonb"`
}

// Refund represents a refund transaction
type Refund struct {
	ID            uint      `json:"id" gorm:"primaryKey"`
	PaymentID     uint      `json:"payment_id" gorm:"not null"`
	Amount        float64   `json:"amount" gorm:"not null"`
	Reason        string    `json:"reason"`
	Status        string    `json:"status" gorm:"default:'pending'"`
	TransactionID string    `json:"transaction_id" gorm:"uniqueIndex"`
	ProcessedAt   *time.Time `json:"processed_at,omitempty"`
	CreatedAt     time.Time `json:"created_at"`
	UpdatedAt     time.Time `json:"updated_at"`
}

// PaymentService handles payment operations
type PaymentService struct {
	db      *gorm.DB
	metrics *Metrics
	config  *Config
}

// Config holds service configuration
type Config struct {
	Port        string
	DatabaseURL string
	Environment string
	EncryptionKey string
	PCICompliant  bool
}

// Metrics holds Prometheus metrics
type Metrics struct {
	RequestsTotal       *prometheus.CounterVec
	RequestDuration     *prometheus.HistogramVec
	DatabaseQueries     *prometheus.CounterVec
	PaymentsTotal       prometheus.Gauge
	PaymentsByStatus    *prometheus.GaugeVec
	PaymentsByMethod    *prometheus.CounterVec
	RefundsTotal        prometheus.Gauge
	TransactionAmount   *prometheus.HistogramVec
	FailedPayments      prometheus.Counter
}

// ProcessPaymentRequest represents a payment processing request
type ProcessPaymentRequest struct {
	OrderID       uint    `json:"order_id" validate:"required"`
	UserID        uint    `json:"user_id" validate:"required"`
	Amount        float64 `json:"amount" validate:"required,min=0.01"`
	Currency      string  `json:"currency" validate:"required,len=3"`
	PaymentMethod string  `json:"payment_method" validate:"required"`
	CardDetails   *CardDetails `json:"card_details,omitempty"`
	BillingAddress *Address `json:"billing_address,omitempty"`
}

// CardDetails represents credit card information (PCI compliant handling)
type CardDetails struct {
	CardNumber     string `json:"card_number" validate:"required"`
	ExpiryMonth    int    `json:"expiry_month" validate:"required,min=1,max=12"`
	ExpiryYear     int    `json:"expiry_year" validate:"required"`
	CVV            string `json:"cvv" validate:"required,len=3"`
	CardholderName string `json:"cardholder_name" validate:"required"`
}

// Address represents billing/shipping address
type Address struct {
	Street     string `json:"street" validate:"required"`
	City       string `json:"city" validate:"required"`
	State      string `json:"state" validate:"required"`
	PostalCode string `json:"postal_code" validate:"required"`
	Country    string `json:"country" validate:"required"`
}

// RefundRequest represents a refund request
type RefundRequest struct {
	PaymentID uint    `json:"payment_id" validate:"required"`
	Amount    float64 `json:"amount" validate:"required,min=0.01"`
	Reason    string  `json:"reason" validate:"required"`
}

// PaymentResponse represents a payment response
type PaymentResponse struct {
	ID              uint      `json:"id"`
	OrderID         uint      `json:"order_id"`
	UserID          uint      `json:"user_id"`
	Amount          float64   `json:"amount"`
	Currency        string    `json:"currency"`
	PaymentMethod   string    `json:"payment_method"`
	Status          string    `json:"status"`
	TransactionID   string    `json:"transaction_id"`
	ProviderTxnID   string    `json:"provider_txn_id,omitempty"`
	ProviderName    string    `json:"provider_name,omitempty"`
	ProcessedAt     *time.Time `json:"processed_at,omitempty"`
	CreatedAt       time.Time `json:"created_at"`
	UpdatedAt       time.Time `json:"updated_at"`
}

// RefundResponse represents a refund response
type RefundResponse struct {
	ID            uint      `json:"id"`
	PaymentID     uint      `json:"payment_id"`
	Amount        float64   `json:"amount"`
	Reason        string    `json:"reason"`
	Status        string    `json:"status"`
	TransactionID string    `json:"transaction_id"`
	ProcessedAt   *time.Time `json:"processed_at,omitempty"`
	CreatedAt     time.Time `json:"created_at"`
	UpdatedAt     time.Time `json:"updated_at"`
}

// ErrorResponse represents an error response
type ErrorResponse struct {
	Error   string `json:"error"`
	Message string `json:"message"`
	Code    int    `json:"code"`
}

// NewPaymentService creates a new payment service
func NewPaymentService(config *Config) (*PaymentService, error) {
	// Connect to database
	db, err := gorm.Open(postgres.Open(config.DatabaseURL), &gorm.Config{})
	if err != nil {
		return nil, fmt.Errorf("failed to connect to database: %w", err)
	}

	// Auto-migrate the schema
	if err := db.AutoMigrate(&Payment{}, &Refund{}); err != nil {
		return nil, fmt.Errorf("failed to migrate database: %w", err)
	}

	// Initialize metrics
	metrics := &Metrics{
		RequestsTotal: prometheus.NewCounterVec(
			prometheus.CounterOpts{
				Name: "payment_service_requests_total",
				Help: "Total number of HTTP requests",
			},
			[]string{"method", "endpoint", "status"},
		),
		RequestDuration: prometheus.NewHistogramVec(
			prometheus.HistogramOpts{
				Name: "payment_service_request_duration_seconds",
				Help: "HTTP request duration in seconds",
			},
			[]string{"method", "endpoint"},
		),
		DatabaseQueries: prometheus.NewCounterVec(
			prometheus.CounterOpts{
				Name: "payment_service_database_queries_total",
				Help: "Total number of database queries",
			},
			[]string{"operation", "table"},
		),
		PaymentsTotal: prometheus.NewGauge(
			prometheus.GaugeOpts{
				Name: "payment_service_payments_total",
				Help: "Total number of payments",
			},
		),
		PaymentsByStatus: prometheus.NewGaugeVec(
			prometheus.GaugeOpts{
				Name: "payment_service_payments_by_status",
				Help: "Number of payments by status",
			},
			[]string{"status"},
		),
		PaymentsByMethod: prometheus.NewCounterVec(
			prometheus.CounterOpts{
				Name: "payment_service_payments_by_method_total",
				Help: "Total payments by payment method",
			},
			[]string{"method"},
		),
		RefundsTotal: prometheus.NewGauge(
			prometheus.GaugeOpts{
				Name: "payment_service_refunds_total",
				Help: "Total number of refunds",
			},
		),
		TransactionAmount: prometheus.NewHistogramVec(
			prometheus.HistogramOpts{
				Name: "payment_service_transaction_amount",
				Help: "Payment transaction amounts",
				Buckets: []float64{1, 5, 10, 25, 50, 100, 250, 500, 1000, 2500, 5000},
			},
			[]string{"currency", "method"},
		),
		FailedPayments: prometheus.NewCounter(
			prometheus.CounterOpts{
				Name: "payment_service_failed_payments_total",
				Help: "Total number of failed payments",
			},
		),
	}

	// Register metrics
	prometheus.MustRegister(
		metrics.RequestsTotal,
		metrics.RequestDuration,
		metrics.DatabaseQueries,
		metrics.PaymentsTotal,
		metrics.PaymentsByStatus,
		metrics.PaymentsByMethod,
		metrics.RefundsTotal,
		metrics.TransactionAmount,
		metrics.FailedPayments,
	)

	return &PaymentService{
		db:      db,
		metrics: metrics,
		config:  config,
	}, nil
}

// Start starts the payment service
func (ps *PaymentService) Start(ctx context.Context) error {
	router := ps.setupRoutes()

	server := &http.Server{
		Addr:         ":" + ps.config.Port,
		Handler:      router,
		ReadTimeout:  15 * time.Second,
		WriteTimeout: 15 * time.Second,
		IdleTimeout:  60 * time.Second,
	}

	// Start metrics update routine
	go ps.updateMetrics(ctx)

	log.Printf("Payment service starting on port %s", ps.config.Port)

	// Start server in a goroutine
	go func() {
		if err := server.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			log.Fatalf("Server failed to start: %v", err)
		}
	}()

	// Wait for context cancellation
	<-ctx.Done()

	log.Println("Shutting down payment service...")

	// Graceful shutdown
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()

	return server.Shutdown(shutdownCtx)
}

// setupRoutes sets up HTTP routes
func (ps *PaymentService) setupRoutes() *mux.Router {
	router := mux.NewRouter()

	// Middleware
	router.Use(ps.loggingMiddleware)
	router.Use(ps.metricsMiddleware)
	router.Use(ps.corsMiddleware)

	// Health endpoints
	router.HandleFunc("/health", ps.handleHealth).Methods("GET")
	router.HandleFunc("/ready", ps.handleReady).Methods("GET")
	router.HandleFunc("/metrics", promhttp.Handler().ServeHTTP).Methods("GET")

	// API routes
	api := router.PathPrefix("/api/v1").Subrouter()
	
	// Payment processing
	api.HandleFunc("/payments", ps.handleProcessPayment).Methods("POST")
	api.HandleFunc("/payments", ps.handleGetPayments).Methods("GET")
	api.HandleFunc("/payments/{id:[0-9]+}", ps.handleGetPayment).Methods("GET")
	api.HandleFunc("/payments/{id:[0-9]+}/status", ps.handleGetPaymentStatus).Methods("GET")
	
	// Refund processing
	api.HandleFunc("/refunds", ps.handleProcessRefund).Methods("POST")
	api.HandleFunc("/refunds", ps.handleGetRefunds).Methods("GET")
	api.HandleFunc("/refunds/{id:[0-9]+}", ps.handleGetRefund).Methods("GET")
	
	// Order-specific payments
	api.HandleFunc("/orders/{order_id:[0-9]+}/payments", ps.handleGetOrderPayments).Methods("GET")
	
	// User-specific payments
	api.HandleFunc("/users/{user_id:[0-9]+}/payments", ps.handleGetUserPayments).Methods("GET")

	return router
}

// handleProcessPayment processes a payment
func (ps *PaymentService) handleProcessPayment(w http.ResponseWriter, r *http.Request) {
	var req ProcessPaymentRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		ps.respondError(w, "Invalid request body", http.StatusBadRequest)
		return
	}

	// Validate request
	if err := ps.validateProcessPaymentRequest(&req); err != nil {
		ps.respondError(w, err.Error(), http.StatusBadRequest)
		return
	}

	// Generate transaction ID
	transactionID, err := ps.generateTransactionID()
	if err != nil {
		ps.respondError(w, "Failed to generate transaction ID", http.StatusInternalServerError)
		return
	}

	// Create payment record
	payment := &Payment{
		OrderID:       req.OrderID,
		UserID:        req.UserID,
		Amount:        req.Amount,
		Currency:      req.Currency,
		PaymentMethod: req.PaymentMethod,
		Status:        "processing",
		TransactionID: transactionID,
		ProviderName:  ps.getPaymentProvider(req.PaymentMethod),
	}

	if err := ps.db.Create(payment).Error; err != nil {
		ps.respondError(w, "Failed to create payment record", http.StatusInternalServerError)
		return
	}

	// Process payment with external provider (simulated)
	success, providerTxnID, failureReason := ps.processWithProvider(payment, &req)

	// Update payment status
	updates := map[string]interface{}{
		"provider_txn_id": providerTxnID,
	}

	if success {
		now := time.Now()
		updates["status"] = "completed"
		updates["processed_at"] = &now
		ps.metrics.PaymentsByMethod.WithLabelValues(req.PaymentMethod).Inc()
		ps.metrics.TransactionAmount.WithLabelValues(req.Currency, req.PaymentMethod).Observe(req.Amount)
	} else {
		updates["status"] = "failed"
		updates["failure_reason"] = failureReason
		ps.metrics.FailedPayments.Inc()
	}

	if err := ps.db.Model(payment).Updates(updates).Error; err != nil {
		log.Printf("Failed to update payment status: %v", err)
	}

	ps.metrics.DatabaseQueries.WithLabelValues("insert", "payments").Inc()

	// Reload payment
	ps.db.First(payment, payment.ID)

	response := ps.paymentToResponse(payment)
	status := http.StatusOK
	if !success {
		status = http.StatusPaymentRequired
	}

	ps.respondJSON(w, response, status)
}

// handleGetPayments retrieves all payments with pagination
func (ps *PaymentService) handleGetPayments(w http.ResponseWriter, r *http.Request) {
	page, _ := strconv.Atoi(r.URL.Query().Get("page"))
	if page < 1 {
		page = 1
	}
	
	limit, _ := strconv.Atoi(r.URL.Query().Get("limit"))
	if limit < 1 || limit > 100 {
		limit = 20
	}
	
	status := r.URL.Query().Get("status")
	method := r.URL.Query().Get("method")
	
	offset := (page - 1) * limit
	
	query := ps.db.Model(&Payment{})
	if status != "" {
		query = query.Where("status = ?", status)
	}
	if method != "" {
		query = query.Where("payment_method = ?", method)
	}
	
	var payments []Payment
	var total int64
	
	query.Count(&total)
	if err := query.Offset(offset).Limit(limit).Find(&payments).Error; err != nil {
		ps.respondError(w, "Failed to retrieve payments", http.StatusInternalServerError)
		return
	}

	ps.metrics.DatabaseQueries.WithLabelValues("select", "payments").Inc()

	responses := make([]PaymentResponse, len(payments))
	for i, payment := range payments {
		responses[i] = ps.paymentToResponse(&payment)
	}

	result := map[string]interface{}{
		"payments": responses,
		"pagination": map[string]interface{}{
			"page":  page,
			"limit": limit,
			"total": total,
			"pages": (total + int64(limit) - 1) / int64(limit),
		},
	}

	ps.respondJSON(w, result, http.StatusOK)
}

// handleGetPayment retrieves a specific payment
func (ps *PaymentService) handleGetPayment(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	id, err := strconv.Atoi(vars["id"])
	if err != nil {
		ps.respondError(w, "Invalid payment ID", http.StatusBadRequest)
		return
	}

	var payment Payment
	if err := ps.db.First(&payment, id).Error; err != nil {
		if err == gorm.ErrRecordNotFound {
			ps.respondError(w, "Payment not found", http.StatusNotFound)
		} else {
			ps.respondError(w, "Failed to retrieve payment", http.StatusInternalServerError)
		}
		return
	}

	ps.metrics.DatabaseQueries.WithLabelValues("select", "payments").Inc()

	response := ps.paymentToResponse(&payment)
	ps.respondJSON(w, response, http.StatusOK)
}

// handleProcessRefund processes a refund
func (ps *PaymentService) handleProcessRefund(w http.ResponseWriter, r *http.Request) {
	var req RefundRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		ps.respondError(w, "Invalid request body", http.StatusBadRequest)
		return
	}

	// Validate request
	if err := ps.validateRefundRequest(&req); err != nil {
		ps.respondError(w, err.Error(), http.StatusBadRequest)
		return
	}

	// Get original payment
	var payment Payment
	if err := ps.db.First(&payment, req.PaymentID).Error; err != nil {
		if err == gorm.ErrRecordNotFound {
			ps.respondError(w, "Payment not found", http.StatusNotFound)
		} else {
			ps.respondError(w, "Failed to retrieve payment", http.StatusInternalServerError)
		}
		return
	}

	// Validate refund amount
	if req.Amount > payment.Amount {
		ps.respondError(w, "Refund amount cannot exceed payment amount", http.StatusBadRequest)
		return
	}

	// Check if payment can be refunded
	if payment.Status != "completed" {
		ps.respondError(w, "Payment cannot be refunded", http.StatusBadRequest)
		return
	}

	// Generate transaction ID
	transactionID, err := ps.generateTransactionID()
	if err != nil {
		ps.respondError(w, "Failed to generate transaction ID", http.StatusInternalServerError)
		return
	}

	// Create refund record
	refund := &Refund{
		PaymentID:     payment.ID,
		Amount:        req.Amount,
		Reason:        req.Reason,
		Status:        "processing",
		TransactionID: transactionID,
	}

	if err := ps.db.Create(refund).Error; err != nil {
		ps.respondError(w, "Failed to create refund record", http.StatusInternalServerError)
		return
	}

	// Process refund with external provider (simulated)
	success, failureReason := ps.processRefundWithProvider(refund, &payment)

	// Update refund status
	updates := map[string]interface{}{}
	if success {
		now := time.Now()
		updates["status"] = "completed"
		updates["processed_at"] = &now
	} else {
		updates["status"] = "failed"
		updates["failure_reason"] = failureReason
	}

	if err := ps.db.Model(refund).Updates(updates).Error; err != nil {
		log.Printf("Failed to update refund status: %v", err)
	}

	ps.metrics.DatabaseQueries.WithLabelValues("insert", "refunds").Inc()

	// Reload refund
	ps.db.First(refund, refund.ID)

	response := ps.refundToResponse(refund)
	status := http.StatusOK
	if !success {
		status = http.StatusInternalServerError
	}

	ps.respondJSON(w, response, status)
}

// handleHealth handles health check requests
func (ps *PaymentService) handleHealth(w http.ResponseWriter, r *http.Request) {
	ps.respondJSON(w, map[string]string{"status": "healthy"}, http.StatusOK)
}

// handleReady handles readiness check requests
func (ps *PaymentService) handleReady(w http.ResponseWriter, r *http.Request) {
	// Check database connectivity
	sqlDB, err := ps.db.DB()
	if err != nil {
		ps.respondError(w, "Database connection failed", http.StatusServiceUnavailable)
		return
	}

	if err := sqlDB.Ping(); err != nil {
		ps.respondError(w, "Database ping failed", http.StatusServiceUnavailable)
		return
	}

	// Check PCI compliance requirements
	if ps.config.PCICompliant {
		if ps.config.EncryptionKey == "" {
			ps.respondError(w, "Encryption key not configured", http.StatusServiceUnavailable)
			return
		}
	}

	ps.respondJSON(w, map[string]string{"status": "ready"}, http.StatusOK)
}

// Payment processing helpers

// generateTransactionID generates a unique transaction ID
func (ps *PaymentService) generateTransactionID() (string, error) {
	bytes := make([]byte, 16)
	if _, err := rand.Read(bytes); err != nil {
		return "", err
	}
	return "TXN_" + hex.EncodeToString(bytes), nil
}

// getPaymentProvider returns the payment provider for a method
func (ps *PaymentService) getPaymentProvider(method string) string {
	providers := map[string]string{
		"credit_card": "stripe",
		"debit_card":  "stripe",
		"paypal":      "paypal",
		"bank_transfer": "plaid",
		"crypto":      "coinbase",
	}
	
	if provider, exists := providers[method]; exists {
		return provider
	}
	return "unknown"
}

// processWithProvider simulates payment processing with external provider
func (ps *PaymentService) processWithProvider(payment *Payment, req *ProcessPaymentRequest) (bool, string, string) {
	// Simulate processing time
	time.Sleep(200 * time.Millisecond)
	
	// Simulate different outcomes based on amount
	if req.Amount > 10000 {
		return false, "", "Amount exceeds daily limit"
	}
	
	if req.PaymentMethod == "credit_card" && req.CardDetails != nil {
		// Simulate card validation
		if len(req.CardDetails.CardNumber) < 13 {
			return false, "", "Invalid card number"
		}
		if req.CardDetails.ExpiryYear < time.Now().Year() {
			return false, "", "Card expired"
		}
	}
	
	// 95% success rate simulation
	if time.Now().Unix()%20 == 0 {
		return false, "", "Payment declined by issuer"
	}
	
	// Generate provider transaction ID
	providerTxnID := fmt.Sprintf("PROV_%d_%d", time.Now().Unix(), payment.ID)
	
	return true, providerTxnID, ""
}

// processRefundWithProvider simulates refund processing with external provider
func (ps *PaymentService) processRefundWithProvider(refund *Refund, payment *Payment) (bool, string) {
	// Simulate processing time
	time.Sleep(150 * time.Millisecond)
	
	// 98% success rate for refunds
	if time.Now().Unix()%50 == 0 {
		return false, "Provider refund processing failed"
	}
	
	return true, ""
}

// Conversion helpers

// paymentToResponse converts Payment to PaymentResponse
func (ps *PaymentService) paymentToResponse(payment *Payment) PaymentResponse {
	return PaymentResponse{
		ID:              payment.ID,
		OrderID:         payment.OrderID,
		UserID:          payment.UserID,
		Amount:          payment.Amount,
		Currency:        payment.Currency,
		PaymentMethod:   payment.PaymentMethod,
		Status:          payment.Status,
		TransactionID:   payment.TransactionID,
		ProviderTxnID:   payment.ProviderTxnID,
		ProviderName:    payment.ProviderName,
		ProcessedAt:     payment.ProcessedAt,
		CreatedAt:       payment.CreatedAt,
		UpdatedAt:       payment.UpdatedAt,
	}
}

// refundToResponse converts Refund to RefundResponse
func (ps *PaymentService) refundToResponse(refund *Refund) RefundResponse {
	return RefundResponse{
		ID:            refund.ID,
		PaymentID:     refund.PaymentID,
		Amount:        refund.Amount,
		Reason:        refund.Reason,
		Status:        refund.Status,
		TransactionID: refund.TransactionID,
		ProcessedAt:   refund.ProcessedAt,
		CreatedAt:     refund.CreatedAt,
		UpdatedAt:     refund.UpdatedAt,
	}
}

// Validation functions

// validateProcessPaymentRequest validates the payment request
func (ps *PaymentService) validateProcessPaymentRequest(req *ProcessPaymentRequest) error {
	if req.OrderID == 0 {
		return fmt.Errorf("order_id is required")
	}
	if req.UserID == 0 {
		return fmt.Errorf("user_id is required")
	}
	if req.Amount <= 0 {
		return fmt.Errorf("amount must be positive")
	}
	if req.Currency == "" {
		return fmt.Errorf("currency is required")
	}
	if req.PaymentMethod == "" {
		return fmt.Errorf("payment_method is required")
	}
	
	// Validate card details for card payments
	if (req.PaymentMethod == "credit_card" || req.PaymentMethod == "debit_card") && req.CardDetails == nil {
		return fmt.Errorf("card_details is required for card payments")
	}
	
	if req.CardDetails != nil {
		if err := ps.validateCardDetails(req.CardDetails); err != nil {
			return err
		}
	}
	
	return nil
}

// validateCardDetails validates credit card details (PCI compliant)
func (ps *PaymentService) validateCardDetails(card *CardDetails) error {
	if len(card.CardNumber) < 13 || len(card.CardNumber) > 19 {
		return fmt.Errorf("invalid card number length")
	}
	if card.ExpiryMonth < 1 || card.ExpiryMonth > 12 {
		return fmt.Errorf("invalid expiry month")
	}
	if card.ExpiryYear < time.Now().Year() {
		return fmt.Errorf("card expired")
	}
	if len(card.CVV) != 3 && len(card.CVV) != 4 {
		return fmt.Errorf("invalid CVV length")
	}
	if card.CardholderName == "" {
		return fmt.Errorf("cardholder name is required")
	}
	
	return nil
}

// validateRefundRequest validates the refund request
func (ps *PaymentService) validateRefundRequest(req *RefundRequest) error {
	if req.PaymentID == 0 {
		return fmt.Errorf("payment_id is required")
	}
	if req.Amount <= 0 {
		return fmt.Errorf("amount must be positive")
	}
	if req.Reason == "" {
		return fmt.Errorf("reason is required")
	}
	
	return nil
}

// updateMetrics updates Prometheus metrics
func (ps *PaymentService) updateMetrics(ctx context.Context) {
	ticker := time.NewTicker(30 * time.Second)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			// Update total payments count
			var totalPayments int64
			ps.db.Model(&Payment{}).Count(&totalPayments)
			ps.metrics.PaymentsTotal.Set(float64(totalPayments))

			// Update payments by status
			statuses := []string{"pending", "processing", "completed", "failed", "cancelled"}
			for _, status := range statuses {
				var count int64
				ps.db.Model(&Payment{}).Where("status = ?", status).Count(&count)
				ps.metrics.PaymentsByStatus.WithLabelValues(status).Set(float64(count))
			}

			// Update total refunds count
			var totalRefunds int64
			ps.db.Model(&Refund{}).Count(&totalRefunds)
			ps.metrics.RefundsTotal.Set(float64(totalRefunds))
		}
	}
}

// Middleware and utility functions

// respondJSON sends a JSON response
func (ps *PaymentService) respondJSON(w http.ResponseWriter, data interface{}, status int) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	json.NewEncoder(w).Encode(data)
}

// respondError sends an error response
func (ps *PaymentService) respondError(w http.ResponseWriter, message string, status int) {
	response := ErrorResponse{
		Error:   http.StatusText(status),
		Message: message,
		Code:    status,
	}
	ps.respondJSON(w, response, status)
}

// loggingMiddleware logs HTTP requests
func (ps *PaymentService) loggingMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		next.ServeHTTP(w, r)
		log.Printf("%s %s %v", r.Method, r.URL.Path, time.Since(start))
	})
}

// metricsMiddleware records Prometheus metrics
func (ps *PaymentService) metricsMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		
		// Wrap response writer to capture status code
		wrapped := &responseWriter{ResponseWriter: w, statusCode: 200}
		
		next.ServeHTTP(wrapped, r)
		
		duration := time.Since(start)
		status := strconv.Itoa(wrapped.statusCode)
		
		ps.metrics.RequestsTotal.WithLabelValues(r.Method, r.URL.Path, status).Inc()
		ps.metrics.RequestDuration.WithLabelValues(r.Method, r.URL.Path).Observe(duration.Seconds())
	})
}

// corsMiddleware handles CORS
func (ps *PaymentService) corsMiddleware(next http.Handler) http.Handler {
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
		Port:          getEnv("PORT", "8083"),
		DatabaseURL:   getEnv("DATABASE_URL", "postgres://admin:password@localhost:5432/microservices?sslmode=disable"),
		Environment:   getEnv("ENVIRONMENT", "development"),
		EncryptionKey: getEnv("ENCRYPTION_KEY", ""),
		PCICompliant:  getBoolEnv("PCI_COMPLIANT", true),
	}

	service, err := NewPaymentService(config)
	if err != nil {
		log.Fatalf("Failed to create payment service: %v", err)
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
		log.Fatalf("Payment service failed: %v", err)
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
