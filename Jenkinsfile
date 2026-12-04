// CI/CD pipeline: test -> build -> push to ECR -> deploy to EKS with Helm -> smoke test
//
// AWS_REGION and EKS_CLUSTER_NAME come from the Jenkins service's environment,
// set by the Terraform bootstrap script. AWS credentials come from the
// instance's IAM role, so no keys are stored in Jenkins.

pipeline {
  agent any

  options {
    timestamps()
    disableConcurrentBuilds()
    buildDiscarder(logRotator(numToKeepStr: '20'))
    timeout(time: 20, unit: 'MINUTES')
  }

  // Check GitHub for new commits every ~2 minutes (outbound only, no webhook needed)
  triggers {
    pollSCM('H/2 * * * *')
  }

  environment {
    APP_NAME      = 'hello-world'
    NAMESPACE     = 'hello-world'
    CHART_PATH    = 'charts/hello-world'
    KUBECONFIG    = "${WORKSPACE}/.kube/config"
    DOCKER_CONFIG = "${WORKSPACE}/.docker"
  }

  stages {
    stage('Prepare') {
      steps {
        script {
          env.GIT_SHA        = sh(script: 'git rev-parse --short=7 HEAD', returnStdout: true).trim()
          env.IMAGE_TAG      = "${env.GIT_SHA}-${env.BUILD_NUMBER}"
          env.AWS_ACCOUNT_ID = sh(script: 'aws sts get-caller-identity --query Account --output text', returnStdout: true).trim()
          env.ECR_REGISTRY   = "${env.AWS_ACCOUNT_ID}.dkr.ecr.${env.AWS_REGION}.amazonaws.com"
          env.IMAGE_URI      = "${env.ECR_REGISTRY}/${env.APP_NAME}"
        }
        echo "Building ${APP_NAME} with tag ${IMAGE_TAG}"
      }
    }

    stage('Test') {
      steps {
        sh 'docker build --target test -t "$APP_NAME:test-$IMAGE_TAG" app'
      }
    }

    stage('Build image') {
      steps {
        sh 'docker build -t "$IMAGE_URI:$IMAGE_TAG" app'
      }
    }

    stage('Push to ECR') {
      steps {
        sh '''
          aws ecr get-login-password --region "$AWS_REGION" \
            | docker login --username AWS --password-stdin "$ECR_REGISTRY"
          docker push "$IMAGE_URI:$IMAGE_TAG"
        '''
      }
    }

    stage('Deploy to EKS') {
      steps {
        sh '''
          aws eks update-kubeconfig --region "$AWS_REGION" --name "$EKS_CLUSTER_NAME"

          helm upgrade --install "$APP_NAME" "$CHART_PATH" \
            --namespace "$NAMESPACE" \
            --set image.repository="$IMAGE_URI" \
            --set image.tag="$IMAGE_TAG" \
            --wait --timeout 5m

          kubectl rollout status deployment/"$APP_NAME" -n "$NAMESPACE" --timeout=120s
          kubectl get pods,hpa,ingress -n "$NAMESPACE" -o wide
        '''
      }
    }

    stage('Smoke test') {
      steps {
        sh '''
          for i in $(seq 1 30); do
            HOST=$(kubectl get ingress "$APP_NAME" -n "$NAMESPACE" \
              -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
            if [ -n "$HOST" ] && curl -fsS "http://$HOST/healthz" | grep -q "$IMAGE_TAG"; then
              echo "Live at http://$HOST serving $IMAGE_TAG"
              exit 0
            fi
            echo "Waiting for the ALB to serve $IMAGE_TAG (attempt $i of 30)"
            sleep 10
          done
          echo "Smoke test failed: the ALB never served $IMAGE_TAG"
          exit 1
        '''
      }
    }
  }

  post {
    success {
      echo "Deployed ${APP_NAME}:${IMAGE_TAG}"
    }
    always {
      sh 'docker logout "$ECR_REGISTRY" || true'
      sh 'docker image prune -f || true'
    }
  }
}