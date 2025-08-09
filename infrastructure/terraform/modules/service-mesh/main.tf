# Istio Service Mesh Terraform Module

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

# Istio system namespace
resource "kubernetes_namespace" "istio_system" {
  metadata {
    name = "istio-system"
    labels = {
      "istio-injection" = "disabled"
      "name"           = "istio-system"
    }
  }
}

# Istio Base Chart (CRDs and base components)
resource "helm_release" "istio_base" {
  name       = "istio-base"
  repository = "https://istio-release.storage.googleapis.com/charts"
  chart      = "base"
  version    = var.istio_version
  namespace  = kubernetes_namespace.istio_system.metadata[0].name

  values = [
    yamlencode({
      defaultRevision = var.istio_revision
      base = {
        enableCRDTemplating = var.enable_crd_templating
        validationURL       = ""
      }
      pilot = {
        env = {
          EXTERNAL_ISTIOD = false
        }
      }
    })
  ]

  timeout = 300

  depends_on = [kubernetes_namespace.istio_system]
}

# Istio Discovery (istiod) - Control Plane
resource "helm_release" "istiod" {
  name       = "istiod"
  repository = "https://istio-release.storage.googleapis.com/charts"
  chart      = "istiod"
  version    = var.istio_version
  namespace  = kubernetes_namespace.istio_system.metadata[0].name

  values = [
    yamlencode({
      revision = var.istio_revision
      global = {
        meshID      = var.mesh_id
        network     = var.network_name
        hub         = var.istio_hub
        tag         = var.istio_tag
        proxy = {
          resources = var.proxy_resources
          logLevel  = var.proxy_log_level
        }
        logging = {
          level = var.control_plane_log_level
        }
        tracer = {
          zipkin = {
            address = var.jaeger_address
          }
        }
      }
      pilot = {
        env = {
          PILOT_TRACE_SAMPLING     = var.trace_sampling
          PILOT_ENABLE_WORKLOAD_ENTRY_AUTOREGISTRATION = var.enable_workload_entry_autoregistration
          PILOT_ENABLE_CROSS_CLUSTER_WORKLOAD_ENTRY    = var.enable_cross_cluster_workload_entry
          PILOT_SKIP_VALIDATE_TRUST_DOMAIN            = var.skip_validate_trust_domain
        }
        resources = var.pilot_resources
        traceSampling = var.trace_sampling
      }
      telemetry = {
        v2 = {
          enabled = var.enable_telemetry_v2
          prometheus = {
            configOverride = {
              metric_relabeling_configs = [
                {
                  source_labels = ["__name__"]
                  regex         = "istio_.*"
                  target_label  = "__tmp_istio_metric"
                }
              ]
            }
          }
        }
      }
      meshConfig = {
        accessLogFile = var.access_log_file
        defaultConfig = {
          gatewayTopology = {
            numTrustedProxies = var.num_trusted_proxies
          }
          proxyStatsMatcher = {
            inclusionRegexps = var.proxy_stats_inclusion_regexps
            exclusionRegexps = var.proxy_stats_exclusion_regexps
          }
        }
        extensionProviders = var.extension_providers
        defaultProviders = {
          metrics    = ["prometheus"]
          tracing    = ["jaeger"]
          accessLogging = ["envoy"]
        }
      }
    })
  ]

  timeout = 600

  depends_on = [helm_release.istio_base]
}

# Istio Ingress Gateway
resource "kubernetes_namespace" "istio_ingress" {
  metadata {
    name = var.ingress_gateway_namespace
    labels = {
      "istio-injection" = "enabled"
      "name"           = var.ingress_gateway_namespace
    }
  }
}

resource "helm_release" "istio_ingress_gateway" {
  name       = "istio-ingress"
  repository = "https://istio-release.storage.googleapis.com/charts"
  chart      = "gateway"
  version    = var.istio_version
  namespace  = kubernetes_namespace.istio_ingress.metadata[0].name

  values = [
    yamlencode({
      revision = var.istio_revision
      service = {
        type = var.ingress_gateway_service_type
        ports = var.ingress_gateway_ports
        annotations = var.ingress_gateway_service_annotations
        loadBalancerIP = var.ingress_gateway_load_balancer_ip
        externalTrafficPolicy = var.ingress_gateway_external_traffic_policy
      }
      resources = var.ingress_gateway_resources
      autoscaling = var.ingress_gateway_autoscaling
      nodeSelector = var.ingress_gateway_node_selector
      tolerations = var.ingress_gateway_tolerations
      affinity = var.ingress_gateway_affinity
      podAnnotations = var.ingress_gateway_pod_annotations
      securityContext = var.ingress_gateway_security_context
      serviceAccount = {
        create = true
        name   = "istio-ingress-gateway"
        annotations = var.ingress_gateway_service_account_annotations
      }
    })
  ]

  timeout = 300

  depends_on = [helm_release.istiod]
}

# Istio Egress Gateway (optional)
resource "helm_release" "istio_egress_gateway" {
  count = var.enable_egress_gateway ? 1 : 0

  name       = "istio-egress"
  repository = "https://istio-release.storage.googleapis.com/charts"
  chart      = "gateway"
  version    = var.istio_version
  namespace  = kubernetes_namespace.istio_ingress.metadata[0].name

  values = [
    yamlencode({
      revision = var.istio_revision
      service = {
        type = "ClusterIP"
        ports = [
          {
            port       = 80
            name       = "http2"
            protocol   = "TCP"
            targetPort = 8080
          },
          {
            port       = 443
            name       = "https"
            protocol   = "TCP"
            targetPort = 8443
          }
        ]
      }
      resources = var.egress_gateway_resources
      autoscaling = var.egress_gateway_autoscaling
      nodeSelector = var.egress_gateway_node_selector
      tolerations = var.egress_gateway_tolerations
      affinity = var.egress_gateway_affinity
      serviceAccount = {
        create = true
        name   = "istio-egress-gateway"
      }
    })
  ]

  timeout = 300

  depends_on = [helm_release.istiod]
}

# Default Istio configuration
resource "kubectl_manifest" "default_peerauth" {
  yaml_body = yamlencode({
    apiVersion = "security.istio.io/v1beta1"
    kind       = "PeerAuthentication"
    metadata = {
      name      = "default"
      namespace = "istio-system"
    }
    spec = {
      mtls = {
        mode = var.default_mtls_mode
      }
    }
  })

  depends_on = [helm_release.istiod]
}

# Default destination rule for mTLS
resource "kubectl_manifest" "default_destination_rule" {
  yaml_body = yamlencode({
    apiVersion = "networking.istio.io/v1beta1"
    kind       = "DestinationRule"
    metadata = {
      name      = "default"
      namespace = "istio-system"
    }
    spec = {
      host = "*.local"
      trafficPolicy = {
        tls = {
          mode = var.default_destination_rule_tls_mode
        }
      }
    }
  })

  depends_on = [helm_release.istiod]
}

# Istio Gateway for ingress traffic
resource "kubectl_manifest" "istio_gateway" {
  yaml_body = yamlencode({
    apiVersion = "networking.istio.io/v1beta1"
    kind       = "Gateway"
    metadata = {
      name      = "default-gateway"
      namespace = var.ingress_gateway_namespace
    }
    spec = {
      selector = {
        istio = "ingress"
      }
      servers = var.gateway_servers
    }
  })

  depends_on = [helm_release.istio_ingress_gateway]
}

# Istio telemetry configuration
resource "kubectl_manifest" "telemetry_config" {
  count = var.enable_telemetry_v2 ? 1 : 0

  yaml_body = yamlencode({
    apiVersion = "telemetry.istio.io/v1alpha1"
    kind       = "Telemetry"
    metadata = {
      name      = "default"
      namespace = "istio-system"
    }
    spec = {
      metrics = [
        {
          providers = [
            {
              name = "prometheus"
            }
          ]
        }
      ]
      tracing = [
        {
          providers = [
            {
              name = "jaeger"
            }
          ]
        }
      ]
      accessLogging = [
        {
          providers = [
            {
              name = "envoy"
            }
          ]
        }
      ]
    }
  })

  depends_on = [helm_release.istiod]
}

# Service Monitor for Prometheus scraping
resource "kubectl_manifest" "istio_service_monitor" {
  count = var.enable_prometheus_monitoring ? 1 : 0

  yaml_body = yamlencode({
    apiVersion = "monitoring.coreos.com/v1"
    kind       = "ServiceMonitor"
    metadata = {
      name      = "istio-system"
      namespace = "istio-system"
      labels = {
        app = "istiod"
      }
    }
    spec = {
      selector = {
        matchLabels = {
          app = "istiod"
        }
      }
      endpoints = [
        {
          port     = "http-monitoring"
          interval = "30s"
          path     = "/stats/prometheus"
        }
      ]
    }
  })

  depends_on = [helm_release.istiod]
}

# Istio proxy service monitor
resource "kubectl_manifest" "istio_proxy_service_monitor" {
  count = var.enable_prometheus_monitoring ? 1 : 0

  yaml_body = yamlencode({
    apiVersion = "monitoring.coreos.com/v1"
    kind       = "ServiceMonitor"
    metadata = {
      name      = "istio-proxy"
      namespace = "istio-system"
    }
    spec = {
      selector = {
        matchExpressions = [
          {
            key      = "app"
            operator = "Exists"
          }
        ]
      }
      endpoints = [
        {
          port     = "http-envoy-prom"
          interval = "30s"
          path     = "/stats/prometheus"
        }
      ]
      namespaceSelector = {
        any = true
      }
    }
  })

  depends_on = [helm_release.istiod]
}

# Kiali for service mesh observability
resource "helm_release" "kiali" {
  count = var.enable_kiali ? 1 : 0

  name       = "kiali-server"
  repository = "https://kiali.org/helm-charts"
  chart      = "kiali-server"
  version    = var.kiali_version
  namespace  = kubernetes_namespace.istio_system.metadata[0].name

  values = [
    yamlencode({
      auth = {
        strategy = var.kiali_auth_strategy
      }
      deployment = {
        ingress = {
          enabled = var.kiali_ingress_enabled
          class_name = var.kiali_ingress_class
        }
      }
      external_services = {
        prometheus = {
          url = var.prometheus_url
        }
        grafana = {
          enabled = true
          url     = var.grafana_url
        }
        tracing = {
          enabled = true
          url     = var.jaeger_url
        }
      }
    })
  ]

  timeout = 300

  depends_on = [helm_release.istiod]
}

# Jaeger for distributed tracing
resource "helm_release" "jaeger" {
  count = var.enable_jaeger ? 1 : 0

  name       = "jaeger"
  repository = "https://jaegertracing.github.io/helm-charts"
  chart      = "jaeger"
  version    = var.jaeger_version
  namespace  = kubernetes_namespace.istio_system.metadata[0].name

  values = [
    yamlencode({
      provisionDataStore = {
        cassandra = false
        elasticsearch = var.jaeger_enable_elasticsearch
      }
      storage = {
        type = var.jaeger_storage_type
        elasticsearch = var.jaeger_enable_elasticsearch ? {
          host = var.jaeger_elasticsearch_host
          port = var.jaeger_elasticsearch_port
        } : null
      }
      agent = {
        enabled = false
      }
      collector = {
        enabled = true
        service = {
          zipkin = {
            port = 9411
          }
        }
      }
      query = {
        enabled = true
        ingress = {
          enabled = var.jaeger_ingress_enabled
          className = var.jaeger_ingress_class
        }
      }
    })
  ]

  timeout = 300

  depends_on = [helm_release.istiod]
}
