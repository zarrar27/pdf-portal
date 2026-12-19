output "alb_url" {
  description = "Public URL of the app"
  value       = "http://${aws_lb.main.dns_name}"
}
output "ecs_cluster" {
  value = aws_ecs_cluster.main.name
}

output "ecs_service" {
  value = aws_ecs_service.app.name
}

output "log_group" {
  value = aws_cloudwatch_log_group.app.name
}

output "dashboard_url" {
  value = "https://${var.region}.console.aws.amazon.com/cloudwatch/home?region=${var.region}#dashboards/dashboard/${aws_cloudwatch_dashboard.main.dashboard_name}"
}

output "app_url" {
  description = "Public HTTPS address of the app (CloudFront)"
  value       = "https://${aws_cloudfront_distribution.main.domain_name}"
}
