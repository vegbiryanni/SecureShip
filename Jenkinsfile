pipeline {
    agent none

    options {
        disableConcurrentBuilds()
        timestamps()
        timeout(time: 45, unit: 'MINUTES')
        buildDiscarder(logRotator(numToKeepStr: '20'))
    }

    environment {
        IMAGE_NAME = 'secureship'
    }

    stages {
        stage('Preflight') {
            agent { label 'secureship-unprivileged' }
            steps {
                sh '''#!/bin/sh
                    set -eu
                    expected_terraform="$(tr -d '[:space:]' < .terraform-version)"
                    actual_terraform="$(terraform version | sed -n 's/^Terraform v//p' | head -n 1)"
                    if [ "$actual_terraform" != "$expected_terraform" ]; then
                        echo "Terraform version mismatch: expected $expected_terraform, found ${actual_terraform:-none}" >&2
                        exit 1
                    fi
                    echo "Terraform $actual_terraform matches .terraform-version"
                    terraform version
                    tflint --version
                    checkov --version
                    trivy --version
                    docker version
                '''
                script {
                    env.IMAGE_TAG = sh(returnStdout: true, script: 'git rev-parse HEAD').trim()
                }
            }
            post { always { cleanWs() } }
        }

        stage('Terraform validation') {
            agent { label 'secureship-unprivileged' }
            steps {
                sh '''#!/bin/sh
                    set -eu
                    terraform -chdir=infra fmt -check -recursive
                    terraform -chdir=infra init -backend=false -input=false -lockfile=readonly
                    terraform -chdir=infra validate -no-color
                    terraform -chdir=infra test -no-color
                    tflint --init --config="$PWD/.tflint.hcl"
                    tflint --recursive --config="$PWD/.tflint.hcl"
                '''
            }
            post { always { cleanWs() } }
        }

        stage('IaC security gate') {
            agent { label 'secureship-unprivileged' }
            steps {
                sh 'checkov -d infra --framework terraform --config-file .checkov.yaml --quiet'
            }
            post { always { cleanWs() } }
        }

        stage('Source security gate') {
            agent { label 'secureship-unprivileged' }
            steps {
                sh '''#!/bin/sh
                    set -eu
                    trivy fs --scanners vuln,misconfig,secret --severity HIGH,CRITICAL --exit-code 1 --no-progress --skip-dirs .git --skip-dirs infra/.terraform .
                '''
            }
            post { always { cleanWs() } }
        }

        stage('Build and scan image') {
            agent { label 'secureship-unprivileged' }
            steps {
                sh '''#!/bin/sh
                    set -eu
                    docker build --pull --tag "$IMAGE_NAME:$IMAGE_TAG" .
                    trivy image --scanners vuln,misconfig --severity HIGH,CRITICAL --exit-code 1 --no-progress "$IMAGE_NAME:$IMAGE_TAG"
                    trivy image --format cyclonedx --output sbom.cdx.json "$IMAGE_NAME:$IMAGE_TAG"
                    digest="$(docker image inspect --format '{{.Id}}' "$IMAGE_NAME:$IMAGE_TAG")"
                    echo "$digest" > image-digest.txt
                    echo "$IMAGE_TAG" > image-tag.txt
                    docker save "$IMAGE_NAME:$IMAGE_TAG" --output image.tar
                '''
                stash name: 'scanned-image', includes: 'image.tar,image-tag.txt,image-digest.txt', useDefaultExcludes: false
                archiveArtifacts artifacts: 'sbom.cdx.json,image-tag.txt,image-digest.txt', fingerprint: true, allowEmptyArchive: false
            }
            post { always { cleanWs() } }
        }

        stage('Publish to ECR') {
            when {
                beforeAgent true
                allOf {
                    branch 'main'
                    not { changeRequest() }
                    expression { env.AWS_REGION && env.AWS_ACCOUNT_ID && env.ECR_REPOSITORY_URL }
                }
            }
            agent { label 'secureship-publisher' }
            steps {
                unstash 'scanned-image'
                sh '''#!/bin/sh
                    set -eu
                    : "${AWS_REGION:?Set AWS_REGION in the Jenkins publisher agent environment}"
                    : "${AWS_ACCOUNT_ID:?Set AWS_ACCOUNT_ID in Jenkins}"
                    : "${ECR_REPOSITORY_URL:?Set ECR_REPOSITORY_URL from Terraform output}"
                    case "$ECR_REPOSITORY_URL" in
                      "$AWS_ACCOUNT_ID".dkr.ecr."$AWS_REGION".*/*) ;;
                      *) echo "ECR URL account/region does not match configured values" >&2; exit 1 ;;
                    esac
                    aws sts get-caller-identity --query Account --output text | grep -Fx "$AWS_ACCOUNT_ID"
                    image_tag="$(cat image-tag.txt)"
                    image_digest="$(cat image-digest.txt)"
                    docker load --input image.tar
                    loaded_digest="$(docker image inspect --format '{{.Id}}' "$IMAGE_NAME:$image_tag")"
                    if [ "$loaded_digest" != "$image_digest" ]; then
                      echo "Loaded image digest does not match the scanned build artifact" >&2
                      exit 1
                    fi
                    registry="${ECR_REPOSITORY_URL%%/*}"
                    aws ecr get-login-password --region "$AWS_REGION" | docker login --username AWS --password-stdin "$registry"
                    docker tag "$IMAGE_NAME:$image_tag" "$ECR_REPOSITORY_URL:$image_tag"
                    docker push "$ECR_REPOSITORY_URL:$image_tag"
                '''
            }
            post { always { cleanWs() } }
        }
    }
}
