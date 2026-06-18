data "archive_file" "backend" {
  type        = "zip"
  output_path = "${path.module}/build/backend.zip"

  source {
    content  = file("${path.module}/lambdas/hello/handler.py")
    filename = "handler.py"
  }
}

resource "aws_lambda_function" "backend" {
  function_name    = "${var.name_prefix}-backend"
  role             = aws_iam_role.backend_lambda.arn
  handler          = "handler.handler"
  runtime          = "python3.12"
  filename         = data.archive_file.backend.output_path
  source_code_hash = data.archive_file.backend.output_base64sha256
  timeout          = 10
}

resource "aws_cloudwatch_log_group" "backend" {
  name              = "/aws/lambda/${aws_lambda_function.backend.function_name}"
  retention_in_days = 14
}

# Allow API Gateway to invoke the backend Lambda.
resource "aws_lambda_permission" "apigw_invoke_backend" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.backend.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.this.execution_arn}/*/*"
}
