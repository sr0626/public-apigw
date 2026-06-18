# Internal Regional API Gateway POC

Terraform prototype for a **regional** API Gateway that:

- is fronted by a **custom domain** (`api.sateesh-poc.com`) using an **internally signed
  certificate** imported into **ACM**,
- is restricted to **internal clients** via an IP-based resource policy,
- is exercised by a **Lambda test client running inside your VPC**.

```
in-VPC test Lambda ──HTTPS──> api.sateesh-poc.com (private Route53 zone)
                                     │  CNAME
                                     ▼
                          REGIONAL custom domain (ACM cert)
                                     │  base-path mapping
                                     ▼
                          REGIONAL REST API  ── resource policy: allow only
                                     │            allowed_cidr_blocks (NAT EIP)
                                     ▼
                              backend "hello" Lambda
```

## Architecture notes

- The API is a **regional** (publicly routable) endpoint, as requested. "Internal only" is
  enforced by a resource policy that **denies any source IP outside `allowed_cidr_blocks`**.
- The test-client Lambda sits in **private subnets** and reaches the API through a **NAT
  gateway**. The NAT gateway's Elastic IP must be listed in `allowed_cidr_blocks`, otherwise
  the API returns `403`.
- `api.sateesh-poc.com` resolves via a **private Route53 hosted zone** associated with your
  VPC, so the name only resolves internally.
- Because the cert is signed by your **private CA**, the Lambda must trust that CA. Its root
  cert is bundled into the Lambda package from `private_ca_cert_pem`.

---

## Prerequisites

Before `terraform apply` you must have:

1. **Terraform** `>= 1.5`, the **AWS CLI**, and **openssl** installed.
2. **AWS credentials** for the target account/region (`aws sts get-caller-identity` works).
3. An existing **VPC** and **subnet IDs** (Terraform does not create the VPC).
4. **An ACM certificate ARN** for `api.sateesh-poc.com`, created by **Step 1 + Step 2 below**.
   This is the key prerequisite — the custom domain will not deploy without it.

> The certificate is **self-managed / internally signed** and lives in a local `pki/`
> directory that is **git-ignored** (it contains private keys). Generate it fresh on the
> machine you deploy from; do not commit it.

The deploy order is therefore: **Step 1** (make the cert) → **Step 2** (import to ACM, get
the ARN) → **Step 3** (put the ARN + your VPC details in `terraform.tfvars`) → **Step 4**
(`terraform apply`).

---

## Step 1 — Create the internal/private CA and server certificate (openssl)

Run these locally. They produce a self-managed private CA and a server cert for
`api.sateesh-poc.com`, then import it into ACM.

```bash
mkdir -p pki && cd pki

# 1. Private CA key + self-signed root certificate (10 years)
openssl genrsa -out ca.key 4096

openssl req -x509 -new -nodes -key ca.key -sha256 -days 3650 \
  -subj "/C=US/O=Sateesh POC/CN=Sateesh POC Internal Root CA" \
  -out ca.crt

# 2. Server private key + CSR for the API domain
openssl genrsa -out server.key 2048

openssl req -new -key server.key \
  -subj "/C=US/O=Sateesh POC/CN=api.sateesh-poc.com" \
  -out server.csr

# 3. Sign the server cert with the CA, including a SAN (required by modern TLS clients)
cat > server_ext.cnf <<'EOF'
basicConstraints = CA:FALSE
keyUsage = digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth
subjectAltName = DNS:api.sateesh-poc.com
EOF

openssl x509 -req -in server.csr -CA ca.crt -CAkey ca.key -CAcreateserial \
  -days 825 -sha256 -extfile server_ext.cnf -out server.crt

# 4. Sanity check
openssl verify -CAfile ca.crt server.crt
```

## Step 2 — Import the certificate into ACM

```bash
aws acm import-certificate \
  --region us-east-1 \
  --certificate     fileb://server.crt \
  --private-key     fileb://server.key \
  --certificate-chain fileb://ca.crt \
  --tags Key=name,Value=sateesh Key=purpose,Value=poc Key=source,Value=manual
```

Copy the returned `CertificateArn` — that is your `acm_certificate_arn`.

---

## Step 3 — Configure Terraform

```bash
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars`:

- `acm_certificate_arn` — the ARN from Step 2.
- `vpc_id` / `subnet_ids` — your VPC and **private (NAT-routed)** subnets.
- `allowed_cidr_blocks` — include your **NAT gateway Elastic IP** (e.g. `203.0.113.10/32`).
- `private_ca_cert_pem` — paste the contents of `pki/ca.crt` (heredoc form shown in the example).

## Step 4 — Deploy

```bash
terraform init
terraform plan
terraform apply
```

## Step 5 — Test from inside the VPC

```bash
# Uses the output command:
aws lambda invoke \
  --region us-east-1 \
  --function-name internal-apigw-poc-test-client \
  --payload '{}' --cli-binary-format raw-in-base64-out \
  /dev/stdout
```

Expected success (HTTPS validated against your private CA, request allowed by the policy):

```json
{"ok": true, "url": "https://api.sateesh-poc.com/", "status": 200,
 "body": {"message": "Hello from the internal regional API Gateway backend", ...}}
```

### Verifying the restriction works

- Call `https://api.sateesh-poc.com/` from an IP **not** in `allowed_cidr_blocks` → `403`
  (`User is not authorized`).
- Invoke the test Lambda → `200`, because its NAT egress IP is allowed.

---

## Allowing on-prem / non-AWS internal clients

The resource policy is purely **source-IP based**, so any internal client can use the API —
it does not have to be in AWS. Three things must line up:

1. **Access (IP allowlist).** A regional (public) API sees the client's **public egress IP**
   (the corporate NAT / firewall / VPN public IP), not its internal `10.x`/`192.168.x` address.
   Find it with `curl -s ifconfig.me` from that network and add it to `allowed_cidr_blocks`:
   ```hcl
   allowed_cidr_blocks = [
     "198.51.100.0/24", # corporate office egress range
     "203.0.113.7/32",  # VPN concentrator public IP
   ]
   ```
2. **DNS.** `api.sateesh-poc.com` lives in a **private** Route53 zone (VPC-only), so on-prem
   clients can't resolve it by default. Either:
   - have them call the public `execute-api` URL (`https://<api-id>.execute-api.<region>.amazonaws.com/<stage>/`),
     which resolves on public DNS and uses AWS's trusted cert; **or**
   - enable the **public split-horizon record** so the custom domain resolves on the internet:
     ```hcl
     enable_public_dns     = true
     public_hosted_zone_id = "Z0123..." # existing public zone, OR leave unset to create one
     ```
     If Terraform creates the zone, delegate your registrar's NS records to the
     `public_zone_name_servers` output, or it won't resolve.
3. **TLS trust.** When clients use the **custom domain**, they receive your **internally
   signed** cert, so each client must trust your **private CA root** (`pki/ca.crt`) in its
   trust store. The `execute-api` URL avoids this (AWS public cert).

| Client uses | DNS needed | Cert trust needed | Still needs IP allowlisted |
|---|---|---|---|
| `execute-api` URL | none (public) | none (AWS cert) | yes |
| `api.sateesh-poc.com` | public record (`enable_public_dns`) or resolver | private CA root | yes |

---

## Files

| File | Purpose |
|------|---------|
| `providers.tf` / `versions.tf` | AWS provider (us-east-1) + default tags, version pins |
| `variables.tf` | Input variables |
| `api_gateway.tf` | Regional REST API, `/hello` + proxy routing, IP resource policy, stage |
| `backend_lambda.tf` | "Hello" backend Lambda + API GW permission |
| `custom_domain.tf` | Regional custom domain + base-path mapping (ACM cert) |
| `dns.tf` | Private Route53 zone + CNAME, optional public split-horizon record |
| `test_client.tf` | In-VPC test-client Lambda (+ SG, CA bundle) |
| `outputs.tf` | Endpoints + invoke command |
| `lambdas/` | Lambda source code |
| `terraform.tfvars.example` | Template for your real values (copy to `terraform.tfvars`) |
| `.gitignore` | Keeps state, real `*.tfvars`, build zips and `pki/` keys out of git |

## Before publishing to a public repo

This repo is safe to publish **as long as you never commit real values or secrets**. The
included `.gitignore` already excludes them, but verify before the first push:

- **`terraform.tfvars`** holds your account ID, VPC/subnet IDs and cert ARN — **ignored**.
  Only `terraform.tfvars.example` (placeholders) is committed.
- **`pki/`** holds your CA/server certs **and private keys** — **fully ignored**. Generate
  it locally as a deploy prerequisite (Step 1); never commit it.
- **`*.tfstate`** can contain secrets and real identifiers — **ignored**. Use a remote
  backend (e.g. S3 + DynamoDB lock) for real use.
- **`build/`** Lambda zips (including the generated `ca-bundle.pem`) — **ignored**.

Quick safety check before committing:

```bash
git init
git add -A
git status            # confirm terraform.tfvars, pki/, *.tfstate are NOT staged
git ls-files | grep -Ei 'tfvars$|tfstate|\.key$|\.pem$|^pki/' && echo "STOP: secrets staged" || echo "clean"
```

Add a `LICENSE` of your choice before publishing if you want others to reuse it.

## Cleanup

```bash
terraform destroy
```

The ACM-imported cert is **not** managed by Terraform; delete it separately if desired:

```bash
aws acm delete-certificate --region us-east-1 --certificate-arn <arn>
```
