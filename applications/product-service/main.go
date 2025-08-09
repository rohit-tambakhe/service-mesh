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

// Product represents a product in the system
type Product struct {
	ID          uint      `json:"id" gorm:"primaryKey"`
	Name        string    `json:"name" gorm:"not null"`
	Description string    `json:"description"`
	SKU         string    `json:"sku" gorm:"uniqueIndex;not null"`
	Price       float64   `json:"price" gorm:"not null"`
	Currency    string    `json:"currency" gorm:"default:'USD'"`
	Category    string    `json:"category"`
	Brand       string    `json:"brand"`
	Stock       int       `json:"stock" gorm:"default:0"`
	MinStock    int       `json:"min_stock" gorm:"default:5"`
	MaxStock    int       `json:"max_stock" gorm:"default:1000"`
	Weight      float64   `json:"weight"`
	Dimensions  string    `json:"dimensions"`
	Images      []string  `json:"images" gorm:"type:text[]"`
	Tags        []string  `json:"tags" gorm:"type:text[]"`
	Active      bool      `json:"active" gorm:"default:true"`
	CreatedAt   time.Time `json:"created_at"`
	UpdatedAt   time.Time `json:"updated_at"`
}

// ProductService represents the product service
type ProductService struct {
	db      *gorm.DB
	metrics *Metrics
	config  *Config
}

// Config holds configuration for the product service
type Config struct {
	Port        string
	DatabaseURL string
	Environment string
}

// Metrics holds Prometheus metrics
type Metrics struct {
	RequestsTotal     *prometheus.CounterVec
	RequestDuration   *prometheus.HistogramVec
	DatabaseQueries   *prometheus.CounterVec
	ProductsTotal     prometheus.Gauge
	LowStockProducts  prometheus.Gauge
	PriceUpdates      prometheus.Counter
	StockUpdates      prometheus.Counter
}

// CreateProductRequest represents a request to create a product
type CreateProductRequest struct {
	Name        string   `json:"name" validate:"required,min=1,max=255"`
	Description string   `json:"description"`
	SKU         string   `json:"sku" validate:"required,min=3,max=50"`
	Price       float64  `json:"price" validate:"required,min=0"`
	Currency    string   `json:"currency" validate:"required,len=3"`
	Category    string   `json:"category" validate:"required"`
	Brand       string   `json:"brand"`
	Stock       int      `json:"stock" validate:"min=0"`
	MinStock    int      `json:"min_stock" validate:"min=0"`
	MaxStock    int      `json:"max_stock" validate:"min=1"`
	Weight      float64  `json:"weight" validate:"min=0"`
	Dimensions  string   `json:"dimensions"`
	Images      []string `json:"images"`
	Tags        []string `json:"tags"`
}

// UpdateProductRequest represents a request to update a product
type UpdateProductRequest struct {
	Name        *string   `json:"name,omitempty"`
	Description *string   `json:"description,omitempty"`
	Price       *float64  `json:"price,omitempty"`
	Currency    *string   `json:"currency,omitempty"`
	Category    *string   `json:"category,omitempty"`
	Brand       *string   `json:"brand,omitempty"`
	Stock       *int      `json:"stock,omitempty"`
	MinStock    *int      `json:"min_stock,omitempty"`
	MaxStock    *int      `json:"max_stock,omitempty"`
	Weight      *float64  `json:"weight,omitempty"`
	Dimensions  *string   `json:"dimensions,omitempty"`
	Images      *[]string `json:"images,omitempty"`
	Tags        *[]string `json:"tags,omitempty"`
	Active      *bool     `json:"active,omitempty"`
}

// ProductResponse represents a product response
type ProductResponse struct {
	ID          uint      `json:"id"`
	Name        string    `json:"name"`
	Description string    `json:"description"`
	SKU         string    `json:"sku"`
	Price       float64   `json:"price"`
	Currency    string    `json:"currency"`
	Category    string    `json:"category"`
	Brand       string    `json:"brand"`
	Stock       int       `json:"stock"`
	MinStock    int       `json:"min_stock"`
	MaxStock    int       `json:"max_stock"`
	Weight      float64   `json:"weight"`
	Dimensions  string    `json:"dimensions"`
	Images      []string  `json:"images"`
	Tags        []string  `json:"tags"`
	Active      bool      `json:"active"`
	CreatedAt   time.Time `json:"created_at"`
	UpdatedAt   time.Time `json:"updated_at"`
	InStock     bool      `json:"in_stock"`
	LowStock    bool      `json:"low_stock"`
}

// ErrorResponse represents an error response
type ErrorResponse struct {
	Error   string `json:"error"`
	Message string `json:"message"`
	Code    int    `json:"code"`
}

// NewProductService creates a new product service
func NewProductService(config *Config) (*ProductService, error) {
	// Connect to database
	db, err := gorm.Open(postgres.Open(config.DatabaseURL), &gorm.Config{})
	if err != nil {
		return nil, fmt.Errorf("failed to connect to database: %w", err)
	}

	// Auto-migrate the schema
	if err := db.AutoMigrate(&Product{}); err != nil {
		return nil, fmt.Errorf("failed to migrate database: %w", err)
	}

	// Initialize metrics
	metrics := &Metrics{
		RequestsTotal: prometheus.NewCounterVec(
			prometheus.CounterOpts{
				Name: "product_service_requests_total",
				Help: "Total number of requests to product service",
			},
			[]string{"method", "endpoint", "status"},
		),
		RequestDuration: prometheus.NewHistogramVec(
			prometheus.HistogramOpts{
				Name: "product_service_request_duration_seconds",
				Help: "Request duration for product service",
			},
			[]string{"method", "endpoint"},
		),
		DatabaseQueries: prometheus.NewCounterVec(
			prometheus.CounterOpts{
				Name: "product_service_database_queries_total",
				Help: "Total number of database queries",
			},
			[]string{"operation", "table"},
		),
		ProductsTotal: prometheus.NewGauge(
			prometheus.GaugeOpts{
				Name: "product_service_products_total",
				Help: "Total number of products",
			},
		),
		LowStockProducts: prometheus.NewGauge(
			prometheus.GaugeOpts{
				Name: "product_service_low_stock_products",
				Help: "Number of products with low stock",
			},
		),
		PriceUpdates: prometheus.NewCounter(
			prometheus.CounterOpts{
				Name: "product_service_price_updates_total",
				Help: "Total number of price updates",
			},
		),
		StockUpdates: prometheus.NewCounter(
			prometheus.CounterOpts{
				Name: "product_service_stock_updates_total",
				Help: "Total number of stock updates",
			},
		),
	}

	// Register metrics
	prometheus.MustRegister(
		metrics.RequestsTotal,
		metrics.RequestDuration,
		metrics.DatabaseQueries,
		metrics.ProductsTotal,
		metrics.LowStockProducts,
		metrics.PriceUpdates,
		metrics.StockUpdates,
	)

	return &ProductService{
		db:      db,
		metrics: metrics,
		config:  config,
	}, nil
}

// Start starts the product service
func (ps *ProductService) Start(ctx context.Context) error {
	log.Println("Starting Product Service...")

	// Update metrics periodically
	go ps.updateMetrics(ctx)

	// Setup HTTP server
	router := ps.setupRoutes()
	server := &http.Server{
		Addr:    ":" + ps.config.Port,
		Handler: router,
	}

	// Start server
	go func() {
		log.Printf("Product Service listening on port %s", ps.config.Port)
		if err := server.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			log.Printf("HTTP server error: %v", err)
		}
	}()

	// Wait for context cancellation
	<-ctx.Done()

	// Graceful shutdown
	log.Println("Shutting down Product Service...")
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()

	return server.Shutdown(shutdownCtx)
}

// setupRoutes sets up HTTP routes
func (ps *ProductService) setupRoutes() *mux.Router {
	router := mux.NewRouter()

	// Middleware
	router.Use(ps.loggingMiddleware)
	router.Use(ps.metricsMiddleware)
	router.Use(ps.corsMiddleware)

	// API routes
	api := router.PathPrefix("/api/v1").Subrouter()

	// Product endpoints
	api.HandleFunc("/products", ps.handleCreateProduct).Methods("POST")
	api.HandleFunc("/products", ps.handleGetProducts).Methods("GET")
	api.HandleFunc("/products/{id:[0-9]+}", ps.handleGetProduct).Methods("GET")
	api.HandleFunc("/products/{id:[0-9]+}", ps.handleUpdateProduct).Methods("PUT")
	api.HandleFunc("/products/{id:[0-9]+}", ps.handleDeleteProduct).Methods("DELETE")
	api.HandleFunc("/products/search", ps.handleSearchProducts).Methods("GET")
	api.HandleFunc("/products/category/{category}", ps.handleGetProductsByCategory).Methods("GET")
	api.HandleFunc("/products/brand/{brand}", ps.handleGetProductsByBrand).Methods("GET")
	api.HandleFunc("/products/low-stock", ps.handleGetLowStockProducts).Methods("GET")
	api.HandleFunc("/products/{id:[0-9]+}/stock", ps.handleUpdateStock).Methods("PUT")
	api.HandleFunc("/products/{id:[0-9]+}/price", ps.handleUpdatePrice).Methods("PUT")

	// Inventory endpoints
	api.HandleFunc("/inventory/check", ps.handleCheckInventory).Methods("POST")
	api.HandleFunc("/inventory/reserve", ps.handleReserveStock).Methods("POST")
	api.HandleFunc("/inventory/release", ps.handleReleaseStock).Methods("POST")

	// Health endpoints
	router.HandleFunc("/health", ps.handleHealth).Methods("GET")
	router.HandleFunc("/ready", ps.handleReady).Methods("GET")
	router.HandleFunc("/metrics", promhttp.Handler().ServeHTTP).Methods("GET")

	return router
}

// HTTP Handlers

func (ps *ProductService) handleCreateProduct(w http.ResponseWriter, r *http.Request) {
	var req CreateProductRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		ps.respondError(w, "Invalid JSON", http.StatusBadRequest)
		return
	}

	// Validate request
	if err := ps.validateCreateProductRequest(&req); err != nil {
		ps.respondError(w, err.Error(), http.StatusBadRequest)
		return
	}

	// Create product
	product := Product{
		Name:        req.Name,
		Description: req.Description,
		SKU:         req.SKU,
		Price:       req.Price,
		Currency:    req.Currency,
		Category:    req.Category,
		Brand:       req.Brand,
		Stock:       req.Stock,
		MinStock:    req.MinStock,
		MaxStock:    req.MaxStock,
		Weight:      req.Weight,
		Dimensions:  req.Dimensions,
		Images:      req.Images,
		Tags:        req.Tags,
		Active:      true,
	}

	ps.metrics.DatabaseQueries.WithLabelValues("create", "products").Inc()
	if err := ps.db.Create(&product).Error; err != nil {
		ps.respondError(w, "Failed to create product", http.StatusInternalServerError)
		return
	}

	response := ps.productToResponse(&product)
	ps.respondJSON(w, response, http.StatusCreated)
}

func (ps *ProductService) handleGetProducts(w http.ResponseWriter, r *http.Request) {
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

	var products []Product
	ps.metrics.DatabaseQueries.WithLabelValues("select", "products").Inc()
	query := ps.db.Where("active = ?", true)
	
	// Apply filters
	if category := r.URL.Query().Get("category"); category != "" {
		query = query.Where("category = ?", category)
	}
	if brand := r.URL.Query().Get("brand"); brand != "" {
		query = query.Where("brand = ?", brand)
	}

	if err := query.Offset(offset).Limit(limit).Find(&products).Error; err != nil {
		ps.respondError(w, "Failed to fetch products", http.StatusInternalServerError)
		return
	}

	// Convert to response format
	responses := make([]ProductResponse, len(products))
	for i, product := range products {
		responses[i] = ps.productToResponse(&product)
	}

	result := map[string]interface{}{
		"products": responses,
		"page":     page,
		"limit":    limit,
		"total":    len(responses),
	}

	ps.respondJSON(w, result, http.StatusOK)
}

func (ps *ProductService) handleGetProduct(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	id, err := strconv.ParseUint(vars["id"], 10, 32)
	if err != nil {
		ps.respondError(w, "Invalid product ID", http.StatusBadRequest)
		return
	}

	var product Product
	ps.metrics.DatabaseQueries.WithLabelValues("select", "products").Inc()
	if err := ps.db.First(&product, id).Error; err != nil {
		if err == gorm.ErrRecordNotFound {
			ps.respondError(w, "Product not found", http.StatusNotFound)
		} else {
			ps.respondError(w, "Failed to fetch product", http.StatusInternalServerError)
		}
		return
	}

	response := ps.productToResponse(&product)
	ps.respondJSON(w, response, http.StatusOK)
}

func (ps *ProductService) handleUpdateProduct(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	id, err := strconv.ParseUint(vars["id"], 10, 32)
	if err != nil {
		ps.respondError(w, "Invalid product ID", http.StatusBadRequest)
		return
	}

	var req UpdateProductRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		ps.respondError(w, "Invalid JSON", http.StatusBadRequest)
		return
	}

	var product Product
	ps.metrics.DatabaseQueries.WithLabelValues("select", "products").Inc()
	if err := ps.db.First(&product, id).Error; err != nil {
		if err == gorm.ErrRecordNotFound {
			ps.respondError(w, "Product not found", http.StatusNotFound)
		} else {
			ps.respondError(w, "Failed to fetch product", http.StatusInternalServerError)
		}
		return
	}

	// Update fields
	if req.Name != nil {
		product.Name = *req.Name
	}
	if req.Description != nil {
		product.Description = *req.Description
	}
	if req.Price != nil {
		product.Price = *req.Price
		ps.metrics.PriceUpdates.Inc()
	}
	if req.Currency != nil {
		product.Currency = *req.Currency
	}
	if req.Category != nil {
		product.Category = *req.Category
	}
	if req.Brand != nil {
		product.Brand = *req.Brand
	}
	if req.Stock != nil {
		product.Stock = *req.Stock
		ps.metrics.StockUpdates.Inc()
	}
	if req.MinStock != nil {
		product.MinStock = *req.MinStock
	}
	if req.MaxStock != nil {
		product.MaxStock = *req.MaxStock
	}
	if req.Weight != nil {
		product.Weight = *req.Weight
	}
	if req.Dimensions != nil {
		product.Dimensions = *req.Dimensions
	}
	if req.Images != nil {
		product.Images = *req.Images
	}
	if req.Tags != nil {
		product.Tags = *req.Tags
	}
	if req.Active != nil {
		product.Active = *req.Active
	}

	ps.metrics.DatabaseQueries.WithLabelValues("update", "products").Inc()
	if err := ps.db.Save(&product).Error; err != nil {
		ps.respondError(w, "Failed to update product", http.StatusInternalServerError)
		return
	}

	response := ps.productToResponse(&product)
	ps.respondJSON(w, response, http.StatusOK)
}

func (ps *ProductService) handleDeleteProduct(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	id, err := strconv.ParseUint(vars["id"], 10, 32)
	if err != nil {
		ps.respondError(w, "Invalid product ID", http.StatusBadRequest)
		return
	}

	ps.metrics.DatabaseQueries.WithLabelValues("delete", "products").Inc()
	if err := ps.db.Delete(&Product{}, id).Error; err != nil {
		ps.respondError(w, "Failed to delete product", http.StatusInternalServerError)
		return
	}

	w.WriteHeader(http.StatusNoContent)
}

func (ps *ProductService) handleSearchProducts(w http.ResponseWriter, r *http.Request) {
	query := r.URL.Query().Get("q")
	if query == "" {
		ps.respondError(w, "Query parameter 'q' is required", http.StatusBadRequest)
		return
	}

	var products []Product
	ps.metrics.DatabaseQueries.WithLabelValues("search", "products").Inc()
	searchQuery := "%" + query + "%"
	if err := ps.db.Where("name ILIKE ? OR description ILIKE ? OR sku ILIKE ? OR category ILIKE ? OR brand ILIKE ?",
		searchQuery, searchQuery, searchQuery, searchQuery, searchQuery).Find(&products).Error; err != nil {
		ps.respondError(w, "Failed to search products", http.StatusInternalServerError)
		return
	}

	responses := make([]ProductResponse, len(products))
	for i, product := range products {
		responses[i] = ps.productToResponse(&product)
	}

	ps.respondJSON(w, responses, http.StatusOK)
}

func (ps *ProductService) handleGetProductsByCategory(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	category := vars["category"]

	var products []Product
	ps.metrics.DatabaseQueries.WithLabelValues("select", "products").Inc()
	if err := ps.db.Where("category = ? AND active = ?", category, true).Find(&products).Error; err != nil {
		ps.respondError(w, "Failed to fetch products", http.StatusInternalServerError)
		return
	}

	responses := make([]ProductResponse, len(products))
	for i, product := range products {
		responses[i] = ps.productToResponse(&product)
	}

	ps.respondJSON(w, responses, http.StatusOK)
}

func (ps *ProductService) handleGetProductsByBrand(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	brand := vars["brand"]

	var products []Product
	ps.metrics.DatabaseQueries.WithLabelValues("select", "products").Inc()
	if err := ps.db.Where("brand = ? AND active = ?", brand, true).Find(&products).Error; err != nil {
		ps.respondError(w, "Failed to fetch products", http.StatusInternalServerError)
		return
	}

	responses := make([]ProductResponse, len(products))
	for i, product := range products {
		responses[i] = ps.productToResponse(&product)
	}

	ps.respondJSON(w, responses, http.StatusOK)
}

func (ps *ProductService) handleGetLowStockProducts(w http.ResponseWriter, r *http.Request) {
	var products []Product
	ps.metrics.DatabaseQueries.WithLabelValues("select", "products").Inc()
	if err := ps.db.Where("stock <= min_stock AND active = ?", true).Find(&products).Error; err != nil {
		ps.respondError(w, "Failed to fetch low stock products", http.StatusInternalServerError)
		return
	}

	responses := make([]ProductResponse, len(products))
	for i, product := range products {
		responses[i] = ps.productToResponse(&product)
	}

	ps.respondJSON(w, responses, http.StatusOK)
}

func (ps *ProductService) handleUpdateStock(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	id, err := strconv.ParseUint(vars["id"], 10, 32)
	if err != nil {
		ps.respondError(w, "Invalid product ID", http.StatusBadRequest)
		return
	}

	var req struct {
		Stock int `json:"stock"`
	}
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		ps.respondError(w, "Invalid JSON", http.StatusBadRequest)
		return
	}

	ps.metrics.DatabaseQueries.WithLabelValues("update", "products").Inc()
	ps.metrics.StockUpdates.Inc()
	if err := ps.db.Model(&Product{}).Where("id = ?", id).Update("stock", req.Stock).Error; err != nil {
		ps.respondError(w, "Failed to update stock", http.StatusInternalServerError)
		return
	}

	w.WriteHeader(http.StatusOK)
}

func (ps *ProductService) handleUpdatePrice(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	id, err := strconv.ParseUint(vars["id"], 10, 32)
	if err != nil {
		ps.respondError(w, "Invalid product ID", http.StatusBadRequest)
		return
	}

	var req struct {
		Price float64 `json:"price"`
	}
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		ps.respondError(w, "Invalid JSON", http.StatusBadRequest)
		return
	}

	ps.metrics.DatabaseQueries.WithLabelValues("update", "products").Inc()
	ps.metrics.PriceUpdates.Inc()
	if err := ps.db.Model(&Product{}).Where("id = ?", id).Update("price", req.Price).Error; err != nil {
		ps.respondError(w, "Failed to update price", http.StatusInternalServerError)
		return
	}

	w.WriteHeader(http.StatusOK)
}

func (ps *ProductService) handleCheckInventory(w http.ResponseWriter, r *http.Request) {
	var req struct {
		ProductIDs []uint `json:"product_ids"`
	}
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		ps.respondError(w, "Invalid JSON", http.StatusBadRequest)
		return
	}

	var products []Product
	ps.metrics.DatabaseQueries.WithLabelValues("select", "products").Inc()
	if err := ps.db.Where("id IN ?", req.ProductIDs).Find(&products).Error; err != nil {
		ps.respondError(w, "Failed to check inventory", http.StatusInternalServerError)
		return
	}

	inventory := make(map[uint]int)
	for _, product := range products {
		inventory[product.ID] = product.Stock
	}

	ps.respondJSON(w, inventory, http.StatusOK)
}

func (ps *ProductService) handleReserveStock(w http.ResponseWriter, r *http.Request) {
	var req struct {
		ProductID uint `json:"product_id"`
		Quantity  int  `json:"quantity"`
	}
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		ps.respondError(w, "Invalid JSON", http.StatusBadRequest)
		return
	}

	// Use transaction for stock reservation
	tx := ps.db.Begin()
	var product Product
	if err := tx.First(&product, req.ProductID).Error; err != nil {
		tx.Rollback()
		ps.respondError(w, "Product not found", http.StatusNotFound)
		return
	}

	if product.Stock < req.Quantity {
		tx.Rollback()
		ps.respondError(w, "Insufficient stock", http.StatusBadRequest)
		return
	}

	product.Stock -= req.Quantity
	if err := tx.Save(&product).Error; err != nil {
		tx.Rollback()
		ps.respondError(w, "Failed to reserve stock", http.StatusInternalServerError)
		return
	}

	tx.Commit()
	ps.metrics.StockUpdates.Inc()
	w.WriteHeader(http.StatusOK)
}

func (ps *ProductService) handleReleaseStock(w http.ResponseWriter, r *http.Request) {
	var req struct {
		ProductID uint `json:"product_id"`
		Quantity  int  `json:"quantity"`
	}
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		ps.respondError(w, "Invalid JSON", http.StatusBadRequest)
		return
	}

	ps.metrics.DatabaseQueries.WithLabelValues("update", "products").Inc()
	ps.metrics.StockUpdates.Inc()
	if err := ps.db.Model(&Product{}).Where("id = ?", req.ProductID).
		Update("stock", gorm.Expr("stock + ?", req.Quantity)).Error; err != nil {
		ps.respondError(w, "Failed to release stock", http.StatusInternalServerError)
		return
	}

	w.WriteHeader(http.StatusOK)
}

func (ps *ProductService) handleHealth(w http.ResponseWriter, r *http.Request) {
	w.WriteHeader(http.StatusOK)
	w.Write([]byte("OK"))
}

func (ps *ProductService) handleReady(w http.ResponseWriter, r *http.Request) {
	// Check database connectivity
	sqlDB, err := ps.db.DB()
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

func (ps *ProductService) productToResponse(product *Product) ProductResponse {
	return ProductResponse{
		ID:          product.ID,
		Name:        product.Name,
		Description: product.Description,
		SKU:         product.SKU,
		Price:       product.Price,
		Currency:    product.Currency,
		Category:    product.Category,
		Brand:       product.Brand,
		Stock:       product.Stock,
		MinStock:    product.MinStock,
		MaxStock:    product.MaxStock,
		Weight:      product.Weight,
		Dimensions:  product.Dimensions,
		Images:      product.Images,
		Tags:        product.Tags,
		Active:      product.Active,
		CreatedAt:   product.CreatedAt,
		UpdatedAt:   product.UpdatedAt,
		InStock:     product.Stock > 0,
		LowStock:    product.Stock <= product.MinStock,
	}
}

func (ps *ProductService) validateCreateProductRequest(req *CreateProductRequest) error {
	if req.Name == "" {
		return fmt.Errorf("name is required")
	}
	if req.SKU == "" {
		return fmt.Errorf("SKU is required")
	}
	if req.Price < 0 {
		return fmt.Errorf("price must be non-negative")
	}
	if req.Currency == "" {
		return fmt.Errorf("currency is required")
	}
	if req.Category == "" {
		return fmt.Errorf("category is required")
	}
	return nil
}

func (ps *ProductService) respondJSON(w http.ResponseWriter, data interface{}, status int) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	json.NewEncoder(w).Encode(data)
}

func (ps *ProductService) respondError(w http.ResponseWriter, message string, status int) {
	error := ErrorResponse{
		Error:   http.StatusText(status),
		Message: message,
		Code:    status,
	}
	ps.respondJSON(w, error, status)
}

func (ps *ProductService) updateMetrics(ctx context.Context) {
	ticker := time.NewTicker(30 * time.Second)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			var totalCount, lowStockCount int64
			ps.db.Model(&Product{}).Where("active = ?", true).Count(&totalCount)
			ps.db.Model(&Product{}).Where("stock <= min_stock AND active = ?", true).Count(&lowStockCount)
			
			ps.metrics.ProductsTotal.Set(float64(totalCount))
			ps.metrics.LowStockProducts.Set(float64(lowStockCount))
		}
	}
}

// Middleware

func (ps *ProductService) loggingMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		next.ServeHTTP(w, r)
		log.Printf("%s %s %v", r.Method, r.URL.Path, time.Since(start))
	})
}

func (ps *ProductService) metricsMiddleware(next http.Handler) http.Handler {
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

func (ps *ProductService) corsMiddleware(next http.Handler) http.Handler {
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
		Port:        getEnv("PORT", "8081"),
		DatabaseURL: getEnv("DATABASE_URL", "postgres://admin:password@localhost:5432/microservices?sslmode=disable"),
		Environment: getEnv("ENVIRONMENT", "development"),
	}

	service, err := NewProductService(config)
	if err != nil {
		log.Fatalf("Failed to create product service: %v", err)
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
		log.Fatalf("Product service failed: %v", err)
	}
}

func getEnv(key, defaultValue string) string {
	if value := os.Getenv(key); value != "" {
		return value
	}
	return defaultValue
}
