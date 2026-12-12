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
