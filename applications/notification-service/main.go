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

// Notification represents a notification in the system
type Notification struct {
	ID          uint      `json:"id" gorm:"primaryKey"`
	UserID      uint      `json:"user_id" gorm:"not null"`
	Type        string    `json:"type" gorm:"not null"` // email, sms, push, webhook
	Channel     string    `json:"channel" gorm:"not null"` // specific channel (email address, phone, etc.)
	Subject     string    `json:"subject"`
	Message     string    `json:"message" gorm:"not null"`
	Status      string    `json:"status" gorm:"default:'pending'"` // pending, sent, failed, delivered
	Priority    string    `json:"priority" gorm:"default:'normal'"` // low, normal, high, urgent
	Category    string    `json:"category"` // order, payment, system, marketing
	ScheduledAt *time.Time `json:"scheduled_at,omitempty"`
	SentAt      *time.Time `json:"sent_at,omitempty"`
	DeliveredAt *time.Time `json:"delivered_at,omitempty"`
	FailureReason string   `json:"failure_reason"`
	RetryCount   int       `json:"retry_count" gorm:"default:0"`
	MaxRetries   int       `json:"max_retries" gorm:"default:3"`
	CreatedAt    time.Time `json:"created_at"`
	UpdatedAt    time.Time `json:"updated_at"`
	Metadata     string    `json:"metadata" gorm:"type:jsonb"`
}

// NotificationTemplate represents a notification template
type NotificationTemplate struct {
	ID          uint      `json:"id" gorm:"primaryKey"`
	Name        string    `json:"name" gorm:"uniqueIndex;not null"`
	Type        string    `json:"type" gorm:"not null"`
	Subject     string    `json:"subject"`
	Body        string    `json:"body" gorm:"not null"`
	Variables   string    `json:"variables" gorm:"type:jsonb"` // JSON array of variable names
	Active      bool      `json:"active" gorm:"default:true"`
	CreatedAt   time.Time `json:"created_at"`
	UpdatedAt   time.Time `json:"updated_at"`
}

// NotificationService handles notification operations
type NotificationService struct {
	db      *gorm.DB
	metrics *Metrics
	config  *Config
}

// Config holds service configuration
type Config struct {
	Port         string
	DatabaseURL  string
	Environment  string
	SMTPHost     string
	SMTPPort     string
	SMTPUsername string
	SMTPPassword string
	SMSProvider  string
	SMSAPIKey    string
	PushProvider string
	PushAPIKey   string
}

// Metrics holds Prometheus metrics
type Metrics struct {
	RequestsTotal         *prometheus.CounterVec
	RequestDuration       *prometheus.HistogramVec
	DatabaseQueries       *prometheus.CounterVec
	NotificationsTotal    prometheus.Gauge
	NotificationsByStatus *prometheus.GaugeVec
	NotificationsByType   *prometheus.CounterVec
	DeliveryLatency       *prometheus.HistogramVec
	FailedNotifications   prometheus.Counter
	RetryAttempts         prometheus.Counter
}

// SendNotificationRequest represents a request to send a notification
type SendNotificationRequest struct {
	UserID      uint                   `json:"user_id" validate:"required"`
	Type        string                 `json:"type" validate:"required"`
	Channel     string                 `json:"channel" validate:"required"`
	Subject     string                 `json:"subject"`
	Message     string                 `json:"message" validate:"required"`
	Priority    string                 `json:"priority"`
	Category    string                 `json:"category"`
	ScheduledAt *time.Time             `json:"scheduled_at,omitempty"`
	Variables   map[string]interface{} `json:"variables,omitempty"`
	Template    string                 `json:"template,omitempty"`
}

// BulkNotificationRequest represents a bulk notification request
type BulkNotificationRequest struct {
	UserIDs     []uint                 `json:"user_ids" validate:"required"`
	Type        string                 `json:"type" validate:"required"`
	Subject     string                 `json:"subject"`
	Message     string                 `json:"message" validate:"required"`
	Priority    string                 `json:"priority"`
	Category    string                 `json:"category"`
	ScheduledAt *time.Time             `json:"scheduled_at,omitempty"`
	Variables   map[string]interface{} `json:"variables,omitempty"`
	Template    string                 `json:"template,omitempty"`
}

// NotificationResponse represents a notification response
type NotificationResponse struct {
	ID            uint      `json:"id"`
	UserID        uint      `json:"user_id"`
	Type          string    `json:"type"`
	Channel       string    `json:"channel"`
	Subject       string    `json:"subject"`
	Message       string    `json:"message"`
	Status        string    `json:"status"`
	Priority      string    `json:"priority"`
	Category      string    `json:"category"`
	ScheduledAt   *time.Time `json:"scheduled_at,omitempty"`
	SentAt        *time.Time `json:"sent_at,omitempty"`
	DeliveredAt   *time.Time `json:"delivered_at,omitempty"`
	FailureReason string    `json:"failure_reason,omitempty"`
	RetryCount    int       `json:"retry_count"`
	CreatedAt     time.Time `json:"created_at"`
	UpdatedAt     time.Time `json:"updated_at"`
}

// ErrorResponse represents an error response
type ErrorResponse struct {
	Error   string `json:"error"`
	Message string `json:"message"`
	Code    int    `json:"code"`
}

// NewNotificationService creates a new notification service
func NewNotificationService(config *Config) (*NotificationService, error) {
	// Connect to database
	db, err := gorm.Open(postgres.Open(config.DatabaseURL), &gorm.Config{})
	if err != nil {
		return nil, fmt.Errorf("failed to connect to database: %w", err)
	}

	// Auto-migrate the schema
	if err := db.AutoMigrate(&Notification{}, &NotificationTemplate{}); err != nil {
		return nil, fmt.Errorf("failed to migrate database: %w", err)
	}

	// Initialize metrics
	metrics := &Metrics{
		RequestsTotal: prometheus.NewCounterVec(
			prometheus.CounterOpts{
				Name: "notification_service_requests_total",
				Help: "Total number of HTTP requests",
			},
			[]string{"method", "endpoint", "status"},
		),
		RequestDuration: prometheus.NewHistogramVec(
			prometheus.HistogramOpts{
				Name: "notification_service_request_duration_seconds",
				Help: "HTTP request duration in seconds",
			},
			[]string{"method", "endpoint"},
		),
		DatabaseQueries: prometheus.NewCounterVec(
			prometheus.CounterOpts{
				Name: "notification_service_database_queries_total",
				Help: "Total number of database queries",
			},
			[]string{"operation", "table"},
		),
		NotificationsTotal: prometheus.NewGauge(
			prometheus.GaugeOpts{
				Name: "notification_service_notifications_total",
				Help: "Total number of notifications",
			},
		),
		NotificationsByStatus: prometheus.NewGaugeVec(
			prometheus.GaugeOpts{
				Name: "notification_service_notifications_by_status",
				Help: "Number of notifications by status",
			},
			[]string{"status"},
		),
		NotificationsByType: prometheus.NewCounterVec(
			prometheus.CounterOpts{
				Name: "notification_service_notifications_by_type_total",
				Help: "Total notifications by type",
			},
			[]string{"type"},
		),
		DeliveryLatency: prometheus.NewHistogramVec(
			prometheus.HistogramOpts{
				Name: "notification_service_delivery_latency_seconds",
				Help: "Notification delivery latency in seconds",
			},
			[]string{"type", "priority"},
		),
		FailedNotifications: prometheus.NewCounter(
			prometheus.CounterOpts{
				Name: "notification_service_failed_notifications_total",
				Help: "Total number of failed notifications",
			},
		),
		RetryAttempts: prometheus.NewCounter(
			prometheus.CounterOpts{
				Name: "notification_service_retry_attempts_total",
				Help: "Total number of retry attempts",
			},
		),
	}

	// Register metrics
	prometheus.MustRegister(
		metrics.RequestsTotal,
		metrics.RequestDuration,
		metrics.DatabaseQueries,
		metrics.NotificationsTotal,
		metrics.NotificationsByStatus,
		metrics.NotificationsByType,
		metrics.DeliveryLatency,
		metrics.FailedNotifications,
		metrics.RetryAttempts,
	)

	return &NotificationService{
		db:      db,
		metrics: metrics,
		config:  config,
	}, nil
}

// Start starts the notification service
func (ns *NotificationService) Start(ctx context.Context) error {
	router := ns.setupRoutes()

	server := &http.Server{
		Addr:         ":" + ns.config.Port,
		Handler:      router,
		ReadTimeout:  15 * time.Second,
		WriteTimeout: 15 * time.Second,
		IdleTimeout:  60 * time.Second,
	}

	// Start background workers
	go ns.updateMetrics(ctx)
	go ns.processScheduledNotifications(ctx)
	go ns.retryFailedNotifications(ctx)

	log.Printf("Notification service starting on port %s", ns.config.Port)

	// Start server in a goroutine
	go func() {
		if err := server.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			log.Fatalf("Server failed to start: %v", err)
		}
	}()

	// Wait for context cancellation
	<-ctx.Done()

	log.Println("Shutting down notification service...")

	// Graceful shutdown
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()

	return server.Shutdown(shutdownCtx)
}

// setupRoutes sets up HTTP routes
func (ns *NotificationService) setupRoutes() *mux.Router {
	router := mux.NewRouter()

	// Middleware
	router.Use(ns.loggingMiddleware)
	router.Use(ns.metricsMiddleware)
	router.Use(ns.corsMiddleware)

	// Health endpoints
	router.HandleFunc("/health", ns.handleHealth).Methods("GET")
	router.HandleFunc("/ready", ns.handleReady).Methods("GET")
	router.HandleFunc("/metrics", promhttp.Handler().ServeHTTP).Methods("GET")

	// API routes
	api := router.PathPrefix("/api/v1").Subrouter()
	
	// Notification management
	api.HandleFunc("/notifications", ns.handleSendNotification).Methods("POST")
	api.HandleFunc("/notifications/bulk", ns.handleSendBulkNotification).Methods("POST")
	api.HandleFunc("/notifications", ns.handleGetNotifications).Methods("GET")
	api.HandleFunc("/notifications/{id:[0-9]+}", ns.handleGetNotification).Methods("GET")
	api.HandleFunc("/notifications/{id:[0-9]+}/retry", ns.handleRetryNotification).Methods("POST")
	
	// User notifications
	api.HandleFunc("/users/{user_id:[0-9]+}/notifications", ns.handleGetUserNotifications).Methods("GET")
	api.HandleFunc("/users/{user_id:[0-9]+}/notifications/unread", ns.handleGetUnreadNotifications).Methods("GET")
	api.HandleFunc("/users/{user_id:[0-9]+}/notifications/{id:[0-9]+}/read", ns.handleMarkAsRead).Methods("POST")
	
	// Templates
	api.HandleFunc("/templates", ns.handleCreateTemplate).Methods("POST")
	api.HandleFunc("/templates", ns.handleGetTemplates).Methods("GET")
	api.HandleFunc("/templates/{id:[0-9]+}", ns.handleGetTemplate).Methods("GET")
	api.HandleFunc("/templates/{id:[0-9]+}", ns.handleUpdateTemplate).Methods("PUT")
	api.HandleFunc("/templates/{id:[0-9]+}", ns.handleDeleteTemplate).Methods("DELETE")

	return router
}

// handleSendNotification sends a single notification
func (ns *NotificationService) handleSendNotification(w http.ResponseWriter, r *http.Request) {
	var req SendNotificationRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		ns.respondError(w, "Invalid request body", http.StatusBadRequest)
		return
	}

	// Validate request
	if err := ns.validateSendNotificationRequest(&req); err != nil {
		ns.respondError(w, err.Error(), http.StatusBadRequest)
		return
	}

	// Process template if specified
	message := req.Message
	subject := req.Subject
	if req.Template != "" {
		var template NotificationTemplate
		if err := ns.db.Where("name = ? AND active = ?", req.Template, true).First(&template).Error; err == nil {
			message = ns.processTemplate(template.Body, req.Variables)
			if template.Subject != "" {
				subject = ns.processTemplate(template.Subject, req.Variables)
			}
		}
	}

	// Create notification record
	notification := &Notification{
		UserID:      req.UserID,
		Type:        req.Type,
		Channel:     req.Channel,
		Subject:     subject,
		Message:     message,
		Status:      "pending",
		Priority:    ns.getValidPriority(req.Priority),
		Category:    req.Category,
		ScheduledAt: req.ScheduledAt,
		MaxRetries:  3,
	}

	if err := ns.db.Create(notification).Error; err != nil {
		ns.respondError(w, "Failed to create notification", http.StatusInternalServerError)
		return
	}

	// Send immediately if not scheduled
	if req.ScheduledAt == nil || req.ScheduledAt.Before(time.Now()) {
		go ns.sendNotification(notification)
	}

	ns.metrics.DatabaseQueries.WithLabelValues("insert", "notifications").Inc()
	ns.metrics.NotificationsByType.WithLabelValues(req.Type).Inc()

	response := ns.notificationToResponse(notification)
	ns.respondJSON(w, response, http.StatusCreated)
}

// handleSendBulkNotification sends notifications to multiple users
func (ns *NotificationService) handleSendBulkNotification(w http.ResponseWriter, r *http.Request) {
	var req BulkNotificationRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		ns.respondError(w, "Invalid request body", http.StatusBadRequest)
		return
	}

	// Validate request
	if err := ns.validateBulkNotificationRequest(&req); err != nil {
		ns.respondError(w, err.Error(), http.StatusBadRequest)
		return
	}

	// Create notifications for each user
	notifications := make([]*Notification, len(req.UserIDs))
	for i, userID := range req.UserIDs {
		// Get user's preferred channel (simplified)
		channel := ns.getUserChannel(userID, req.Type)
		
		notification := &Notification{
			UserID:      userID,
			Type:        req.Type,
			Channel:     channel,
			Subject:     req.Subject,
			Message:     req.Message,
			Status:      "pending",
			Priority:    ns.getValidPriority(req.Priority),
			Category:    req.Category,
			ScheduledAt: req.ScheduledAt,
			MaxRetries:  3,
		}

		if err := ns.db.Create(notification).Error; err != nil {
			log.Printf("Failed to create notification for user %d: %v", userID, err)
			continue
		}

		notifications[i] = notification

		// Send immediately if not scheduled
		if req.ScheduledAt == nil || req.ScheduledAt.Before(time.Now()) {
			go ns.sendNotification(notification)
		}
	}

	ns.metrics.DatabaseQueries.WithLabelValues("insert", "notifications").Inc()

	result := map[string]interface{}{
		"message": fmt.Sprintf("Bulk notification queued for %d users", len(req.UserIDs)),
		"count":   len(notifications),
	}

	ns.respondJSON(w, result, http.StatusCreated)
}

// handleGetNotifications retrieves notifications with pagination
func (ns *NotificationService) handleGetNotifications(w http.ResponseWriter, r *http.Request) {
	page, _ := strconv.Atoi(r.URL.Query().Get("page"))
	if page < 1 {
		page = 1
	}
	
	limit, _ := strconv.Atoi(r.URL.Query().Get("limit"))
	if limit < 1 || limit > 100 {
		limit = 20
	}
	
	status := r.URL.Query().Get("status")
	notifType := r.URL.Query().Get("type")
	priority := r.URL.Query().Get("priority")
	
	offset := (page - 1) * limit
	
	query := ns.db.Model(&Notification{})
	if status != "" {
		query = query.Where("status = ?", status)
	}
	if notifType != "" {
		query = query.Where("type = ?", notifType)
	}
	if priority != "" {
		query = query.Where("priority = ?", priority)
	}
	
	var notifications []Notification
	var total int64
	
	query.Count(&total)
	if err := query.Order("created_at DESC").Offset(offset).Limit(limit).Find(&notifications).Error; err != nil {
		ns.respondError(w, "Failed to retrieve notifications", http.StatusInternalServerError)
		return
	}

	ns.metrics.DatabaseQueries.WithLabelValues("select", "notifications").Inc()

	responses := make([]NotificationResponse, len(notifications))
	for i, notification := range notifications {
		responses[i] = ns.notificationToResponse(&notification)
	}

	result := map[string]interface{}{
		"notifications": responses,
		"pagination": map[string]interface{}{
			"page":  page,
			"limit": limit,
			"total": total,
			"pages": (total + int64(limit) - 1) / int64(limit),
		},
	}

	ns.respondJSON(w, result, http.StatusOK)
}

// handleGetUserNotifications retrieves notifications for a specific user
func (ns *NotificationService) handleGetUserNotifications(w http.ResponseWriter, r *http.Request) {
	vars := mux.Vars(r)
	userID, err := strconv.Atoi(vars["user_id"])
	if err != nil {
		ns.respondError(w, "Invalid user ID", http.StatusBadRequest)
		return
	}

	var notifications []Notification
	if err := ns.db.Where("user_id = ?", userID).Order("created_at DESC").Find(&notifications).Error; err != nil {
		ns.respondError(w, "Failed to retrieve user notifications", http.StatusInternalServerError)
		return
	}

	ns.metrics.DatabaseQueries.WithLabelValues("select", "notifications").Inc()

	responses := make([]NotificationResponse, len(notifications))
	for i, notification := range notifications {
		responses[i] = ns.notificationToResponse(&notification)
	}

	ns.respondJSON(w, map[string]interface{}{"notifications": responses}, http.StatusOK)
}

// sendNotification sends a notification through the appropriate channel
func (ns *NotificationService) sendNotification(notification *Notification) {
	start := time.Now()
	
	log.Printf("Sending notification %d via %s to %s", notification.ID, notification.Type, notification.Channel)

	var success bool
	var failureReason string

	switch notification.Type {
	case "email":
		success, failureReason = ns.sendEmail(notification)
	case "sms":
		success, failureReason = ns.sendSMS(notification)
	case "push":
		success, failureReason = ns.sendPushNotification(notification)
	case "webhook":
		success, failureReason = ns.sendWebhook(notification)
	default:
		success = false
		failureReason = "Unsupported notification type"
	}

	// Update notification status
	updates := map[string]interface{}{
		"status": "failed",
	}

	if success {
		now := time.Now()
		updates["status"] = "sent"
		updates["sent_at"] = &now
		
		// Record delivery latency
		latency := time.Since(start)
		ns.metrics.DeliveryLatency.WithLabelValues(notification.Type, notification.Priority).Observe(latency.Seconds())
		
		// Simulate delivery confirmation (in real implementation, this would be async)
		go ns.simulateDeliveryConfirmation(notification.ID, 2*time.Second)
	} else {
		updates["failure_reason"] = failureReason
		updates["retry_count"] = notification.RetryCount + 1
		ns.metrics.FailedNotifications.Inc()
	}

	if err := ns.db.Model(notification).Updates(updates).Error; err != nil {
		log.Printf("Failed to update notification status: %v", err)
	}

	ns.metrics.DatabaseQueries.WithLabelValues("update", "notifications").Inc()
}

// Channel-specific sending methods (simulated)

// sendEmail sends an email notification
func (ns *NotificationService) sendEmail(notification *Notification) (bool, string) {
	// Simulate email sending
	time.Sleep(100 * time.Millisecond)
	
	// Simulate occasional failures
	if time.Now().Unix()%25 == 0 {
		return false, "SMTP server temporarily unavailable"
	}
	
	log.Printf("Email sent to %s: %s", notification.Channel, notification.Subject)
	return true, ""
}

// sendSMS sends an SMS notification
func (ns *NotificationService) sendSMS(notification *Notification) (bool, string) {
	// Simulate SMS sending
	time.Sleep(80 * time.Millisecond)
	
	// Simulate occasional failures
	if time.Now().Unix()%30 == 0 {
		return false, "Invalid phone number"
	}
	
	log.Printf("SMS sent to %s: %s", notification.Channel, notification.Message[:min(50, len(notification.Message))])
	return true, ""
}

// sendPushNotification sends a push notification
func (ns *NotificationService) sendPushNotification(notification *Notification) (bool, string) {
	// Simulate push notification sending
	time.Sleep(50 * time.Millisecond)
	
	// Simulate occasional failures
	if time.Now().Unix()%40 == 0 {
		return false, "Device token invalid"
	}
	
	log.Printf("Push notification sent to %s: %s", notification.Channel, notification.Subject)
	return true, ""
}

// sendWebhook sends a webhook notification
func (ns *NotificationService) sendWebhook(notification *Notification) (bool, string) {
	// Simulate webhook sending
	time.Sleep(120 * time.Millisecond)
	
	// Simulate occasional failures
	if time.Now().Unix()%20 == 0 {
		return false, "Webhook endpoint unreachable"
	}
	
	log.Printf("Webhook sent to %s", notification.Channel)
	return true, ""
}

// simulateDeliveryConfirmation simulates delivery confirmation
func (ns *NotificationService) simulateDeliveryConfirmation(notificationID uint, delay time.Duration) {
	time.Sleep(delay)
	
	now := time.Now()
	if err := ns.db.Model(&Notification{}).Where("id = ?", notificationID).Updates(map[string]interface{}{
		"status": "delivered",
		"delivered_at": &now,
	}).Error; err != nil {
		log.Printf("Failed to update delivery status for notification %d: %v", notificationID, err)
	}
}

// Background workers

// processScheduledNotifications processes scheduled notifications
func (ns *NotificationService) processScheduledNotifications(ctx context.Context) {
	ticker := time.NewTicker(1 * time.Minute)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			var notifications []Notification
			now := time.Now()
			
			if err := ns.db.Where("status = ? AND scheduled_at <= ?", "pending", now).Find(&notifications).Error; err != nil {
				log.Printf("Failed to fetch scheduled notifications: %v", err)
				continue
			}

			for _, notification := range notifications {
				go ns.sendNotification(&notification)
			}
		}
	}
}

// retryFailedNotifications retries failed notifications
func (ns *NotificationService) retryFailedNotifications(ctx context.Context) {
	ticker := time.NewTicker(5 * time.Minute)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			var notifications []Notification
			
			// Get failed notifications that haven't exceeded max retries
			if err := ns.db.Where("status = ? AND retry_count < max_retries", "failed").Find(&notifications).Error; err != nil {
				log.Printf("Failed to fetch failed notifications: %v", err)
				continue
			}

			for _, notification := range notifications {
				ns.metrics.RetryAttempts.Inc()
				go ns.sendNotification(&notification)
			}
		}
	}
}

// Helper functions

// getUserChannel gets the preferred channel for a user and notification type
func (ns *NotificationService) getUserChannel(userID uint, notifType string) string {
	// In a real implementation, this would query user preferences
	// For now, return default channels based on type
	defaults := map[string]string{
		"email": fmt.Sprintf("user%d@example.com", userID),
		"sms":   fmt.Sprintf("+1555000%04d", userID),
		"push":  fmt.Sprintf("device_token_%d", userID),
		"webhook": fmt.Sprintf("https://api.example.com/webhooks/user/%d", userID),
	}
	
	if channel, exists := defaults[notifType]; exists {
		return channel
	}
	return fmt.Sprintf("user%d@example.com", userID)
}

// getValidPriority returns a valid priority value
func (ns *NotificationService) getValidPriority(priority string) string {
	validPriorities := map[string]bool{
		"low":    true,
		"normal": true,
		"high":   true,
		"urgent": true,
	}
	
	if validPriorities[priority] {
		return priority
	}
	return "normal"
}

// processTemplate processes a template with variables
func (ns *NotificationService) processTemplate(template string, variables map[string]interface{}) string {
	// Simple template processing (in real implementation, use proper template engine)
	result := template
	if variables != nil {
		for key, value := range variables {
			placeholder := fmt.Sprintf("{{.%s}}", key)
			replacement := fmt.Sprintf("%v", value)
			result = fmt.Sprintf(result, placeholder, replacement)
		}
	}
	return result
}

// Conversion helpers

// notificationToResponse converts Notification to NotificationResponse
func (ns *NotificationService) notificationToResponse(notification *Notification) NotificationResponse {
	return NotificationResponse{
		ID:            notification.ID,
		UserID:        notification.UserID,
		Type:          notification.Type,
		Channel:       notification.Channel,
		Subject:       notification.Subject,
		Message:       notification.Message,
		Status:        notification.Status,
		Priority:      notification.Priority,
		Category:      notification.Category,
		ScheduledAt:   notification.ScheduledAt,
		SentAt:        notification.SentAt,
		DeliveredAt:   notification.DeliveredAt,
		FailureReason: notification.FailureReason,
		RetryCount:    notification.RetryCount,
		CreatedAt:     notification.CreatedAt,
		UpdatedAt:     notification.UpdatedAt,
	}
}

// Validation functions

// validateSendNotificationRequest validates the send notification request
func (ns *NotificationService) validateSendNotificationRequest(req *SendNotificationRequest) error {
	if req.UserID == 0 {
		return fmt.Errorf("user_id is required")
	}
	if req.Type == "" {
		return fmt.Errorf("type is required")
	}
	if req.Channel == "" {
		return fmt.Errorf("channel is required")
	}
	if req.Message == "" && req.Template == "" {
		return fmt.Errorf("message or template is required")
	}
	
	validTypes := map[string]bool{
		"email": true, "sms": true, "push": true, "webhook": true,
	}
	if !validTypes[req.Type] {
		return fmt.Errorf("invalid notification type")
	}
	
	return nil
}

// validateBulkNotificationRequest validates the bulk notification request
func (ns *NotificationService) validateBulkNotificationRequest(req *BulkNotificationRequest) error {
	if len(req.UserIDs) == 0 {
		return fmt.Errorf("user_ids is required")
	}
	if len(req.UserIDs) > 1000 {
		return fmt.Errorf("maximum 1000 users per bulk notification")
	}
	if req.Type == "" {
		return fmt.Errorf("type is required")
	}
	if req.Message == "" && req.Template == "" {
		return fmt.Errorf("message or template is required")
	}
	
	return nil
}

// updateMetrics updates Prometheus metrics
func (ns *NotificationService) updateMetrics(ctx context.Context) {
	ticker := time.NewTicker(30 * time.Second)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			// Update total notifications count
			var totalNotifications int64
			ns.db.Model(&Notification{}).Count(&totalNotifications)
			ns.metrics.NotificationsTotal.Set(float64(totalNotifications))

			// Update notifications by status
			statuses := []string{"pending", "sent", "delivered", "failed"}
			for _, status := range statuses {
				var count int64
				ns.db.Model(&Notification{}).Where("status = ?", status).Count(&count)
				ns.metrics.NotificationsByStatus.WithLabelValues(status).Set(float64(count))
			}
		}
	}
}

// Health endpoints

// handleHealth handles health check requests
func (ns *NotificationService) handleHealth(w http.ResponseWriter, r *http.Request) {
	ns.respondJSON(w, map[string]string{"status": "healthy"}, http.StatusOK)
}

// handleReady handles readiness check requests
func (ns *NotificationService) handleReady(w http.ResponseWriter, r *http.Request) {
	// Check database connectivity
	sqlDB, err := ns.db.DB()
	if err != nil {
		ns.respondError(w, "Database connection failed", http.StatusServiceUnavailable)
		return
	}

	if err := sqlDB.Ping(); err != nil {
		ns.respondError(w, "Database ping failed", http.StatusServiceUnavailable)
		return
	}

	ns.respondJSON(w, map[string]string{"status": "ready"}, http.StatusOK)
}

// Utility functions

// respondJSON sends a JSON response
func (ns *NotificationService) respondJSON(w http.ResponseWriter, data interface{}, status int) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	json.NewEncoder(w).Encode(data)
}

// respondError sends an error response
func (ns *NotificationService) respondError(w http.ResponseWriter, message string, status int) {
	response := ErrorResponse{
		Error:   http.StatusText(status),
		Message: message,
		Code:    status,
	}
	ns.respondJSON(w, response, status)
}

// Middleware

// loggingMiddleware logs HTTP requests
func (ns *NotificationService) loggingMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		next.ServeHTTP(w, r)
		log.Printf("%s %s %v", r.Method, r.URL.Path, time.Since(start))
	})
}

// metricsMiddleware records Prometheus metrics
func (ns *NotificationService) metricsMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		
		// Wrap response writer to capture status code
		wrapped := &responseWriter{ResponseWriter: w, statusCode: 200}
		
		next.ServeHTTP(wrapped, r)
		
		duration := time.Since(start)
		status := strconv.Itoa(wrapped.statusCode)
		
		ns.metrics.RequestsTotal.WithLabelValues(r.Method, r.URL.Path, status).Inc()
		ns.metrics.RequestDuration.WithLabelValues(r.Method, r.URL.Path).Observe(duration.Seconds())
	})
}

// corsMiddleware handles CORS
func (ns *NotificationService) corsMiddleware(next http.Handler) http.Handler {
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

func min(a, b int) int {
	if a < b {
		return a
	}
	return b
}

// Main function
func main() {
	config := &Config{
		Port:         getEnv("PORT", "8084"),
		DatabaseURL:  getEnv("DATABASE_URL", "postgres://admin:password@localhost:5432/microservices?sslmode=disable"),
		Environment:  getEnv("ENVIRONMENT", "development"),
		SMTPHost:     getEnv("SMTP_HOST", "localhost"),
		SMTPPort:     getEnv("SMTP_PORT", "587"),
		SMTPUsername: getEnv("SMTP_USERNAME", ""),
		SMTPPassword: getEnv("SMTP_PASSWORD", ""),
		SMSProvider:  getEnv("SMS_PROVIDER", "twilio"),
		SMSAPIKey:    getEnv("SMS_API_KEY", ""),
		PushProvider: getEnv("PUSH_PROVIDER", "firebase"),
		PushAPIKey:   getEnv("PUSH_API_KEY", ""),
	}

	service, err := NewNotificationService(config)
	if err != nil {
		log.Fatalf("Failed to create notification service: %v", err)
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
		log.Fatalf("Notification service failed: %v", err)
	}
}

func getEnv(key, defaultValue string) string {
	if value := os.Getenv(key); value != "" {
		return value
	}
	return defaultValue
}
