# Outputs for Kong API Gateway Module

output "kong_namespace" {
  description = "Kong namespace name"
  value       = kubernetes_namespace.kong.metadata[0].name
}

output "kong_release_name" {
  description = "Kong Helm release name"
  value       = helm_release.kong.name
}

output "kong_release_status" {
  description = "Kong Helm release status"
  value       = helm_release.kong.status
}

output "kong_chart_version" {
  description = "Kong Helm chart version"
  value       = var.kong_chart_version
}

# PostgreSQL outputs
output "postgresql_release_name" {
  description = "PostgreSQL Helm release name"
  value       = var.enable_database && var.database_type == "postgresql" ? helm_release.postgresql[0].name : null
}

output "postgresql_release_status" {
  description = "PostgreSQL Helm release status"
  value       = var.enable_database && var.database_type == "postgresql" ? helm_release.postgresql[0].status : null
}

output "postgresql_enabled" {
  description = "Whether PostgreSQL is enabled"
  value       = var.enable_database && var.database_type == "postgresql"
}

# Kong Ingress Controller outputs
output "kong_ingress_controller_release_name" {
  description = "Kong Ingress Controller Helm release name"
  value       = var.enable_ingress_controller ? helm_release.kong_ingress_controller[0].name : null
}

output "kong_ingress_controller_release_status" {
  description = "Kong Ingress Controller Helm release status"
  value       = var.enable_ingress_controller ? helm_release.kong_ingress_controller[0].status : null
}

output "kong_ingress_controller_enabled" {
  description = "Whether Kong Ingress Controller is enabled"
  value       = var.enable_ingress_controller
}

output "kong_ingress_class" {
  description = "Kong ingress class name"
  value       = var.kong_ingress_class
}

# Service endpoints
output "kong_proxy_service_name" {
  description = "Kong proxy service name"
  value       = "${var.kong_release_name}-kong-proxy"
}

output "kong_admin_service_name" {
  description = "Kong admin service name"
  value       = "${var.kong_release_name}-kong-admin"
}

output "kong_manager_service_name" {
  description = "Kong Manager service name"
  value       = var.kong_manager_enabled ? "${var.kong_release_name}-kong-manager" : null
}

output "kong_portal_service_name" {
  description = "Kong Portal service name"
  value       = var.kong_portal_enabled ? "${var.kong_release_name}-kong-portal" : null
}

output "kong_portal_api_service_name" {
  description = "Kong Portal API service name"
  value       = var.kong_portal_api_enabled ? "${var.kong_release_name}-kong-portalapi" : null
}

# Service URLs
output "kong_proxy_url" {
  description = "Kong proxy service URL"
  value       = "http://${var.kong_release_name}-kong-proxy.${kubernetes_namespace.kong.metadata[0].name}.svc.cluster.local"
}

output "kong_proxy_https_url" {
  description = "Kong proxy HTTPS service URL"
  value       = var.kong_proxy_https_enabled ? "https://${var.kong_release_name}-kong-proxy.${kubernetes_namespace.kong.metadata[0].name}.svc.cluster.local:${var.kong_proxy_https_port}" : null
}

output "kong_admin_url" {
  description = "Kong admin service URL"
  value       = var.kong_admin_enabled ? "http://${var.kong_release_name}-kong-admin.${kubernetes_namespace.kong.metadata[0].name}.svc.cluster.local:${var.kong_admin_http_port}" : null
}

output "kong_admin_https_url" {
  description = "Kong admin HTTPS service URL"
  value       = var.kong_admin_enabled && var.kong_admin_https_enabled ? "https://${var.kong_release_name}-kong-admin.${kubernetes_namespace.kong.metadata[0].name}.svc.cluster.local:${var.kong_admin_https_port}" : null
}

output "kong_manager_url" {
  description = "Kong Manager service URL"
  value       = var.kong_manager_enabled ? "http://${var.kong_release_name}-kong-manager.${kubernetes_namespace.kong.metadata[0].name}.svc.cluster.local:${var.kong_manager_http_port}" : null
}

output "kong_portal_url" {
  description = "Kong Portal service URL"
  value       = var.kong_portal_enabled ? "http://${var.kong_release_name}-kong-portal.${kubernetes_namespace.kong.metadata[0].name}.svc.cluster.local:${var.kong_portal_http_port}" : null
}

output "kong_portal_api_url" {
  description = "Kong Portal API service URL"
  value       = var.kong_portal_api_enabled ? "http://${var.kong_release_name}-kong-portalapi.${kubernetes_namespace.kong.metadata[0].name}.svc.cluster.local:${var.kong_portal_api_http_port}" : null
}

# Configuration outputs
output "kong_image" {
  description = "Kong image"
  value       = "${var.kong_image_repository}:${var.kong_image_tag}"
}

output "kong_plugins" {
  description = "Kong plugins enabled"
  value       = var.kong_plugins
}

output "kong_log_level" {
  description = "Kong log level"
  value       = var.kong_log_level
}

output "database_enabled" {
  description = "Whether database is enabled"
  value       = var.enable_database
}

output "database_type" {
  description = "Database type"
  value       = var.database_type
}

output "declarative_config_enabled" {
  description = "Whether declarative configuration is enabled"
  value       = var.enable_declarative_config
}

output "clustering_enabled" {
  description = "Whether clustering is enabled"
  value       = var.enable_clustering
}

# Enterprise features
output "kong_enterprise_enabled" {
  description = "Whether Kong Enterprise is enabled"
  value       = var.kong_enterprise_enabled
}

output "kong_vitals_enabled" {
  description = "Whether Kong Vitals is enabled"
  value       = var.kong_enterprise_enabled && var.kong_vitals_enabled
}

output "kong_rbac_enabled" {
  description = "Whether Kong RBAC is enabled"
  value       = var.kong_enterprise_enabled && var.kong_rbac_enabled
}

output "kong_portal_enabled" {
  description = "Whether Kong Portal is enabled"
  value       = var.kong_portal_enabled
}

output "kong_manager_enabled" {
  description = "Whether Kong Manager is enabled"
  value       = var.kong_manager_enabled
}

# Service configuration
output "kong_proxy_service_type" {
  description = "Kong proxy service type"
  value       = var.kong_proxy_service_type
}

output "kong_proxy_http_port" {
  description = "Kong proxy HTTP port"
  value       = var.kong_proxy_http_port
}

output "kong_proxy_https_port" {
  description = "Kong proxy HTTPS port"
  value       = var.kong_proxy_https_port
}

output "kong_admin_http_port" {
  description = "Kong admin HTTP port"
  value       = var.kong_admin_http_port
}

output "kong_admin_https_port" {
  description = "Kong admin HTTPS port"
  value       = var.kong_admin_https_port
}

# Resource configuration
output "kong_resources" {
  description = "Kong resource configuration"
  value       = var.kong_resources
}

output "kong_autoscaling" {
  description = "Kong autoscaling configuration"
  value       = var.kong_autoscaling
}

output "postgresql_resources" {
  description = "PostgreSQL resource configuration"
  value       = var.postgresql_resources
}

# Monitoring
output "prometheus_monitoring_enabled" {
  description = "Whether Prometheus monitoring is enabled"
  value       = var.enable_prometheus_monitoring
}

output "postgresql_metrics_enabled" {
  description = "Whether PostgreSQL metrics are enabled"
  value       = var.postgresql_metrics_enabled
}

# Network policies
output "network_policies_enabled" {
  description = "Whether network policies are enabled"
  value       = var.enable_network_policies
}

# Istio integration
output "istio_injection_enabled" {
  description = "Whether Istio injection is enabled"
  value       = var.enable_istio_injection
}

# Secrets
output "kong_license_secret_name" {
  description = "Kong license secret name"
  value       = var.kong_enterprise_enabled ? var.kong_license_secret : null
}

output "kong_cluster_cert_secret_name" {
  description = "Kong cluster certificate secret name"
  value       = var.enable_clustering ? "kong-cluster-cert" : null
}

output "kong_declarative_config_name" {
  description = "Kong declarative configuration ConfigMap name"
  value       = var.enable_declarative_config ? "kong-declarative-config" : null
}

# Kong configuration for other modules
output "kong_config" {
  description = "Kong configuration for other modules"
  value = {
    namespace                = kubernetes_namespace.kong.metadata[0].name
    release_name            = var.kong_release_name
    proxy_service_name      = "${var.kong_release_name}-kong-proxy"
    admin_service_name      = "${var.kong_release_name}-kong-admin"
    proxy_url              = "http://${var.kong_release_name}-kong-proxy.${kubernetes_namespace.kong.metadata[0].name}.svc.cluster.local"
    admin_url              = var.kong_admin_enabled ? "http://${var.kong_release_name}-kong-admin.${kubernetes_namespace.kong.metadata[0].name}.svc.cluster.local:${var.kong_admin_http_port}" : null
    ingress_class          = var.kong_ingress_class
    enterprise_enabled     = var.kong_enterprise_enabled
    database_enabled       = var.enable_database
    ingress_controller_enabled = var.enable_ingress_controller
  }
  sensitive = false
}
