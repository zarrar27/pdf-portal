terraform {
  backend "s3" {
    bucket       = "pdf-portal-tfstate-zarrar27-2026"
    key          = "pdf-portal/terraform.tfstate"
    region       = "eu-north-1"
    encrypt      = true
    use_lockfile = true
  }
}
