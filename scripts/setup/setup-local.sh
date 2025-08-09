#!/bin/bash

set -e

echo "🚀 Setting up Microservices Platform locally..."

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Function to print colored output
print_status() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

print_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# Check prerequisites
check_prerequisites() {
    print_status "Checking prerequisites..."
    
    # Check Docker
    if ! command -v docker &> /dev/null; then
        print_error "Docker is not installed. Please install Docker first."
        exit 1
    fi
    
    # Check Docker Compose
    if ! command -v docker-compose &> /dev/null; then
        print_error "Docker Compose is not installed. Please install Docker Compose first."
        exit 1
    fi
    
    # Check if Docker daemon is running
    if ! docker info &> /dev/null; then
        print_error "Docker daemon is not running. Please start Docker first."
        exit 1
    fi
    
    print_success "Prerequisites check passed"
}

# Build Docker images
build_images() {
    print_status "Building Docker images..."
    
    # Navigate to project root
    cd "$(dirname "$0")/../.."
    
    # Build each service
    services=("user-service" "product-service")
    platform_tools=("service-discovery" "circuit-breaker" "load-balancer")
    
    for service in "${services[@]}"; do
        print_status "Building $service..."
        docker build -t $service:latest ./applications/$service/
        print_success "$service image built successfully"
    done
    
    for tool in "${platform_tools[@]}"; do
        print_status "Building $tool..."
        docker build -t $tool:latest ./platform-tools/$tool/
        print_success "$tool image built successfully"
    done
}

# Start the platform
start_platform() {
    print_status "Starting the microservices platform..."
    
    # Navigate to docker-compose directory
    cd docker-compose/local-dev
    
    # Start infrastructure services first
    print_status "Starting infrastructure services..."
    docker-compose up -d postgres redis rabbitmq
    
    # Wait for databases to be ready
    print_status "Waiting for databases to be ready..."
    sleep 30
    
    # Start monitoring services
    print_status "Starting monitoring services..."
    docker-compose up -d prometheus grafana jaeger
    
    # Start API gateway
    print_status "Starting API gateway..."
    docker-compose up -d kong
    
    # Wait for Kong to be ready
    sleep 10
    
    # Start platform tools
    print_status "Starting platform tools..."
    docker-compose up -d service-discovery circuit-breaker load-balancer
    
    # Start microservices
    print_status "Starting microservices..."
    docker-compose up -d user-service product-service
    
    print_success "All services started successfully"
}

# Wait for services to be healthy
wait_for_health() {
    print_status "Waiting for services to be healthy..."
    
    services=(
        "http://localhost:8080/health:User Service"
        "http://localhost:8081/health:Product Service"
        "http://localhost:8090/health:Service Discovery"
        "http://localhost:8091/health:Circuit Breaker"
        "http://localhost:8092/health:Load Balancer"
        "http://localhost:9090/-/healthy:Prometheus"
        "http://localhost:3000/api/health:Grafana"
        "http://localhost:8001:Kong Admin"
    )
    
    for service_info in "${services[@]}"; do
        IFS=':' read -r url name <<< "$service_info"
        print_status "Checking $name..."
        
        max_attempts=30
        attempt=1
        
        while [ $attempt -le $max_attempts ]; do
            if curl -s -f "$url" > /dev/null 2>&1; then
                print_success "$name is healthy"
                break
            fi
            
            if [ $attempt -eq $max_attempts ]; then
                print_warning "$name is not responding after $max_attempts attempts"
                break
            fi
            
            sleep 5
            ((attempt++))
        done
    done
}

# Show access information
show_access_info() {
    print_success "🎉 Microservices Platform is ready!"
    echo
    echo "📋 Service Access Information:"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo
    echo "🔧 Microservices:"
    echo "  • User Service:         http://localhost:8080"
    echo "  • Product Service:      http://localhost:8081"
    echo
    echo "🛠️  Platform Tools:"
    echo "  • Service Discovery:    http://localhost:8090"
    echo "  • Circuit Breaker:      http://localhost:8091"
    echo "  • Load Balancer:        http://localhost:8092"
    echo
    echo "🌐 API Gateway:"
    echo "  • Kong Proxy:           http://localhost:8000"
    echo "  • Kong Admin:           http://localhost:8001"
    echo "  • Kong Manager:         http://localhost:8002"
    echo
    echo "📊 Monitoring:"
    echo "  • Prometheus:           http://localhost:9090"
    echo "  • Grafana:              http://localhost:3000 (admin/admin)"
    echo "  • Jaeger:               http://localhost:16686"
    echo
    echo "💾 Databases:"
    echo "  • PostgreSQL:           localhost:5432 (admin/password)"
    echo "  • Redis:                localhost:6379"
    echo "  • RabbitMQ Management:  http://localhost:15672 (admin/password)"
    echo
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo
    echo "📖 Quick Start Commands:"
    echo "  • View logs:            docker-compose logs -f [service-name]"
    echo "  • Stop platform:        docker-compose down"
    echo "  • Restart service:      docker-compose restart [service-name]"
    echo "  • View status:          docker-compose ps"
    echo
    echo "🧪 Test the platform:"
    echo "  curl http://localhost:8080/api/v1/users"
    echo "  curl http://localhost:8081/api/v1/products"
    echo
    echo "Happy coding! 🚀"
}

# Cleanup function
cleanup() {
    print_status "Cleaning up..."
    cd docker-compose/local-dev
    docker-compose down -v
    print_success "Cleanup completed"
}

# Main execution
main() {
    case "${1:-start}" in
        "start")
            check_prerequisites
            build_images
            start_platform
            wait_for_health
            show_access_info
            ;;
        "stop")
            cleanup
            ;;
        "restart")
            cleanup
            main start
            ;;
        "build")
            build_images
            ;;
        "status")
            cd docker-compose/local-dev
            docker-compose ps
            ;;
        "logs")
            cd docker-compose/local-dev
            if [ -n "$2" ]; then
                docker-compose logs -f "$2"
            else
                docker-compose logs -f
            fi
            ;;
        "help"|"-h"|"--help")
            echo "Usage: $0 [COMMAND]"
            echo
            echo "Commands:"
            echo "  start     Start the microservices platform (default)"
            echo "  stop      Stop and cleanup the platform"
            echo "  restart   Restart the platform"
            echo "  build     Build Docker images only"
            echo "  status    Show service status"
            echo "  logs      Show logs (optionally specify service name)"
            echo "  help      Show this help message"
            ;;
        *)
            print_error "Unknown command: $1"
            echo "Use '$0 help' for usage information"
            exit 1
            ;;
    esac
}

# Handle script interruption
trap cleanup EXIT

# Run main function
main "$@"
