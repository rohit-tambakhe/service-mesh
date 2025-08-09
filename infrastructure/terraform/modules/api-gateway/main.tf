# Kong API Gateway Terraform Module

terraform {
  required_version = ">= 1.0"
  required_providers {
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

# Kong namespace
resource "kubernetes_namespace" "kong" {
  metadata {
    name = var.kong_namespace
    labels = {
      "istio-injection" = var.enable_istio_injection ? "enabled" : "disabled"
      "name"           = var.kong_namespace
    }
  }
}

# Kong PostgreSQL database (if enabled)
resource "helm_release" "postgresql" {
  count = var.enable_database && var.database_type == "postgresql" ? 1 : 0

  name       = "kong-postgresql"
  repository = "https://charts.bitnami.com/bitnami"
  chart      = "postgresql"
  version    = var.postgresql_chart_version
  namespace  = kubernetes_namespace.kong.metadata[0].name

  values = [
    yamlencode({
      auth = {
        postgresPassword = var.postgresql_password
        username         = var.postgresql_username
        password         = var.postgresql_user_password
        database         = var.postgresql_database
      }
      primary = {
        persistence = {
          enabled = var.postgresql_persistence_enabled
          size    = var.postgresql_persistence_size
        }
        resources = var.postgresql_resources
      }
      metrics = {
        enabled = var.postgresql_metrics_enabled
        serviceMonitor = {
          enabled = var.postgresql_metrics_enabled
        }
      }
    })
  ]

  timeout = 600
}

# Kong Helm Chart
resource "helm_release" "kong" {
  name       = var.kong_release_name
  repository = "https://charts.konghq.com"
  chart      = "kong"
  version    = var.kong_chart_version
  namespace  = kubernetes_namespace.kong.metadata[0].name

  values = [
    yamlencode({
      # Kong deployment configuration
      deployment = {
        kong = {
          enabled = true
        }
        serviceAccount = {
          create = true
          name   = var.kong_service_account_name
          annotations = var.kong_service_account_annotations
        }
      }

      # Kong image configuration
      image = {
        repository = var.kong_image_repository
        tag        = var.kong_image_tag
        pullPolicy = var.kong_image_pull_policy
      }

      # Environment variables
      env = merge({
        # Database configuration
        database = var.enable_database ? var.database_type : "off"
        pg_host = var.enable_database && var.database_type == "postgresql" ? 
          "kong-postgresql.${kubernetes_namespace.kong.metadata[0].name}.svc.cluster.local" : ""
        pg_port     = var.enable_database && var.database_type == "postgresql" ? "5432" : ""
        pg_database = var.enable_database && var.database_type == "postgresql" ? var.postgresql_database : ""
        pg_user     = var.enable_database && var.database_type == "postgresql" ? var.postgresql_username : ""
        pg_password = var.enable_database && var.database_type == "postgresql" ? var.postgresql_user_password : ""

        # Kong configuration
        prefix              = "/kong_prefix/"
        log_level          = var.kong_log_level
        plugins            = join(",", var.kong_plugins)
        admin_access_log   = "/dev/stdout"
        admin_error_log    = "/dev/stderr"
        proxy_access_log   = "/dev/stdout"
        proxy_error_log    = "/dev/stderr"

        # Security
        nginx_worker_processes = "auto"
        trusted_ips           = join(",", var.kong_trusted_ips)
        real_ip_header        = var.kong_real_ip_header
        real_ip_recursive     = var.kong_real_ip_recursive ? "on" : "off"

        # Performance
        worker_connections    = var.kong_worker_connections
        worker_state_update_frequency = var.kong_worker_state_update_frequency

        # Clustering (for multi-instance deployments)
        cluster_listen = var.enable_clustering ? "0.0.0.0:8005" : "off"
        cluster_cert   = var.enable_clustering ? "/etc/secrets/kong-cluster-cert/tls.crt" : ""
        cluster_cert_key = var.enable_clustering ? "/etc/secrets/kong-cluster-cert/tls.key" : ""

        # Declarative configuration
        declarative_config = var.enable_declarative_config ? "/kong/declarative/kong.yml" : ""
      }, var.kong_env_vars)

      # Resource configuration
      resources = var.kong_resources

      # Autoscaling
      autoscaling = var.kong_autoscaling

      # Node selection
      nodeSelector = var.kong_node_selector
      tolerations  = var.kong_tolerations
      affinity     = var.kong_affinity

      # Pod configuration
      podAnnotations = var.kong_pod_annotations
      podSecurityContext = var.kong_pod_security_context
      securityContext = var.kong_security_context

      # Readiness and liveness probes
      readinessProbe = var.kong_readiness_probe
      livenessProbe  = var.kong_liveness_probe

      # Service configuration
      proxy = {
        enabled = true
        type    = var.kong_proxy_service_type
        annotations = var.kong_proxy_service_annotations
        loadBalancerIP = var.kong_proxy_load_balancer_ip
        externalTrafficPolicy = var.kong_proxy_external_traffic_policy
        http = {
          enabled      = var.kong_proxy_http_enabled
          servicePort  = var.kong_proxy_http_port
          containerPort = 8000
        }
        tls = {
          enabled      = var.kong_proxy_https_enabled
          servicePort  = var.kong_proxy_https_port
          containerPort = 8443
        }
        stream = var.kong_proxy_stream_ports
      }

      admin = {
        enabled = var.kong_admin_enabled
        type    = var.kong_admin_service_type
        annotations = var.kong_admin_service_annotations
        http = {
          enabled      = true
          servicePort  = var.kong_admin_http_port
          containerPort = 8001
        }
        tls = {
          enabled      = var.kong_admin_https_enabled
          servicePort  = var.kong_admin_https_port
          containerPort = 8444
        }
        ingress = var.kong_admin_ingress
      }

      # Manager (Kong Manager UI)
      manager = {
        enabled = var.kong_manager_enabled
        type    = var.kong_manager_service_type
        annotations = var.kong_manager_service_annotations
        http = {
          enabled      = true
          servicePort  = var.kong_manager_http_port
          containerPort = 8002
        }
        tls = {
          enabled      = var.kong_manager_https_enabled
          servicePort  = var.kong_manager_https_port
          containerPort = 8445
        }
        ingress = var.kong_manager_ingress
      }

      # Portal (Kong Developer Portal)
      portal = {
        enabled = var.kong_portal_enabled
        type    = var.kong_portal_service_type
        annotations = var.kong_portal_service_annotations
        http = {
          enabled      = true
          servicePort  = var.kong_portal_http_port
          containerPort = 8003
        }
        tls = {
          enabled      = var.kong_portal_https_enabled
          servicePort  = var.kong_portal_https_port
          containerPort = 8446
        }
        ingress = var.kong_portal_ingress
      }

      # Portal API
      portalapi = {
        enabled = var.kong_portal_api_enabled
        type    = var.kong_portal_api_service_type
        annotations = var.kong_portal_api_service_annotations
        http = {
          enabled      = true
          servicePort  = var.kong_portal_api_http_port
          containerPort = 8004
        }
        tls = {
          enabled      = var.kong_portal_api_https_enabled
          servicePort  = var.kong_portal_api_https_port
          containerPort = 8447
        }
        ingress = var.kong_portal_api_ingress
      }

      # Enterprise features
      enterprise = {
        enabled = var.kong_enterprise_enabled
        license_secret = var.kong_enterprise_enabled ? var.kong_license_secret : ""
        vitals = {
          enabled = var.kong_enterprise_enabled && var.kong_vitals_enabled
        }
        portal = {
          enabled = var.kong_enterprise_enabled && var.kong_portal_enabled
        }
        rbac = {
          enabled = var.kong_enterprise_enabled && var.kong_rbac_enabled
        }
      }

      # Migrations
      migrations = {
        preUpgrade = var.enable_database
        postUpgrade = var.enable_database
        resources = var.kong_migration_resources
      }

      # Secrets
      secretVolumes = var.kong_secret_volumes

      # Custom volumes
      extraVolumes = var.kong_extra_volumes
      extraVolumeMounts = var.kong_extra_volume_mounts

      # Init containers
      waitImage = {
        enabled = var.enable_database
        repository = var.kong_wait_image_repository
        tag = var.kong_wait_image_tag
      }
    })
  ]

  timeout = 600

  depends_on = [
    kubernetes_namespace.kong,
    helm_release.postgresql
  ]
}

# Kong Ingress Controller
resource "helm_release" "kong_ingress_controller" {
  count = var.enable_ingress_controller ? 1 : 0

  name       = "kong-ingress-controller"
  repository = "https://charts.konghq.com"
  chart      = "kong"
  version    = var.kong_chart_version
  namespace  = kubernetes_namespace.kong.metadata[0].name

  values = [
    yamlencode({
      # Disable Kong proxy (only run controller)
      deployment = {
        kong = {
          enabled = false
        }
      }

      # Enable ingress controller
      ingressController = {
        enabled = true
        image = {
          repository = var.kong_ingress_controller_image_repository
          tag        = var.kong_ingress_controller_image_tag
        }
        resources = var.kong_ingress_controller_resources
        env = {
          kong_admin_url = "http://${var.kong_release_name}-kong-admin.${kubernetes_namespace.kong.metadata[0].name}.svc.cluster.local:${var.kong_admin_http_port}"
          kong_admin_tls_skip_verify = "true"
          publish_service = "${kubernetes_namespace.kong.metadata[0].name}/${var.kong_release_name}-kong-proxy"
          kong_workspace = var.kong_workspace
        }
        admissionWebhook = var.kong_admission_webhook
        ingressClass = var.kong_ingress_class
        rbac = {
          create = true
        }
        serviceAccount = {
          create = true
          name   = "kong-ingress-controller"
          annotations = var.kong_ingress_controller_service_account_annotations
        }
      }
    })
  ]

  timeout = 300

  depends_on = [helm_release.kong]
}

# Kong Enterprise License Secret
resource "kubernetes_secret" "kong_enterprise_license" {
  count = var.kong_enterprise_enabled && var.kong_license_data != "" ? 1 : 0

  metadata {
    name      = var.kong_license_secret
    namespace = kubernetes_namespace.kong.metadata[0].name
  }

  data = {
    license = var.kong_license_data
  }

  type = "Opaque"
}

# Kong TLS Certificates
resource "kubernetes_secret" "kong_cluster_cert" {
  count = var.enable_clustering && var.kong_cluster_cert_data != "" && var.kong_cluster_key_data != "" ? 1 : 0

  metadata {
    name      = "kong-cluster-cert"
    namespace = kubernetes_namespace.kong.metadata[0].name
  }

  data = {
    "tls.crt" = var.kong_cluster_cert_data
    "tls.key" = var.kong_cluster_key_data
  }

  type = "kubernetes.io/tls"
}

# Kong Bootstrap Configuration (for declarative mode)
resource "kubernetes_config_map" "kong_declarative_config" {
  count = var.enable_declarative_config && var.kong_declarative_config != "" ? 1 : 0

  metadata {
    name      = "kong-declarative-config"
    namespace = kubernetes_namespace.kong.metadata[0].name
  }

  data = {
    "kong.yml" = var.kong_declarative_config
  }
}

# Service Monitor for Prometheus
resource "kubectl_manifest" "kong_service_monitor" {
  count = var.enable_prometheus_monitoring ? 1 : 0

  yaml_body = yamlencode({
    apiVersion = "monitoring.coreos.com/v1"
    kind       = "ServiceMonitor"
    metadata = {
      name      = "kong"
      namespace = kubernetes_namespace.kong.metadata[0].name
      labels = {
        app = "kong"
      }
    }
    spec = {
      selector = {
        matchLabels = {
          app = "kong"
        }
      }
      endpoints = [
        {
          port     = "kong-admin"
          interval = "30s"
          path     = "/metrics"
        }
      ]
    }
  })

  depends_on = [helm_release.kong]
}

# Network Policies (if enabled)
resource "kubernetes_network_policy" "kong_network_policy" {
  count = var.enable_network_policies ? 1 : 0

  metadata {
    name      = "kong-network-policy"
    namespace = kubernetes_namespace.kong.metadata[0].name
  }

  spec {
    pod_selector {
      match_labels = {
        app = "kong"
      }
    }

    policy_types = ["Ingress", "Egress"]

    ingress {
      from {
        namespace_selector {
          match_labels = {
            name = "istio-ingress"
          }
        }
      }
      from {
        namespace_selector {
          match_labels = {
            name = "monitoring"
          }
        }
      }
      ports {
        protocol = "TCP"
        port     = "8000"  # Proxy port
      }
      ports {
        protocol = "TCP"
        port     = "8001"  # Admin port
      }
      ports {
        protocol = "TCP"
        port     = "8443"  # Proxy SSL port
      }
    }

    egress {
      to {
        namespace_selector {}
      }
      ports {
        protocol = "TCP"
        port     = "53"    # DNS
      }
      ports {
        protocol = "UDP"
        port     = "53"    # DNS
      }
      ports {
        protocol = "TCP"
        port     = "443"   # HTTPS
      }
      ports {
        protocol = "TCP"
        port     = "80"    # HTTP
      }
    }

    # Allow communication with PostgreSQL
    dynamic "egress" {
      for_each = var.enable_database && var.database_type == "postgresql" ? [1] : []
      content {
        to {
          pod_selector {
            match_labels = {
              app = "postgresql"
            }
          }
        }
        ports {
          protocol = "TCP"
          port     = "5432"
        }
      }
    }
  }
}
