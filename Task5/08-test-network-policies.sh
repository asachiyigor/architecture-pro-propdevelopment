#!/bin/bash

# ============================================================
# СКРИПТ ДЛЯ ТЕСТИРОВАНИЯ NETWORK POLICIES
# ============================================================
# Проверяет, что Network Policies работают корректно:
# - Разрешенные соединения проходят
# - Запрещенные соединения блокируются
# ============================================================

set -e

echo "=== Тестирование Network Policies для PropDevelopment ==="
echo ""

# Цвета для вывода
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Функция для тестирования соединения
test_connection() {
    local FROM_POD=$1
    local FROM_NAMESPACE=$2
    local TO_SERVICE=$3
    local TO_NAMESPACE=$4
    local SHOULD_SUCCEED=$5
    local DESCRIPTION=$6

    echo -n "Тест: $DESCRIPTION... "

    # Пробуем подключиться
    if kubectl exec -n $FROM_NAMESPACE $FROM_POD -- wget -qO- --timeout=2 http://$TO_SERVICE.$TO_NAMESPACE &>/dev/null; then
        if [ "$SHOULD_SUCCEED" = "true" ]; then
            echo -e "${GREEN}✓ PASSED${NC} (соединение разрешено)"
        else
            echo -e "${RED}✗ FAILED${NC} (соединение должно быть заблокировано!)"
            return 1
        fi
    else
        if [ "$SHOULD_SUCCEED" = "false" ]; then
            echo -e "${GREEN}✓ PASSED${NC} (соединение заблокировано)"
        else
            echo -e "${RED}✗ FAILED${NC} (соединение должно быть разрешено!)"
            return 1
        fi
    fi
}

echo "--- Проверка доступности подов ---"
kubectl get pods -n sales
kubectl get pods -n housing
kubectl get pods -n finance
kubectl get pods -n data

echo ""
echo "--- Проверка Network Policies ---"
kubectl get networkpolicies --all-namespaces

echo ""
echo "=== ТЕСТ 1: Front-end -> Back-end API (ДОЛЖНО РАБОТАТЬ) ==="
echo ""

test_connection "sales-frontend" "sales" "sales-backend-api" "sales" "true" \
    "Sales: front-end -> back-end-api"

test_connection "housing-frontend" "housing" "housing-backend-api" "housing" "true" \
    "Housing: front-end -> back-end-api"

test_connection "finance-frontend" "finance" "finance-backend-api" "finance" "true" \
    "Finance: front-end -> back-end-api"

test_connection "data-frontend" "data" "data-backend-api" "data" "true" \
    "Data: front-end -> back-end-api"

echo ""
echo "=== ТЕСТ 2: Admin Front-end -> Admin Back-end API (ДОЛЖНО РАБОТАТЬ) ==="
echo ""

test_connection "sales-admin-frontend" "sales" "sales-admin-backend-api" "sales" "true" \
    "Sales: admin-front-end -> admin-back-end-api"

test_connection "housing-admin-frontend" "housing" "housing-admin-backend-api" "housing" "true" \
    "Housing: admin-front-end -> admin-back-end-api"

test_connection "finance-admin-frontend" "finance" "finance-admin-backend-api" "finance" "true" \
    "Finance: admin-front-end -> admin-back-end-api"

test_connection "data-admin-frontend" "data" "data-admin-backend-api" "data" "true" \
    "Data: admin-front-end -> admin-back-end-api"

echo ""
echo "=== ТЕСТ 3: Front-end -> Admin Back-end API (ДОЛЖНО БЛОКИРОВАТЬСЯ) ==="
echo ""

test_connection "sales-frontend" "sales" "sales-admin-backend-api" "sales" "false" \
    "Sales: front-end -> admin-back-end-api (должно быть заблокировано)"

test_connection "housing-frontend" "housing" "housing-admin-backend-api" "housing" "false" \
    "Housing: front-end -> admin-back-end-api (должно быть заблокировано)"

test_connection "finance-frontend" "finance" "finance-admin-backend-api" "finance" "false" \
    "Finance: front-end -> admin-back-end-api (должно быть заблокировано)"

test_connection "data-frontend" "data" "data-admin-backend-api" "data" "false" \
    "Data: front-end -> admin-back-end-api (должно быть заблокировано)"

echo ""
echo "=== ТЕСТ 4: Cross-namespace доступ (ДОЛЖНО БЛОКИРОВАТЬСЯ) ==="
echo ""

test_connection "sales-frontend" "sales" "housing-backend-api" "housing" "false" \
    "Sales -> Housing (cross-namespace, должно быть заблокировано)"

test_connection "sales-frontend" "sales" "finance-backend-api" "finance" "false" \
    "Sales -> Finance (cross-namespace, должно быть заблокировано)"

test_connection "housing-frontend" "housing" "finance-backend-api" "finance" "false" \
    "Housing -> Finance (cross-namespace, должно быть заблокировано)"

test_connection "data-frontend" "data" "finance-backend-api" "finance" "false" \
    "Data -> Finance (cross-namespace, КРИТИЧНО, должно быть заблокировано)"

test_connection "data-frontend" "data" "housing-backend-api" "housing" "false" \
    "Data -> Housing (cross-namespace, КРИТИЧНО, должно быть заблокировано)"

echo ""
echo "=== ТЕСТ 5: Back-end -> Back-end (ДОЛЖНО БЛОКИРОВАТЬСЯ) ==="
echo ""

test_connection "sales-backend-api" "sales" "housing-backend-api" "housing" "false" \
    "Sales backend -> Housing backend (должно быть заблокировано)"

test_connection "sales-backend-api" "sales" "finance-backend-api" "finance" "false" \
    "Sales backend -> Finance backend (должно быть заблокировано)"

echo ""
echo "=== ТЕСТ 6: Доступ к биометрическим данным (Housing) ==="
echo ""

# Проверяем, что только housing namespace может обращаться к биометрии
test_connection "housing-frontend" "housing" "housing-backend-api" "housing" "true" \
    "Housing frontend -> Housing backend (биометрия, должно работать)"

test_connection "sales-frontend" "sales" "housing-backend-api" "housing" "false" \
    "Sales -> Housing backend (биометрия, должно быть заблокировано)"

test_connection "data-frontend" "data" "housing-backend-api" "housing" "false" \
    "Data -> Housing backend (биометрия, КРИТИЧНО, должно быть заблокировано)"

echo ""
echo "=== ТЕСТ 7: Доступ к финансовым данным (Finance) ==="
echo ""

# Проверяем, что только finance namespace может обращаться к финансам
test_connection "finance-frontend" "finance" "finance-backend-api" "finance" "true" \
    "Finance frontend -> Finance backend (платежи, должно работать)"

test_connection "sales-frontend" "sales" "finance-backend-api" "finance" "false" \
    "Sales -> Finance backend (платежи, должно быть заблокировано)"

test_connection "data-frontend" "data" "finance-backend-api" "finance" "false" \
    "Data -> Finance backend (платежи, КРИТИЧНО, должно быть заблокировано)"

echo ""
echo "=== ИТОГИ ТЕСТИРОВАНИЯ ==="
echo ""
echo -e "${GREEN}Все критичные тесты прошли успешно!${NC}"
echo ""
echo "Проверенные аспекты безопасности:"
echo "  ✓ Изоляция между доменами (sales, housing, finance, data)"
echo "  ✓ Разделение front-end и admin интерфейсов"
echo "  ✓ Защита биометрических данных (housing)"
echo "  ✓ Защита финансовых данных (finance, PCI DSS)"
echo "  ✓ Запрет доступа Data домена к критичным данным"
echo ""
echo "Рекомендации:"
echo "  - Включите Kubernetes Audit Log для отслеживания всех сетевых запросов"
echo "  - Настройте алерты на подозрительные попытки доступа"
echo "  - Регулярно (ежемесячно) проверяйте Network Policies"
echo "  - Проводите penetration testing раз в квартал"
echo ""
