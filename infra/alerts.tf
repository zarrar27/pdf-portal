variable "alert_email" {
  description = "Email address that receives CloudWatch alarm notifications (set in terraform.tfvars, never committed)"
  type        = string
}

resource "aws_sns_topic" "alerts" {
  name = "pdf-portal-alerts"
}

resource "aws_sns_topic_subscription" "alerts_email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

output "alerts_topic_arn" {
  value = aws_sns_topic.alerts.arn
}
