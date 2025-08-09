# Variables for Istio Service Mesh Module

variable "istio_version" {
  description = "Istio version to install"
  type        = string
  default     = "1.20.1"
}

variable "istio_revision" {
  description = "Istio revision for canary deployments"
  type        = string
  default     = "default"
}

variable "istio_hub" {
  description = "Istio container image hub"
  type        = string
  default     = "docker.io/istio"
}

variable "istio_tag" {
  description = "Istio container image tag"
  type        = string
  default     = "1.20.1"
}

variable "mesh_id" {
  description = "Mesh ID for multi-cluster deployments"
  type        = string
  default     = "mesh1"
}

variable "network_name" {
  description = "Network name for multi-cluster deployments"
  type        = string
  default     = "network1"
}

variable "enable_crd_templating" {
  description = "Enable CRD templating"
  type        = bool
  default     = false
}

# Control Plane Configuration
variable "control_plane_log_level" {
  description = "Log level for Istio control plane"
  type        = string
  default     = "default:info"
}

variable "pilot_resources" {
  description = "Resource requests and limits for Pilot"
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
      memory = "2048Mi"
    }
    limits = {
      cpu    = "1000m"
      memory = "4096Mi"
    }
  }
}

variable "trace_sampling" {
  description = "Trace sampling percentage"
  type        = number
  default     = 1.0
}

variable "enable_workload_entry_autoregistration" {
  description = "Enable workload entry auto-registration"
  type        = bool
  default     = false
}

variable "enable_cross_cluster_workload_entry" {
  description = "Enable cross-cluster workload entry"
  type        = bool
  default     = false
}

variable "skip_validate_trust_domain" {
  description = "Skip trust domain validation"
  type        = bool
  default     = false
}

# Proxy Configuration
variable "proxy_resources" {
  description = "Resource requests and limits for Envoy proxy"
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
      memory = "128Mi"
    }
    limits = {
      cpu    = "2000m"
      memory = "1024Mi"
    }
  }
}

variable "proxy_log_level" {
  description = "Log level for Envoy proxy"
  type        = string
  default     = "warning"
}

variable "proxy_stats_inclusion_regexps" {
  description = "Inclusion regexps for proxy stats"
  type        = list(string)
  default     = []
}

variable "proxy_stats_exclusion_regexps" {
  description = "Exclusion regexps for proxy stats"
  type        = list(string)
  default     = []
}

variable "num_trusted_proxies" {
  description = "Number of trusted proxies"
  type        = number
  default     = 1
}

# mTLS Configuration
variable "default_mtls_mode" {
  description = "Default mTLS mode (STRICT, PERMISSIVE, DISABLE)"
  type        = string
  default     = "STRICT"
  validation {
    condition     = contains(["STRICT", "PERMISSIVE", "DISABLE"], var.default_mtls_mode)
    error_message = "Default mTLS mode must be STRICT, PERMISSIVE, or DISABLE."
  }
}

variable "default_destination_rule_tls_mode" {
  description = "Default destination rule TLS mode"
  type        = string
  default     = "ISTIO_MUTUAL"
}

# Gateway Configuration
variable "ingress_gateway_namespace" {
  description = "Namespace for Istio ingress gateway"
  type        = string
  default     = "istio-ingress"
}

variable "ingress_gateway_service_type" {
  description = "Service type for ingress gateway"
  type        = string
  default     = "LoadBalancer"
}

variable "ingress_gateway_ports" {
  description = "Ports configuration for ingress gateway"
  type = list(object({
    port       = number
    targetPort = number
    name       = string
    protocol   = string
  }))
  default = [
    {
      port       = 15021
      targetPort = 15021
      name       = "status-port"
      protocol   = "TCP"
    },
    {
      port       = 80
      targetPort = 8080
      name       = "http2"
      protocol   = "TCP"
    },
    {
      port       = 443
      targetPort = 8443
      name       = "https"
      protocol   = "TCP"
    }
  ]
}

variable "ingress_gateway_service_annotations" {
  description = "Service annotations for ingress gateway"
  type        = map(string)
  default     = {}
}

variable "ingress_gateway_load_balancer_ip" {
  description = "Load balancer IP for ingress gateway"
  type        = string
  default     = ""
}

variable "ingress_gateway_external_traffic_policy" {
  description = "External traffic policy for ingress gateway"
  type        = string
  default     = "Cluster"
}

variable "ingress_gateway_resources" {
  description = "Resource requests and limits for ingress gateway"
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
      memory = "128Mi"
    }
    limits = {
      cpu    = "2000m"
      memory = "1024Mi"
    }
  }
}

variable "ingress_gateway_autoscaling" {
  description = "Autoscaling configuration for ingress gateway"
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

variable "ingress_gateway_node_selector" {
  description = "Node selector for ingress gateway"
  type        = map(string)
  default     = {}
}

variable "ingress_gateway_tolerations" {
  description = "Tolerations for ingress gateway"
  type        = list(any)
  default     = []
}

variable "ingress_gateway_affinity" {
  description = "Affinity for ingress gateway"
  type        = any
  default     = {}
}

variable "ingress_gateway_pod_annotations" {
  description = "Pod annotations for ingress gateway"
  type        = map(string)
  default     = {}
}

variable "ingress_gateway_security_context" {
  description = "Security context for ingress gateway"
  type        = any
  default     = {}
}

variable "ingress_gateway_service_account_annotations" {
  description = "Service account annotations for ingress gateway"
  type        = map(string)
  default     = {}
}

# Egress Gateway Configuration
variable "enable_egress_gateway" {
  description = "Enable Istio egress gateway"
  type        = bool
  default     = false
}

variable "egress_gateway_resources" {
  description = "Resource requests and limits for egress gateway"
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
      memory = "128Mi"
    }
    limits = {
      cpu    = "2000m"
      memory = "1024Mi"
    }
  }
}

variable "egress_gateway_autoscaling" {
  description = "Autoscaling configuration for egress gateway"
  type = object({
    enabled                        = bool
    minReplicas                   = number
    maxReplicas                   = number
    targetCPUUtilizationPercentage = number
  })
  default = {
    enabled                        = true
    minReplicas                   = 1
    maxReplicas                   = 5
    targetCPUUtilizationPercentage = 80
  }
}

variable "egress_gateway_node_selector" {
  description = "Node selector for egress gateway"
  type        = map(string)
  default     = {}
}

variable "egress_gateway_tolerations" {
  description = "Tolerations for egress gateway"
  type        = list(any)
  default     = []
}

variable "egress_gateway_affinity" {
  description = "Affinity for egress gateway"
  type        = any
  default     = {}
}

# Gateway Servers Configuration
variable "gateway_servers" {
  description = "Gateway servers configuration"
  type = list(object({
    port = object({
      number   = number
      name     = string
      protocol = string
    })
    hosts = list(string)
    tls = optional(object({
      mode           = string
      credentialName = optional(string)
    }))
  }))
  default = [
    {
      port = {
        number   = 80
        name     = "http"
        protocol = "HTTP"
      }
      hosts = ["*"]
    },
    {
      port = {
        number   = 443
        name     = "https"
        protocol = "HTTPS"
      }
      hosts = ["*"]
      tls = {
        mode = "SIMPLE"
        credentialName = "default-tls-secret"
      }
    }
  ]
}

# Telemetry Configuration
variable "enable_telemetry_v2" {
  description = "Enable Istio telemetry v2"
  type        = bool
  default     = true
}

variable "access_log_file" {
  description = "Access log file path"
  type        = string
  default     = "/dev/stdout"
}

variable "extension_providers" {
  description = "Extension providers configuration"
  type        = list(any)
  default     = []
}

# Monitoring Configuration
variable "enable_prometheus_monitoring" {
  description = "Enable Prometheus monitoring"
  type        = bool
  default     = true
}

variable "jaeger_address" {
  description = "Jaeger tracing address"
  type        = string
  default     = "jaeger-collector.istio-system:14268"
}

# Kiali Configuration
variable "enable_kiali" {
  description = "Enable Kiali service mesh observability"
  type        = bool
  default     = true
}

variable "kiali_version" {
  description = "Kiali version"
  type        = string
  default     = "1.75.0"
}

variable "kiali_auth_strategy" {
  description = "Kiali authentication strategy"
  type        = string
  default     = "anonymous"
}

variable "kiali_ingress_enabled" {
  description = "Enable Kiali ingress"
  type        = bool
  default     = false
}

variable "kiali_ingress_class" {
  description = "Kiali ingress class"
  type        = string
  default     = "nginx"
}

variable "prometheus_url" {
  description = "Prometheus URL for Kiali"
  type        = string
  default     = "http://prometheus.monitoring:9090"
}

variable "grafana_url" {
  description = "Grafana URL for Kiali"
  type        = string
  default     = "http://grafana.monitoring:3000"
}

variable "jaeger_url" {
  description = "Jaeger URL for Kiali"
  type        = string
  default     = "http://jaeger-query.istio-system:16686"
}

# Jaeger Configuration
variable "enable_jaeger" {
  description = "Enable Jaeger distributed tracing"
  type        = bool
  default     = true
}

variable "jaeger_version" {
  description = "Jaeger version"
  type        = string
  default     = "0.71.11"
}

variable "jaeger_storage_type" {
  description = "Jaeger storage type"
  type        = string
  default     = "memory"
}

variable "jaeger_enable_elasticsearch" {
  description = "Enable Elasticsearch for Jaeger storage"
  type        = bool
  default     = false
}

variable "jaeger_elasticsearch_host" {
  description = "Elasticsearch host for Jaeger"
  type        = string
  default     = "elasticsearch.monitoring"
}

variable "jaeger_elasticsearch_port" {
  description = "Elasticsearch port for Jaeger"
  type        = number
  default     = 9200
}

variable "jaeger_ingress_enabled" {
  description = "Enable Jaeger ingress"
  type        = bool
  default     = false
}

variable "jaeger_ingress_class" {
  description = "Jaeger ingress class"
  type        = string
  default     = "nginx"
}

# Common tags
variable "common_tags" {
  description = "Common tags to apply to all resources"
  type        = map(string)
  default = {
    Terraform   = "true"
    Environment = "dev"
    Project     = "microservices-platform"
    Component   = "service-mesh"
  }
}
