# Data sources for EKS cluster authentication
data "aws_eks_cluster" "cluster" {
  name       = var.cluster_name
  depends_on = [module.eks]
}

data "aws_eks_cluster_auth" "cluster" {
  name       = var.cluster_name
  depends_on = [module.eks]
}

# IMPORTANT: Uncomment the resources below AFTER the EKS cluster is created
# and the k8s providers are properly configured

/*
# Storage Class for gp3 EBS volumes
resource "kubernetes_storage_class" "gp3" {
  metadata {
    name = "gp3"
    annotations = {
      "storageclass.kubernetes.io/is-default-class" = "true"
    }
  }
  storage_provisioner    = "ebs.csi.aws.com"
  reclaim_policy        = "Delete"
  volume_binding_mode   = "WaitForFirstConsumer"
  allow_volume_expansion = true
  
  parameters = {
    type = "gp3"
    fsType = "ext4"
    encrypted = "true"
  }

  depends_on = [module.eks]
}

# Prometheus Stack Installation (includes Prometheus, Grafana, AlertManager)
resource "helm_release" "prometheus_stack" {
  name       = "prometheus-stack"
  repository = "https://prometheus-community.github.io/helm-charts"
  chart      = "kube-prometheus-stack"
  namespace  = "monitoring"
  version    = "55.5.0"

  create_namespace = true

  values = [
    yamlencode({
      prometheus = {
        enabled = true
        prometheusSpec = {
          storageSpec = {
            volumeClaimTemplate = {
              spec = {
                storageClassName = "gp3"
                accessModes      = ["ReadWriteOnce"]
                resources = {
                  requests = {
                    storage = "50Gi"
                  }
                }
              }
            }
          }
          retention = "30d"
          resources = {
            limits = {
              cpu    = "2000m"
              memory = "8Gi"
            }
            requests = {
              cpu    = "1000m"
              memory = "4Gi"
            }
          }
        }
      }
      grafana = {
        enabled = true
        adminPassword = "admin123"
        persistence = {
          enabled          = true
          storageClassName = "gp3"
          size             = "10Gi"
        }
        resources = {
          limits = {
            cpu    = "1000m"
            memory = "1Gi"
          }
          requests = {
            cpu    = "500m"
            memory = "512Mi"
          }
        }
        service = {
          type = "LoadBalancer"
        }
        datasources = {
          "datasources.yaml" = {
            apiVersion = 1
            datasources = [
              {
                name      = "Prometheus"
                type      = "prometheus"
                url       = "http://prometheus-stack-kube-prom-prometheus:9090"
                access    = "proxy"
                isDefault = true
              },
              {
                name   = "Elasticsearch"
                type   = "elasticsearch"
                url    = "http://elasticsearch-master:9200"
                access = "proxy"
                database = "logstash-*"
                jsonData = {
                  esVersion = "7.17.0"
                  timeField = "@timestamp"
                }
              }
            ]
          }
        }
      }
      alertmanager = {
        enabled = true
        alertmanagerSpec = {
          storage = {
            volumeClaimTemplate = {
              spec = {
                storageClassName = "gp3"
                accessModes      = ["ReadWriteOnce"]
                resources = {
                  requests = {
                    storage = "10Gi"
                  }
                }
              }
            }
          }
        }
      }
    })
  ]

  depends_on = [module.eks]
}

# Elasticsearch Installation
resource "helm_release" "elasticsearch" {
  name       = "elasticsearch"
  repository = "https://helm.elastic.co"
  chart      = "elasticsearch"
  namespace  = "logging"
  version    = "7.17.3"

  create_namespace = true

  values = [
    yamlencode({
      clusterName = "elasticsearch"
      nodeGroup   = "master"
      
      masterService = "elasticsearch-master"
      
      roles = {
        master = "true"
        ingest = "true"
        data   = "true"
        remote_cluster_client = "true"
        ml     = "true"
      }

      replicas = 3
      minimumMasterNodes = 2

      esMajorVersion = "7"

      volumeClaimTemplate = {
        accessModes = ["ReadWriteOnce"]
        storageClassName = "gp3"
        resources = {
          requests = {
            storage = "100Gi"
          }
        }
      }

      resources = {
        requests = {
          cpu    = "1000m"
          memory = "2Gi"
        }
        limits = {
          cpu    = "2000m"
          memory = "4Gi"
        }
      }

      esConfig = {
        "elasticsearch.yml" = <<-EOF
          cluster.name: "elasticsearch"
          network.host: 0.0.0.0
          discovery.seed_hosts: "elasticsearch-master-headless"
          cluster.initial_master_nodes: "elasticsearch-master-0,elasticsearch-master-1,elasticsearch-master-2"
          xpack.security.enabled: false
          xpack.monitoring.collection.enabled: true
        EOF
      }

      service = {
        type = "ClusterIP"
        ports = [
          {
            name = "http"
            port = 9200
            protocol = "TCP"
          },
          {
            name = "transport"
            port = 9300
            protocol = "TCP"
          }
        ]
      }
    })
  ]

  depends_on = [module.eks]
}

# Kibana Installation
resource "helm_release" "kibana" {
  name       = "kibana"
  repository = "https://helm.elastic.co"
  chart      = "kibana"
  namespace  = "logging"
  version    = "7.17.3"

  create_namespace = false

  values = [
    yamlencode({
      elasticsearchHosts = "http://elasticsearch-master:9200"
      
      replicas = 1

      resources = {
        requests = {
          cpu    = "500m"
          memory = "1Gi"
        }
        limits = {
          cpu    = "1000m"
          memory = "2Gi"
        }
      }

      service = {
        type = "LoadBalancer"
        port = 5601
      }

      kibanaConfig = {
        "kibana.yml" = <<-EOF
          server.host: 0.0.0.0
          elasticsearch.hosts: ["http://elasticsearch-master:9200"]
          xpack.monitoring.ui.container.elasticsearch.enabled: true
        EOF
      }
    })
  ]

  depends_on = [helm_release.elasticsearch]
}

# Fluent Bit for Log Collection
resource "helm_release" "fluent_bit" {
  name       = "fluent-bit"
  repository = "https://fluent.github.io/helm-charts"
  chart      = "fluent-bit"
  namespace  = "logging"
  version    = "0.21.7"

  create_namespace = false

  values = [
    yamlencode({
      image = {
        tag = "2.2.0"
      }

      resources = {
        limits = {
          cpu    = "500m"
          memory = "512Mi"
        }
        requests = {
          cpu    = "100m"
          memory = "128Mi"
        }
      }

      config = {
        service = <<-EOF
          [SERVICE]
              Daemon Off
              Flush 1
              Log_Level info
              Parsers_File parsers.conf
              Parsers_File custom_parsers.conf
              HTTP_Server On
              HTTP_Listen 0.0.0.0
              HTTP_Port 2020
              Health_Check On
        EOF

        inputs = <<-EOF
          [INPUT]
              Name tail
              Path /var/log/containers/*.log
              multiline.parser docker, cri
              Tag kube.*
              Mem_Buf_Limit 50MB
              Skip_Long_Lines On

          [INPUT]
              Name systemd
              Tag host.*
              Systemd_Filter _SYSTEMD_UNIT=kubelet.service
              Read_From_Tail On
        EOF

        filters = <<-EOF
          [FILTER]
              Name kubernetes
              Match kube.*
              Kube_URL https://kubernetes.default.svc:443
              Kube_CA_File /var/run/secrets/kubernetes.io/serviceaccount/ca.crt
              Kube_Token_File /var/run/secrets/kubernetes.io/serviceaccount/token
              Kube_Tag_Prefix kube.var.log.containers.
              Merge_Log On
              Keep_Log Off
              K8S-Logging.Parser On
              K8S-Logging.Exclude On
        EOF

        outputs = <<-EOF
          [OUTPUT]
              Name es
              Match kube.*
              Host elasticsearch-master
              Port 9200
              Logstash_Format On
              Logstash_Prefix logstash
              Retry_Limit False
              Type _doc
              Include_Tag_Key On
              Tag_Key @tag

          [OUTPUT]
              Name es
              Match host.*
              Host elasticsearch-master
              Port 9200
              Logstash_Format On
              Logstash_Prefix node
              Retry_Limit False
              Type _doc
              Include_Tag_Key On
              Tag_Key @tag
        EOF
      }

      tolerations = [
        {
          key    = "node-role.kubernetes.io/master"
          operator = "Exists"
          effect = "NoSchedule"
        }
      ]
    })
  ]

  depends_on = [helm_release.elasticsearch]
}

# KEDA Installation
resource "helm_release" "keda" {
  name       = "keda"
  repository = "https://kedacore.github.io/charts"
  chart      = "keda"
  namespace  = "keda-system"
  version    = "2.12.1"

  create_namespace = true

  values = [
    yamlencode({
      image = {
        keda = {
          tag = "2.12.1"
        }
        metricsApiServer = {
          tag = "2.12.1"
        }
        webhooks = {
          tag = "2.12.1"
        }
      }
      resources = {
        operator = {
          limits = {
            cpu    = "1000m"
            memory = "1000Mi"
          }
          requests = {
            cpu    = "100m"
            memory = "100Mi"
          }
        }
        metricServer = {
          limits = {
            cpu    = "1000m"
            memory = "1000Mi"
          }
          requests = {
            cpu    = "100m"
            memory = "100Mi"
          }
        }
        webhooks = {
          limits = {
            cpu    = "50m"
            memory = "100Mi"
          }
          requests = {
            cpu    = "10m"
            memory = "10Mi"
          }
        }
      }
    })
  ]

  depends_on = [module.eks]
}

# Karpenter IAM Role
resource "aws_iam_role" "karpenter_controller" {
  name = "${var.cluster_name}-karpenter-controller"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = module.eks.cluster_oidc_issuer_arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "${replace(module.eks.cluster_oidc_issuer_url, "https://", "")}:sub" = "system:serviceaccount:karpenter:karpenter"
            "${replace(module.eks.cluster_oidc_issuer_url, "https://", "")}:aud" = "sts.amazonaws.com"
          }
        }
      }
    ]
  })
}

# Karpenter IAM Policy
resource "aws_iam_policy" "karpenter_controller" {
  name = "${var.cluster_name}-karpenter-controller"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "ssm:GetParameter",
          "iam:PassRole",
          "ec2:DescribeImages",
          "ec2:RunInstances",
          "ec2:DescribeSubnets",
          "ec2:DescribeSecurityGroups",
          "ec2:DescribeLaunchTemplates",
          "ec2:DescribeInstances",
          "ec2:DescribeInstanceTypes",
          "ec2:DescribeInstanceTypeOfferings",
          "ec2:DescribeAvailabilityZones",
          "ec2:DeleteLaunchTemplate",
          "ec2:CreateTags",
          "ec2:CreateLaunchTemplate",
          "ec2:CreateFleet",
          "ec2:DescribeSpotPriceHistory",
          "pricing:GetProducts"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "ec2:TerminateInstances"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:ResourceTag/karpenter.sh/cluster" = var.cluster_name
          }
        }
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "karpenter_controller" {
  role       = aws_iam_role.karpenter_controller.name
  policy_arn = aws_iam_policy.karpenter_controller.arn
}

# Karpenter Node Instance Profile
resource "aws_iam_role" "karpenter_node_instance_profile" {
  name = "${var.cluster_name}-karpenter-node-instance-profile"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "karpenter_node_instance_profile_worker_node_policy" {
  role       = aws_iam_role.karpenter_node_instance_profile.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
}

resource "aws_iam_role_policy_attachment" "karpenter_node_instance_profile_cni_policy" {
  role       = aws_iam_role.karpenter_node_instance_profile.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
}

resource "aws_iam_role_policy_attachment" "karpenter_node_instance_profile_container_registry_policy" {
  role       = aws_iam_role.karpenter_node_instance_profile.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
}

resource "aws_iam_role_policy_attachment" "karpenter_node_instance_profile_ssm_managed_instance_core" {
  role       = aws_iam_role.karpenter_node_instance_profile.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "karpenter_node_instance_profile" {
  name = "${var.cluster_name}-karpenter-node-instance-profile"
  role = aws_iam_role.karpenter_node_instance_profile.name
}

# Karpenter Installation
resource "helm_release" "karpenter" {
  name       = "karpenter"
  repository = "oci://public.ecr.aws/karpenter"
  chart      = "karpenter"
  namespace  = "karpenter"
  version    = "v0.32.1"

  create_namespace = true

  values = [
    yamlencode({
      settings = {
        aws = {
          clusterName            = var.cluster_name
          defaultInstanceProfile = aws_iam_instance_profile.karpenter_node_instance_profile.name
          interruptionQueueName  = var.cluster_name
        }
      }
      serviceAccount = {
        annotations = {
          "eks.amazonaws.com/role-arn" = aws_iam_role.karpenter_controller.arn
        }
      }
      controller = {
        resources = {
          requests = {
            cpu    = "1"
            memory = "1Gi"
          }
          limits = {
            cpu    = "1"
            memory = "1Gi"
          }
        }
      }
    })
  ]

  depends_on = [
    module.eks,
    helm_release.keda
  ]
}

# Karpenter NodePool
resource "kubectl_manifest" "karpenter_node_pool" {
  yaml_body = yamlencode({
    apiVersion = "karpenter.sh/v1beta1"
    kind       = "NodePool"
    metadata = {
      name = "default"
    }
    spec = {
      template = {
        metadata = {
          labels = {
            "karpenter.sh/cluster" = var.cluster_name
          }
        }
        spec = {
          requirements = [
            {
              key      = "kubernetes.io/arch"
              operator = "In"
              values   = ["amd64"]
            },
            {
              key      = "kubernetes.io/os"
              operator = "In"
              values   = ["linux"]
            },
            {
              key      = "karpenter.sh/capacity-type"
              operator = "In"
              values   = ["spot", "on-demand"]
            },
            {
              key      = "node.kubernetes.io/instance-type"
              operator = "In"
              values   = ["m5.large", "m5.xlarge", "m5.2xlarge", "m5.4xlarge"]
            }
          ]
          nodeClassRef = {
            apiVersion = "karpenter.k8s.aws/v1beta1"
            kind       = "EC2NodeClass"
            name       = "default"
          }
          taints = []
        }
      }
      limits = {
        cpu = 1000
      }
      disruption = {
        consolidationPolicy = "WhenUnderutilized"
        consolidateAfter    = "30s"
        expireAfter         = "30m"
      }
    }
  })

  depends_on = [helm_release.karpenter]
}

# Karpenter EC2NodeClass
resource "kubectl_manifest" "karpenter_node_class" {
  yaml_body = yamlencode({
    apiVersion = "karpenter.k8s.aws/v1beta1"
    kind       = "EC2NodeClass"
    metadata = {
      name = "default"
    }
    spec = {
      amiFamily = "AL2"
      subnetSelectorTerms = [
        {
          tags = {
            "karpenter.sh/discovery" = var.cluster_name
          }
        }
      ]
      securityGroupSelectorTerms = [
        {
          tags = {
            "karpenter.sh/discovery" = var.cluster_name
          }
        }
      ]
      role                = aws_iam_role.karpenter_node_instance_profile.name
      instanceStorePolicy = "NVME"
      userData = base64encode(<<-EOF
        #!/bin/bash
        /etc/eks/bootstrap.sh ${var.cluster_name}
        EOF
      )
    }
  })

  depends_on = [helm_release.karpenter]
}
*/
