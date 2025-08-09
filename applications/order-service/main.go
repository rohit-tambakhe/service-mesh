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

// Order represents an order in the system
type Order struct {
	ID              uint      `json:"id" gorm:"primaryKey"`
	UserID          uint      `json:"user_id" gorm:"not null"`
	Status          string    `json:"status" gorm:"default:'pending'"`
	TotalAmount     float64   `json:"total_amount" gorm:"not null"`
	Currency        string    `json:"currency" gorm:"default:'USD'"`
	PaymentStatus   string    `json:"payment_status" gorm:"default:'pending'"`
	PaymentMethod   string    `json:"payment_method"`
	ShippingAddress string    `json:"shipping_address"`
	BillingAddress  string    `json:"billing_address"`
	Items           []OrderItem `json:"items" gorm:"foreignKey:OrderID"`
	CreatedAt       time.Time `json:"created_at"`
	UpdatedAt       time.Time `json:"updated_at"`
	CompletedAt     *time.Time `json:"completed_at,omitempty"`
}

// OrderItem represents an item in an order
type OrderItem struct {
	ID        uint    `json:"id" gorm:"primaryKey"`
	OrderID   uint    `json:"order_id" gorm:"not null"`
	ProductID uint    `json:"product_id" gorm:"not null"`
	Quantity  int     `json:"quantity" gorm:"not null"`
	UnitPrice float64 `json:"unit_price" gorm:"not null"`
	TotalPrice float64 `json:"total_price" gorm:"not null"`
}

// OrderService handles order operations
type OrderService struct {
	db      *gorm.DB
	metrics *Metrics
	config  *Config
}

// Config holds service configuration
type Config struct {
	Port        string
	DatabaseURL string
	Environment string
	UserServiceURL string
	ProductServiceURL string
	PaymentServiceURL string
}

// Metrics holds Prometheus metrics
type Metrics struct {
	RequestsTotal     *prometheus.CounterVec
	RequestDuration   *prometheus.HistogramVec
	DatabaseQueries   *prometheus.CounterVec
	OrdersTotal       prometheus.Gauge
	OrdersByStatus    *prometheus.GaugeVec
	SagaTransactions  *prometheus.CounterVec
}

// CreateOrderRequest represents the request to create an order
type CreateOrderRequest struct {
	UserID          uint    `json:"user_id" validate:"required"`
	Items           []CreateOrderItemRequest `json:"items" validate:"required,dive"`
	PaymentMethod   string  `json:"payment_method" validate:"required"`
	ShippingAddress string  `json:"shipping_address" validate:"required"`
	BillingAddress  string  `json:"billing_address"`
}

// CreateOrderItemRequest represents an item in create order request
type CreateOrderItemRequest struct {
	ProductID uint `json:"product_id" validate:"required"`
	Quantity  int  `json:"quantity" validate:"required,min=1"`
}

// UpdateOrderRequest represents the request to update an order
type UpdateOrderRequest struct {
	Status          *string `json:"status,omitempty"`
	PaymentStatus   *string `json:"payment_status,omitempty"`
	ShippingAddress *string `json:"shipping_address,omitempty"`
	BillingAddress  *string `json:"billing_address,omitempty"`
}

// OrderResponse represents the response for an order
type OrderResponse struct {
	ID              uint      `json:"id"`
	UserID          uint      `json:"user_id"`
	Status          string    `json:"status"`
	TotalAmount     float64   `json:"total_amount"`
	Currency        string    `json:"currency"`
	PaymentStatus   string    `json:"payment_status"`
	PaymentMethod   string    `json:"payment_method"`
	ShippingAddress string    `json:"shipping_address"`
	BillingAddress  string    `json:"billing_address"`
	Items           []OrderItemResponse `json:"items"`
	CreatedAt       time.Time `json:"created_at"`
	UpdatedAt       time.Time `json:"updated_at"`
	CompletedAt     *time.Time `json:"completed_at,omitempty"`
}

// OrderItemResponse represents an order item in response
type OrderItemResponse struct {
	ID         uint    `json:"id"`
	ProductID  uint    `json:"product_id"`
	Quantity   int     `json:"quantity"`
	UnitPrice  float64 `json:"unit_price"`
	TotalPrice float64 `json:"total_price"`
}

// ErrorResponse represents an error response
type ErrorResponse struct {
	Error   string `json:"error"`
	Message string `json:"message"`
	Code    int    `json:"code"`
}

// NewOrderService creates a new order service
func NewOrderService(config *Config) (*OrderService, error) {
	// Connect to database
	db, err := gorm.Open(postgres.Open(config.DatabaseURL), &gorm.Config{})
	if err != nil {
		return nil, fmt.Errorf("failed to connect to database: %w", err)
	}

	// Auto-migrate the schema
	if err := db.AutoMigrate(&Order{}, &OrderItem{}); err != nil {
		return nil, fmt.Errorf("failed to migrate database: %w", err)
	}

	// Initialize metrics
	metrics := &Metrics{
		RequestsTotal: prometheus.NewCounterVec(
			prometheus.CounterOpts{
				Name: "order_service_requests_total",
				Help: "Total number of HTTP requests",
			},
			[]string{"method", "endpoint", "status"},
		),
		RequestDuration: prometheus.NewHistogramVec(
			prometheus.HistogramOpts{
				Name: "order_service_request_duration_seconds",
				Help: "HTTP request duration in seconds",
			},
			[]string{"method", "endpoint"},
		),
		DatabaseQueries: prometheus.NewCounterVec(
			prometheus.CounterOpts{
				Name: "order_service_database_queries_total",
				Help: "Total number of database queries",
			},
			[]string{"operation", "table"},
		),
		OrdersTotal: prometheus.NewGauge(
			prometheus.GaugeOpts{
				Name: "order_service_orders_total",
				Help: "Total number of orders",
			},
		),
		OrdersByStatus: prometheus.NewGaugeVec(
			prometheus.GaugeOpts{
				Name: "order_service_orders_by_status",
				Help: "Number of orders by status",
			},
			[]string{"status"},
		),
		SagaTransactions: prometheus.NewCounterVec(
			prometheus.CounterOpts{
				Name: "order_service_saga_transactions_total",
				Help: "Total number of saga transactions",
			},
			[]string{"saga_type", "status"},
		),
	}

	// Register metrics
	prometheus.MustRegister(
		metrics.RequestsTotal,
		metrics.RequestDuration,
		metrics.DatabaseQueries,
		metrics.OrdersTotal,
		metrics.OrdersByStatus,
		metrics.SagaTransactions,
	)

	return &OrderService{
		db:      db,
		metrics: metrics,
		config:  config,
	}, nil
}

// Start starts the order service
func (os *OrderService) Start(ctx context.Context) error {
	router := os.setupRoutes()

	server := &http.Server{
		Addr:         ":" + os.config.Port,
		Handler:      router,
		ReadTimeout:  15 * time.Second,
		WriteTimeout: 15 * time.Second,
		IdleTimeout:  60 * time.Second,
	}

	// Start metrics update routine
	go os.updateMetrics(ctx)

	log.Printf("Order service starting on port %s", os.config.Port)

	// Start server in a goroutine
	go func() {
		if err := server.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			log.Fatalf("Server failed to start: %v", err)
		}
	}()

	// Wait for context cancellation
	<-ctx.Done()

	log.Println("Shutting down order service...")

	// Graceful shutdown
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()

	return server.Shutdown(shutdownCtx)
}

// setupRoutes sets up HTTP routes
func (os *OrderService) setupRoutes() *mux.Router {
	router := mux.NewRouter()

	// Middleware
	router.Use(os.loggingMiddleware)
	router.Use(os.metricsMiddleware)
	router.Use(os.corsMiddleware)

	// Health endpoints
	router.HandleFunc("/health", os.handleHealth).Methods("GET")
	router.HandleFunc("/ready", os.handleReady).Methods("GET")
	router.HandleFunc("/metrics", promhttp.Handler().ServeHTTP).Methods("GET")

	// API routes
	api := router.PathPrefix("/api/v1").Subrouter()
	
	// Order management
	api.HandleFunc("/orders", os.handleCreateOrder).Methods("POST")
	api.HandleFunc("/orders", os.handleGetOrders).Methods("GET")
	api.HandleFunc("/orders/{id:[0-9]+}", os.handleGetOrder).Methods("GET")
	api.HandleFunc("/orders/{id:[0-9]+}", os.handleUpdateOrder).Methods("PUT")
	api.HandleFunc("/orders/{id:[0-9]+}/cancel", os.handleCancelOrder).Methods("POST")
	api.HandleFunc("/orders/{id:[0-9]+}/complete", os.handleCompleteOrder).Methods("POST")
	
	// User orders
	api.HandleFunc("/users/{user_id:[0-9]+}/orders", os.handleGetUserOrders).Methods("GET")
	
	// Order status tracking
	api.HandleFunc("/orders/{id:[0-9]+}/status", os.handleGetOrderStatus).Methods("GET")
	api.HandleFunc("/orders/{id:[0-9]+}/track", os.handleTrackOrder).Methods("GET")

	return router
}

// handleCreateOrder creates a new order using saga pattern
func (os *OrderService) handleCreateOrder(w http.ResponseWriter, r *http.Request) {
	var req CreateOrderRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		os.respondError(w, "Invalid request body", http.StatusBadRequest)
		return
	}

	// Validate request
	if err := os.validateCreateOrderRequest(&req); err != nil {
		os.respondError(w, err.Error(), http.StatusBadRequest)
		return
	}

	// Start saga transaction
	os.metrics.SagaTransactions.WithLabelValues("create_order", "started").Inc()

	// Step 1: Validate user exists
	if !os.validateUser(req.UserID) {
		os.metrics.SagaTransactions.WithLabelValues("create_order", "failed").Inc()
		os.respondError(w, "User not found", http.StatusBadRequest)
		return
	}

	// Step 2: Validate and reserve products
	totalAmount, err := os.validateAndReserveProducts(req.Items)
	if err != nil {
		os.metrics.SagaTransactions.WithLabelValues("create_order", "failed").Inc()
		os.respondError(w, err.Error(), http.StatusBadRequest)
		return
	}

	// Step 3: Create order
	order := &Order{
		UserID:          req.UserID,
		Status:          "pending",
		TotalAmount:     totalAmount,
		Currency:        "USD",
		PaymentStatus:   "pending",
		PaymentMethod:   req.PaymentMethod,
		ShippingAddress: req.ShippingAddress,
		BillingAddress:  req.BillingAddress,
	}

	if err := os.db.Create(order).Error; err != nil {
		// Compensate: Release reserved products
		os.releaseProductReservations(req.Items)
		os.metrics.SagaTransactions.WithLabelValues("create_order", "failed").Inc()
		os.respondError(w, "Failed to create order", http.StatusInternalServerError)
		return
	}

	// Step 4: Create order items
	for _, item := range req.Items {
		// Get product price (simplified - should cache this)
		unitPrice := os.getProductPrice(item.ProductID)
		orderItem := &OrderItem{
			OrderID:    order.ID,
			ProductID:  item.ProductID,
			Quantity:   item.Quantity,
			UnitPrice:  unitPrice,
			TotalPrice: unitPrice * float64(item.Quantity),
		}
		
		if err := os.db.Create(orderItem).Error; err != nil {
			// Compensate: Delete order and release reservations
			os.db.Delete(order)
			os.releaseProductReservations(req.Items)
			os.metrics.SagaTransactions.WithLabelValues("create_order", "failed").Inc()
			os.respondError(w, "Failed to create order items", http.StatusInternalServerError)
			return
		}
	}

	// Step 5: Process payment (simplified)
	if err := os.processPayment(order.ID, totalAmount, req.PaymentMethod); err != nil {
		// Compensate: Mark order as failed and release reservations
		os.db.Model(order).Updates(map[string]interface{}{
			"status": "failed",
			"payment_status": "failed",
		})
		os.releaseProductReservations(req.Items)
		os.metrics.SagaTransactions.WithLabelValues("create_order", "failed").Inc()
		os.respondError(w, "Payment processing failed", http.StatusPaymentRequired)
		return
	}

	// Success: Update order status
	os.db.Model(order).Updates(map[string]interface{}{
		"status": "confirmed",
		"payment_status": "completed",
	})

	os.metrics.SagaTransactions.WithLabelValues("create_order", "completed").Inc()
	os.metrics.DatabaseQueries.WithLabelValues("insert", "orders").Inc()

	// Load complete order with items
	os.db.Preload("Items").First(order, order.ID)

	response := os.orderToResponse(order)
	os.respondJSON(w, response, http.StatusCreated)
}

// handleGetOrders retrieves all orders with pagination
func (os *OrderService) handleGetOrders(w http.ResponseWriter, r *http.Request) {
	page, _ := strconv.Atoi(r.URL.Query().Get("page"))
	if page < 1 {
		page = 1
	}
	
	limit, _ := strconv.Atoi(r.URL.Query().Get("limit"))
	if limit < 1 || limit > 100 {
		limit = 20
	}
	
	status := r.URL.Query().Get("status")
	
	offset := (page - 1) * limit
	
	query := os.db.Preload("Items")
	if status != "" {
		query = query.Where("status = ?", status)
	}
	
	var orders []Order
	var total int64
	
	query.Model(&Order{}).Count(&total)
	if err := query.Offset(offset).Limit(limit).Find(&orders).Error; err != nil {
		os.respondError(w, "Failed to retrieve orders", http.StatusInternalServerError)
		return
	}

	os.metrics.DatabaseQueries.WithLabelValues("select", "orders").Inc()

	responses := make([]OrderResponse, len(orders))
	for i, order := range orders {
		responses[i] = os.orderToResponse(&order)
	}

	result := map[string]interface{}{
		"orders": responses,
		"pagination": map[string]interface{}{
			"page":  page,
			"limit": limit,
			"total": total,
			"pages": (total + int64(limit) - 1) / int64(limit),
		},
	}

	os.respondJSON(w, result, http.StatusOK)
}

// handleGetOrder retrieves a specific order
func (os *OrderService) handleGetOrder(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	id, err := strconv.Atoi(vars["id"])
	if err != nil {
		os.respondError(w, "Invalid order ID", http.StatusBadRequest)
		return
	}

	var order Order
	if err := os.db.Preload("Items").First(&order, id).Error; err != nil {
		if err == gorm.ErrRecordNotFound {
			os.respondError(w, "Order not found", http.StatusNotFound)
		} else {
			os.respondError(w, "Failed to retrieve order", http.StatusInternalServerError)
		}
		return
	}

	os.metrics.DatabaseQueries.WithLabelValues("select", "orders").Inc()

	response := os.orderToResponse(&order)
	os.respondJSON(w, response, http.StatusOK)
}

// handleUpdateOrder updates an order
func (os *OrderService) handleUpdateOrder(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	id, err := strconv.Atoi(vars["id"])
	if err != nil {
		os.respondError(w, "Invalid order ID", http.StatusBadRequest)
		return
	}

	var req UpdateOrderRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		os.respondError(w, "Invalid request body", http.StatusBadRequest)
		return
	}

	var order Order
	if err := os.db.First(&order, id).Error; err != nil {
		if err == gorm.ErrRecordNotFound {
			os.respondError(w, "Order not found", http.StatusNotFound)
		} else {
			os.respondError(w, "Failed to retrieve order", http.StatusInternalServerError)
		}
		return
	}

	updates := make(map[string]interface{})
	if req.Status != nil {
		updates["status"] = *req.Status
		if *req.Status == "completed" {
			now := time.Now()
			updates["completed_at"] = &now
		}
	}
	if req.PaymentStatus != nil {
		updates["payment_status"] = *req.PaymentStatus
	}
	if req.ShippingAddress != nil {
		updates["shipping_address"] = *req.ShippingAddress
	}
	if req.BillingAddress != nil {
		updates["billing_address"] = *req.BillingAddress
	}

	if err := os.db.Model(&order).Updates(updates).Error; err != nil {
		os.respondError(w, "Failed to update order", http.StatusInternalServerError)
		return
	}

	os.metrics.DatabaseQueries.WithLabelValues("update", "orders").Inc()

	// Reload order with items
	os.db.Preload("Items").First(&order, order.ID)

	response := os.orderToResponse(&order)
	os.respondJSON(w, response, http.StatusOK)
}

// handleCancelOrder cancels an order
func (os *OrderService) handleCancelOrder(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	id, err := strconv.Atoi(vars["id"])
	if err != nil {
		os.respondError(w, "Invalid order ID", http.StatusBadRequest)
		return
	}

	var order Order
	if err := os.db.Preload("Items").First(&order, id).Error; err != nil {
		if err == gorm.ErrRecordNotFound {
			os.respondError(w, "Order not found", http.StatusNotFound)
		} else {
			os.respondError(w, "Failed to retrieve order", http.StatusInternalServerError)
		}
		return
	}

	// Check if order can be cancelled
	if order.Status == "completed" || order.Status == "cancelled" {
		os.respondError(w, "Order cannot be cancelled", http.StatusBadRequest)
		return
	}

	// Start cancellation saga
	os.metrics.SagaTransactions.WithLabelValues("cancel_order", "started").Inc()

	// Release product reservations
	items := make([]CreateOrderItemRequest, len(order.Items))
	for i, item := range order.Items {
		items[i] = CreateOrderItemRequest{
			ProductID: item.ProductID,
			Quantity:  item.Quantity,
		}
	}
	os.releaseProductReservations(items)

	// Refund payment if needed
	if order.PaymentStatus == "completed" {
		if err := os.refundPayment(order.ID, order.TotalAmount); err != nil {
			log.Printf("Failed to refund payment for order %d: %v", order.ID, err)
		}
	}

	// Update order status
	if err := os.db.Model(&order).Updates(map[string]interface{}{
		"status": "cancelled",
		"payment_status": "refunded",
	}).Error; err != nil {
		os.metrics.SagaTransactions.WithLabelValues("cancel_order", "failed").Inc()
		os.respondError(w, "Failed to cancel order", http.StatusInternalServerError)
		return
	}

	os.metrics.SagaTransactions.WithLabelValues("cancel_order", "completed").Inc()
	os.metrics.DatabaseQueries.WithLabelValues("update", "orders").Inc()

	os.respondJSON(w, map[string]string{"message": "Order cancelled successfully"}, http.StatusOK)
}

// handleCompleteOrder marks an order as completed
func (os *OrderService) handleCompleteOrder(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	id, err := strconv.Atoi(vars["id"])
	if err != nil {
		os.respondError(w, "Invalid order ID", http.StatusBadRequest)
		return
	}

	var order Order
	if err := os.db.First(&order, id).Error; err != nil {
		if err == gorm.ErrRecordNotFound {
			os.respondError(w, "Order not found", http.StatusNotFound)
		} else {
			os.respondError(w, "Failed to retrieve order", http.StatusInternalServerError)
		}
		return
	}

	// Check if order can be completed
	if order.Status != "confirmed" || order.PaymentStatus != "completed" {
		os.respondError(w, "Order cannot be completed", http.StatusBadRequest)
		return
	}

	now := time.Now()
	if err := os.db.Model(&order).Updates(map[string]interface{}{
		"status": "completed",
		"completed_at": &now,
	}).Error; err != nil {
		os.respondError(w, "Failed to complete order", http.StatusInternalServerError)
		return
	}

	os.metrics.DatabaseQueries.WithLabelValues("update", "orders").Inc()

	os.respondJSON(w, map[string]string{"message": "Order completed successfully"}, http.StatusOK)
}

// handleGetUserOrders retrieves orders for a specific user
func (os *OrderService) handleGetUserOrders(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	userID, err := strconv.Atoi(vars["user_id"])
	if err != nil {
		os.respondError(w, "Invalid user ID", http.StatusBadRequest)
		return
	}

	var orders []Order
	if err := os.db.Preload("Items").Where("user_id = ?", userID).Find(&orders).Error; err != nil {
		os.respondError(w, "Failed to retrieve user orders", http.StatusInternalServerError)
		return
	}

	os.metrics.DatabaseQueries.WithLabelValues("select", "orders").Inc()

	responses := make([]OrderResponse, len(orders))
	for i, order := range orders {
		responses[i] = os.orderToResponse(&order)
	}

	os.respondJSON(w, map[string]interface{}{"orders": responses}, http.StatusOK)
}

// handleGetOrderStatus retrieves order status
func (os *OrderService) handleGetOrderStatus(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	id, err := strconv.Atoi(vars["id"])
	if err != nil {
		os.respondError(w, "Invalid order ID", http.StatusBadRequest)
		return
	}

	var order Order
	if err := os.db.Select("id, status, payment_status, created_at, updated_at, completed_at").First(&order, id).Error; err != nil {
		if err == gorm.ErrRecordNotFound {
			os.respondError(w, "Order not found", http.StatusNotFound)
		} else {
			os.respondError(w, "Failed to retrieve order", http.StatusInternalServerError)
		}
		return
	}

	status := map[string]interface{}{
		"id":             order.ID,
		"status":         order.Status,
		"payment_status": order.PaymentStatus,
		"created_at":     order.CreatedAt,
		"updated_at":     order.UpdatedAt,
		"completed_at":   order.CompletedAt,
	}

	os.respondJSON(w, status, http.StatusOK)
}

// handleTrackOrder provides order tracking information
func (os *OrderService) handleTrackOrder(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	id, err := strconv.Atoi(vars["id"])
	if err != nil {
		os.respondError(w, "Invalid order ID", http.StatusBadRequest)
		return
	}

	var order Order
	if err := os.db.First(&order, id).Error; err != nil {
		if err == gorm.ErrRecordNotFound {
			os.respondError(w, "Order not found", http.StatusNotFound)
		} else {
			os.respondError(w, "Failed to retrieve order", http.StatusInternalServerError)
		}
		return
	}

	// Generate tracking information based on order status
	tracking := map[string]interface{}{
		"order_id": order.ID,
		"status":   order.Status,
		"timeline": os.generateOrderTimeline(&order),
		"estimated_delivery": os.calculateEstimatedDelivery(&order),
	}

	os.respondJSON(w, tracking, http.StatusOK)
}

// handleHealth handles health check requests
func (os *OrderService) handleHealth(w http.ResponseWriter, r *http.Request) {
	os.respondJSON(w, map[string]string{"status": "healthy"}, http.StatusOK)
}

// handleReady handles readiness check requests
func (os *OrderService) handleReady(w http.ResponseWriter, r *http.Request) {
	// Check database connectivity
	sqlDB, err := os.db.DB()
	if err != nil {
		os.respondError(w, "Database connection failed", http.StatusServiceUnavailable)
		return
	}

	if err := sqlDB.Ping(); err != nil {
		os.respondError(w, "Database ping failed", http.StatusServiceUnavailable)
		return
	}

	os.respondJSON(w, map[string]string{"status": "ready"}, http.StatusOK)
}

// Helper functions for saga pattern

// validateUser validates that a user exists
func (os *OrderService) validateUser(userID uint) bool {
	// In a real implementation, this would call the user service
	// For now, we'll assume the user exists if userID > 0
	return userID > 0
}

// validateAndReserveProducts validates products and reserves stock
func (os *OrderService) validateAndReserveProducts(items []CreateOrderItemRequest) (float64, error) {
	totalAmount := 0.0
	
	for _, item := range items {
		// In a real implementation, this would call the product service
		// to validate product exists and reserve stock
		price := os.getProductPrice(item.ProductID)
		if price <= 0 {
			return 0, fmt.Errorf("product %d not found or invalid", item.ProductID)
		}
		totalAmount += price * float64(item.Quantity)
	}
	
	return totalAmount, nil
}

// releaseProductReservations releases reserved product stock
func (os *OrderService) releaseProductReservations(items []CreateOrderItemRequest) {
	// In a real implementation, this would call the product service
	// to release reserved stock
	log.Printf("Releasing product reservations for %d items", len(items))
}

// getProductPrice gets the price of a product
func (os *OrderService) getProductPrice(productID uint) float64 {
	// In a real implementation, this would call the product service
	// For now, return a mock price
	return 99.99
}

// processPayment processes payment for an order
func (os *OrderService) processPayment(orderID uint, amount float64, method string) error {
	// In a real implementation, this would call the payment service
	// For now, simulate payment processing
	time.Sleep(100 * time.Millisecond) // Simulate processing time
	return nil
}

// refundPayment processes a refund for an order
func (os *OrderService) refundPayment(orderID uint, amount float64) error {
	// In a real implementation, this would call the payment service
	// For now, simulate refund processing
	time.Sleep(50 * time.Millisecond) // Simulate processing time
	return nil
}

// generateOrderTimeline generates a timeline for order tracking
func (os *OrderService) generateOrderTimeline(order *Order) []map[string]interface{} {
	timeline := []map[string]interface{}{
		{
			"status":    "created",
			"timestamp": order.CreatedAt,
			"message":   "Order created",
		},
	}

	if order.Status != "pending" {
		timeline = append(timeline, map[string]interface{}{
			"status":    "confirmed",
			"timestamp": order.UpdatedAt,
			"message":   "Order confirmed and payment processed",
		})
	}

	if order.Status == "completed" && order.CompletedAt != nil {
		timeline = append(timeline, map[string]interface{}{
			"status":    "completed",
			"timestamp": *order.CompletedAt,
			"message":   "Order completed and delivered",
		})
	}

	return timeline
}

// calculateEstimatedDelivery calculates estimated delivery date
func (os *OrderService) calculateEstimatedDelivery(order *Order) *time.Time {
	if order.Status == "completed" {
		return order.CompletedAt
	}
	
	// Estimate 3-5 business days from order creation
	estimated := order.CreatedAt.AddDate(0, 0, 4)
	return &estimated
}

// orderToResponse converts Order to OrderResponse
func (os *OrderService) orderToResponse(order *Order) OrderResponse {
	items := make([]OrderItemResponse, len(order.Items))
	for i, item := range order.Items {
		items[i] = OrderItemResponse{
			ID:         item.ID,
			ProductID:  item.ProductID,
			Quantity:   item.Quantity,
			UnitPrice:  item.UnitPrice,
			TotalPrice: item.TotalPrice,
		}
	}

	return OrderResponse{
		ID:              order.ID,
		UserID:          order.UserID,
		Status:          order.Status,
		TotalAmount:     order.TotalAmount,
		Currency:        order.Currency,
		PaymentStatus:   order.PaymentStatus,
		PaymentMethod:   order.PaymentMethod,
		ShippingAddress: order.ShippingAddress,
		BillingAddress:  order.BillingAddress,
		Items:           items,
		CreatedAt:       order.CreatedAt,
		UpdatedAt:       order.UpdatedAt,
		CompletedAt:     order.CompletedAt,
	}
}

// validateCreateOrderRequest validates the create order request
func (os *OrderService) validateCreateOrderRequest(req *CreateOrderRequest) error {
	if req.UserID == 0 {
		return fmt.Errorf("user_id is required")
	}
	if len(req.Items) == 0 {
		return fmt.Errorf("at least one item is required")
	}
	if req.PaymentMethod == "" {
		return fmt.Errorf("payment_method is required")
	}
	if req.ShippingAddress == "" {
		return fmt.Errorf("shipping_address is required")
	}
	
	for i, item := range req.Items {
		if item.ProductID == 0 {
			return fmt.Errorf("item %d: product_id is required", i)
		}
		if item.Quantity <= 0 {
			return fmt.Errorf("item %d: quantity must be positive", i)
		}
	}
	
	return nil
}

// respondJSON sends a JSON response
func (os *OrderService) respondJSON(w http.ResponseWriter, data interface{}, status int) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	json.NewEncoder(w).Encode(data)
}

// respondError sends an error response
func (os *OrderService) respondError(w http.ResponseWriter, message string, status int) {
	response := ErrorResponse{
		Error:   http.StatusText(status),
		Message: message,
		Code:    status,
	}
	os.respondJSON(w, response, status)
}

// updateMetrics updates Prometheus metrics
func (os *OrderService) updateMetrics(ctx context.Context) {
	ticker := time.NewTicker(30 * time.Second)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			// Update total orders count
			var totalOrders int64
			os.db.Model(&Order{}).Count(&totalOrders)
			os.metrics.OrdersTotal.Set(float64(totalOrders))

			// Update orders by status
			statuses := []string{"pending", "confirmed", "completed", "cancelled", "failed"}
			for _, status := range statuses {
				var count int64
				os.db.Model(&Order{}).Where("status = ?", status).Count(&count)
				os.metrics.OrdersByStatus.WithLabelValues(status).Set(float64(count))
			}
		}
	}
}

// Middleware functions

// loggingMiddleware logs HTTP requests
func (os *OrderService) loggingMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		next.ServeHTTP(w, r)
		log.Printf("%s %s %v", r.Method, r.URL.Path, time.Since(start))
	})
}

// metricsMiddleware records Prometheus metrics
func (os *OrderService) metricsMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		
		// Wrap response writer to capture status code
		wrapped := &responseWriter{ResponseWriter: w, statusCode: 200}
		
		next.ServeHTTP(wrapped, r)
		
		duration := time.Since(start)
		status := strconv.Itoa(wrapped.statusCode)
		
		os.metrics.RequestsTotal.WithLabelValues(r.Method, r.URL.Path, status).Inc()
		os.metrics.RequestDuration.WithLabelValues(r.Method, r.URL.Path).Observe(duration.Seconds())
	})
}

// corsMiddleware handles CORS
func (os *OrderService) corsMiddleware(next http.Handler) http.Handler {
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
		Port:              getEnv("PORT", "8082"),
		DatabaseURL:       getEnv("DATABASE_URL", "postgres://admin:password@localhost:5432/microservices?sslmode=disable"),
		Environment:       getEnv("ENVIRONMENT", "development"),
		UserServiceURL:    getEnv("USER_SERVICE_URL", "http://user-service:8080"),
		ProductServiceURL: getEnv("PRODUCT_SERVICE_URL", "http://product-service:8081"),
		PaymentServiceURL: getEnv("PAYMENT_SERVICE_URL", "http://payment-service:8083"),
	}

	service, err := NewOrderService(config)
	if err != nil {
		log.Fatalf("Failed to create order service: %v", err)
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
		log.Fatalf("Order service failed: %v", err)
	}
}

func getEnv(key, defaultValue string) string {
	if value := os.Getenv(key); value != "" {
		return value
	}
	return defaultValue
}
