variable "aws_region" {
  description = "AWS region to deploy the regional API Gateway and supporting resources."
  type        = string
  default     = "us-east-1"
}

variable "name_prefix" {
  description = "Prefix applied to resource names."
  type        = string
  default     = "internal-apigw-poc"
}

variable "acm_certificate_arn" {
  description = <<-EOT
    ARN of the ACM certificate (internally / privately signed, imported into ACM)
    used by the regional custom domain. You generate the cert with the openssl
    commands in the README, import it into ACM, and paste the ARN here.
  EOT
  type        = string
}

variable "api_domain_name" {
  description = "Custom domain name exposed by the API Gateway (must match the cert CN/SAN)."
  type        = string
  default     = "api.sateesh-poc.com"
}

variable "hosted_zone_name" {
  description = "Parent DNS zone created as a PRIVATE Route53 hosted zone, associated with var.vpc_id."
  type        = string
  default     = "sateesh-poc.com"
}

variable "stage_name" {
  description = "API Gateway deployment stage name."
  type        = string
  default     = "v1"
}

variable "vpc_id" {
  description = "VPC where the test-client Lambda runs and the private hosted zone is associated."
  type        = string
}

variable "subnet_ids" {
  description = <<-EOT
    Subnets for the test-client Lambda ENIs. These subnets MUST have egress to the
    public API Gateway endpoint (e.g. a route to a NAT gateway). The NAT egress IP
    must be included in var.allowed_cidr_blocks.
  EOT
  type        = list(string)
}

variable "allowed_cidr_blocks" {
  description = <<-EOT
    Source IP CIDRs allowed to invoke the API (the resource policy denies all others).
    Typically your VPC's NAT gateway EIP (e.g. "203.0.113.10/32") and/or corporate ranges.
  EOT
  type        = list(string)
}

variable "enable_public_dns" {
  description = <<-EOT
    Create a PUBLIC (split-horizon) DNS record for api_domain_name so on-prem /
    non-AWS internal clients can resolve it over the internet. Access is still
    gated by allowed_cidr_blocks and by the client trusting the internal CA.
  EOT
  type        = bool
  default     = false
}

variable "public_hosted_zone_id" {
  description = <<-EOT
    Optional existing PUBLIC Route53 hosted zone ID for hosted_zone_name. If set
    (and enable_public_dns = true) the public record is added to this zone.
    Leave empty to have Terraform create a new public zone (you must then delegate
    the registrar's NS records to the output public_zone_name_servers).
  EOT
  type        = string
  default     = ""
}

variable "private_ca_cert_pem" {
  description = <<-EOT
    PEM contents of the internal/private CA root (and any intermediates) that signed the
    server cert. Bundled into the test-client Lambda so it can validate the API's TLS cert.
    Paste the contents of ca.crt produced by the README openssl steps.
  EOT
  type        = string
  default     = ""
}

variable "tags" {
  description = "Additional tags merged into the provider default_tags."
  type        = map(string)
  default     = {}
}
