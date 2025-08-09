# Outputs for Monitoring Stack Module

output "monitoring_namespace" {
  description = "Monitoring namespace name"
  value       = kubernetes_namespace.monitoring.metadata[0].name
}

# Prometheus Operator outputs
output "prometheus_operator_release_name" {
  description = "Prometheus Operator Helm release name"
  value       = var.enable_prometheus_operator ? helm_release.prometheus_operator[0].name : null
}

output "prometheus_operator_release_status" {
  description = "Prometheus Operator Helm release status"
  value       = var.enable_prometheus_operator ? helm_release.prometheus_operator[0].status : null
}

output "prometheus_operator_enabled" {
  description = "Whether Prometheus Operator is enabled"
  value       = var.enable_prometheus_operator
}

# Prometheus outputs
output "prometheus_enabled" {
  description = "Whether Prometheus is enabled"
  value       = var.enable_prometheus
}

output "prometheus_service_name" {
  description = "Prometheus service name"
  value       = var.enable_prometheus ? "prometheus-operator-kube-p-prometheus" : null
}

output "prometheus_service_url" {
  description = "Prometheus service URL"
  value       = var.enable_prometheus ? "http://prometheus-operator-kube-p-prometheus.${kubernetes_namespace.monitoring.metadata[0].name}.svc.cluster.local:${var.prometheus_service_port}" : null
}

output "prometheus_external_url" {
  description = "Prometheus external URL (if ingress enabled)"
  value       = var.enable_prometheus && var.prometheus_ingress.enabled ? var.prometheus_ingress.hosts[0] : null
}

output "prometheus_retention" {
  description = "Prometheus data retention period"
  value       = var.prometheus_retention
}

output "prometheus_storage_size" {
  description = "Prometheus storage size"
  value       = var.prometheus_storage_size
}

# Alertmanager outputs
output "alertmanager_enabled" {
  description = "Whether Alertmanager is enabled"
  value       = var.enable_alertmanager
}

output "alertmanager_service_name" {
  description = "Alertmanager service name"
  value       = var.enable_alertmanager ? "prometheus-operator-kube-p-alertmanager" : null
}

output "alertmanager_service_url" {
  description = "Alertmanager service URL"
  value       = var.enable_alertmanager ? "http://prometheus-operator-kube-p-alertmanager.${kubernetes_namespace.monitoring.metadata[0].name}.svc.cluster.local:${var.alertmanager_service_port}" : null
}

output "alertmanager_external_url" {
  description = "Alertmanager external URL (if ingress enabled)"
  value       = var.enable_alertmanager && var.alertmanager_ingress.enabled ? var.alertmanager_ingress.hosts[0] : null
}

# Grafana outputs
output "grafana_enabled" {
  description = "Whether Grafana is enabled"
  value       = var.enable_grafana
}

output "grafana_service_name" {
  description = "Grafana service name"
  value       = var.enable_grafana ? "prometheus-operator-grafana" : null
}

output "grafana_service_url" {
  description = "Grafana service URL"
  value       = var.enable_grafana ? "http://prometheus-operator-grafana.${kubernetes_namespace.monitoring.metadata[0].name}.svc.cluster.local:${var.grafana_service_port}" : null
}

output "grafana_external_url" {
  description = "Grafana external URL (if ingress enabled)"
  value       = var.enable_grafana && var.grafana_ingress.enabled ? var.grafana_ingress.hosts[0] : null
}

output "grafana_admin_user" {
  description = "Grafana admin username"
  value       = "admin"
}

output "grafana_admin_password" {
  description = "Grafana admin password"
  value       = var.grafana_admin_password
  sensitive   = true
}

# Jaeger outputs
output "jaeger_enabled" {
  description = "Whether Jaeger is enabled"
  value       = var.enable_jaeger
}

output "jaeger_release_name" {
  description = "Jaeger Helm release name"
  value       = var.enable_jaeger ? helm_release.jaeger[0].name : null
}

output "jaeger_release_status" {
  description = "Jaeger Helm release status"
  value       = var.enable_jaeger ? helm_release.jaeger[0].status : null
}

output "jaeger_collector_service_name" {
  description = "Jaeger collector service name"
  value       = var.enable_jaeger ? "jaeger-collector" : null
}

output "jaeger_collector_service_url" {
  description = "Jaeger collector service URL"
  value       = var.enable_jaeger ? "http://jaeger-collector.${kubernetes_namespace.monitoring.metadata[0].name}.svc.cluster.local:14268" : null
}

output "jaeger_query_service_name" {
  description = "Jaeger query service name"
  value       = var.enable_jaeger ? "jaeger-query" : null
}

output "jaeger_query_service_url" {
  description = "Jaeger query service URL"
  value       = var.enable_jaeger ? "http://jaeger-query.${kubernetes_namespace.monitoring.metadata[0].name}.svc.cluster.local:16686" : null
}

output "jaeger_external_url" {
  description = "Jaeger external URL (if ingress enabled)"
  value       = var.enable_jaeger && var.jaeger_query_ingress.enabled ? var.jaeger_query_ingress.hosts[0] : null
}

output "jaeger_storage_type" {
  description = "Jaeger storage type"
  value       = var.jaeger_storage_type
}

# Elasticsearch outputs (for Jaeger)
output "elasticsearch_enabled" {
  description = "Whether Elasticsearch is enabled for Jaeger"
  value       = var.enable_jaeger && var.jaeger_enable_elasticsearch && var.jaeger_deploy_elasticsearch
}

output "elasticsearch_release_name" {
  description = "Elasticsearch Helm release name"
  value       = var.enable_jaeger && var.jaeger_enable_elasticsearch && var.jaeger_deploy_elasticsearch ? helm_release.elasticsearch[0].name : null
}

output "elasticsearch_release_status" {
  description = "Elasticsearch Helm release status"
  value       = var.enable_jaeger && var.jaeger_enable_elasticsearch && var.jaeger_deploy_elasticsearch ? helm_release.elasticsearch[0].status : null
}

output "elasticsearch_service_name" {
  description = "Elasticsearch service name"
  value       = var.enable_jaeger && var.jaeger_enable_elasticsearch && var.jaeger_deploy_elasticsearch ? "elasticsearch-master" : null
}

output "elasticsearch_service_url" {
  description = "Elasticsearch service URL"
  value       = var.enable_jaeger && var.jaeger_enable_elasticsearch && var.jaeger_deploy_elasticsearch ? "http://elasticsearch-master.${kubernetes_namespace.monitoring.metadata[0].name}.svc.cluster.local:9200" : null
}

# Node Exporter outputs
output "node_exporter_enabled" {
  description = "Whether Node Exporter is enabled"
  value       = var.enable_node_exporter
}

# Kube State Metrics outputs
output "kube_state_metrics_enabled" {
  description = "Whether Kube State Metrics is enabled"
  value       = var.enable_kube_state_metrics
}

# Service Monitor outputs
output "istio_monitoring_enabled" {
  description = "Whether Istio monitoring is enabled"
  value       = var.enable_istio_monitoring
}

output "kong_monitoring_enabled" {
  description = "Whether Kong monitoring is enabled"
  value       = var.enable_kong_monitoring
}

# Network policies
output "network_policies_enabled" {
  description = "Whether network policies are enabled"
  value       = var.enable_network_policies
}

# Configuration for other modules
output "monitoring_config" {
  description = "Monitoring configuration for other modules"
  value = {
    namespace                    = kubernetes_namespace.monitoring.metadata[0].name
    prometheus_enabled          = var.enable_prometheus
    prometheus_url              = var.enable_prometheus ? "http://prometheus-operator-kube-p-prometheus.${kubernetes_namespace.monitoring.metadata[0].name}.svc.cluster.local:${var.prometheus_service_port}" : null
    grafana_enabled             = var.enable_grafana
    grafana_url                 = var.enable_grafana ? "http://prometheus-operator-grafana.${kubernetes_namespace.monitoring.metadata[0].name}.svc.cluster.local:${var.grafana_service_port}" : null
    alertmanager_enabled        = var.enable_alertmanager
    alertmanager_url            = var.enable_alertmanager ? "http://prometheus-operator-kube-p-alertmanager.${kubernetes_namespace.monitoring.metadata[0].name}.svc.cluster.local:${var.alertmanager_service_port}" : null
    jaeger_enabled              = var.enable_jaeger
    jaeger_collector_url        = var.enable_jaeger ? "http://jaeger-collector.${kubernetes_namespace.monitoring.metadata[0].name}.svc.cluster.local:14268" : null
    jaeger_query_url            = var.enable_jaeger ? "http://jaeger-query.${kubernetes_namespace.monitoring.metadata[0].name}.svc.cluster.local:16686" : null
    elasticsearch_enabled       = var.enable_jaeger && var.jaeger_enable_elasticsearch && var.jaeger_deploy_elasticsearch
    elasticsearch_url           = var.enable_jaeger && var.jaeger_enable_elasticsearch && var.jaeger_deploy_elasticsearch ? "http://elasticsearch-master.${kubernetes_namespace.monitoring.metadata[0].name}.svc.cluster.local:9200" : null
  }
  sensitive = false
}

# Datasource configurations for integrations
output "prometheus_datasource_config" {
  description = "Prometheus datasource configuration"
  value = var.enable_prometheus ? {
    name      = "Prometheus"
    type      = "prometheus"
    url       = "http://prometheus-operator-kube-p-prometheus.${kubernetes_namespace.monitoring.metadata[0].name}.svc.cluster.local:${var.prometheus_service_port}"
    access    = "proxy"
    isDefault = true
  } : null
}

output "jaeger_datasource_config" {
  description = "Jaeger datasource configuration"
  value = var.enable_jaeger ? {
    name   = "Jaeger"
    type   = "jaeger"
    url    = "http://jaeger-query.${kubernetes_namespace.monitoring.metadata[0].name}.svc.cluster.local:16686"
    access = "proxy"
  } : null
}

# Resource configurations
output "prometheus_resources" {
  description = "Prometheus resource configuration"
  value       = var.prometheus_resources
}

output "grafana_resources" {
  description = "Grafana resource configuration"
  value       = var.grafana_resources
}

output "jaeger_collector_resources" {
  description = "Jaeger collector resource configuration"
  value       = var.jaeger_collector_resources
}

output "jaeger_query_resources" {
  description = "Jaeger query resource configuration"
  value       = var.jaeger_query_resources
}

# Storage configurations
output "prometheus_storage_config" {
  description = "Prometheus storage configuration"
  value = {
    enabled      = var.prometheus_storage_enabled
    size         = var.prometheus_storage_size
    storageClass = var.prometheus_storage_class
  }
}

output "grafana_storage_config" {
  description = "Grafana storage configuration"
  value = {
    enabled      = var.grafana_persistence_enabled
    size         = var.grafana_persistence_size
    storageClass = var.grafana_storage_class
  }
}

output "elasticsearch_storage_config" {
  description = "Elasticsearch storage configuration"
  value = var.enable_jaeger && var.jaeger_enable_elasticsearch ? {
    enabled      = var.jaeger_elasticsearch_persistence_enabled
    size         = var.jaeger_elasticsearch_persistence_size
    storageClass = var.jaeger_elasticsearch_storage_class
  } : null
}
