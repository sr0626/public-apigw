output "api_invoke_url" {
  description = "Default execute-api stage URL (still IP-restricted by the resource policy)."
  value       = aws_api_gateway_stage.this.invoke_url
}

output "custom_domain_name" {
  description = "Custom domain exposed to internal clients."
  value       = aws_api_gateway_domain_name.this.domain_name
}

output "custom_domain_target" {
  description = "Regional target the DNS record points to (d-xxxx.execute-api...)."
  value       = aws_api_gateway_domain_name.this.regional_domain_name
}

output "api_endpoint" {
  description = "Full internal endpoint clients should call."
  value       = "https://${var.api_domain_name}/"
}

output "private_hosted_zone_id" {
  description = "ID of the private Route53 zone associated with the VPC."
  value       = aws_route53_zone.private.zone_id
}

output "test_client_lambda_name" {
  description = "Name of the in-VPC test-client Lambda."
  value       = aws_lambda_function.test_client.function_name
}

output "allowed_cidr_blocks" {
  description = "Source IP CIDRs currently permitted by the API resource policy (all others are denied)."
  value       = var.allowed_cidr_blocks
}

output "public_zone_name_servers" {
  description = "Name servers for the created public zone. Delegate your registrar's NS records to these so api_domain_name resolves on the internet. Empty unless a new public zone was created."
  value       = local.create_public_zone ? aws_route53_zone.public[0].name_servers : []
}

output "test_client_invoke_command" {
  description = "AWS CLI command to invoke the test client and see the API response."
  value       = "aws lambda invoke --region ${var.aws_region} --function-name ${aws_lambda_function.test_client.function_name} --payload '{}' --cli-binary-format raw-in-base64-out /dev/stdout"
}
