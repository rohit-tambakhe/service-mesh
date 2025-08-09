-- Test Database Initialization Script
-- Creates test databases and users for each microservice

-- Create test databases
CREATE DATABASE IF NOT EXISTS userdb_test;
CREATE DATABASE IF NOT EXISTS productdb_test;
CREATE DATABASE IF NOT EXISTS orderdb_test;
CREATE DATABASE IF NOT EXISTS paymentdb_test;
CREATE DATABASE IF NOT EXISTS notificationdb_test;

-- Create test users with limited privileges
CREATE USER IF NOT EXISTS 'test_user_service'@'%' IDENTIFIED BY 'test_user_pass';
CREATE USER IF NOT EXISTS 'test_product_service'@'%' IDENTIFIED BY 'test_product_pass';
CREATE USER IF NOT EXISTS 'test_order_service'@'%' IDENTIFIED BY 'test_order_pass';
CREATE USER IF NOT EXISTS 'test_payment_service'@'%' IDENTIFIED BY 'test_payment_pass';
CREATE USER IF NOT EXISTS 'test_notification_service'@'%' IDENTIFIED BY 'test_notification_pass';

-- Grant privileges
GRANT ALL PRIVILEGES ON userdb_test.* TO 'test_user_service'@'%';
GRANT ALL PRIVILEGES ON productdb_test.* TO 'test_product_service'@'%';
GRANT ALL PRIVILEGES ON orderdb_test.* TO 'test_order_service'@'%';
GRANT ALL PRIVILEGES ON paymentdb_test.* TO 'test_payment_service'@'%';
GRANT ALL PRIVILEGES ON notificationdb_test.* TO 'test_notification_service'@'%';

-- Grant read access to test runner
GRANT SELECT ON userdb_test.* TO 'testuser'@'%';
GRANT SELECT ON productdb_test.* TO 'testuser'@'%';
GRANT SELECT ON orderdb_test.* TO 'testuser'@'%';
GRANT SELECT ON paymentdb_test.* TO 'testuser'@'%';
GRANT SELECT ON notificationdb_test.* TO 'testuser'@'%';

FLUSH PRIVILEGES;

-- Switch to userdb_test and create test data
USE userdb_test;

-- Create users table for testing
CREATE TABLE IF NOT EXISTS users (
    id SERIAL PRIMARY KEY,
    username VARCHAR(50) UNIQUE NOT NULL,
    email VARCHAR(100) UNIQUE NOT NULL,
    first_name VARCHAR(100) NOT NULL,
    last_name VARCHAR(100) NOT NULL,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    active BOOLEAN DEFAULT TRUE
);

-- Insert test users
INSERT INTO users (username, email, first_name, last_name) VALUES
('testuser1', 'test1@example.com', 'Test', 'User1'),
('testuser2', 'test2@example.com', 'Test', 'User2'),
('testuser3', 'test3@example.com', 'Test', 'User3'),
('admin', 'admin@example.com', 'Admin', 'User'),
('inactive', 'inactive@example.com', 'Inactive', 'User');

-- Update inactive user
UPDATE users SET active = FALSE WHERE username = 'inactive';

-- Switch to productdb_test and create test data
USE productdb_test;

-- Create products table for testing
CREATE TABLE IF NOT EXISTS products (
    id SERIAL PRIMARY KEY,
    name VARCHAR(255) NOT NULL,
    description TEXT,
    sku VARCHAR(50) UNIQUE NOT NULL,
    price DECIMAL(10,2) NOT NULL,
    currency VARCHAR(3) DEFAULT 'USD',
    category VARCHAR(100),
    brand VARCHAR(100),
    stock INTEGER DEFAULT 0,
    min_stock INTEGER DEFAULT 5,
    max_stock INTEGER DEFAULT 1000,
    weight DECIMAL(8,2),
    dimensions VARCHAR(100),
    active BOOLEAN DEFAULT TRUE,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
);

-- Insert test products
INSERT INTO products (name, description, sku, price, category, brand, stock, weight) VALUES
('Test Laptop', 'High-performance test laptop', 'TEST-LAPTOP-001', 999.99, 'Electronics', 'TestBrand', 50, 2.5),
('Test Phone', 'Latest test smartphone', 'TEST-PHONE-001', 699.99, 'Electronics', 'TestBrand', 100, 0.2),
('Test Book', 'Comprehensive testing guide', 'TEST-BOOK-001', 29.99, 'Books', 'TestPublisher', 200, 0.5),
('Test Headphones', 'Noise-cancelling test headphones', 'TEST-HEADPHONES-001', 199.99, 'Electronics', 'TestBrand', 75, 0.3),
('Out of Stock Item', 'This item is out of stock', 'TEST-OOS-001', 49.99, 'Test', 'TestBrand', 0, 0.1);

-- Switch to orderdb_test and create test data
USE orderdb_test;

-- Create orders table for testing
CREATE TABLE IF NOT EXISTS orders (
    id SERIAL PRIMARY KEY,
    user_id INTEGER NOT NULL,
    status VARCHAR(50) DEFAULT 'pending',
    total_amount DECIMAL(10,2) NOT NULL,
    currency VARCHAR(3) DEFAULT 'USD',
    payment_status VARCHAR(50) DEFAULT 'pending',
    payment_method VARCHAR(50),
    shipping_address TEXT,
    billing_address TEXT,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    completed_at TIMESTAMP NULL
);

-- Create order_items table for testing
CREATE TABLE IF NOT EXISTS order_items (
    id SERIAL PRIMARY KEY,
    order_id INTEGER NOT NULL,
    product_id INTEGER NOT NULL,
    quantity INTEGER NOT NULL,
    unit_price DECIMAL(10,2) NOT NULL,
    total_price DECIMAL(10,2) NOT NULL,
    FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE
);

-- Insert test orders
INSERT INTO orders (user_id, status, total_amount, payment_status, payment_method, shipping_address, billing_address) VALUES
(1, 'completed', 999.99, 'completed', 'credit_card', '123 Test St, Test City', '123 Test St, Test City'),
(2, 'pending', 729.98, 'pending', 'paypal', '456 Test Ave, Test City', '456 Test Ave, Test City'),
(3, 'cancelled', 29.99, 'failed', 'credit_card', '789 Test Blvd, Test City', '789 Test Blvd, Test City');

-- Insert test order items
INSERT INTO order_items (order_id, product_id, quantity, unit_price, total_price) VALUES
(1, 1, 1, 999.99, 999.99),
(2, 2, 1, 699.99, 699.99),
(2, 4, 1, 29.99, 29.99),
(3, 3, 1, 29.99, 29.99);

-- Switch to paymentdb_test and create test data
USE paymentdb_test;

-- Create payments table for testing
CREATE TABLE IF NOT EXISTS payments (
    id SERIAL PRIMARY KEY,
    order_id INTEGER NOT NULL,
    user_id INTEGER NOT NULL,
    amount DECIMAL(10,2) NOT NULL,
    currency VARCHAR(3) DEFAULT 'USD',
    payment_method VARCHAR(50) NOT NULL,
    status VARCHAR(50) DEFAULT 'pending',
    transaction_id VARCHAR(100) UNIQUE,
    provider_txn_id VARCHAR(100),
    provider_name VARCHAR(50),
    failure_reason TEXT,
    processed_at TIMESTAMP NULL,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    metadata JSON
);

-- Create refunds table for testing
CREATE TABLE IF NOT EXISTS refunds (
    id SERIAL PRIMARY KEY,
    payment_id INTEGER NOT NULL,
    amount DECIMAL(10,2) NOT NULL,
    reason TEXT,
    status VARCHAR(50) DEFAULT 'pending',
    transaction_id VARCHAR(100) UNIQUE,
    processed_at TIMESTAMP NULL,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    FOREIGN KEY (payment_id) REFERENCES payments(id) ON DELETE CASCADE
);

-- Insert test payments
INSERT INTO payments (order_id, user_id, amount, payment_method, status, transaction_id, provider_name, processed_at) VALUES
(1, 1, 999.99, 'credit_card', 'completed', 'TXN-TEST-001', 'stripe', NOW()),
(2, 2, 729.98, 'paypal', 'pending', 'TXN-TEST-002', 'paypal', NULL),
(3, 3, 29.99, 'credit_card', 'failed', 'TXN-TEST-003', 'stripe', NOW());

-- Switch to notificationdb_test and create test data
USE notificationdb_test;

-- Create notifications table for testing
CREATE TABLE IF NOT EXISTS notifications (
    id SERIAL PRIMARY KEY,
    user_id INTEGER NOT NULL,
    type VARCHAR(50) NOT NULL,
    channel VARCHAR(100) NOT NULL,
    subject VARCHAR(255),
    message TEXT NOT NULL,
    status VARCHAR(50) DEFAULT 'pending',
    priority VARCHAR(20) DEFAULT 'normal',
    category VARCHAR(50),
    scheduled_at TIMESTAMP NULL,
    sent_at TIMESTAMP NULL,
    delivered_at TIMESTAMP NULL,
    failure_reason TEXT,
    retry_count INTEGER DEFAULT 0,
    max_retries INTEGER DEFAULT 3,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    metadata JSON
);

-- Create notification_templates table for testing
CREATE TABLE IF NOT EXISTS notification_templates (
    id SERIAL PRIMARY KEY,
    name VARCHAR(100) UNIQUE NOT NULL,
    type VARCHAR(50) NOT NULL,
    subject VARCHAR(255),
    body TEXT NOT NULL,
    variables JSON,
    active BOOLEAN DEFAULT TRUE,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
);

-- Insert test notifications
INSERT INTO notifications (user_id, type, channel, subject, message, status, category) VALUES
(1, 'email', 'test1@example.com', 'Welcome!', 'Welcome to our platform', 'sent', 'welcome'),
(1, 'email', 'test1@example.com', 'Order Confirmation', 'Your order has been confirmed', 'delivered', 'order'),
(2, 'sms', '+1234567890', '', 'Your order is being processed', 'pending', 'order'),
(3, 'email', 'test3@example.com', 'Order Cancelled', 'Your order has been cancelled', 'failed', 'order');

-- Insert test notification templates
INSERT INTO notification_templates (name, type, subject, body, variables) VALUES
('welcome_email', 'email', 'Welcome {{.FirstName}}!', 'Hello {{.FirstName}}, welcome to our platform!', '["FirstName"]'),
('order_confirmation', 'email', 'Order #{{.OrderID}} Confirmed', 'Your order #{{.OrderID}} for ${{.Amount}} has been confirmed.', '["OrderID", "Amount"]'),
('payment_failed', 'email', 'Payment Failed', 'Your payment for order #{{.OrderID}} has failed. Please try again.', '["OrderID"]');

-- Create indexes for better test performance
CREATE INDEX idx_users_email_test ON users(email);
CREATE INDEX idx_users_username_test ON users(username);
CREATE INDEX idx_products_sku_test ON products(sku);
CREATE INDEX idx_products_category_test ON products(category);
CREATE INDEX idx_orders_user_id_test ON orders(user_id);
CREATE INDEX idx_orders_status_test ON orders(status);
CREATE INDEX idx_payments_order_id_test ON payments(order_id);
CREATE INDEX idx_payments_status_test ON payments(status);
CREATE INDEX idx_notifications_user_id_test ON notifications(user_id);
CREATE INDEX idx_notifications_status_test ON notifications(status);
