
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.12"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.0"
    }
    kubectl = {
      source  = "gavinbunney/kubectl"
      version = "~> 1.14"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }
  backend "s3" {
    bucket         = "remote-backend-s3"
    key            = "terraform.tfstate"
    region         = "us-west-2"
    dynamodb_table = "remote-backend-locks"
    encrypt        = true
  }
}


provider "aws" {
  region = var.region
}

# Note: Helm and Kubernetes providers need to be configured after EKS cluster creation
# For initial deployment, run:
# 1. terraform apply -target=module.vpc -target=module.eks
# 2. Then configure kubeconfig: aws eks update-kubeconfig --region us-west-2 --name my-eks-cluster  
# 3. Finally run: terraform apply
