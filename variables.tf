variable "aws_region" {
  description = "AWS region used to deploy all resources."
  type        = string
  default     = "ap-southeast-1"
}

variable "project_name" {
  description = "Project name used as a prefix for resource names and tags."
  type        = string
  default     = "k8s-minikube"
}

variable "instance_type" {
  description = "EC2 instance type for the minikube host."
  type        = string
  default     = "t3.small"
}

variable "key_name" {
  description = "Optional EC2 key pair name. Leave empty to launch without a key pair."
  type        = string
  default     = ""
}

variable "ssh_cidr" {
  description = "CIDR allowed to SSH to the EC2 instance for debugging."
  type        = string
  default     = "0.0.0.0/0"
}
