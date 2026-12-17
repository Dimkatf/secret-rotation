pipeline {
    agent any

    parameters {
        choice(name: 'ACTION', choices: ['status', 'rotate', 'rollback'], description: 'Действие')
        string(name: 'SECRET_NAME', defaultValue: 'db_password', description: 'Имя секрета')
        booleanParam(name: 'DRY_RUN', defaultValue: false, description: 'Только показать, не менять')
    }

    stages {
        stage('Checkout') {
            steps {
                sh 'echo "Workspace: $(pwd)"'
                sh 'ls -la'
            }
        }

        stage('Validate') {
            steps {
                sh 'test -x /home/dchernyaev/secret-rotation/rotator/rotate.sh'
                sh 'docker ps --filter label=secrets=${SECRET_NAME} --format "{{.Names}}" | grep -q .'
            }
        }

        stage('Run') {
            steps {
                script {
                    if (params.DRY_RUN) {
                        echo "DRY_RUN: would run ${params.ACTION} ${params.SECRET_NAME}"
                    } else {
                        sh "cd /home/dchernyaev/secret-rotation && ./rotator/rotate.sh ${params.ACTION} ${params.SECRET_NAME}"
                    }
                }
            }
        }

        stage('Verify') {
            steps {
                sh "cd /home/dchernyaev/secret-rotation && ./rotator/rotate.sh status ${params.SECRET_NAME}"
            }
        }
    }

    post {
        success { echo "Pipeline OK" }
        failure { echo "Pipeline FAILED — смотри logs/rotations.log" }
    }
}
