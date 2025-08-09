# Outputs for Istio Service Mesh Module

output "istio_system_namespace" {
  description = "Istio system namespace name"
  value       = kubernetes_namespace.istio_system.metadata[0].name
}

output "istio_ingress_namespace" {
  description = "Istio ingress gateway namespace name"
  value       = kubernetes_namespace.istio_ingress.metadata[0].name
}

output "istio_base_release_name" {
  description = "Istio base Helm release name"
  value       = helm_release.istio_base.name
}

output "istio_base_release_status" {
  description = "Istio base Helm release status"
  value       = helm_release.istio_base.status
}

output "istiod_release_name" {
  description = "Istiod Helm release name"
  value       = helm_release.istiod.name
}

output "istiod_release_status" {
  description = "Istiod Helm release status"
  value       = helm_release.istiod.status
}

output "istio_ingress_gateway_release_name" {
  description = "Istio ingress gateway Helm release name"
  value       = helm_release.istio_ingress_gateway.name
}

output "istio_ingress_gateway_release_status" {
  description = "Istio ingress gateway Helm release status"
  value       = helm_release.istio_ingress_gateway.status
}

output "istio_egress_gateway_release_name" {
  description = "Istio egress gateway Helm release name"
  value       = var.enable_egress_gateway ? helm_release.istio_egress_gateway[0].name : null
}

output "istio_egress_gateway_release_status" {
  description = "Istio egress gateway Helm release status"
  value       = var.enable_egress_gateway ? helm_release.istio_egress_gateway[0].status : null
}

output "istio_version" {
  description = "Installed Istio version"
  value       = var.istio_version
}

output "istio_revision" {
  description = "Istio revision"
  value       = var.istio_revision
}

output "mesh_id" {
  description = "Istio mesh ID"
  value       = var.mesh_id
}

output "network_name" {
  description = "Istio network name"
  value       = var.network_name
}

output "default_mtls_mode" {
  description = "Default mTLS mode"
  value       = var.default_mtls_mode
}

output "ingress_gateway_service_type" {
  description = "Ingress gateway service type"
  value       = var.ingress_gateway_service_type
}

output "ingress_gateway_ports" {
  description = "Ingress gateway ports configuration"
  value       = var.ingress_gateway_ports
}

# Kiali outputs
output "kiali_release_name" {
  description = "Kiali Helm release name"
  value       = var.enable_kiali ? helm_release.kiali[0].name : null
}

output "kiali_release_status" {
  description = "Kiali Helm release status"
  value       = var.enable_kiali ? helm_release.kiali[0].status : null
}

output "kiali_enabled" {
  description = "Whether Kiali is enabled"
  value       = var.enable_kiali
}

output "kiali_auth_strategy" {
  description = "Kiali authentication strategy"
  value       = var.kiali_auth_strategy
}

# Jaeger outputs
output "jaeger_release_name" {
  description = "Jaeger Helm release name"
  value       = var.enable_jaeger ? helm_release.jaeger[0].name : null
}

output "jaeger_release_status" {
  description = "Jaeger Helm release status"
  value       = var.enable_jaeger ? helm_release.jaeger[0].status : null
}

output "jaeger_enabled" {
  description = "Whether Jaeger is enabled"
  value       = var.enable_jaeger
}

output "jaeger_storage_type" {
  description = "Jaeger storage type"
  value       = var.jaeger_storage_type
}

output "jaeger_address" {
  description = "Jaeger collector address"
  value       = var.jaeger_address
}

# Gateway configuration outputs
output "gateway_servers" {
  description = "Gateway servers configuration"
  value       = var.gateway_servers
}

output "default_gateway_name" {
  description = "Default gateway name"
  value       = "default-gateway"
}

# Telemetry outputs
output "telemetry_v2_enabled" {
  description = "Whether telemetry v2 is enabled"
  value       = var.enable_telemetry_v2
}

output "prometheus_monitoring_enabled" {
  description = "Whether Prometheus monitoring is enabled"
  value       = var.enable_prometheus_monitoring
}

output "trace_sampling" {
  description = "Trace sampling percentage"
  value       = var.trace_sampling
}

# Resource configuration outputs
output "pilot_resources" {
  description = "Pilot resource configuration"
  value       = var.pilot_resources
}

output "proxy_resources" {
  description = "Proxy resource configuration"
  value       = var.proxy_resources
}

output "ingress_gateway_resources" {
  description = "Ingress gateway resource configuration"
  value       = var.ingress_gateway_resources
}

output "ingress_gateway_autoscaling" {
  description = "Ingress gateway autoscaling configuration"
  value       = var.ingress_gateway_autoscaling
}

# Control plane configuration outputs
output "control_plane_log_level" {
  description = "Control plane log level"
  value       = var.control_plane_log_level
}

output "proxy_log_level" {
  description = "Proxy log level"
  value       = var.proxy_log_level
}

output "access_log_file" {
  description = "Access log file path"
  value       = var.access_log_file
}

# Service URLs for integration
output "kiali_service_url" {
  description = "Kiali service URL"
  value       = var.enable_kiali ? "http://kiali.${kubernetes_namespace.istio_system.metadata[0].name}:20001" : null
}

output "jaeger_query_service_url" {
  description = "Jaeger query service URL"
  value       = var.enable_jaeger ? "http://jaeger-query.${kubernetes_namespace.istio_system.metadata[0].name}:16686" : null
}

output "jaeger_collector_service_url" {
  description = "Jaeger collector service URL"
  value       = var.enable_jaeger ? "http://jaeger-collector.${kubernetes_namespace.istio_system.metadata[0].name}:14268" : null
}

# Configuration for other modules
output "istio_config" {
  description = "Istio configuration for other modules"
  value = {
    version              = var.istio_version
    revision            = var.istio_revision
    mesh_id             = var.mesh_id
    network_name        = var.network_name
    system_namespace    = kubernetes_namespace.istio_system.metadata[0].name
    ingress_namespace   = kubernetes_namespace.istio_ingress.metadata[0].name
    mtls_mode          = var.default_mtls_mode
    telemetry_enabled  = var.enable_telemetry_v2
    tracing_enabled    = var.enable_jaeger
    monitoring_enabled = var.enable_prometheus_monitoring
  }
  sensitive = false
}
