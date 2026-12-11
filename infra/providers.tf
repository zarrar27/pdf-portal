provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = "pdf-portal"
      ManagedBy = "terraform"
    }
  }
}
