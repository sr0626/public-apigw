# Security group for the test-client Lambda: egress only (HTTPS out to the API).
resource "aws_security_group" "test_client" {
  name        = "${var.name_prefix}-test-client"
  description = "Egress for the in-VPC API test-client Lambda"
  vpc_id      = var.vpc_id

  egress {
    description = "HTTPS to the regional API Gateway endpoint"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# Package handler + the private CA bundle so TLS validation succeeds.
data "archive_file" "test_client" {
  type        = "zip"
  output_path = "${path.module}/build/test_client.zip"

  source {
    content  = file("${path.module}/lambdas/test_client/handler.py")
    filename = "handler.py"
  }

  source {
    content  = var.private_ca_cert_pem != "" ? var.private_ca_cert_pem : "# no CA provided\n"
    filename = "ca-bundle.pem"
  }
}

resource "aws_lambda_function" "test_client" {
  function_name    = "${var.name_prefix}-test-client"
  role             = aws_iam_role.test_client_lambda.arn
  handler          = "handler.handler"
  runtime          = "python3.12"
  filename         = data.archive_file.test_client.output_path
  source_code_hash = data.archive_file.test_client.output_base64sha256
  timeout          = 15

  vpc_config {
    subnet_ids         = var.subnet_ids
    security_group_ids = [aws_security_group.test_client.id]
  }

  environment {
    variables = {
      API_URL = "https://${var.api_domain_name}/hello"
    }
  }

  depends_on = [
    aws_iam_role_policy_attachment.test_client_vpc,
  ]
}

resource "aws_cloudwatch_log_group" "test_client" {
  name              = "/aws/lambda/${aws_lambda_function.test_client.function_name}"
  retention_in_days = 14
}
