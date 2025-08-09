# Monitoring Stack Terraform Module (Prometheus, Grafana, Jaeger)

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

# Monitoring namespace
resource "kubernetes_namespace" "monitoring" {
  metadata {
    name = var.monitoring_namespace
    labels = {
      "istio-injection" = var.enable_istio_injection ? "enabled" : "disabled"
      "name"           = var.monitoring_namespace
    }
  }
}

# Prometheus Operator
resource "helm_release" "prometheus_operator" {
  count = var.enable_prometheus_operator ? 1 : 0

  name       = "prometheus-operator"
  repository = "https://prometheus-community.github.io/helm-charts"
  chart      = "kube-prometheus-stack"
  version    = var.prometheus_operator_chart_version
  namespace  = kubernetes_namespace.monitoring.metadata[0].name

  values = [
    yamlencode({
      # Global configuration
      global = {
        rbac = {
          create = true
        }
        imageRegistry = var.image_registry
      }

      # Prometheus configuration
      prometheus = {
        enabled = var.enable_prometheus
        prometheusSpec = {
          retention                = var.prometheus_retention
          retentionSize           = var.prometheus_retention_size
          replicas               = var.prometheus_replicas
          resources              = var.prometheus_resources
          storageSpec = var.prometheus_storage_enabled ? {
            volumeClaimTemplate = {
              spec = {
                storageClassName = var.prometheus_storage_class
                accessModes      = ["ReadWriteOnce"]
                resources = {
                  requests = {
                    storage = var.prometheus_storage_size
                  }
                }
              }
            }
          } : null
          nodeSelector = var.prometheus_node_selector
          tolerations  = var.prometheus_tolerations
          affinity     = var.prometheus_affinity
          securityContext = {
            fsGroup      = 2000
            runAsNonRoot = true
            runAsUser    = 1000
          }
          serviceMonitorSelectorNilUsesHelmValues = false
          serviceMonitorSelector = {}
          ruleSelectorNilUsesHelmValues = false
          ruleSelector = {}
          podMonitorSelectorNilUsesHelmValues = false
          podMonitorSelector = {}
          probeSelectorNilUsesHelmValues = false
          probeSelector = {}
          additionalScrapeConfigs = var.prometheus_additional_scrape_configs
          remoteWrite = var.prometheus_remote_write_configs
          externalLabels = var.prometheus_external_labels
        }
        service = {
          type = var.prometheus_service_type
          port = var.prometheus_service_port
          annotations = var.prometheus_service_annotations
        }
        ingress = var.prometheus_ingress
      }

      # Alertmanager configuration
      alertmanager = {
        enabled = var.enable_alertmanager
        alertmanagerSpec = {
          replicas    = var.alertmanager_replicas
          resources   = var.alertmanager_resources
          storage = var.alertmanager_storage_enabled ? {
            volumeClaimTemplate = {
              spec = {
                storageClassName = var.alertmanager_storage_class
                accessModes      = ["ReadWriteOnce"]
                resources = {
                  requests = {
                    storage = var.alertmanager_storage_size
                  }
                }
              }
            }
          } : null
          nodeSelector = var.alertmanager_node_selector
          tolerations  = var.alertmanager_tolerations
          affinity     = var.alertmanager_affinity
          securityContext = {
            fsGroup      = 2000
            runAsNonRoot = true
            runAsUser    = 1000
          }
          configSecret = var.alertmanager_config_secret
        }
        service = {
          type = var.alertmanager_service_type
          port = var.alertmanager_service_port
          annotations = var.alertmanager_service_annotations
        }
        ingress = var.alertmanager_ingress
      }

      # Grafana configuration
      grafana = {
        enabled = var.enable_grafana
        image = {
          registry   = var.image_registry
          repository = var.grafana_image_repository
          tag        = var.grafana_image_tag
        }
        replicas = var.grafana_replicas
        resources = var.grafana_resources
        persistence = var.grafana_persistence_enabled ? {
          enabled = true
          type    = "pvc"
          size    = var.grafana_persistence_size
          storageClassName = var.grafana_storage_class
        } : {
          enabled = false
        }
        nodeSelector = var.grafana_node_selector
        tolerations  = var.grafana_tolerations
        affinity     = var.grafana_affinity
        securityContext = {
          fsGroup      = 472
          runAsNonRoot = true
          runAsUser    = 472
        }
        service = {
          type = var.grafana_service_type
          port = var.grafana_service_port
          annotations = var.grafana_service_annotations
        }
        ingress = var.grafana_ingress
        adminPassword = var.grafana_admin_password
        plugins = var.grafana_plugins
        dashboardProviders = {
          "dashboardproviders.yaml" = {
            apiVersion = 1
            providers = [
              {
                name            = "default"
                orgId           = 1
                folder          = ""
                type            = "file"
                disableDeletion = false
                editable        = true
                options = {
                  path = "/var/lib/grafana/dashboards/default"
                }
              }
            ]
          }
        }
        dashboards = var.grafana_dashboards
        datasources = {
          "datasources.yaml" = {
            apiVersion = 1
            datasources = concat([
              {
                name      = "Prometheus"
                type      = "prometheus"
                url       = "http://prometheus-operator-kube-p-prometheus.${kubernetes_namespace.monitoring.metadata[0].name}.svc.cluster.local:9090"
                access    = "proxy"
                isDefault = true
              }
            ], var.enable_jaeger ? [
              {
                name = "Jaeger"
                type = "jaeger"
                url  = "http://jaeger-query.${kubernetes_namespace.monitoring.metadata[0].name}.svc.cluster.local:16686"
                access = "proxy"
              }
            ] : [], var.grafana_additional_datasources)
          }
        }
        sidecar = {
          dashboards = {
            enabled = true
            label   = "grafana_dashboard"
            labelValue = "1"
            searchNamespace = "ALL"
          }
          datasources = {
            enabled = true
            label   = "grafana_datasource"
            labelValue = "1"
            searchNamespace = "ALL"
          }
        }
        extraConfigmapMounts = var.grafana_extra_configmap_mounts
        extraSecretMounts    = var.grafana_extra_secret_mounts
      }

      # Node Exporter
      nodeExporter = {
        enabled = var.enable_node_exporter
        resources = var.node_exporter_resources
        tolerations = [
          {
            operator = "Exists"
          }
        ]
      }

      # Kube State Metrics
      kubeStateMetrics = {
        enabled = var.enable_kube_state_metrics
        resources = var.kube_state_metrics_resources
      }

      # Prometheus Node Exporter
      "prometheus-node-exporter" = {
        enabled = var.enable_node_exporter
        resources = var.node_exporter_resources
        tolerations = [
          {
            operator = "Exists"
          }
        ]
      }

      # Default rules
      defaultRules = {
        create = var.enable_default_rules
        rules = {
          alertmanager              = true
          etcd                     = true
          configReloaders          = true
          general                  = true
          k8s                      = true
          kubeApiserverAvailability = true
          kubeApiserverBurnrate    = true
          kubeApiserverHistogram   = true
          kubeApiserverSlos        = true
          kubelet                  = true
          kubeProxy                = true
          kubePrometheusGeneral    = true
          kubePrometheusNodeRecording = true
          kubernetesApps           = true
          kubernetesResources      = true
          kubernetesStorage        = true
          kubernetesSystem         = true
          kubeScheduler            = true
          kubeStateMetrics         = true
          network                  = true
          node                     = true
          nodeExporterAlerting     = true
          nodeExporterRecording    = true
          prometheus               = true
          prometheusOperator       = true
        }
      }

      # Cluster role binding
      prometheusOperator = {
        enabled = true
        resources = var.prometheus_operator_resources
        nodeSelector = var.prometheus_operator_node_selector
        tolerations  = var.prometheus_operator_tolerations
        affinity     = var.prometheus_operator_affinity
        securityContext = {
          fsGroup      = 65534
          runAsNonRoot = true
          runAsUser    = 65534
        }
      }
    })
  ]

  timeout = 900

  depends_on = [kubernetes_namespace.monitoring]
}

# Jaeger Tracing
resource "helm_release" "jaeger" {
  count = var.enable_jaeger ? 1 : 0

  name       = "jaeger"
  repository = "https://jaegertracing.github.io/helm-charts"
  chart      = "jaeger"
  version    = var.jaeger_chart_version
  namespace  = kubernetes_namespace.monitoring.metadata[0].name

  values = [
    yamlencode({
      # Storage configuration
      provisionDataStore = {
        cassandra     = false
        elasticsearch = var.jaeger_enable_elasticsearch
      }

      storage = {
        type = var.jaeger_storage_type
        elasticsearch = var.jaeger_enable_elasticsearch ? {
          host     = var.jaeger_elasticsearch_host
          port     = var.jaeger_elasticsearch_port
          user     = var.jaeger_elasticsearch_user
          password = var.jaeger_elasticsearch_password
        } : null
        cassandra = var.jaeger_enable_cassandra ? {
          host     = var.jaeger_cassandra_host
          port     = var.jaeger_cassandra_port
          keyspace = var.jaeger_cassandra_keyspace
        } : null
      }

      # Agent configuration (disabled for Istio integration)
      agent = {
        enabled = false
      }

      # Collector configuration
      collector = {
        enabled = true
        image = {
          repository = var.jaeger_collector_image_repository
          tag        = var.jaeger_image_tag
        }
        resources = var.jaeger_collector_resources
        service = {
          type = var.jaeger_collector_service_type
          zipkin = {
            port = 9411
          }
          grpc = {
            port = 14250
          }
          http = {
            port = 14268
          }
          annotations = var.jaeger_collector_service_annotations
        }
        nodeSelector = var.jaeger_collector_node_selector
        tolerations  = var.jaeger_collector_tolerations
        affinity     = var.jaeger_collector_affinity
        securityContext = {
          runAsNonRoot = true
          runAsUser    = 10001
        }
        env = var.jaeger_collector_env_vars
        extraConfigmapMounts = var.jaeger_collector_extra_configmap_mounts
        extraSecretMounts    = var.jaeger_collector_extra_secret_mounts
      }

      # Query configuration
      query = {
        enabled = true
        image = {
          repository = var.jaeger_query_image_repository
          tag        = var.jaeger_image_tag
        }
        resources = var.jaeger_query_resources
        service = {
          type = var.jaeger_query_service_type
          port = 16686
          annotations = var.jaeger_query_service_annotations
        }
        ingress = var.jaeger_query_ingress
        nodeSelector = var.jaeger_query_node_selector
        tolerations  = var.jaeger_query_tolerations
        affinity     = var.jaeger_query_affinity
        securityContext = {
          runAsNonRoot = true
          runAsUser    = 10001
        }
        env = var.jaeger_query_env_vars
        extraConfigmapMounts = var.jaeger_query_extra_configmap_mounts
        extraSecretMounts    = var.jaeger_query_extra_secret_mounts
      }

      # Hotrod example application (disabled by default)
      hotrod = {
        enabled = false
      }

      # Elasticsearch (if enabled)
      elasticsearch = var.jaeger_enable_elasticsearch && var.jaeger_deploy_elasticsearch ? {
        enabled = true
        replicas = var.jaeger_elasticsearch_replicas
        minimumMasterNodes = var.jaeger_elasticsearch_minimum_master_nodes
        resources = var.jaeger_elasticsearch_resources
        persistence = {
          enabled = var.jaeger_elasticsearch_persistence_enabled
          size    = var.jaeger_elasticsearch_persistence_size
        }
        nodeSelector = var.jaeger_elasticsearch_node_selector
        tolerations  = var.jaeger_elasticsearch_tolerations
        affinity     = var.jaeger_elasticsearch_affinity
      } : {
        enabled = false
      }

      # Cassandra (if enabled)
      cassandra = var.jaeger_enable_cassandra && var.jaeger_deploy_cassandra ? {
        enabled = true
        config = {
          cluster_size = var.jaeger_cassandra_cluster_size
          seed_size    = var.jaeger_cassandra_seed_size
        }
        resources = var.jaeger_cassandra_resources
        persistence = {
          enabled = var.jaeger_cassandra_persistence_enabled
          size    = var.jaeger_cassandra_persistence_size
        }
        nodeSelector = var.jaeger_cassandra_node_selector
        tolerations  = var.jaeger_cassandra_tolerations
        affinity     = var.jaeger_cassandra_affinity
      } : {
        enabled = false
      }
    })
  ]

  timeout = 600

  depends_on = [kubernetes_namespace.monitoring]
}

# Elasticsearch for Jaeger (if using external Elasticsearch)
resource "helm_release" "elasticsearch" {
  count = var.enable_jaeger && var.jaeger_enable_elasticsearch && var.jaeger_deploy_elasticsearch ? 1 : 0

  name       = "elasticsearch"
  repository = "https://helm.elastic.co"
  chart      = "elasticsearch"
  version    = var.elasticsearch_chart_version
  namespace  = kubernetes_namespace.monitoring.metadata[0].name

  values = [
    yamlencode({
      replicas = var.jaeger_elasticsearch_replicas
      minimumMasterNodes = var.jaeger_elasticsearch_minimum_master_nodes
      
      esConfig = {
        "elasticsearch.yml" = yamlencode({
          cluster.name = "jaeger"
          network.host = "0.0.0.0"
          discovery.type = "zen"
          discovery.zen.minimum_master_nodes = var.jaeger_elasticsearch_minimum_master_nodes
          discovery.zen.ping.unicast.hosts = "elasticsearch-master-headless"
        })
      }

      resources = var.jaeger_elasticsearch_resources

      volumeClaimTemplate = var.jaeger_elasticsearch_persistence_enabled ? {
        accessModes      = ["ReadWriteOnce"]
        storageClassName = var.jaeger_elasticsearch_storage_class
        resources = {
          requests = {
            storage = var.jaeger_elasticsearch_persistence_size
          }
        }
      } : null

      nodeSelector = var.jaeger_elasticsearch_node_selector
      tolerations  = var.jaeger_elasticsearch_tolerations
      affinity     = var.jaeger_elasticsearch_affinity

      securityContext = {
        fsGroup      = 1000
        runAsNonRoot = true
        runAsUser    = 1000
      }

      service = {
        type = "ClusterIP"
        port = 9200
      }
    })
  ]

  timeout = 600

  depends_on = [kubernetes_namespace.monitoring]
}

# Service Monitors for additional services
resource "kubectl_manifest" "istio_service_monitors" {
  count = var.enable_istio_monitoring ? 1 : 0

  yaml_body = yamlencode({
    apiVersion = "monitoring.coreos.com/v1"
    kind       = "ServiceMonitor"
    metadata = {
      name      = "istio-mesh"
      namespace = kubernetes_namespace.monitoring.metadata[0].name
      labels = {
        app = "istio-proxy"
      }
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
          interval = "15s"
          path     = "/stats/prometheus"
        }
      ]
      namespaceSelector = {
        any = true
      }
    }
  })

  depends_on = [helm_release.prometheus_operator]
}

# Kong Service Monitor
resource "kubectl_manifest" "kong_service_monitor" {
  count = var.enable_kong_monitoring ? 1 : 0

  yaml_body = yamlencode({
    apiVersion = "monitoring.coreos.com/v1"
    kind       = "ServiceMonitor"
    metadata = {
      name      = "kong"
      namespace = kubernetes_namespace.monitoring.metadata[0].name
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
      namespaceSelector = {
        matchNames = [var.kong_namespace]
      }
    }
  })

  depends_on = [helm_release.prometheus_operator]
}

# Network Policies
resource "kubernetes_network_policy" "monitoring_network_policy" {
  count = var.enable_network_policies ? 1 : 0

  metadata {
    name      = "monitoring-network-policy"
    namespace = kubernetes_namespace.monitoring.metadata[0].name
  }

  spec {
    pod_selector {}

    policy_types = ["Ingress", "Egress"]

    ingress {
      from {
        namespace_selector {
          match_labels = {
            name = "istio-system"
          }
        }
      }
      from {
        namespace_selector {
          match_labels = {
            name = var.kong_namespace
          }
        }
      }
      from {
        namespace_selector {
          match_labels = {
            name = "default"
          }
        }
      }
    }

    egress {
      to {}
    }
  }
}
