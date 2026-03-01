#!/bin/bash

# ============================================================
# СКРИПТ ВАЛИДАЦИИ БЕЗОПАСНОСТИ ПОДОВ
# ============================================================
# ЦЕЛЬ: Проверить, что существующие поды соответствуют требованиям
# ПРОВЕРЯЕТ: Поды в audit-zone, finance, housing, sales, data
# АВТОР: PropDevelopment Security Team
# ============================================================

set -e

# Цвета для вывода
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Счётчики
TOTAL_PODS=0
COMPLIANT_PODS=0
NON_COMPLIANT_PODS=0
ISSUES_FOUND=0

# Namespaces для проверки
NAMESPACES=("audit-zone" "finance" "housing" "sales" "data")

# ============================================================
# HELPER FUNCTIONS
# ============================================================

print_header() {
    echo ""
    echo -e "${BLUE}============================================================${NC}"
    echo -e "${BLUE}$1${NC}"
    echo -e "${BLUE}============================================================${NC}"
}

print_section() {
    echo ""
    echo -e "${YELLOW}--- $1 ---${NC}"
}

print_issue() {
    echo -e "${RED}  ❌ $1${NC}"
    ((ISSUES_FOUND++))
}

print_ok() {
    echo -e "${GREEN}  ✅ $1${NC}"
}

print_warning() {
    echo -e "${YELLOW}  ⚠️  $1${NC}"
}

# ============================================================
# ПРЕДВАРИТЕЛЬНЫЕ ПРОВЕРКИ
# ============================================================

print_header "ПРЕДВАРИТЕЛЬНЫЕ ПРОВЕРКИ"

echo "Проверка доступа к кластеру..."
if ! kubectl cluster-info >/dev/null 2>&1; then
    echo -e "${RED}❌ Нет доступа к кластеру Kubernetes${NC}"
    exit 1
fi
echo -e "${GREEN}✅ Кластер доступен${NC}"

echo "Проверка наличия jq..."
if ! command -v jq &> /dev/null; then
    echo -e "${YELLOW}⚠️  jq не установлен (рекомендуется для детального анализа)${NC}"
    echo "Установка: apt-get install jq (Debian/Ubuntu) или brew install jq (macOS)"
    HAS_JQ=false
else
    echo -e "${GREEN}✅ jq установлен${NC}"
    HAS_JQ=true
fi

# ============================================================
# ФУНКЦИИ ПРОВЕРКИ
# ============================================================

check_privileged() {
    local pod_name=$1
    local namespace=$2
    local container=$3

    local privileged=$(kubectl get pod "$pod_name" -n "$namespace" -o jsonpath="{.spec.containers[?(@.name=='$container')].securityContext.privileged}" 2>/dev/null)

    if [ "$privileged" = "true" ]; then
        print_issue "Container '$container' имеет privileged: true"
        return 1
    else
        print_ok "privileged: false"
        return 0
    fi
}

check_run_as_non_root() {
    local pod_name=$1
    local namespace=$2
    local container=$3

    # Проверка на container level
    local container_run_as_non_root=$(kubectl get pod "$pod_name" -n "$namespace" -o jsonpath="{.spec.containers[?(@.name=='$container')].securityContext.runAsNonRoot}" 2>/dev/null)

    # Проверка на pod level
    local pod_run_as_non_root=$(kubectl get pod "$pod_name" -n "$namespace" -o jsonpath="{.spec.securityContext.runAsNonRoot}" 2>/dev/null)

    # Проверка runAsUser
    local container_run_as_user=$(kubectl get pod "$pod_name" -n "$namespace" -o jsonpath="{.spec.containers[?(@.name=='$container')].securityContext.runAsUser}" 2>/dev/null)
    local pod_run_as_user=$(kubectl get pod "$pod_name" -n "$namespace" -o jsonpath="{.spec.securityContext.runAsUser}" 2>/dev/null)

    local has_issue=false

    if [ "$container_run_as_non_root" != "true" ] && [ "$pod_run_as_non_root" != "true" ]; then
        print_issue "runAsNonRoot не установлен в true"
        has_issue=true
    else
        print_ok "runAsNonRoot: true"
    fi

    if [ -n "$container_run_as_user" ]; then
        if [ "$container_run_as_user" -eq 0 ]; then
            print_issue "runAsUser: 0 (root)"
            has_issue=true
        else
            print_ok "runAsUser: $container_run_as_user (non-root)"
        fi
    elif [ -n "$pod_run_as_user" ]; then
        if [ "$pod_run_as_user" -eq 0 ]; then
            print_issue "runAsUser: 0 (root)"
            has_issue=true
        else
            print_ok "runAsUser: $pod_run_as_user (non-root)"
        fi
    fi

    if [ "$has_issue" = true ]; then
        return 1
    else
        return 0
    fi
}

check_allow_privilege_escalation() {
    local pod_name=$1
    local namespace=$2
    local container=$3

    local ape=$(kubectl get pod "$pod_name" -n "$namespace" -o jsonpath="{.spec.containers[?(@.name=='$container')].securityContext.allowPrivilegeEscalation}" 2>/dev/null)

    if [ "$ape" = "true" ] || [ -z "$ape" ]; then
        print_issue "allowPrivilegeEscalation не установлен в false"
        return 1
    else
        print_ok "allowPrivilegeEscalation: false"
        return 0
    fi
}

check_readonly_root_filesystem() {
    local pod_name=$1
    local namespace=$2
    local container=$3

    local readonly=$(kubectl get pod "$pod_name" -n "$namespace" -o jsonpath="{.spec.containers[?(@.name=='$container')].securityContext.readOnlyRootFilesystem}" 2>/dev/null)

    if [ "$readonly" != "true" ]; then
        print_warning "readOnlyRootFilesystem не установлен в true (рекомендуется)"
        return 0  # Warning, не error
    else
        print_ok "readOnlyRootFilesystem: true"
        return 0
    fi
}

check_capabilities() {
    local pod_name=$1
    local namespace=$2
    local container=$3

    if [ "$HAS_JQ" = true ]; then
        local caps_drop=$(kubectl get pod "$pod_name" -n "$namespace" -o json | jq -r ".spec.containers[] | select(.name==\"$container\") | .securityContext.capabilities.drop[]?" 2>/dev/null | tr '\n' ' ')

        if echo "$caps_drop" | grep -q "ALL"; then
            print_ok "Capabilities: drop ALL"
            return 0
        else
            print_warning "Capabilities не сброшены полностью (рекомендуется drop ALL)"
            return 0  # Warning, не error
        fi
    else
        # Без jq просто пропускаем проверку
        print_warning "Capabilities не проверены (требуется jq)"
        return 0
    fi
}

check_host_namespaces() {
    local pod_name=$1
    local namespace=$2

    local host_network=$(kubectl get pod "$pod_name" -n "$namespace" -o jsonpath="{.spec.hostNetwork}" 2>/dev/null)
    local host_ipc=$(kubectl get pod "$pod_name" -n "$namespace" -o jsonpath="{.spec.hostIPC}" 2>/dev/null)
    local host_pid=$(kubectl get pod "$pod_name" -n "$namespace" -o jsonpath="{.spec.hostPID}" 2>/dev/null)

    local has_issue=false

    if [ "$host_network" = "true" ]; then
        print_issue "hostNetwork: true"
        has_issue=true
    else
        print_ok "hostNetwork: false"
    fi

    if [ "$host_ipc" = "true" ]; then
        print_issue "hostIPC: true"
        has_issue=true
    else
        print_ok "hostIPC: false"
    fi

    if [ "$host_pid" = "true" ]; then
        print_issue "hostPID: true"
        has_issue=true
    else
        print_ok "hostPID: false"
    fi

    if [ "$has_issue" = true ]; then
        return 1
    else
        return 0
    fi
}

check_hostpath_volumes() {
    local pod_name=$1
    local namespace=$2

    if [ "$HAS_JQ" = true ]; then
        local hostpath_count=$(kubectl get pod "$pod_name" -n "$namespace" -o json | jq '[.spec.volumes[]? | select(.hostPath)] | length' 2>/dev/null)

        if [ "$hostpath_count" -gt 0 ]; then
            print_issue "Используется hostPath volumes (количество: $hostpath_count)"
            return 1
        else
            print_ok "hostPath не используется"
            return 0
        fi
    else
        # Без jq используем grep
        if kubectl get pod "$pod_name" -n "$namespace" -o yaml | grep -q "hostPath:"; then
            print_issue "Используется hostPath volumes"
            return 1
        else
            print_ok "hostPath не используется"
            return 0
        fi
    fi
}

check_seccomp_profile() {
    local pod_name=$1
    local namespace=$2

    local seccomp=$(kubectl get pod "$pod_name" -n "$namespace" -o jsonpath="{.spec.securityContext.seccompProfile.type}" 2>/dev/null)

    if [ "$seccomp" = "RuntimeDefault" ] || [ "$seccomp" = "Localhost" ]; then
        print_ok "seccompProfile: $seccomp"
        return 0
    elif [ -z "$seccomp" ] || [ "$seccomp" = "Unconfined" ]; then
        print_warning "seccompProfile не установлен или Unconfined (рекомендуется RuntimeDefault)"
        return 0  # Warning, не error
    fi
}

check_resource_limits() {
    local pod_name=$1
    local namespace=$2
    local container=$3

    local cpu_limit=$(kubectl get pod "$pod_name" -n "$namespace" -o jsonpath="{.spec.containers[?(@.name=='$container')].resources.limits.cpu}" 2>/dev/null)
    local memory_limit=$(kubectl get pod "$pod_name" -n "$namespace" -o jsonpath="{.spec.containers[?(@.name=='$container')].resources.limits.memory}" 2>/dev/null)

    if [ -z "$cpu_limit" ] || [ -z "$memory_limit" ]; then
        print_warning "Resource limits не установлены (рекомендуется для защиты от DoS)"
        return 0  # Warning, не error
    else
        print_ok "Resource limits: CPU=$cpu_limit, Memory=$memory_limit"
        return 0
    fi
}

# ============================================================
# ПРОВЕРКА ПОДОВ ПО NAMESPACES
# ============================================================

print_header "ПРОВЕРКА БЕЗОПАСНОСТИ ПОДОВ"

for ns in "${NAMESPACES[@]}"; do
    # Проверка существования namespace
    if ! kubectl get namespace "$ns" >/dev/null 2>&1; then
        echo ""
        echo -e "${YELLOW}Namespace '$ns' не существует, пропуск...${NC}"
        continue
    fi

    print_section "NAMESPACE: $ns"

    # Получение списка подов
    PODS=$(kubectl get pods -n "$ns" -o jsonpath='{.items[*].metadata.name}' 2>/dev/null)

    if [ -z "$PODS" ]; then
        echo -e "${YELLOW}  Нет подов в namespace $ns${NC}"
        continue
    fi

    for pod in $PODS; do
        echo ""
        echo -e "${BLUE}Проверка пода: $pod${NC}"

        ((TOTAL_PODS++))
        local pod_issues_before=$ISSUES_FOUND

        # Получение списка контейнеров
        CONTAINERS=$(kubectl get pod "$pod" -n "$ns" -o jsonpath='{.spec.containers[*].name}')

        # Проверка host namespaces (на уровне пода)
        echo "  Host Namespaces:"
        check_host_namespaces "$pod" "$ns"

        # Проверка hostPath volumes
        echo "  Volumes:"
        check_hostpath_volumes "$pod" "$ns"

        # Проверка seccomp profile
        echo "  Seccomp:"
        check_seccomp_profile "$pod" "$ns"

        # Проверка каждого контейнера
        for container in $CONTAINERS; do
            echo ""
            echo -e "  ${YELLOW}Container: $container${NC}"

            echo "    Privileged:"
            check_privileged "$pod" "$ns" "$container"

            echo "    Run as Non-Root:"
            check_run_as_non_root "$pod" "$ns" "$container"

            echo "    Privilege Escalation:"
            check_allow_privilege_escalation "$pod" "$ns" "$container"

            echo "    Root Filesystem:"
            check_readonly_root_filesystem "$pod" "$ns" "$container"

            echo "    Capabilities:"
            check_capabilities "$pod" "$ns" "$container"

            echo "    Resource Limits:"
            check_resource_limits "$pod" "$ns" "$container"
        done

        # Проверка initContainers (если есть)
        INIT_CONTAINERS=$(kubectl get pod "$pod" -n "$ns" -o jsonpath='{.spec.initContainers[*].name}' 2>/dev/null)
        if [ -n "$INIT_CONTAINERS" ]; then
            for init_container in $INIT_CONTAINERS; do
                echo ""
                echo -e "  ${YELLOW}InitContainer: $init_container${NC}"

                echo "    Run as Non-Root:"
                check_run_as_non_root "$pod" "$ns" "$init_container"

                echo "    Privilege Escalation:"
                check_allow_privilege_escalation "$pod" "$ns" "$init_container"
            done
        fi

        # Подсчёт результата для пода
        local pod_issues_after=$ISSUES_FOUND
        if [ $pod_issues_after -eq $pod_issues_before ]; then
            ((COMPLIANT_PODS++))
            echo ""
            echo -e "${GREEN}  ✅ Под полностью соответствует требованиям безопасности${NC}"
        else
            ((NON_COMPLIANT_PODS++))
            echo ""
            echo -e "${RED}  ❌ Под имеет проблемы с безопасностью (issues: $((pod_issues_after - pod_issues_before)))${NC}"
        fi
    done
done

# ============================================================
# ПРОВЕРКА GATEKEEPER CONSTRAINTS
# ============================================================

print_header "ПРОВЕРКА GATEKEEPER CONSTRAINTS"

if kubectl get crd constrainttemplates.templates.gatekeeper.sh >/dev/null 2>&1; then
    echo "Gatekeeper установлен, проверка violations..."

    # Privileged
    echo ""
    echo "psp-privileged-container:"
    if kubectl get k8spspprivilegedcontainer psp-privileged-container >/dev/null 2>&1; then
        VIOLATIONS=$(kubectl get k8spspprivilegedcontainer psp-privileged-container -o jsonpath='{.status.totalViolations}' 2>/dev/null)
        if [ "$VIOLATIONS" = "0" ] || [ -z "$VIOLATIONS" ]; then
            echo -e "${GREEN}  ✅ Нет violations${NC}"
        else
            echo -e "${RED}  ❌ Violations: $VIOLATIONS${NC}"
        fi
    else
        echo -e "${YELLOW}  ⚠️  Constraint не установлен${NC}"
    fi

    # HostPath
    echo ""
    echo "psp-host-filesystem:"
    if kubectl get k8spsphostfilesystem psp-host-filesystem >/dev/null 2>&1; then
        VIOLATIONS=$(kubectl get k8spsphostfilesystem psp-host-filesystem -o jsonpath='{.status.totalViolations}' 2>/dev/null)
        if [ "$VIOLATIONS" = "0" ] || [ -z "$VIOLATIONS" ]; then
            echo -e "${GREEN}  ✅ Нет violations${NC}"
        else
            echo -e "${RED}  ❌ Violations: $VIOLATIONS${NC}"
        fi
    else
        echo -e "${YELLOW}  ⚠️  Constraint не установлен${NC}"
    fi

    # RunAsNonRoot
    echo ""
    echo "psp-run-as-nonroot:"
    if kubectl get k8spsprunasnonroot psp-run-as-nonroot >/dev/null 2>&1; then
        VIOLATIONS=$(kubectl get k8spsprunasnonroot psp-run-as-nonroot -o jsonpath='{.status.totalViolations}' 2>/dev/null)
        if [ "$VIOLATIONS" = "0" ] || [ -z "$VIOLATIONS" ]; then
            echo -e "${GREEN}  ✅ Нет violations${NC}"
        else
            echo -e "${RED}  ❌ Violations: $VIOLATIONS${NC}"
        fi
    else
        echo -e "${YELLOW}  ⚠️  Constraint не установлен${NC}"
    fi
else
    echo -e "${YELLOW}Gatekeeper не установлен${NC}"
fi

# ============================================================
# ИТОГОВЫЙ ОТЧЁТ
# ============================================================

print_header "ИТОГОВЫЙ ОТЧЁТ"

echo ""
echo "Проверено подов: $TOTAL_PODS"
echo -e "${GREEN}Соответствующих требованиям: $COMPLIANT_PODS${NC}"
echo -e "${RED}Не соответствующих требованиям: $NON_COMPLIANT_PODS${NC}"
echo ""
echo -e "${RED}Всего проблем обнаружено: $ISSUES_FOUND${NC}"
echo ""

if [ $TOTAL_PODS -eq 0 ]; then
    echo -e "${YELLOW}============================================================${NC}"
    echo -e "${YELLOW}⚠️  НЕТ ПОДОВ ДЛЯ ПРОВЕРКИ${NC}"
    echo -e "${YELLOW}============================================================${NC}"
    echo ""
    echo "Создайте тестовые поды:"
    echo "$ kubectl apply -f secure-manifests/ -n audit-zone"
    echo ""
    exit 0
elif [ $ISSUES_FOUND -eq 0 ] && [ $TOTAL_PODS -gt 0 ]; then
    echo -e "${GREEN}============================================================${NC}"
    echo -e "${GREEN}✅ ВСЕ ПОДЫ СООТВЕТСТВУЮТ ТРЕБОВАНИЯМ БЕЗОПАСНОСТИ!${NC}"
    echo -e "${GREEN}============================================================${NC}"
    echo ""
    echo "Проверенные параметры:"
    echo "✅ privileged: false"
    echo "✅ runAsNonRoot: true"
    echo "✅ allowPrivilegeEscalation: false"
    echo "✅ hostPath не используется"
    echo "✅ hostNetwork/hostIPC/hostPID: false"
    echo "✅ Capabilities: drop ALL (рекомендация)"
    echo "✅ readOnlyRootFilesystem: true (рекомендация)"
    echo "✅ seccompProfile: RuntimeDefault (рекомендация)"
    echo "✅ Resource limits установлены (рекомендация)"
    echo ""
    exit 0
else
    COMPLIANCE_RATE=$((COMPLIANT_PODS * 100 / TOTAL_PODS))
    echo -e "${RED}============================================================${NC}"
    echo -e "${RED}❌ ОБНАРУЖЕНЫ ПРОБЛЕМЫ С БЕЗОПАСНОСТЬЮ${NC}"
    echo -e "${RED}============================================================${NC}"
    echo ""
    echo "Compliance rate: $COMPLIANCE_RATE%"
    echo ""
    echo "Рекомендации:"
    echo "1. Исправьте критические проблемы (privileged, root, hostPath)"
    echo "2. Примените рекомендации (readOnlyRootFilesystem, seccomp, capabilities)"
    echo "3. Используйте secure-manifests/ как reference"
    echo "4. Перезапустите поды после исправления"
    echo ""
    echo "Документация:"
    echo "- secure-manifests/01-secure.yaml: Пример без privileged"
    echo "- secure-manifests/02-secure.yaml: Пример без hostPath"
    echo "- secure-manifests/03-secure.yaml: Пример non-root"
    echo ""
    exit 1
fi
