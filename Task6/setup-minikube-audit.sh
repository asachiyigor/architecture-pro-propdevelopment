#!/bin/bash

# ============================================================
# СКРИПТ НАСТРОЙКИ MINIKUBE С ВКЛЮЧЁННЫМ AUDIT LOG
# ============================================================
# Настраивает Minikube для логирования всех операций API
# ============================================================

set -e

echo "================================================================"
echo "НАСТРОЙКА MINIKUBE С KUBERNETES AUDIT LOG"
echo "================================================================"
echo ""

# Проверка наличия minikube
if ! command -v minikube &> /dev/null; then
    echo "❌ Ошибка: minikube не установлен"
    echo "Установите minikube: https://minikube.sigs.k8s.io/docs/start/"
    exit 1
fi

# Проверка наличия kubectl
if ! command -v kubectl &> /dev/null; then
    echo "❌ Ошибка: kubectl не установлен"
    echo "Установите kubectl: https://kubernetes.io/docs/tasks/tools/"
    exit 1
fi

echo "✓ minikube найден: $(minikube version --short)"
echo "✓ kubectl найден: $(kubectl version --client --short 2>/dev/null || kubectl version --client)"
echo ""

# Остановка существующего minikube (если запущен)
echo "Проверка существующего кластера..."
if minikube status &> /dev/null; then
    echo "⚠️  Обнаружен запущенный кластер Minikube"
    echo "Остановка и удаление..."
    minikube stop
    minikube delete
    echo "✓ Старый кластер удалён"
fi

# Создание директории для audit файлов
AUDIT_DIR="$HOME/.minikube/files/etc/ssl/certs"
mkdir -p "$AUDIT_DIR"

# Копирование audit-policy.yaml
echo ""
echo "Копирование audit-policy.yaml..."
cp audit-policy.yaml "$AUDIT_DIR/audit-policy.yaml"
echo "✓ audit-policy.yaml скопирован в $AUDIT_DIR"

# Запуск Minikube с audit
echo ""
echo "Запуск Minikube с включённым Audit Log..."
echo "Это может занять несколько минут..."
echo ""

minikube start \
  --kubernetes-version=v1.28.0 \
  --extra-config=apiserver.audit-policy-file=/etc/ssl/certs/audit-policy.yaml \
  --extra-config=apiserver.audit-log-path=/var/log/kubernetes/audit.log \
  --extra-config=apiserver.audit-log-maxage=30 \
  --extra-config=apiserver.audit-log-maxbackup=10 \
  --extra-config=apiserver.audit-log-maxsize=100 \
  --memory=4096 \
  --cpus=2

echo ""
echo "✓ Minikube запущен с Audit Log"

# Ожидание готовности кластера
echo ""
echo "Ожидание готовности кластера..."
kubectl wait --for=condition=Ready nodes --all --timeout=120s

echo ""
echo "Создание необходимых namespaces..."
kubectl create namespace sales --dry-run=client -o yaml | kubectl apply -f -
kubectl create namespace housing --dry-run=client -o yaml | kubectl apply -f -
kubectl create namespace finance --dry-run=client -o yaml | kubectl apply -f -
kubectl create namespace data --dry-run=client -o yaml | kubectl apply -f -
kubectl create namespace monitoring --dry-run=client -o yaml | kubectl apply -f -

# Добавление меток для namespace selector
kubectl label namespace sales name=sales --overwrite
kubectl label namespace housing name=housing --overwrite
kubectl label namespace finance name=finance --overwrite
kubectl label namespace data name=data --overwrite
kubectl label namespace monitoring name=monitoring --overwrite
kubectl label namespace kube-system name=kube-system --overwrite

echo "✓ Namespaces созданы и помечены"

# Проверка audit log
echo ""
echo "Проверка Audit Log..."
sleep 5

if minikube ssh -- sudo test -f /var/log/kubernetes/audit.log; then
    echo "✓ Audit Log работает"
    AUDIT_SIZE=$(minikube ssh -- sudo wc -l /var/log/kubernetes/audit.log 2>/dev/null | awk '{print $1}')
    echo "  Записей в audit.log: $AUDIT_SIZE"
else
    echo "⚠️  Audit Log не найден. Проверьте конфигурацию."
fi

echo ""
echo "================================================================"
echo "НАСТРОЙКА ЗАВЕРШЕНА УСПЕШНО!"
echo "================================================================"
echo ""
echo "Следующие шаги:"
echo ""
echo "1. Запустите симуляцию инцидентов:"
echo "   ./simulate-incident.sh"
echo ""
echo "2. Скопируйте audit.log из Minikube:"
echo "   minikube cp /var/log/kubernetes/audit.log ./audit.log"
echo ""
echo "3. Проанализируйте лог:"
echo "   ./analyze-audit.sh audit.log"
echo ""
echo "4. Изучите отчёт:"
echo "   cat analysis.md"
echo ""
echo "Полезные команды:"
echo ""
echo "  Просмотр audit.log в реальном времени:"
echo "    minikube ssh -- sudo tail -f /var/log/kubernetes/audit.log"
echo ""
echo "  Копирование audit.log:"
echo "    minikube cp /var/log/kubernetes/audit.log ./audit.log"
echo ""
echo "  Остановка Minikube:"
echo "    minikube stop"
echo ""
echo "  Удаление Minikube:"
echo "    minikube delete"
echo ""
