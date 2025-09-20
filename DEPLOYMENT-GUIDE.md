# KEDA and Karpenter Deployment Guide

This guide explains how to deploy KEDA and Karpenter to your EKS cluster using Terraform.

## Prerequisites

1. AWS CLI configured with appropriate permissions
2. Terraform >= 1.0
3. kubectl configured to access your EKS cluster

## Deployment Steps

### Step 1: Deploy the Infrastructure (EKS Cluster + VPC)

```bash
# Navigate to the project directory
cd terraform-projects

# Initialize Terraform
terraform init

# Plan and apply the infrastructure (this creates EKS cluster and VPC only)
terraform plan
terraform apply -target=module.vpc -target=module.eks
```

Wait for the EKS cluster to be fully created (usually 10-15 minutes).

### Step 2: Configure kubectl

```bash
# Update kubeconfig to access the cluster
aws eks update-kubeconfig --region us-west-2 --name my-eks-cluster

# Verify cluster access
kubectl get nodes
```

### Step 3: Enable Kubernetes Providers

```bash
# Uncomment the providers in k8s-providers-after-cluster.tf
# Remove the /* and */ comment blocks from that file
```

### Step 4: Deploy KEDA and Karpenter

```bash
# Uncomment the Helm resources in helm.tf
# Remove the /* and */ comment blocks from that file

# Apply the Helm releases and Karpenter resources
terraform apply
```

This will:
- Install KEDA in the `keda-system` namespace
- Install Karpenter in the `karpenter` namespace  
- Create Karpenter NodePool and EC2NodeClass for autoscaling

## What Gets Installed

### KEDA (Kubernetes Event-driven Autoscaling)
- **Version**: 2.12.1
- **Namespace**: keda-system
- **Components**: 
  - KEDA Operator
  - KEDA Metrics Server
  - KEDA Webhooks
- **Purpose**: Autoscale pods based on external metrics (queues, databases, etc.)

### Karpenter (Node Autoscaling)
- **Version**: v0.32.1
- **Namespace**: karpenter
- **Components**:
  - Karpenter Controller
  - NodePool (default)
  - EC2NodeClass (default)
- **Purpose**: Autoscale worker nodes based on pod requirements

## Configuration Details

### KEDA Configuration
- Resource limits and requests are configured for optimal performance
- Supports scaling based on various triggers (AWS SQS, CloudWatch, Prometheus, etc.)

### Karpenter Configuration
- **Instance Types**: m5.large, m5.xlarge, m5.2xlarge, m5.4xlarge
- **Capacity Types**: Both Spot and On-Demand instances
- **Architecture**: AMD64 Linux nodes
- **Limits**: Up to 1000 vCPUs
- **Disruption Policy**: Consolidate when underutilized after 30s, expire after 30m

## Verification

### Check KEDA Installation
```bash
kubectl get pods -n keda-system
kubectl get scaledobjects --all-namespaces
```

### Check Karpenter Installation
```bash
kubectl get pods -n karpenter
kubectl get nodepools
kubectl get ec2nodeclasses
```

### Test Autoscaling
```bash
# Create a test deployment to trigger Karpenter
kubectl create deployment test-app --image=nginx --replicas=10
kubectl scale deployment test-app --replicas=50
```

## Troubleshooting

### Common Issues

1. **Provider Configuration Error**: Make sure to apply infrastructure first, then the Helm charts
2. **IAM Permissions**: Ensure your AWS credentials have sufficient permissions for EKS, EC2, and IAM
3. **OIDC Provider**: The OIDC provider is automatically created for service account role assumptions

### Useful Commands
```bash
# Check EKS cluster status
aws eks describe-cluster --name my-eks-cluster

# Check node status
kubectl get nodes

# Check Karpenter logs
kubectl logs -n karpenter deployment/karpenter

# Check KEDA logs
kubectl logs -n keda-system deployment/keda-operator
```

## Cleanup

To remove all resources:
```bash
# Delete Kubernetes resources first
kubectl delete deployment test-app
terraform destroy -target=helm_release.karpenter
terraform destroy -target=helm_release.keda

# Then destroy infrastructure
terraform destroy
```

## Architecture Overview

```
EKS Cluster
├── KEDA (Pod Autoscaling)
│   ├── Operator (monitors external metrics)
│   ├── Metrics Server (exposes custom metrics)
│   └── Webhooks (validates ScaledObjects)
└── Karpenter (Node Autoscaling)
    ├── Controller (provisions nodes)
    ├── NodePool (defines node requirements)
    └── EC2NodeClass (AWS-specific configuration)
```

## Next Steps

1. **Configure KEDA ScaledObjects**: Create scaling rules based on your application metrics
2. **Tune Karpenter Settings**: Adjust NodePool and EC2NodeClass based on your workload requirements
3. **Monitor Resources**: Set up monitoring for both KEDA and Karpenter performance
4. **Cost Optimization**: Review Spot instance usage and scaling policies