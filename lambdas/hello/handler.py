import json


def handler(event, context):
    """Backend behind the regional API Gateway. Returns a small JSON echo so we can
    confirm the full path (custom domain -> API GW -> Lambda) works end to end."""
    request_context = event.get("requestContext", {})
    identity = request_context.get("identity", {})

    body = {
        "message": "Hello from the internal regional API Gateway backend",
        "path": event.get("path"),
        "httpMethod": event.get("httpMethod"),
        "sourceIp": identity.get("sourceIp"),
        "domainName": request_context.get("domainName"),
        "stage": request_context.get("stage"),
    }

    return {
        "statusCode": 200,
        "headers": {"Content-Type": "application/json"},
        "body": json.dumps(body),
    }
