output "pdf_bucket_name" {
  description = "Name of the S3 bucket that stores the PDFs"
  value       = aws_s3_bucket.pdfs.id
}

output "pdf_bucket_arn" {
  description = "ARN of the PDF bucket, used later in IAM policies"
  value       = aws_s3_bucket.pdfs.arn
}

output "ecr_repository_urls" {
  description = "Push targets for the container images"
  value       = { for name, repo in aws_ecr_repository.app : name => repo.repository_url }
}
