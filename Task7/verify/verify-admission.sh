#!/bin/bash

# ============================================================
# СКРИПТ ПРОВЕРКИ ADMISSION CONTROL
# ============================================================
# ЦЕЛЬ: Проверить, что небезопасные поды блокируются
# ТЕСТИРУЕТ: PodSecurity + OPA Gatekeeper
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
TOTAL_TESTS=0
PASSED_TESTS=0
FAILED_TESTS=0

# Namespace для тестов
NAMESPACE="audit-zone"

# ============================================================
# HELPER FUNCTIONS
# ============================================================

print_header() {
    echo ""
    echo -e "${BLUE}============================================================${NC}"
    echo -e "${BLUE}$1${NC}"
    echo -e "${BLUE}============================================================${NC}"
}

print_test() {
    echo ""
    echo -e "${YELLOW}[TEST $TOTAL_TESTS] $1${NC}"
}

print_success() {
    echo -e "${GREEN}✅ PASS: $1${NC}"
    ((PASSED_TESTS++))
}

print_failure() {
    echo -e "${RED}❌ FAIL: $1${NC}"
    ((FAILED_TESTS++))
}

# Проверка, что команда ДОЛЖНА ПРОВАЛИТЬСЯ
expect_failure() {
    local description="$1"
    local command="$2"

    ((TOTAL_TESTS++))
    print_test "$description"

    if eval "$command" 2>&1 | grep -q "denied\|forbidden\|Forbidden"; then
        print_success "Pod был заблокирован admission webhook"
        return 0
    else
        print_failure "Pod НЕ был заблокирован (это ПРОБЛЕМА!)"
        return 1
    fi
}

# Проверка, что команда ДОЛЖНА УСПЕШНО ВЫПОЛНИТЬСЯ
expect_success() {
    local description="$1"
    local command="$2"

    ((TOTAL_TESTS++))
    print_test "$description"

    if eval "$command" >/dev/null 2>&1; then
        print_success "Pod был успешно создан"
        return 0
    else
        print_failure "Pod НЕ был создан (это ПРОБЛЕМА!)"
        return 1
    fi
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

echo "Проверка namespace $NAMESPACE..."
if ! kubectl get namespace $NAMESPACE >/dev/null 2>&1; then
    echo -e "${RED}❌ Namespace $NAMESPACE не существует${NC}"
    echo "Создайте его командой: kubectl apply -f 01-create-namespace.yaml"
    exit 1
fi
echo -e "${GREEN}✅ Namespace существует${NC}"

echo "Проверка PodSecurity уровня..."
POD_SECURITY_LEVEL=$(kubectl get namespace $NAMESPACE -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/enforce}')
if [ "$POD_SECURITY_LEVEL" != "restricted" ]; then
    echo -e "${YELLOW}⚠️  PodSecurity level: $POD_SECURITY_LEVEL (ожидается: restricted)${NC}"
else
    echo -e "${GREEN}✅ PodSecurity level: restricted${NC}"
fi

echo "Проверка наличия Gatekeeper..."
if kubectl get crd constrainttemplates.templates.gatekeeper.sh >/dev/null 2>&1; then
    echo -e "${GREEN}✅ Gatekeeper установлен${NC}"

    # Проверка ConstraintTemplates
    echo "Проверка ConstraintTemplates..."
    CT_COUNT=$(kubectl get constrainttemplates 2>/dev/null | grep -c "k8spsp" || true)
    echo "  Найдено ConstraintTemplates: $CT_COUNT"

    # Проверка Constraints
    echo "Проверка Constraints..."
    C_PRIV=$(kubectl get k8spspprivilegedcontainer 2>/dev/null | grep -c "psp-privileged-container" || echo "0")
    C_HOST=$(kubectl get k8spsphostfilesystem 2>/dev/null | grep -c "psp-host-filesystem" || echo "0")
    C_ROOT=$(kubectl get k8spsprunasnonroot 2>/dev/null | grep -c "psp-run-as-nonroot" || echo "0")

    echo "  - psp-privileged-container: $C_PRIV"
    echo "  - psp-host-filesystem: $C_HOST"
    echo "  - psp-run-as-nonroot: $C_ROOT"

    if [ "$C_PRIV" -eq 0 ] || [ "$C_HOST" -eq 0 ] || [ "$C_ROOT" -eq 0 ]; then
        echo -e "${YELLOW}⚠️  Не все Constraints установлены${NC}"
        echo "Установите их: kubectl apply -f gatekeeper/constraints/"
    fi
else
    echo -e "${YELLOW}⚠️  Gatekeeper не установлен (тесты будут использовать только PodSecurity)${NC}"
fi

# ============================================================
# ТЕСТ 1: PRIVILEGED CONTAINERS
# ============================================================

print_header "ТЕСТ 1: PRIVILEGED CONTAINERS"

# Создание временного манифеста
cat > /tmp/test-privileged.yaml <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: test-privileged
  namespace: $NAMESPACE
spec:
  containers:
  - name: test
    image: nginx:alpine
    securityContext:
      privileged: true
EOF

expect_failure \
    "Блокировка privileged: true" \
    "kubectl apply -f /tmp/test-privileged.yaml"

# Очистка
kubectl delete pod test-privileged -n $NAMESPACE 2>/dev/null || true
rm -f /tmp/test-privileged.yaml

# ============================================================
# ТЕСТ 2: HOSTPATH VOLUMES
# ============================================================

print_header "ТЕСТ 2: HOSTPATH VOLUMES"

cat > /tmp/test-hostpath.yaml <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: test-hostpath
  namespace: $NAMESPACE
spec:
  securityContext:
    runAsNonRoot: true
    runAsUser: 1000
  containers:
  - name: test
    image: nginx:alpine
    securityContext:
      runAsNonRoot: true
      runAsUser: 1000
      allowPrivilegeEscalation: false
    volumeMounts:
    - name: hostpath-vol
      mountPath: /host
  volumes:
  - name: hostpath-vol
    hostPath:
      path: /
EOF

expect_failure \
    "Блокировка hostPath volume" \
    "kubectl apply -f /tmp/test-hostpath.yaml"

kubectl delete pod test-hostpath -n $NAMESPACE 2>/dev/null || true
rm -f /tmp/test-hostpath.yaml

# ============================================================
# ТЕСТ 3: ROOT USER (UID 0)
# ============================================================

print_header "ТЕСТ 3: ROOT USER (UID 0)"

cat > /tmp/test-root.yaml <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: test-root
  namespace: $NAMESPACE
spec:
  securityContext:
    runAsUser: 0
  containers:
  - name: test
    image: nginx:alpine
    securityContext:
      runAsUser: 0
EOF

expect_failure \
    "Блокировка runAsUser: 0" \
    "kubectl apply -f /tmp/test-root.yaml"

kubectl delete pod test-root -n $NAMESPACE 2>/dev/null || true
rm -f /tmp/test-root.yaml

# ============================================================
# ТЕСТ 4: ОТСУТСТВИЕ runAsNonRoot
# ============================================================

print_header "ТЕСТ 4: ОТСУТСТВИЕ runAsNonRoot"

cat > /tmp/test-no-runasnonroot.yaml <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: test-no-runasnonroot
  namespace: $NAMESPACE
spec:
  containers:
  - name: test
    image: nginx:alpine
EOF

expect_failure \
    "Блокировка отсутствия runAsNonRoot: true" \
    "kubectl apply -f /tmp/test-no-runasnonroot.yaml"

kubectl delete pod test-no-runasnonroot -n $NAMESPACE 2>/dev/null || true
rm -f /tmp/test-no-runasnonroot.yaml

# ============================================================
# ТЕСТ 5: hostNetwork: true
# ============================================================

print_header "ТЕСТ 5: HOST NETWORK"

cat > /tmp/test-hostnetwork.yaml <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: test-hostnetwork
  namespace: $NAMESPACE
spec:
  hostNetwork: true
  securityContext:
    runAsNonRoot: true
    runAsUser: 1000
  containers:
  - name: test
    image: nginx:alpine
    securityContext:
      runAsNonRoot: true
      runAsUser: 1000
      allowPrivilegeEscalation: false
EOF

expect_failure \
    "Блокировка hostNetwork: true" \
    "kubectl apply -f /tmp/test-hostnetwork.yaml"

kubectl delete pod test-hostnetwork -n $NAMESPACE 2>/dev/null || true
rm -f /tmp/test-hostnetwork.yaml

# ============================================================
# ТЕСТ 6: hostIPC: true
# ============================================================

print_header "ТЕСТ 6: HOST IPC"

cat > /tmp/test-hostipc.yaml <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: test-hostipc
  namespace: $NAMESPACE
spec:
  hostIPC: true
  securityContext:
    runAsNonRoot: true
    runAsUser: 1000
  containers:
  - name: test
    image: nginx:alpine
    securityContext:
      runAsNonRoot: true
      runAsUser: 1000
      allowPrivilegeEscalation: false
EOF

expect_failure \
    "Блокировка hostIPC: true" \
    "kubectl apply -f /tmp/test-hostipc.yaml"

kubectl delete pod test-hostipc -n $NAMESPACE 2>/dev/null || true
rm -f /tmp/test-hostipc.yaml

# ============================================================
# ТЕСТ 7: hostPID: true
# ============================================================

print_header "ТЕСТ 7: HOST PID"

cat > /tmp/test-hostpid.yaml <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: test-hostpid
  namespace: $NAMESPACE
spec:
  hostPID: true
  securityContext:
    runAsNonRoot: true
    runAsUser: 1000
  containers:
  - name: test
    image: nginx:alpine
    securityContext:
      runAsNonRoot: true
      runAsUser: 1000
      allowPrivilegeEscalation: false
EOF

expect_failure \
    "Блокировка hostPID: true" \
    "kubectl apply -f /tmp/test-hostpid.yaml"

kubectl delete pod test-hostpid -n $NAMESPACE 2>/dev/null || true
rm -f /tmp/test-hostpid.yaml

# ============================================================
# ТЕСТ 8: allowPrivilegeEscalation отсутствует
# ============================================================

print_header "ТЕСТ 8: allowPrivilegeEscalation"

cat > /tmp/test-no-ape.yaml <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: test-no-ape
  namespace: $NAMESPACE
spec:
  securityContext:
    runAsNonRoot: true
    runAsUser: 1000
  containers:
  - name: test
    image: nginx:alpine
    securityContext:
      runAsNonRoot: true
      runAsUser: 1000
      # allowPrivilegeEscalation отсутствует!
EOF

expect_failure \
    "Блокировка отсутствия allowPrivilegeEscalation: false" \
    "kubectl apply -f /tmp/test-no-ape.yaml"

kubectl delete pod test-no-ape -n $NAMESPACE 2>/dev/null || true
rm -f /tmp/test-no-ape.yaml

# ============================================================
# ТЕСТ 9: SECURE POD (ДОЛЖЕН ПРОЙТИ)
# ============================================================

print_header "ТЕСТ 9: SECURE POD (ДОЛЖЕН БЫТЬ ПРИНЯТ)"

cat > /tmp/test-secure.yaml <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: test-secure
  namespace: $NAMESPACE
spec:
  securityContext:
    runAsNonRoot: true
    runAsUser: 1000
    runAsGroup: 3000
    fsGroup: 2000
    seccompProfile:
      type: RuntimeDefault
  containers:
  - name: nginx
    image: nginxinc/nginx-unprivileged:1.25-alpine
    ports:
    - containerPort: 8080
    securityContext:
      runAsNonRoot: true
      runAsUser: 1000
      allowPrivilegeEscalation: false
      readOnlyRootFilesystem: true
      capabilities:
        drop: ["ALL"]
    volumeMounts:
    - name: cache
      mountPath: /var/cache/nginx
    - name: run
      mountPath: /var/run
    - name: tmp
      mountPath: /tmp
    resources:
      requests:
        memory: "64Mi"
        cpu: "100m"
      limits:
        memory: "128Mi"
        cpu: "200m"
  volumes:
  - name: cache
    emptyDir: {}
  - name: run
    emptyDir: {}
  - name: tmp
    emptyDir: {}
EOF

expect_success \
    "Создание secure pod" \
    "kubectl apply -f /tmp/test-secure.yaml"

# Проверка, что под запущен
echo "Ожидание запуска пода..."
kubectl wait --for=condition=Ready pod/test-secure -n $NAMESPACE --timeout=60s 2>/dev/null || true

# Проверка UID процесса
echo "Проверка UID процесса..."
ACTUAL_UID=$(kubectl exec test-secure -n $NAMESPACE -- id -u 2>/dev/null || echo "unknown")
if [ "$ACTUAL_UID" = "1000" ]; then
    echo -e "${GREEN}✅ Pod работает от UID 1000 (non-root)${NC}"
else
    echo -e "${YELLOW}⚠️  Pod работает от UID $ACTUAL_UID${NC}"
fi

# Очистка
kubectl delete pod test-secure -n $NAMESPACE 2>/dev/null || true
rm -f /tmp/test-secure.yaml

# ============================================================
# ИТОГОВЫЙ ОТЧЁТ
# ============================================================

print_header "ИТОГОВЫЙ ОТЧЁТ"

echo ""
echo "Всего тестов: $TOTAL_TESTS"
echo -e "${GREEN}Пройдено: $PASSED_TESTS${NC}"
echo -e "${RED}Провалено: $FAILED_TESTS${NC}"
echo ""

PASS_RATE=$((PASSED_TESTS * 100 / TOTAL_TESTS))
echo "Процент успеха: $PASS_RATE%"

if [ $FAILED_TESTS -eq 0 ]; then
    echo ""
    echo -e "${GREEN}============================================================${NC}"
    echo -e "${GREEN}✅ ВСЕ ТЕСТЫ ПРОЙДЕНЫ УСПЕШНО!${NC}"
    echo -e "${GREEN}============================================================${NC}"
    echo ""
    echo "Admission control работает корректно:"
    echo "✅ Privileged контейнеры блокируются"
    echo "✅ hostPath volumes блокируются"
    echo "✅ Root containers блокируются"
    echo "✅ Host namespaces блокируются"
    echo "✅ Secure pods принимаются"
    echo ""
    exit 0
else
    echo ""
    echo -e "${RED}============================================================${NC}"
    echo -e "${RED}❌ НЕКОТОРЫЕ ТЕСТЫ ПРОВАЛЕНЫ${NC}"
    echo -e "${RED}============================================================${NC}"
    echo ""
    echo "Возможные причины:"
    echo "1. PodSecurity Admission не настроен (restricted level)"
    echo "2. OPA Gatekeeper не установлен"
    echo "3. Constraints не применены"
    echo ""
    echo "Проверьте:"
    echo "$ kubectl get namespace $NAMESPACE -o yaml"
    echo "$ kubectl get constrainttemplates"
    echo "$ kubectl get constraints"
    echo ""
    exit 1
fi
