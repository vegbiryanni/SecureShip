# SecureShip

**[Test evidence · Jenkins builds, container health, SBOM and scan comparison](evidence/README.md)**

**Container security and delivery with Jenkins, Terraform and Amazon ECR**

SecureShip separates the work of building a container from the authority to publish it. Jenkins checks the infrastructure and source, builds the image, scans it and generates a software bill of materials (SBOM). For trusted builds on `main`, a dedicated publisher loads the scanned image, checks its identity and pushes it to Amazon ECR under the Git commit SHA.

[Architecture](#architecture) · [Security gates](#security-gates) · [Validation results](#validation-results) · [Run the checks](#run-the-checks) · [Configure publishing](#configure-publishing)

## Architecture

```mermaid
flowchart TD
    Git["Git commit or pull request"] --> Checks
    subgraph Build["Build and scan agents"]
        Checks["Terraform tests and TFLint"] --> Policy["Checkov and Trivy source scan"]
        Policy --> Image["Docker build and Trivy image scan"]
        Image --> Bundle["Save image, ID and commit tag"]
    end
    Bundle --> Archive["Archive SBOM, image ID and tag"]
    Archive -->|"Trusted main build only"| Verify
    subgraph Publisher["Dedicated publisher agent"]
        Verify["Load image and compare IDs"] --> Push["Authenticate and push"]
    end
    Push --> ECR["Amazon ECR · immutable tags"]
    classDef check fill:#dbeafe,stroke:#2563eb,color:#172554
    classDef publish fill:#ccfbf1,stroke:#0f766e,color:#134e4a
    classDef registry fill:#ede9fe,stroke:#7c3aed,color:#3b0764
    class Checks,Policy,Image,Bundle check
    class Verify,Push publish
    class ECR registry
```

The [Jenkinsfile](Jenkinsfile) evaluates the branch and change-request conditions before allocating the publisher. Pull requests can exercise the build and scan stages while the ECR role stays on a separate EC2 instance.

### What crosses the agent boundary

| Artifact | Purpose |
| --- | --- |
| `image.tar` | Transfers the image produced by the build stage so the publisher can load it directly. |
| `image-digest.txt` | Records Docker's local image ID at build time. A mismatch after `docker load` stops publication. |
| `image-tag.txt` | Carries the source commit SHA used as the immutable ECR tag. |
| `sbom.cdx.json` | Lists the image components in CycloneDX format. Jenkins archives it alongside the image ID and tag. |

The ID comparison checks the transfer between agents. The registry manifest digest is a separate identifier for downstream deployments. Because the image and ID travel together, this check relies on the integrity of the Jenkins controller and artifact storage. The [CI threat model](docs/ci-threat-model.md) covers these trust assumptions.

## Security gates

A failing command stops the pipeline. The [security policy](docs/security-policy.md) defines thresholds and the review process for time-limited exceptions.

| Stage | Required outcome |
| --- | --- |
| **1. Preflight** | Terraform matches [the pinned version](.terraform-version). TFLint, Checkov, Trivy and Docker respond to version checks. |
| **2. Terraform validation** | Formatting, initialization with the provider lock file in read-only mode, validation, configuration tests and recursive TFLint checks pass. |
| **3. Infrastructure policy** | Checkov completes the Terraform scan with zero failed policies. |
| **4. Source scan** | Trivy finds no HIGH or CRITICAL vulnerabilities, misconfigurations or secrets in the scanned files. |
| **5. Build and scan** | The Docker build succeeds, the image passes the HIGH and CRITICAL vulnerability and misconfiguration checks, and Jenkins saves the artifacts. |
| **6. Publish to ECR** | Only `main` builds qualify. Jenkins skips this stage for change requests. The publisher checks the AWS account, registry configuration and loaded image ID before pushing. |

## Validation results

**Terminal screenshots** · [Checkov](evidence/screenshots/checkov.png) · [TFLint](evidence/screenshots/tflint.png) · [Trivy source](evidence/screenshots/trivy-fs.png) · [Trivy image](evidence/screenshots/trivy-image.png)

The scanner rows reflect the [December 30, 2026 rerun](evidence/README.md#scanner-terminal-results). See the [earlier validation record](docs/validation.md) for the December 26 checks.

| Check | Recorded result |
| --- | --- |
| Terraform and TFLint | All 5 configuration tests passed with 36 assertions. TFLint reported 0 issues. |
| Checkov | 34 passed, 0 failed, 0 skipped |
| Trivy | 0 HIGH or CRITICAL findings in the filesystem and image scans |
| Image transfer and SBOM | Docker preserved the image ID through save and load. The CycloneDX inventory listed 72 components. |
| Container smoke test | HTTP 200, healthy container, NGINX running as UID 101 |
| Jenkinsfile | Declarative lint passed. The shell commands in stages 1–5 exited successfully, and the publishing script passed `sh -n`. |

### Fixing 19 HIGH findings

The initial scan of `nginx:1.30.8-alpine3.24` flagged 19 HIGH vulnerabilities in packages including BusyBox, OpenSSL libraries and libxml2. The [Dockerfile](Dockerfile) moved to `nginx:1.30.9-alpine3.24` and applies Alpine package updates during the build. The recorded rescan found **zero HIGH or CRITICAL vulnerabilities** with the original severity threshold.

## Run the checks

From the repository root, use Terraform **1.16.5**, TFLint, Checkov, Trivy and Docker. The [setup guide](docs/setup.md) covers prerequisites and agent configuration. Scanner results can change as vulnerability databases and package versions change.

### Infrastructure and source

```sh
terraform -chdir=infra fmt -check -recursive
terraform -chdir=infra init -backend=false -input=false -lockfile=readonly
terraform -chdir=infra validate
terraform -chdir=infra test
tflint --init --config="$PWD/.tflint.hcl"
tflint --recursive --config="$PWD/.tflint.hcl"
checkov -d infra --framework terraform --config-file .checkov.yaml
trivy fs --scanners vuln,misconfig,secret --severity HIGH,CRITICAL --exit-code 1 \
  --skip-dirs .git --skip-dirs infra/.terraform .
```

The [Terraform tests](infra/tests/secureship.tftest.hcl) check ECR settings, lifecycle retention, input validation, the EC2 trust policy and the publisher's allowed actions.

### Image and software inventory

```sh
docker build --pull -t secureship:local .
trivy image --scanners vuln,misconfig --severity HIGH,CRITICAL --exit-code 1 secureship:local
trivy image --format cyclonedx --output sbom.cdx.json secureship:local
docker image inspect --format '{{.Id}}' secureship:local
```

To try the [sample service](app/index.html), run the container in the foreground, open `http://127.0.0.1:8080/` and press Ctrl+C in the terminal when finished.

```sh
docker run --rm -p 127.0.0.1:8080:8080 secureship:local
```

## Configure publishing

The [Terraform configuration](infra/main.tf) defines an ECR repository with immutable tags, scan-on-push, KMS encryption and a default retention limit of 20 images. It also defines the EC2 instance profile and [publisher permissions](docs/iam-policy.md). A separate release workflow can use the published image for an application deployment.

1. **Provision the registry and role.** Follow the [setup guide](docs/setup.md). Review storage and agent costs, protect Terraform state and configure a locked, encrypted backend for shared environments.
2. **Separate the agents.** Assign build jobs to `secureship-unprivileged`. Attach the instance profile only to the dedicated `secureship-publisher` EC2 agent. Keep Docker daemons separate and use the instance role for temporary credentials.
3. **Protect the pipeline.** Require reviews on `main`, use a trusted Jenkinsfile for pull requests and restrict access to the publisher agent. Configure the Pipeline, Timestamper and Workspace Cleanup plugins.
4. **Set the target.** Set `AWS_REGION` to the repository region. Populate `AWS_ACCOUNT_ID` and `ECR_REPOSITORY_URL` from the [Terraform outputs](infra/outputs.tf). Keep static AWS keys out of the repository and Jenkins credentials.

[Setup and cleanup](docs/setup.md#costs-state-and-cleanup) · [CI threat model](docs/ci-threat-model.md) · [Security policy](docs/security-policy.md) · [MIT license](LICENSE)
