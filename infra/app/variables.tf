variable "region" {
  description = "AWS region for all resources"
  type        = string
  default     = "eu-north-1"
}

variable "project" {
  description = "Name prefix for all resources"
  type        = string
  default     = "pdf-portal"
}

variable "pdf_bucket_name" {
  description = "Existing S3 bucket with the PDFs (managed in infra/)"
  type        = string
  default     = "pdf-portal-zarrar27-2026"
}

variable "vpc_cidr" {
  description = "IP range of the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "image_tag" {
  description = "Image tag to deploy (the git commit SHA), same for api and web"
  type        = string
}

variable "task_cpu" {
  description = "Task CPU units (256 = 0.25 vCPU)"
  type        = number
  default     = 256
}

variable "task_memory" {
  description = "Task memory in MiB"
  type        = number
  default     = 512
}
