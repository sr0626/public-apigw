# Private hosted zone so api.sateesh-poc.com resolves only inside the VPC.
resource "aws_route53_zone" "private" {
  name          = var.hosted_zone_name
  comment       = "Private zone for internal API Gateway POC"
  force_destroy = true

  vpc {
    vpc_id = var.vpc_id
  }
}

# api.sateesh-poc.com -> regional custom-domain target.
# CNAME (rather than alias) is used so it resolves cleanly inside a private zone.
resource "aws_route53_record" "api" {
  zone_id = aws_route53_zone.private.zone_id
  name    = var.api_domain_name
  type    = "CNAME"
  ttl     = 60
  records = [aws_api_gateway_domain_name.this.regional_domain_name]
}

# ---------------------------------------------------------------------------
# Optional PUBLIC DNS (split-horizon) so on-prem / non-AWS internal clients can
# resolve api.sateesh-poc.com over the internet. Enable with enable_public_dns.
# The public record only governs name resolution; access is still gated by the
# IP-based resource policy (allowed_cidr_blocks) and by the client trusting the
# internal CA cert.
# ---------------------------------------------------------------------------
locals {
  # Reuse an existing public zone if its id was provided; otherwise create one.
  create_public_zone = var.enable_public_dns && var.public_hosted_zone_id == ""
  public_zone_id     = var.enable_public_dns ? (var.public_hosted_zone_id != "" ? var.public_hosted_zone_id : aws_route53_zone.public[0].zone_id) : ""
}

resource "aws_route53_zone" "public" {
  count = local.create_public_zone ? 1 : 0

  name    = var.hosted_zone_name
  comment = "Public zone for internal API Gateway POC (split-horizon)"
  # NOTE: for this to resolve on the internet, delegate the registrar's NS
  # records to the name servers output as public_zone_name_servers.
}

resource "aws_route53_record" "api_public" {
  count = var.enable_public_dns ? 1 : 0

  zone_id = local.public_zone_id
  name    = var.api_domain_name
  type    = "CNAME"
  ttl     = 60
  records = [aws_api_gateway_domain_name.this.regional_domain_name]
}
