# Security Policy

## Scope

This repository contains OpenTofu/Terraform infrastructure modules and CI/CD pipelines for provisioning Azure Kubernetes Service clusters. The security policy covers:

- Vulnerabilities in the `modules/aks-cluster` module that could result in misconfigured or insecure AKS clusters
- Security issues in the GitHub Actions pipeline (e.g. credential exposure, injection risks)
- Insecure default variable values or missing input validation that could be exploited by a caller

Issues in provisioned Azure infrastructure that are not caused by this module (e.g. operator misconfiguration, network-level vulnerabilities) are out of scope.

## Supported versions

| Version | Supported |
|---|---|
| `v1.x` (latest) | Yes |
| Older tags | No — upgrade to the latest release |

Always pin to the latest supported tag in your module source reference. Unpinned references (`?ref=main`) are not supported and will not receive security fixes.

## Reporting a vulnerability

**Do not open a public GitHub issue for security vulnerabilities.** Public disclosure before a fix is available puts all teams consuming this module at risk.

To report a vulnerability:

1. Navigate to the **Security** tab of this repository
2. Select **Advisories → Report a vulnerability**
3. Fill in the advisory form with as much detail as possible:
   - Affected module version(s) and the relevant resource or variable
   - Description of the vulnerability and potential impact
   - Steps to reproduce or a proof-of-concept configuration
   - Suggested remediation if you have one

Alternatively, email the platform team directly at the address listed in the internal team directory.

## Response timeline

| Stage | Target |
|---|---|
| Acknowledgement | Within 2 business days |
| Initial assessment and severity triage | Within 5 business days |
| Fix or mitigation available | Dependent on severity — critical within 7 days |
| Public disclosure (coordinated) | After fix is released and consumers have had time to upgrade |

## Severity assessment

Reported issues are assessed using the [CVSS v3.1](https://www.first.org/cvss/calculator/3.1) scoring framework. Severity levels map to:

| CVSS Score | Severity | Example |
|---|---|---|
| 9.0 – 10.0 | Critical | Default values that expose the API server publicly with no auth |
| 7.0 – 8.9 | High | Module enables local accounts that bypass Azure AD RBAC |
| 4.0 – 6.9 | Medium | Missing network policy allowing unrestricted pod-to-pod traffic |
| 0.1 – 3.9 | Low | Informational misconfiguration flagged by a scanner |

## Security design principles

This module is built on the following security assumptions. Deviating from them without understanding the consequences may introduce risk:

- **No service principals** — the cluster uses a SystemAssigned managed identity. Callers should not disable this.
- **RBAC is on by default** — `enable_azure_rbac = true` disables local cluster accounts. This should never be set to `false` in production.
- **OIDC is always enabled** — `oidc_issuer_enabled` and `workload_identity_enabled` are hardcoded to `true` and cannot be disabled via variables. Pod workloads should use federated identity rather than mounted secrets.
- **Network policy is enforced** — Calico is set as the network policy engine. Changing `network_config.policy` to `none` removes all pod-to-pod traffic restrictions.
- **API server access** — the `api_server_authorized_ip_ranges` variable defaults to empty (unrestricted). Production deployments must restrict this to known CIDRs.