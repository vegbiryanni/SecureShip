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
                    terraform version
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
                dir('infra') {
                    sh '''#!/bin/sh
                        set -eu
                        terraform fmt -check -recursive
                        terraform init -backend=false -input=false
                        terraform validate -no-color
                    '''
                }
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
                    docker save "$IMAGE_NAME:$IMAGE_TAG" --output image.tar
                    echo "$IMAGE_TAG" > image-tag.txt
                '''
                stash name: 'scanned-image', includes: 'image.tar,image-tag.txt', useDefaultExcludes: false
            }
            post { always { cleanWs() } }
        }

        stage('Publish to ECR') {
            when { branch 'main' }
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
                    docker load --input image.tar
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
