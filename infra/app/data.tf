data "aws_availability_zones" "available" {
  state = "available"
}

data "aws_s3_bucket" "pdfs" {
  bucket = var.pdf_bucket_name
}

data "aws_ecr_repository" "api" {
  name = "${var.project}-api"
}

data "aws_ecr_repository" "web" {
  name = "${var.project}-web"
}

locals {
  azs = slice(data.aws_availability_zones.available.names, 0, 2)
}
