# Development Environment Configuration

terraform {
  required_version = ">= 1.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.20"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.10"
    }
    kubectl = {
      source  = "gavinbunney/kubectl"
      version = "~> 1.14"
    }
  }
}

# Provider configurations
provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Environment = "dev"
      Project     = "microservices-platform"
      Terraform   = "true"
    }
  }
}

# Data sources
data "aws_eks_cluster" "cluster" {
  name = module.k8s_cluster.cluster_id
}

data "aws_eks_cluster_auth" "cluster" {
  name = module.k8s_cluster.cluster_id
}

provider "kubernetes" {
  host                   = data.aws_eks_cluster.cluster.endpoint
  cluster_ca_certificate = base64decode(data.aws_eks_cluster.cluster.certificate_authority[0].data)
  token                  = data.aws_eks_cluster_auth.cluster.token
}

provider "helm" {
  kubernetes {
    host                   = data.aws_eks_cluster.cluster.endpoint
    cluster_ca_certificate = base64decode(data.aws_eks_cluster.cluster.certificate_authority[0].data)
    token                  = data.aws_eks_cluster_auth.cluster.token
  }
}

provider "kubectl" {
  host                   = data.aws_eks_cluster.cluster.endpoint
  cluster_ca_certificate = base64decode(data.aws_eks_cluster.cluster.certificate_authority[0].data)
  token                  = data.aws_eks_cluster_auth.cluster.token
  load_config_file       = false
}

# Kubernetes Cluster
module "k8s_cluster" {
  source = "../../modules/k8s-cluster"

  cluster_name       = var.cluster_name
  kubernetes_version = var.kubernetes_version
  vpc_cidr          = var.vpc_cidr

  public_subnet_cidrs  = var.public_subnet_cidrs
  private_subnet_cidrs = var.private_subnet_cidrs

  endpoint_public_access       = var.endpoint_public_access
  endpoint_public_access_cidrs = var.endpoint_public_access_cidrs

  node_groups = {
    general = {
      capacity_type              = "ON_DEMAND"
      instance_types            = ["t3.medium"]
      ami_type                  = "AL2_x86_64"
      disk_size                 = 50
      desired_size              = 2
      max_size                  = 5
      min_size                  = 1
      max_unavailable_percentage = 25
      labels = {
        role = "general"
        environment = "dev"
      }
      taints = null
      launch_template = null
    }
    spot = {
      capacity_type              = "SPOT"
      instance_types            = ["t3.medium", "t3.large", "t3a.medium"]
      ami_type                  = "AL2_x86_64"
      disk_size                 = 50
      desired_size              = 1
      max_size                  = 3
      min_size                  = 0
      max_unavailable_percentage = 50
      labels = {
        role = "spot"
        environment = "dev"
        "node.kubernetes.io/capacity-type" = "spot"
      }
      taints = [{
        key    = "spot"
        value  = "true"
        effect = "NO_SCHEDULE"
      }]
      launch_template = null
    }
  }

  cluster_addons = {
    coredns = {
      version           = "v1.10.1-eksbuild.5"
      resolve_conflicts = "OVERWRITE"
    }
    kube-proxy = {
      version           = "v1.28.2-eksbuild.2"
      resolve_conflicts = "OVERWRITE"
    }
    vpc-cni = {
      version           = "v1.15.4-eksbuild.1"
      resolve_conflicts = "OVERWRITE"
    }
    aws-ebs-csi-driver = {
      version           = "v1.24.0-eksbuild.1"
      resolve_conflicts = "OVERWRITE"
    }
  }

  common_tags = {
    Terraform   = "true"
    Environment = "dev"
    Project     = "microservices-platform"
  }
}

# Service Mesh (Istio)
module "service_mesh" {
  source = "../../modules/service-mesh"

  istio_version = var.istio_version
  mesh_id       = "${var.cluster_name}-mesh"
  network_name  = "${var.cluster_name}-network"

  # Control plane configuration for dev
  pilot_resources = {
    requests = {
      cpu    = "250m"
      memory = "1Gi"
    }
    limits = {
      cpu    = "500m"
      memory = "2Gi"
    }
  }

  # Proxy configuration for dev
  proxy_resources = {
    requests = {
      cpu    = "50m"
      memory = "64Mi"
    }
    limits = {
      cpu    = "500m"
      memory = "512Mi"
    }
  }

  # Gateway configuration
  ingress_gateway_service_type = "LoadBalancer"
  ingress_gateway_autoscaling = {
    enabled                        = true
    minReplicas                   = 1
    maxReplicas                   = 3
    targetCPUUtilizationPercentage = 80
  }

  # mTLS configuration
  default_mtls_mode = "PERMISSIVE"  # More permissive for dev

  # Observability
  enable_kiali  = true
  enable_jaeger = true
  
  kiali_auth_strategy = "anonymous"  # Simplified auth for dev
  prometheus_url      = "http://prometheus-operator-kube-p-prometheus.monitoring:9090"
  grafana_url         = "http://prometheus-operator-grafana.monitoring:3000"
  jaeger_url          = "http://jaeger-query.monitoring:16686"

  common_tags = {
    Terraform   = "true"
    Environment = "dev"
    Project     = "microservices-platform"
    Component   = "service-mesh"
  }

  depends_on = [module.k8s_cluster]
}

# API Gateway (Kong)
module "api_gateway" {
  source = "../../modules/api-gateway"

  kong_namespace    = "kong"
  kong_release_name = "kong"

  # Database configuration for dev
  enable_database = true
  database_type   = "postgresql"

  # PostgreSQL configuration
  postgresql_resources = {
    requests = {
      cpu    = "250m"
      memory = "256Mi"
    }
    limits = {
      cpu    = "500m"
      memory = "512Mi"
    }
  }

  # Kong configuration
  kong_resources = {
    requests = {
      cpu    = "250m"
      memory = "256Mi"
    }
    limits = {
      cpu    = "1000m"
      memory = "1Gi"
    }
  }

  kong_autoscaling = {
    enabled                        = true
    minReplicas                   = 1
    maxReplicas                   = 3
    targetCPUUtilizationPercentage = 80
  }

  # Service configuration
  kong_proxy_service_type = "LoadBalancer"
  kong_admin_enabled      = true

  # Enterprise features (disabled for dev)
  kong_enterprise_enabled = false
  kong_manager_enabled    = false
  kong_portal_enabled     = false

  # Ingress controller
  enable_ingress_controller = true
  kong_ingress_class       = "kong"

  # Monitoring
  enable_prometheus_monitoring = true

  common_tags = {
    Terraform   = "true"
    Environment = "dev"
    Project     = "microservices-platform"
    Component   = "api-gateway"
  }

  depends_on = [module.k8s_cluster]
}

# Monitoring Stack
module "monitoring" {
  source = "../../modules/monitoring"

  monitoring_namespace = "monitoring"

  # Prometheus configuration for dev
  enable_prometheus = true
  prometheus_retention = "7d"  # Shorter retention for dev
  prometheus_storage_size = "20Gi"  # Smaller storage for dev
  prometheus_replicas = 1  # Single replica for dev

  prometheus_resources = {
    requests = {
      cpu    = "500m"
      memory = "1Gi"
    }
    limits = {
      cpu    = "1000m"
      memory = "2Gi"
    }
  }

  # Grafana configuration for dev
  enable_grafana = true
  grafana_admin_password = var.grafana_admin_password
  grafana_persistence_size = "5Gi"  # Smaller storage for dev

  grafana_resources = {
    requests = {
      cpu    = "100m"
      memory = "256Mi"
    }
    limits = {
      cpu    = "500m"
      memory = "512Mi"
    }
  }

  # Alertmanager configuration for dev
  enable_alertmanager = true
  alertmanager_replicas = 1  # Single replica for dev
  alertmanager_storage_size = "5Gi"  # Smaller storage for dev

  # Jaeger configuration for dev
  enable_jaeger = true
  jaeger_storage_type = "memory"  # Use memory storage for dev
  jaeger_enable_elasticsearch = false  # Disable ES for dev simplicity

  jaeger_collector_resources = {
    requests = {
      cpu    = "250m"
      memory = "512Mi"
    }
    limits = {
      cpu    = "500m"
      memory = "1Gi"
    }
  }

  jaeger_query_resources = {
    requests = {
      cpu    = "100m"
      memory = "256Mi"
    }
    limits = {
      cpu    = "250m"
      memory = "512Mi"
    }
  }

  # Monitoring integrations
  enable_istio_monitoring = true
  enable_kong_monitoring  = true
  kong_namespace         = module.api_gateway.kong_config.namespace

  common_tags = {
    Terraform   = "true"
    Environment = "dev"
    Project     = "microservices-platform"
    Component   = "monitoring"
  }

  depends_on = [module.k8s_cluster, module.service_mesh, module.api_gateway]
}
