variable "region" {
  description = "AWS region for all resources"
  type        = string
  default     = "eu-north-1"
}

variable "pdf_bucket_name" {
  description = "Name of the existing S3 bucket that stores the PDFs"
  type        = string
  default     = "pdf-portal-zarrar27-2026"
}
