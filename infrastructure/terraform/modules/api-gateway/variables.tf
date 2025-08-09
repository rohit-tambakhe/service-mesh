# Variables for Kong API Gateway Module

variable "kong_namespace" {
  description = "Kubernetes namespace for Kong"
  type        = string
  default     = "kong"
}

variable "kong_release_name" {
  description = "Helm release name for Kong"
  type        = string
  default     = "kong"
}

variable "kong_chart_version" {
  description = "Kong Helm chart version"
  type        = string
  default     = "2.33.3"
}

variable "enable_istio_injection" {
  description = "Enable Istio sidecar injection for Kong namespace"
  type        = bool
  default     = true
}

# Kong Image Configuration
variable "kong_image_repository" {
  description = "Kong image repository"
  type        = string
  default     = "kong"
}

variable "kong_image_tag" {
  description = "Kong image tag"
  type        = string
  default     = "3.4"
}

variable "kong_image_pull_policy" {
  description = "Kong image pull policy"
  type        = string
  default     = "IfNotPresent"
}

# Database Configuration
variable "enable_database" {
  description = "Enable database for Kong (PostgreSQL)"
  type        = bool
  default     = true
}

variable "database_type" {
  description = "Database type for Kong (postgresql or off for DB-less mode)"
  type        = string
  default     = "postgresql"
  validation {
    condition     = contains(["postgresql", "off"], var.database_type)
    error_message = "Database type must be 'postgresql' or 'off'."
  }
}

# PostgreSQL Configuration
variable "postgresql_chart_version" {
  description = "PostgreSQL Helm chart version"
  type        = string
  default     = "12.12.10"
}

variable "postgresql_password" {
  description = "PostgreSQL postgres user password"
  type        = string
  default     = "kong"
  sensitive   = true
}

variable "postgresql_username" {
  description = "PostgreSQL username for Kong"
  type        = string
  default     = "kong"
}

variable "postgresql_user_password" {
  description = "PostgreSQL user password for Kong"
  type        = string
  default     = "kong"
  sensitive   = true
}

variable "postgresql_database" {
  description = "PostgreSQL database name for Kong"
  type        = string
  default     = "kong"
}

variable "postgresql_persistence_enabled" {
  description = "Enable PostgreSQL persistence"
  type        = bool
  default     = true
}

variable "postgresql_persistence_size" {
  description = "PostgreSQL persistence size"
  type        = string
  default     = "8Gi"
}

variable "postgresql_resources" {
  description = "PostgreSQL resource requests and limits"
  type = object({
    requests = object({
      cpu    = string
      memory = string
    })
    limits = object({
      cpu    = string
      memory = string
    })
  })
  default = {
    requests = {
      cpu    = "250m"
      memory = "256Mi"
    }
    limits = {
      cpu    = "1000m"
      memory = "1Gi"
    }
  }
}

variable "postgresql_metrics_enabled" {
  description = "Enable PostgreSQL metrics"
  type        = bool
  default     = true
}

# Kong Service Account
variable "kong_service_account_name" {
  description = "Kong service account name"
  type        = string
  default     = "kong"
}

variable "kong_service_account_annotations" {
  description = "Kong service account annotations"
  type        = map(string)
  default     = {}
}

# Kong Configuration
variable "kong_log_level" {
  description = "Kong log level"
  type        = string
  default     = "notice"
}

variable "kong_plugins" {
  description = "List of Kong plugins to enable"
  type        = list(string)
  default = [
    "bundled",
    "rate-limiting",
    "jwt",
    "oauth2",
    "key-auth",
    "basic-auth",
    "hmac-auth",
    "ldap-auth",
    "cors",
    "request-transformer",
    "response-transformer",
    "prometheus",
    "zipkin",
    "datadog",
    "tcp-log",
    "udp-log",
    "file-log",
    "http-log",
    "statsd"
  ]
}

variable "kong_trusted_ips" {
  description = "List of trusted IPs for Kong"
  type        = list(string)
  default     = ["0.0.0.0/0", "::/0"]
}

variable "kong_real_ip_header" {
  description = "Real IP header for Kong"
  type        = string
  default     = "X-Real-IP"
}

variable "kong_real_ip_recursive" {
  description = "Enable real IP recursive for Kong"
  type        = bool
  default     = false
}

variable "kong_worker_connections" {
  description = "Kong worker connections"
  type        = number
  default     = 1024
}

variable "kong_worker_state_update_frequency" {
  description = "Kong worker state update frequency"
  type        = number
  default     = 1
}

variable "kong_env_vars" {
  description = "Additional environment variables for Kong"
  type        = map(string)
  default     = {}
}

# Kong Resources
variable "kong_resources" {
  description = "Kong resource requests and limits"
  type = object({
    requests = object({
      cpu    = string
      memory = string
    })
    limits = object({
      cpu    = string
      memory = string
    })
  })
  default = {
    requests = {
      cpu    = "500m"
      memory = "512Mi"
    }
    limits = {
      cpu    = "2000m"
      memory = "2Gi"
    }
  }
}

# Kong Autoscaling
variable "kong_autoscaling" {
  description = "Kong autoscaling configuration"
  type = object({
    enabled                        = bool
    minReplicas                   = number
    maxReplicas                   = number
    targetCPUUtilizationPercentage = number
  })
  default = {
    enabled                        = true
    minReplicas                   = 2
    maxReplicas                   = 10
    targetCPUUtilizationPercentage = 80
  }
}

# Kong Node Selection
variable "kong_node_selector" {
  description = "Kong node selector"
  type        = map(string)
  default     = {}
}

variable "kong_tolerations" {
  description = "Kong tolerations"
  type        = list(any)
  default     = []
}

variable "kong_affinity" {
  description = "Kong affinity"
  type        = any
  default     = {}
}

# Kong Pod Configuration
variable "kong_pod_annotations" {
  description = "Kong pod annotations"
  type        = map(string)
  default     = {}
}

variable "kong_pod_security_context" {
  description = "Kong pod security context"
  type        = any
  default     = {}
}

variable "kong_security_context" {
  description = "Kong container security context"
  type        = any
  default     = {}
}

# Kong Health Checks
variable "kong_readiness_probe" {
  description = "Kong readiness probe configuration"
  type        = any
  default = {
    httpGet = {
      path   = "/status"
      port   = 8100
      scheme = "HTTP"
    }
    initialDelaySeconds = 5
    timeoutSeconds      = 5
    periodSeconds       = 10
    successThreshold    = 1
    failureThreshold    = 3
  }
}

variable "kong_liveness_probe" {
  description = "Kong liveness probe configuration"
  type        = any
  default = {
    httpGet = {
      path   = "/status"
      port   = 8100
      scheme = "HTTP"
    }
    initialDelaySeconds = 30
    timeoutSeconds      = 5
    periodSeconds       = 10
    successThreshold    = 1
    failureThreshold    = 3
  }
}

# Kong Proxy Service
variable "kong_proxy_service_type" {
  description = "Kong proxy service type"
  type        = string
  default     = "LoadBalancer"
}

variable "kong_proxy_service_annotations" {
  description = "Kong proxy service annotations"
  type        = map(string)
  default     = {}
}

variable "kong_proxy_load_balancer_ip" {
  description = "Kong proxy load balancer IP"
  type        = string
  default     = ""
}

variable "kong_proxy_external_traffic_policy" {
  description = "Kong proxy external traffic policy"
  type        = string
  default     = "Cluster"
}

variable "kong_proxy_http_enabled" {
  description = "Enable Kong proxy HTTP"
  type        = bool
  default     = true
}

variable "kong_proxy_http_port" {
  description = "Kong proxy HTTP port"
  type        = number
  default     = 80
}

variable "kong_proxy_https_enabled" {
  description = "Enable Kong proxy HTTPS"
  type        = bool
  default     = true
}

variable "kong_proxy_https_port" {
  description = "Kong proxy HTTPS port"
  type        = number
  default     = 443
}

variable "kong_proxy_stream_ports" {
  description = "Kong proxy stream ports configuration"
  type        = list(any)
  default     = []
}

# Kong Admin Service
variable "kong_admin_enabled" {
  description = "Enable Kong admin service"
  type        = bool
  default     = true
}

variable "kong_admin_service_type" {
  description = "Kong admin service type"
  type        = string
  default     = "ClusterIP"
}

variable "kong_admin_service_annotations" {
  description = "Kong admin service annotations"
  type        = map(string)
  default     = {}
}

variable "kong_admin_http_port" {
  description = "Kong admin HTTP port"
  type        = number
  default     = 8001
}

variable "kong_admin_https_enabled" {
  description = "Enable Kong admin HTTPS"
  type        = bool
  default     = false
}

variable "kong_admin_https_port" {
  description = "Kong admin HTTPS port"
  type        = number
  default     = 8444
}

variable "kong_admin_ingress" {
  description = "Kong admin ingress configuration"
  type        = any
  default = {
    enabled = false
  }
}

# Kong Manager
variable "kong_manager_enabled" {
  description = "Enable Kong Manager"
  type        = bool
  default     = false
}

variable "kong_manager_service_type" {
  description = "Kong Manager service type"
  type        = string
  default     = "ClusterIP"
}

variable "kong_manager_service_annotations" {
  description = "Kong Manager service annotations"
  type        = map(string)
  default     = {}
}

variable "kong_manager_http_port" {
  description = "Kong Manager HTTP port"
  type        = number
  default     = 8002
}

variable "kong_manager_https_enabled" {
  description = "Enable Kong Manager HTTPS"
  type        = bool
  default     = false
}

variable "kong_manager_https_port" {
  description = "Kong Manager HTTPS port"
  type        = number
  default     = 8445
}

variable "kong_manager_ingress" {
  description = "Kong Manager ingress configuration"
  type        = any
  default = {
    enabled = false
  }
}

# Kong Portal
variable "kong_portal_enabled" {
  description = "Enable Kong Developer Portal"
  type        = bool
  default     = false
}

variable "kong_portal_service_type" {
  description = "Kong Portal service type"
  type        = string
  default     = "ClusterIP"
}

variable "kong_portal_service_annotations" {
  description = "Kong Portal service annotations"
  type        = map(string)
  default     = {}
}

variable "kong_portal_http_port" {
  description = "Kong Portal HTTP port"
  type        = number
  default     = 8003
}

variable "kong_portal_https_enabled" {
  description = "Enable Kong Portal HTTPS"
  type        = bool
  default     = false
}

variable "kong_portal_https_port" {
  description = "Kong Portal HTTPS port"
  type        = number
  default     = 8446
}

variable "kong_portal_ingress" {
  description = "Kong Portal ingress configuration"
  type        = any
  default = {
    enabled = false
  }
}

# Kong Portal API
variable "kong_portal_api_enabled" {
  description = "Enable Kong Portal API"
  type        = bool
  default     = false
}

variable "kong_portal_api_service_type" {
  description = "Kong Portal API service type"
  type        = string
  default     = "ClusterIP"
}

variable "kong_portal_api_service_annotations" {
  description = "Kong Portal API service annotations"
  type        = map(string)
  default     = {}
}

variable "kong_portal_api_http_port" {
  description = "Kong Portal API HTTP port"
  type        = number
  default     = 8004
}

variable "kong_portal_api_https_enabled" {
  description = "Enable Kong Portal API HTTPS"
  type        = bool
  default     = false
}

variable "kong_portal_api_https_port" {
  description = "Kong Portal API HTTPS port"
  type        = number
  default     = 8447
}

variable "kong_portal_api_ingress" {
  description = "Kong Portal API ingress configuration"
  type        = any
  default = {
    enabled = false
  }
}

# Kong Enterprise
variable "kong_enterprise_enabled" {
  description = "Enable Kong Enterprise features"
  type        = bool
  default     = false
}

variable "kong_license_secret" {
  description = "Kong Enterprise license secret name"
  type        = string
  default     = "kong-enterprise-license"
}

variable "kong_license_data" {
  description = "Kong Enterprise license data"
  type        = string
  default     = ""
  sensitive   = true
}

variable "kong_vitals_enabled" {
  description = "Enable Kong Vitals"
  type        = bool
  default     = false
}

variable "kong_rbac_enabled" {
  description = "Enable Kong RBAC"
  type        = bool
  default     = false
}

# Kong Clustering
variable "enable_clustering" {
  description = "Enable Kong clustering"
  type        = bool
  default     = false
}

variable "kong_cluster_cert_data" {
  description = "Kong cluster certificate data"
  type        = string
  default     = ""
  sensitive   = true
}

variable "kong_cluster_key_data" {
  description = "Kong cluster key data"
  type        = string
  default     = ""
  sensitive   = true
}

# Kong Declarative Configuration
variable "enable_declarative_config" {
  description = "Enable Kong declarative configuration"
  type        = bool
  default     = false
}

variable "kong_declarative_config" {
  description = "Kong declarative configuration YAML"
  type        = string
  default     = ""
}

# Kong Migrations
variable "kong_migration_resources" {
  description = "Kong migration resource requests and limits"
  type = object({
    requests = object({
      cpu    = string
      memory = string
    })
    limits = object({
      cpu    = string
      memory = string
    })
  })
  default = {
    requests = {
      cpu    = "100m"
      memory = "256Mi"
    }
    limits = {
      cpu    = "500m"
      memory = "512Mi"
    }
  }
}

# Kong Wait Image
variable "kong_wait_image_repository" {
  description = "Kong wait image repository"
  type        = string
  default     = "bash"
}

variable "kong_wait_image_tag" {
  description = "Kong wait image tag"
  type        = string
  default     = "5"
}

# Kong Volumes
variable "kong_secret_volumes" {
  description = "Kong secret volumes"
  type        = list(any)
  default     = []
}

variable "kong_extra_volumes" {
  description = "Kong extra volumes"
  type        = list(any)
  default     = []
}

variable "kong_extra_volume_mounts" {
  description = "Kong extra volume mounts"
  type        = list(any)
  default     = []
}

# Kong Ingress Controller
variable "enable_ingress_controller" {
  description = "Enable Kong Ingress Controller"
  type        = bool
  default     = true
}

variable "kong_ingress_controller_image_repository" {
  description = "Kong Ingress Controller image repository"
  type        = string
  default     = "kong/kubernetes-ingress-controller"
}

variable "kong_ingress_controller_image_tag" {
  description = "Kong Ingress Controller image tag"
  type        = string
  default     = "2.12"
}

variable "kong_ingress_controller_resources" {
  description = "Kong Ingress Controller resource requests and limits"
  type = object({
    requests = object({
      cpu    = string
      memory = string
    })
    limits = object({
      cpu    = string
      memory = string
    })
  })
  default = {
    requests = {
      cpu    = "100m"
      memory = "256Mi"
    }
    limits = {
      cpu    = "500m"
      memory = "512Mi"
    }
  }
}

variable "kong_ingress_controller_service_account_annotations" {
  description = "Kong Ingress Controller service account annotations"
  type        = map(string)
  default     = {}
}

variable "kong_workspace" {
  description = "Kong workspace for Ingress Controller"
  type        = string
  default     = "default"
}

variable "kong_admission_webhook" {
  description = "Kong admission webhook configuration"
  type        = any
  default = {
    enabled = false
  }
}

variable "kong_ingress_class" {
  description = "Kong ingress class"
  type        = string
  default     = "kong"
}

# Monitoring
variable "enable_prometheus_monitoring" {
  description = "Enable Prometheus monitoring for Kong"
  type        = bool
  default     = true
}

# Network Policies
variable "enable_network_policies" {
  description = "Enable Kubernetes network policies"
  type        = bool
  default     = true
}

# Common tags
variable "common_tags" {
  description = "Common tags to apply to all resources"
  type        = map(string)
  default = {
    Terraform   = "true"
    Environment = "dev"
    Project     = "microservices-platform"
    Component   = "api-gateway"
  }
}
