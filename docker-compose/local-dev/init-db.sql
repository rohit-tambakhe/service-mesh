-- Create databases for different services
CREATE DATABASE IF NOT EXISTS userdb;
CREATE DATABASE IF NOT EXISTS productdb;
CREATE DATABASE IF NOT EXISTS orderdb;
CREATE DATABASE IF NOT EXISTS paymentdb;
CREATE DATABASE IF NOT EXISTS notificationdb;

-- Create users with appropriate permissions
CREATE USER IF NOT EXISTS 'user_service'@'%' IDENTIFIED BY 'user_password';
CREATE USER IF NOT EXISTS 'product_service'@'%' IDENTIFIED BY 'product_password';
CREATE USER IF NOT EXISTS 'order_service'@'%' IDENTIFIED BY 'order_password';
CREATE USER IF NOT EXISTS 'payment_service'@'%' IDENTIFIED BY 'payment_password';
CREATE USER IF NOT EXISTS 'notification_service'@'%' IDENTIFIED BY 'notification_password';

-- Grant permissions
GRANT ALL PRIVILEGES ON userdb.* TO 'user_service'@'%';
GRANT ALL PRIVILEGES ON productdb.* TO 'product_service'@'%';
GRANT ALL PRIVILEGES ON orderdb.* TO 'order_service'@'%';
GRANT ALL PRIVILEGES ON paymentdb.* TO 'payment_service'@'%';
GRANT ALL PRIVILEGES ON notificationdb.* TO 'notification_service'@'%';

-- Grant read access for order service to user and product databases
GRANT SELECT ON userdb.* TO 'order_service'@'%';
GRANT SELECT ON productdb.* TO 'order_service'@'%';

FLUSH PRIVILEGES;

-- Initialize some sample data for testing
USE userdb;
CREATE TABLE IF NOT EXISTS users (
    id SERIAL PRIMARY KEY,
    username VARCHAR(50) UNIQUE NOT NULL,
    email VARCHAR(100) UNIQUE NOT NULL,
    first_name VARCHAR(100),
    last_name VARCHAR(100),
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    active BOOLEAN DEFAULT TRUE
);

INSERT INTO users (username, email, first_name, last_name) VALUES
('john_doe', 'john.doe@example.com', 'John', 'Doe'),
('jane_smith', 'jane.smith@example.com', 'Jane', 'Smith'),
('bob_wilson', 'bob.wilson@example.com', 'Bob', 'Wilson');

USE productdb;
CREATE TABLE IF NOT EXISTS products (
    id SERIAL PRIMARY KEY,
    name VARCHAR(255) NOT NULL,
    description TEXT,
    sku VARCHAR(50) UNIQUE NOT NULL,
    price DECIMAL(10,2) NOT NULL,
    currency VARCHAR(3) DEFAULT 'USD',
    category VARCHAR(100),
    brand VARCHAR(100),
    stock INT DEFAULT 0,
    min_stock INT DEFAULT 5,
    max_stock INT DEFAULT 1000,
    weight DECIMAL(10,2),
    dimensions VARCHAR(100),
    active BOOLEAN DEFAULT TRUE,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
);

INSERT INTO products (name, description, sku, price, category, brand, stock) VALUES
('Laptop Pro 15', 'High-performance laptop', 'LAPTOP-PRO-15', 1299.99, 'Electronics', 'TechBrand', 50),
('Wireless Mouse', 'Ergonomic wireless mouse', 'MOUSE-WL-001', 29.99, 'Electronics', 'TechBrand', 200),
('Coffee Mug', 'Ceramic coffee mug', 'MUG-COFFEE-01', 12.99, 'Kitchen', 'HomeBrand', 100);

-- Create indexes for better performance
CREATE INDEX idx_users_email ON users(email);
CREATE INDEX idx_users_username ON users(username);
CREATE INDEX idx_products_sku ON products(sku);
CREATE INDEX idx_products_category ON products(category);
CREATE INDEX idx_products_brand ON products(brand);
