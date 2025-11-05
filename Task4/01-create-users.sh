#!/bin/bash

# Скрипт для создания пользователей Kubernetes для PropDevelopment
# Использует сертификаты для аутентификации пользователей

set -e

CLUSTER_NAME="propdevelopment-cluster"
CA_CERT="/etc/kubernetes/pki/ca.crt"
CA_KEY="/etc/kubernetes/pki/ca.key"
USERS_DIR="./users"

# Создаём директорию для пользовательских сертификатов
mkdir -p $USERS_DIR

echo "=== Создание пользователей Kubernetes для PropDevelopment ==="

# Функция для создания пользователя
create_user() {
    local USERNAME=$1
    local GROUP=$2
    local USER_DIR="$USERS_DIR/$USERNAME"

    echo "Создание пользователя: $USERNAME (группа: $GROUP)"

    mkdir -p $USER_DIR

    # Генерируем приватный ключ
    openssl genrsa -out $USER_DIR/$USERNAME.key 2048

    # Создаём запрос на сертификат (CSR)
    openssl req -new -key $USER_DIR/$USERNAME.key \
        -out $USER_DIR/$USERNAME.csr \
        -subj "/CN=$USERNAME/O=$GROUP"

    # Подписываем сертификат с помощью CA кластера
    openssl x509 -req -in $USER_DIR/$USERNAME.csr \
        -CA $CA_CERT -CAkey $CA_KEY \
        -CAcreateserial \
        -out $USER_DIR/$USERNAME.crt -days 365

    # Создаём kubeconfig для пользователя
    kubectl config set-cluster $CLUSTER_NAME \
        --certificate-authority=$CA_CERT \
        --server=https://k8s.propdevelopment.ru:6443 \
        --kubeconfig=$USER_DIR/$USERNAME-kubeconfig

    kubectl config set-credentials $USERNAME \
        --client-certificate=$USER_DIR/$USERNAME.crt \
        --client-key=$USER_DIR/$USERNAME.key \
        --kubeconfig=$USER_DIR/$USERNAME-kubeconfig

    kubectl config set-context $USERNAME-context \
        --cluster=$CLUSTER_NAME \
        --user=$USERNAME \
        --kubeconfig=$USER_DIR/$USERNAME-kubeconfig

    kubectl config use-context $USERNAME-context \
        --kubeconfig=$USER_DIR/$USERNAME-kubeconfig

    echo "✓ Пользователь $USERNAME создан"
    echo "  Kubeconfig: $USER_DIR/$USERNAME-kubeconfig"
    echo ""
}

# ============================================================
# 1. РАЗРАБОТЧИКИ - ДОМЕН ПРОДАЖ (sales-developers)
# ============================================================
echo "--- Создание разработчиков домена продаж ---"
create_user "dev-sales-vitrina-1" "sales-developers"
create_user "dev-sales-vitrina-2" "sales-developers"
create_user "dev-sales-tour-1" "sales-developers"
create_user "dev-sales-tour-2" "sales-developers"
create_user "dev-sales-deal-1" "sales-developers"

# ============================================================
# 2. РАЗРАБОТЧИКИ - ДОМЕН ЖКУ (housing-developers)
# ============================================================
echo "--- Создание разработчиков домена ЖКУ ---"
create_user "dev-housing-mobile-1" "housing-developers"
create_user "dev-housing-mobile-2" "housing-developers"
create_user "dev-housing-smarthome-1" "housing-developers"
create_user "dev-housing-smarthome-2" "housing-developers"

# ============================================================
# 3. РАЗРАБОТЧИКИ - ФИНАНСОВЫЙ ДОМЕН (finance-developers)
# ============================================================
echo "--- Создание разработчиков финансового домена ---"
create_user "dev-finance-accounting-1" "finance-developers"
create_user "dev-finance-accounting-2" "finance-developers"

# ============================================================
# 4. РАЗРАБОТЧИКИ - ДОМЕН ДАННЫХ (data-developers)
# ============================================================
echo "--- Создание разработчиков домена данных ---"
create_user "dev-data-bi-1" "data-developers"
create_user "dev-data-bi-2" "data-developers"

# ============================================================
# 5. DEVOPS КОМАНДА (devops-team)
# ============================================================
echo "--- Создание DevOps команды ---"
create_user "devops-engineer-1" "devops-team"
create_user "devops-engineer-2" "devops-team"
create_user "devops-engineer-3" "devops-team"
create_user "devops-senior" "devops-team"

# ============================================================
# 6. КОМАНДА ПОДДЕРЖКИ (support-team)
# ============================================================
echo "--- Создание команды поддержки ---"
create_user "support-specialist-1" "support-team"
create_user "support-specialist-2" "support-team"
create_user "support-specialist-3" "support-team"

# ============================================================
# 7. КОМАНДА МОНИТОРИНГА (monitoring-team)
# ============================================================
echo "--- Создание команды мониторинга ---"
create_user "monitoring-engineer-1" "monitoring-team"
create_user "monitoring-engineer-2" "monitoring-team"

# ============================================================
# 8. КОМАНДА БЕЗОПАСНОСТИ (security-team)
# ============================================================
echo "--- Создание команды безопасности ---"
create_user "security-specialist" "security-team"
create_user "security-assistant" "security-team"

# ============================================================
# 9. СЕТЕВЫЕ АДМИНИСТРАТОРЫ (network-admins)
# ============================================================
echo "--- Создание сетевых администраторов ---"
create_user "network-admin-1" "network-admins"
create_user "network-admin-2" "network-admins"

# ============================================================
# 10. АДМИНИСТРАТОРЫ ХРАНИЛИЩА (storage-admins)
# ============================================================
echo "--- Создание администраторов хранилища ---"
create_user "storage-admin-1" "storage-admins"
create_user "storage-admin-2" "storage-admins"

# ============================================================
# 11. ЛИДЫ ДОМЕНОВ (domain-leads)
# ============================================================
echo "--- Создание лидов доменов ---"
create_user "domain-lead-sales" "domain-leads"
create_user "domain-lead-housing" "domain-leads"
create_user "domain-lead-finance" "domain-leads"
create_user "domain-lead-data" "domain-leads"

# ============================================================
# 12. АДМИНИСТРАТОРЫ ПЛАТФОРМЫ (platform-admins)
# ============================================================
echo "--- Создание администраторов платформы ---"
create_user "cto" "platform-admins"
create_user "chief-architect" "platform-admins"
create_user "senior-devops-lead" "platform-admins"

# ============================================================
# 13. SERVICE ACCOUNTS ДЛЯ CI/CD
# ============================================================
echo "--- Создание ServiceAccounts для CI/CD ---"
kubectl create serviceaccount gitlab-runner -n sales --dry-run=client -o yaml | kubectl apply -f -
kubectl create serviceaccount gitlab-runner -n housing --dry-run=client -o yaml | kubectl apply -f -
kubectl create serviceaccount gitlab-runner -n finance --dry-run=client -o yaml | kubectl apply -f -
kubectl create serviceaccount gitlab-runner -n data --dry-run=client -o yaml | kubectl apply -f -

kubectl create serviceaccount jenkins-agent -n sales --dry-run=client -o yaml | kubectl apply -f -
kubectl create serviceaccount jenkins-agent -n housing --dry-run=client -o yaml | kubectl apply -f -
kubectl create serviceaccount jenkins-agent -n finance --dry-run=client -o yaml | kubectl apply -f -
kubectl create serviceaccount jenkins-agent -n data --dry-run=client -o yaml | kubectl apply -f -

# ============================================================
# 14. SERVICE ACCOUNTS ДЛЯ МОНИТОРИНГА
# ============================================================
echo "--- Создание ServiceAccounts для мониторинга ---"
kubectl create serviceaccount prometheus -n monitoring --dry-run=client -o yaml | kubectl apply -f -
kubectl create serviceaccount grafana -n monitoring --dry-run=client -o yaml | kubectl apply -f -

# ============================================================
# 15. SERVICE ACCOUNTS ДЛЯ ПРИЛОЖЕНИЙ
# ============================================================
echo "--- Создание ServiceAccounts для приложений ---"

# Sales domain
kubectl create serviceaccount sales-showcase-sa -n sales --dry-run=client -o yaml | kubectl apply -f -
kubectl create serviceaccount sales-tour-sa -n sales --dry-run=client -o yaml | kubectl apply -f -
kubectl create serviceaccount sales-deal-sa -n sales --dry-run=client -o yaml | kubectl apply -f -

# Housing domain
kubectl create serviceaccount housing-mobile-sa -n housing --dry-run=client -o yaml | kubectl apply -f -
kubectl create serviceaccount housing-smarthome-sa -n housing --dry-run=client -o yaml | kubectl apply -f -
kubectl create serviceaccount housing-intercom-sa -n housing --dry-run=client -o yaml | kubectl apply -f -
kubectl create serviceaccount housing-gate-sa -n housing --dry-run=client -o yaml | kubectl apply -f -

# Finance domain
kubectl create serviceaccount finance-accounting-sa -n finance --dry-run=client -o yaml | kubectl apply -f -
kubectl create serviceaccount finance-payment-sa -n finance --dry-run=client -o yaml | kubectl apply -f -

# Data domain
kubectl create serviceaccount data-bi-sa -n data --dry-run=client -o yaml | kubectl apply -f -
kubectl create serviceaccount data-warehouse-sa -n data --dry-run=client -o yaml | kubectl apply -f -

echo ""
echo "=== Создание пользователей завершено ==="
echo ""
echo "Сводка:"
echo "  - Создано 38 пользовательских сертификатов"
echo "  - Создано 22 ServiceAccounts"
echo "  - Kubeconfig файлы сохранены в: $USERS_DIR/<username>/"
echo ""
echo "Следующий шаг: Примените роли и роль-биндинги"
echo "  kubectl apply -f 02-create-roles.yaml"
echo "  kubectl apply -f 03-create-rolebindings.yaml"
