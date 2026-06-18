import json
import os
import ssl
import urllib.error
import urllib.request

API_URL = os.environ.get("API_URL", "")
# ca-bundle.pem is bundled into the deployment package by Terraform from
# var.private_ca_cert_pem so we can validate the internally signed server cert.
CA_BUNDLE = os.path.join(os.path.dirname(__file__), "ca-bundle.pem")


def _build_ssl_context():
    ctx = ssl.create_default_context()
    # Keep the public roots, and additionally trust the internal/private CA.
    if os.path.exists(CA_BUNDLE) and os.path.getsize(CA_BUNDLE) > 50:
        try:
            ctx.load_verify_locations(cafile=CA_BUNDLE)
        except ssl.SSLError as exc:
            print(f"warning: could not load private CA bundle: {exc}")
    return ctx


def _maybe_json(text):
    try:
        return json.loads(text)
    except (ValueError, TypeError):
        return text


def handler(event, context):
    """Invoke the internal API endpoint from inside the VPC and report the result.

    Override the target by passing {"url": "https://..."} in the event payload;
    otherwise the API_URL env var (the custom domain endpoint) is used."""
    url = (event or {}).get("url") or API_URL
    if not url:
        return {"ok": False, "error": "no url provided and API_URL env var is empty"}

    ctx = _build_ssl_context()
    req = urllib.request.Request(url, headers={"Accept": "application/json"})

    try:
        with urllib.request.urlopen(req, timeout=10, context=ctx) as resp:
            payload = resp.read().decode("utf-8", errors="replace")
            return {
                "ok": True,
                "url": url,
                "status": resp.status,
                "body": _maybe_json(payload),
            }
    except urllib.error.HTTPError as exc:
        # Reached the API but got a non-2xx (e.g. 403 if the resource policy blocks us).
        payload = exc.read().decode("utf-8", errors="replace")
        return {
            "ok": False,
            "url": url,
            "status": exc.code,
            "body": _maybe_json(payload),
        }
    except Exception as exc:  # noqa: BLE001 - surface any TLS/DNS/connectivity error
        return {"ok": False, "url": url, "error": f"{type(exc).__name__}: {exc}"}
