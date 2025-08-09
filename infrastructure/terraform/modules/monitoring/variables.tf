# Variables for Monitoring Stack Module

variable "monitoring_namespace" {
  description = "Kubernetes namespace for monitoring stack"
  type        = string
  default     = "monitoring"
}

variable "enable_istio_injection" {
  description = "Enable Istio sidecar injection for monitoring namespace"
  type        = bool
  default     = false
}

variable "image_registry" {
  description = "Container image registry"
  type        = string
  default     = "docker.io"
}

# Prometheus Operator Configuration
variable "enable_prometheus_operator" {
  description = "Enable Prometheus Operator"
  type        = bool
  default     = true
}

variable "prometheus_operator_chart_version" {
  description = "Prometheus Operator Helm chart version"
  type        = string
  default     = "55.5.0"
}

variable "prometheus_operator_resources" {
  description = "Prometheus Operator resource requests and limits"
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

variable "prometheus_operator_node_selector" {
  description = "Prometheus Operator node selector"
  type        = map(string)
  default     = {}
}

variable "prometheus_operator_tolerations" {
  description = "Prometheus Operator tolerations"
  type        = list(any)
  default     = []
}

variable "prometheus_operator_affinity" {
  description = "Prometheus Operator affinity"
  type        = any
  default     = {}
}

# Prometheus Configuration
variable "enable_prometheus" {
  description = "Enable Prometheus"
  type        = bool
  default     = true
}

variable "prometheus_retention" {
  description = "Prometheus data retention period"
  type        = string
  default     = "30d"
}

variable "prometheus_retention_size" {
  description = "Prometheus data retention size"
  type        = string
  default     = "50GiB"
}

variable "prometheus_replicas" {
  description = "Number of Prometheus replicas"
  type        = number
  default     = 2
}

variable "prometheus_resources" {
  description = "Prometheus resource requests and limits"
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
      cpu    = "1000m"
      memory = "2Gi"
    }
    limits = {
      cpu    = "2000m"
      memory = "4Gi"
    }
  }
}

variable "prometheus_storage_enabled" {
  description = "Enable Prometheus persistent storage"
  type        = bool
  default     = true
}

variable "prometheus_storage_class" {
  description = "Prometheus storage class"
  type        = string
  default     = "gp3-fast"
}

variable "prometheus_storage_size" {
  description = "Prometheus storage size"
  type        = string
  default     = "50Gi"
}

variable "prometheus_node_selector" {
  description = "Prometheus node selector"
  type        = map(string)
  default     = {}
}

variable "prometheus_tolerations" {
  description = "Prometheus tolerations"
  type        = list(any)
  default     = []
}

variable "prometheus_affinity" {
  description = "Prometheus affinity"
  type        = any
  default     = {}
}

variable "prometheus_service_type" {
  description = "Prometheus service type"
  type        = string
  default     = "ClusterIP"
}

variable "prometheus_service_port" {
  description = "Prometheus service port"
  type        = number
  default     = 9090
}

variable "prometheus_service_annotations" {
  description = "Prometheus service annotations"
  type        = map(string)
  default     = {}
}

variable "prometheus_ingress" {
  description = "Prometheus ingress configuration"
  type        = any
  default = {
    enabled = false
  }
}

variable "prometheus_additional_scrape_configs" {
  description = "Additional scrape configurations for Prometheus"
  type        = list(any)
  default     = []
}

variable "prometheus_remote_write_configs" {
  description = "Remote write configurations for Prometheus"
  type        = list(any)
  default     = []
}

variable "prometheus_external_labels" {
  description = "External labels for Prometheus"
  type        = map(string)
  default     = {}
}

# Alertmanager Configuration
variable "enable_alertmanager" {
  description = "Enable Alertmanager"
  type        = bool
  default     = true
}

variable "alertmanager_replicas" {
  description = "Number of Alertmanager replicas"
  type        = number
  default     = 2
}

variable "alertmanager_resources" {
  description = "Alertmanager resource requests and limits"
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

variable "alertmanager_storage_enabled" {
  description = "Enable Alertmanager persistent storage"
  type        = bool
  default     = true
}

variable "alertmanager_storage_class" {
  description = "Alertmanager storage class"
  type        = string
  default     = "gp3-standard"
}

variable "alertmanager_storage_size" {
  description = "Alertmanager storage size"
  type        = string
  default     = "10Gi"
}

variable "alertmanager_node_selector" {
  description = "Alertmanager node selector"
  type        = map(string)
  default     = {}
}

variable "alertmanager_tolerations" {
  description = "Alertmanager tolerations"
  type        = list(any)
  default     = []
}

variable "alertmanager_affinity" {
  description = "Alertmanager affinity"
  type        = any
  default     = {}
}

variable "alertmanager_service_type" {
  description = "Alertmanager service type"
  type        = string
  default     = "ClusterIP"
}

variable "alertmanager_service_port" {
  description = "Alertmanager service port"
  type        = number
  default     = 9093
}

variable "alertmanager_service_annotations" {
  description = "Alertmanager service annotations"
  type        = map(string)
  default     = {}
}

variable "alertmanager_ingress" {
  description = "Alertmanager ingress configuration"
  type        = any
  default = {
    enabled = false
  }
}

variable "alertmanager_config_secret" {
  description = "Alertmanager configuration secret name"
  type        = string
  default     = ""
}

# Grafana Configuration
variable "enable_grafana" {
  description = "Enable Grafana"
  type        = bool
  default     = true
}

variable "grafana_image_repository" {
  description = "Grafana image repository"
  type        = string
  default     = "grafana/grafana"
}

variable "grafana_image_tag" {
  description = "Grafana image tag"
  type        = string
  default     = "10.2.3"
}

variable "grafana_replicas" {
  description = "Number of Grafana replicas"
  type        = number
  default     = 1
}

variable "grafana_resources" {
  description = "Grafana resource requests and limits"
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
      memory = "512Mi"
    }
    limits = {
      cpu    = "1000m"
      memory = "1Gi"
    }
  }
}

variable "grafana_persistence_enabled" {
  description = "Enable Grafana persistent storage"
  type        = bool
  default     = true
}

variable "grafana_storage_class" {
  description = "Grafana storage class"
  type        = string
  default     = "gp3-standard"
}

variable "grafana_persistence_size" {
  description = "Grafana persistence size"
  type        = string
  default     = "10Gi"
}

variable "grafana_node_selector" {
  description = "Grafana node selector"
  type        = map(string)
  default     = {}
}

variable "grafana_tolerations" {
  description = "Grafana tolerations"
  type        = list(any)
  default     = []
}

variable "grafana_affinity" {
  description = "Grafana affinity"
  type        = any
  default     = {}
}

variable "grafana_service_type" {
  description = "Grafana service type"
  type        = string
  default     = "ClusterIP"
}

variable "grafana_service_port" {
  description = "Grafana service port"
  type        = number
  default     = 80
}

variable "grafana_service_annotations" {
  description = "Grafana service annotations"
  type        = map(string)
  default     = {}
}

variable "grafana_ingress" {
  description = "Grafana ingress configuration"
  type        = any
  default = {
    enabled = false
  }
}

variable "grafana_admin_password" {
  description = "Grafana admin password"
  type        = string
  default     = "admin"
  sensitive   = true
}

variable "grafana_plugins" {
  description = "List of Grafana plugins to install"
  type        = list(string)
  default = [
    "grafana-piechart-panel",
    "grafana-worldmap-panel",
    "grafana-clock-panel",
    "briangann-gauge-panel",
    "natel-plotly-panel",
    "vonage-status-panel"
  ]
}

variable "grafana_dashboards" {
  description = "Grafana dashboards configuration"
  type        = any
  default     = {}
}

variable "grafana_additional_datasources" {
  description = "Additional datasources for Grafana"
  type        = list(any)
  default     = []
}

variable "grafana_extra_configmap_mounts" {
  description = "Extra ConfigMap mounts for Grafana"
  type        = list(any)
  default     = []
}

variable "grafana_extra_secret_mounts" {
  description = "Extra secret mounts for Grafana"
  type        = list(any)
  default     = []
}

# Node Exporter Configuration
variable "enable_node_exporter" {
  description = "Enable Node Exporter"
  type        = bool
  default     = true
}

variable "node_exporter_resources" {
  description = "Node Exporter resource requests and limits"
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
      cpu    = "200m"
      memory = "256Mi"
    }
  }
}

# Kube State Metrics Configuration
variable "enable_kube_state_metrics" {
  description = "Enable Kube State Metrics"
  type        = bool
  default     = true
}

variable "kube_state_metrics_resources" {
  description = "Kube State Metrics resource requests and limits"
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

# Default Rules
variable "enable_default_rules" {
  description = "Enable default Prometheus rules"
  type        = bool
  default     = true
}

# Jaeger Configuration
variable "enable_jaeger" {
  description = "Enable Jaeger distributed tracing"
  type        = bool
  default     = true
}

variable "jaeger_chart_version" {
  description = "Jaeger Helm chart version"
  type        = string
  default     = "0.71.11"
}

variable "jaeger_image_tag" {
  description = "Jaeger image tag"
  type        = string
  default     = "1.52.0"
}

variable "jaeger_storage_type" {
  description = "Jaeger storage type (memory, elasticsearch, cassandra)"
  type        = string
  default     = "elasticsearch"
  validation {
    condition     = contains(["memory", "elasticsearch", "cassandra"], var.jaeger_storage_type)
    error_message = "Jaeger storage type must be memory, elasticsearch, or cassandra."
  }
}

# Jaeger Elasticsearch Configuration
variable "jaeger_enable_elasticsearch" {
  description = "Enable Elasticsearch for Jaeger storage"
  type        = bool
  default     = true
}

variable "jaeger_deploy_elasticsearch" {
  description = "Deploy Elasticsearch with Jaeger"
  type        = bool
  default     = true
}

variable "jaeger_elasticsearch_host" {
  description = "Elasticsearch host for Jaeger"
  type        = string
  default     = "elasticsearch-master.monitoring.svc.cluster.local"
}

variable "jaeger_elasticsearch_port" {
  description = "Elasticsearch port for Jaeger"
  type        = number
  default     = 9200
}

variable "jaeger_elasticsearch_user" {
  description = "Elasticsearch user for Jaeger"
  type        = string
  default     = ""
}

variable "jaeger_elasticsearch_password" {
  description = "Elasticsearch password for Jaeger"
  type        = string
  default     = ""
  sensitive   = true
}

variable "elasticsearch_chart_version" {
  description = "Elasticsearch Helm chart version"
  type        = string
  default     = "8.5.1"
}

variable "jaeger_elasticsearch_replicas" {
  description = "Number of Elasticsearch replicas for Jaeger"
  type        = number
  default     = 3
}

variable "jaeger_elasticsearch_minimum_master_nodes" {
  description = "Minimum master nodes for Elasticsearch"
  type        = number
  default     = 2
}

variable "jaeger_elasticsearch_resources" {
  description = "Elasticsearch resource requests and limits for Jaeger"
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
      cpu    = "1000m"
      memory = "2Gi"
    }
    limits = {
      cpu    = "2000m"
      memory = "4Gi"
    }
  }
}

variable "jaeger_elasticsearch_persistence_enabled" {
  description = "Enable Elasticsearch persistence for Jaeger"
  type        = bool
  default     = true
}

variable "jaeger_elasticsearch_persistence_size" {
  description = "Elasticsearch persistence size for Jaeger"
  type        = string
  default     = "100Gi"
}

variable "jaeger_elasticsearch_storage_class" {
  description = "Elasticsearch storage class for Jaeger"
  type        = string
  default     = "gp3-fast"
}

variable "jaeger_elasticsearch_node_selector" {
  description = "Elasticsearch node selector for Jaeger"
  type        = map(string)
  default     = {}
}

variable "jaeger_elasticsearch_tolerations" {
  description = "Elasticsearch tolerations for Jaeger"
  type        = list(any)
  default     = []
}

variable "jaeger_elasticsearch_affinity" {
  description = "Elasticsearch affinity for Jaeger"
  type        = any
  default     = {}
}

# Jaeger Cassandra Configuration
variable "jaeger_enable_cassandra" {
  description = "Enable Cassandra for Jaeger storage"
  type        = bool
  default     = false
}

variable "jaeger_deploy_cassandra" {
  description = "Deploy Cassandra with Jaeger"
  type        = bool
  default     = false
}

variable "jaeger_cassandra_host" {
  description = "Cassandra host for Jaeger"
  type        = string
  default     = "cassandra.monitoring.svc.cluster.local"
}

variable "jaeger_cassandra_port" {
  description = "Cassandra port for Jaeger"
  type        = number
  default     = 9042
}

variable "jaeger_cassandra_keyspace" {
  description = "Cassandra keyspace for Jaeger"
  type        = string
  default     = "jaeger_v1_test"
}

variable "jaeger_cassandra_cluster_size" {
  description = "Cassandra cluster size for Jaeger"
  type        = number
  default     = 3
}

variable "jaeger_cassandra_seed_size" {
  description = "Cassandra seed size for Jaeger"
  type        = number
  default     = 1
}

variable "jaeger_cassandra_resources" {
  description = "Cassandra resource requests and limits for Jaeger"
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
      memory = "1Gi"
    }
    limits = {
      cpu    = "1000m"
      memory = "2Gi"
    }
  }
}

variable "jaeger_cassandra_persistence_enabled" {
  description = "Enable Cassandra persistence for Jaeger"
  type        = bool
  default     = true
}

variable "jaeger_cassandra_persistence_size" {
  description = "Cassandra persistence size for Jaeger"
  type        = string
  default     = "50Gi"
}

variable "jaeger_cassandra_node_selector" {
  description = "Cassandra node selector for Jaeger"
  type        = map(string)
  default     = {}
}

variable "jaeger_cassandra_tolerations" {
  description = "Cassandra tolerations for Jaeger"
  type        = list(any)
  default     = []
}

variable "jaeger_cassandra_affinity" {
  description = "Cassandra affinity for Jaeger"
  type        = any
  default     = {}
}

# Jaeger Collector Configuration
variable "jaeger_collector_image_repository" {
  description = "Jaeger collector image repository"
  type        = string
  default     = "jaegertracing/jaeger-collector"
}

variable "jaeger_collector_resources" {
  description = "Jaeger collector resource requests and limits"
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
      memory = "1Gi"
    }
    limits = {
      cpu    = "1000m"
      memory = "2Gi"
    }
  }
}

variable "jaeger_collector_service_type" {
  description = "Jaeger collector service type"
  type        = string
  default     = "ClusterIP"
}

variable "jaeger_collector_service_annotations" {
  description = "Jaeger collector service annotations"
  type        = map(string)
  default     = {}
}

variable "jaeger_collector_node_selector" {
  description = "Jaeger collector node selector"
  type        = map(string)
  default     = {}
}

variable "jaeger_collector_tolerations" {
  description = "Jaeger collector tolerations"
  type        = list(any)
  default     = []
}

variable "jaeger_collector_affinity" {
  description = "Jaeger collector affinity"
  type        = any
  default     = {}
}

variable "jaeger_collector_env_vars" {
  description = "Jaeger collector environment variables"
  type        = map(string)
  default     = {}
}

variable "jaeger_collector_extra_configmap_mounts" {
  description = "Jaeger collector extra ConfigMap mounts"
  type        = list(any)
  default     = []
}

variable "jaeger_collector_extra_secret_mounts" {
  description = "Jaeger collector extra secret mounts"
  type        = list(any)
  default     = []
}

# Jaeger Query Configuration
variable "jaeger_query_image_repository" {
  description = "Jaeger query image repository"
  type        = string
  default     = "jaegertracing/jaeger-query"
}

variable "jaeger_query_resources" {
  description = "Jaeger query resource requests and limits"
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
      memory = "512Mi"
    }
    limits = {
      cpu    = "500m"
      memory = "1Gi"
    }
  }
}

variable "jaeger_query_service_type" {
  description = "Jaeger query service type"
  type        = string
  default     = "ClusterIP"
}

variable "jaeger_query_service_annotations" {
  description = "Jaeger query service annotations"
  type        = map(string)
  default     = {}
}

variable "jaeger_query_ingress" {
  description = "Jaeger query ingress configuration"
  type        = any
  default = {
    enabled = false
  }
}

variable "jaeger_query_node_selector" {
  description = "Jaeger query node selector"
  type        = map(string)
  default     = {}
}

variable "jaeger_query_tolerations" {
  description = "Jaeger query tolerations"
  type        = list(any)
  default     = []
}

variable "jaeger_query_affinity" {
  description = "Jaeger query affinity"
  type        = any
  default     = {}
}

variable "jaeger_query_env_vars" {
  description = "Jaeger query environment variables"
  type        = map(string)
  default     = {}
}

variable "jaeger_query_extra_configmap_mounts" {
  description = "Jaeger query extra ConfigMap mounts"
  type        = list(any)
  default     = []
}

variable "jaeger_query_extra_secret_mounts" {
  description = "Jaeger query extra secret mounts"
  type        = list(any)
  default     = []
}

# Monitoring Integration
variable "enable_istio_monitoring" {
  description = "Enable Istio monitoring"
  type        = bool
  default     = true
}

variable "enable_kong_monitoring" {
  description = "Enable Kong monitoring"
  type        = bool
  default     = true
}

variable "kong_namespace" {
  description = "Kong namespace for monitoring"
  type        = string
  default     = "kong"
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
    Component   = "monitoring"
  }
}
