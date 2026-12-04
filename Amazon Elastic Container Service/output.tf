output "app_url" {
  description = "URL of the service (https when certificate_arn is set, http otherwise)"
  value       = "${local.https_enabled ? "https" : "http"}://${aws_alb.application_load_balancer.dns_name}"
}

output "transport_warning" {
  description = "Set when the service is served over plain HTTP"
  value       = local.https_enabled ? null : "WARNING: HTTPS is not enabled. Uploaded PDFs and API calls are sent unencrypted. Set certificate_arn to enable HTTPS."
}
