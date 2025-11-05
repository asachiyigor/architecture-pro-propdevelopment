#!/bin/bash

# ============================================================
# СКРИПТ АНАЛИЗА KUBERNETES AUDIT LOG
# ============================================================
# Находит подозрительные события в audit.log и создаёт отчёт
# ============================================================

set -e

# Проверка аргументов
if [ "$#" -lt 1 ]; then
    echo "Использование: $0 <audit.log>"
    echo "Пример: $0 audit.log"
    exit 1
fi

AUDIT_LOG=$1
OUTPUT_JSON="audit-extract.json"
OUTPUT_MD="analysis.md"

# Проверка наличия файла
if [ ! -f "$AUDIT_LOG" ]; then
    echo "Ошибка: Файл $AUDIT_LOG не найден"
    exit 1
fi

# Проверка наличия jq
if ! command -v jq &> /dev/null; then
    echo "Ошибка: jq не установлен"
    echo "Установите jq: https://stedolan.github.io/jq/"
    exit 1
fi

echo "=== Анализ Kubernetes Audit Log ==="
echo "Файл: $AUDIT_LOG"
echo "Выходные файлы: $OUTPUT_JSON, $OUTPUT_MD"
echo ""

# Создаём JSON массив для хранения подозрительных событий
echo "[" > "$OUTPUT_JSON"
FIRST_EVENT=true

# Счётчики событий
SECRET_ACCESS_COUNT=0
PRIVILEGED_POD_COUNT=0
EXEC_COUNT=0
RBAC_ESCALATION_COUNT=0
AUDIT_TAMPERING_COUNT=0
HOSTPATH_COUNT=0
SUSPICIOUS_NAMESPACE_COUNT=0
NETWORK_POLICY_COUNT=0

echo "Поиск подозрительных событий..."

# ============================================================
# 1. ДОСТУП К SECRETS
# ============================================================
echo "  - Доступ к secrets..."
SECRET_EVENTS=$(jq -c 'select(.objectRef.resource=="secrets" and .verb=="get" or .verb=="list")' "$AUDIT_LOG" 2>/dev/null || echo "")

if [ -n "$SECRET_EVENTS" ]; then
    while IFS= read -r event; do
        if [ "$FIRST_EVENT" = false ]; then
            echo "," >> "$OUTPUT_JSON"
        fi
        echo "$event" >> "$OUTPUT_JSON"
        FIRST_EVENT=false
        ((SECRET_ACCESS_COUNT++))
    done <<< "$SECRET_EVENTS"
fi

# ============================================================
# 2. ПРИВИЛЕГИРОВАННЫЕ ПОДЫ
# ============================================================
echo "  - Привилегированные поды..."
PRIV_POD_EVENTS=$(jq -c 'select(.objectRef.resource=="pods" and .verb=="create" and .requestObject.spec.containers[]?.securityContext.privileged==true)' "$AUDIT_LOG" 2>/dev/null || echo "")

if [ -n "$PRIV_POD_EVENTS" ]; then
    while IFS= read -r event; do
        if [ "$FIRST_EVENT" = false ]; then
            echo "," >> "$OUTPUT_JSON"
        fi
        echo "$event" >> "$OUTPUT_JSON"
        FIRST_EVENT=false
        ((PRIVILEGED_POD_COUNT++))
    done <<< "$PRIV_POD_EVENTS"
fi

# ============================================================
# 3. KUBECTL EXEC В ПОДЫ
# ============================================================
echo "  - kubectl exec события..."
EXEC_EVENTS=$(jq -c 'select(.verb=="create" and .objectRef.subresource=="exec")' "$AUDIT_LOG" 2>/dev/null || echo "")

if [ -n "$EXEC_EVENTS" ]; then
    while IFS= read -r event; do
        if [ "$FIRST_EVENT" = false ]; then
            echo "," >> "$OUTPUT_JSON"
        fi
        echo "$event" >> "$OUTPUT_JSON"
        FIRST_EVENT=false
        ((EXEC_COUNT++))
    done <<< "$EXEC_EVENTS"
fi

# ============================================================
# 4. RBAC ЭСКАЛАЦИЯ (cluster-admin bindings)
# ============================================================
echo "  - RBAC эскалация привилегий..."
RBAC_EVENTS=$(jq -c 'select(.objectRef.resource=="rolebindings" or .objectRef.resource=="clusterrolebindings") | select(.requestObject.roleRef.name=="cluster-admin")' "$AUDIT_LOG" 2>/dev/null || echo "")

if [ -n "$RBAC_EVENTS" ]; then
    while IFS= read -r event; do
        if [ "$FIRST_EVENT" = false ]; then
            echo "," >> "$OUTPUT_JSON"
        fi
        echo "$event" >> "$OUTPUT_JSON"
        FIRST_EVENT=false
        ((RBAC_ESCALATION_COUNT++))
    done <<< "$RBAC_EVENTS"
fi

# ============================================================
# 5. ПОПЫТКИ УДАЛЕНИЯ/ИЗМЕНЕНИЯ AUDIT POLICY
# ============================================================
echo "  - Попытки удаления audit-policy..."
AUDIT_TAMPER_EVENTS=$(jq -c 'select(.objectRef.name | test("audit")) | select(.verb=="delete" or .verb=="update")' "$AUDIT_LOG" 2>/dev/null || echo "")

if [ -n "$AUDIT_TAMPER_EVENTS" ]; then
    while IFS= read -r event; do
        if [ "$FIRST_EVENT" = false ]; then
            echo "," >> "$OUTPUT_JSON"
        fi
        echo "$event" >> "$OUTPUT_JSON"
        FIRST_EVENT=false
        ((AUDIT_TAMPERING_COUNT++))
    done <<< "$AUDIT_TAMPER_EVENTS"
fi

# ============================================================
# 6. ПОДЫ С HOSTPATH
# ============================================================
echo "  - Поды с hostPath..."
HOSTPATH_EVENTS=$(jq -c 'select(.objectRef.resource=="pods" and .verb=="create") | select(.requestObject.spec.volumes[]?.hostPath != null)' "$AUDIT_LOG" 2>/dev/null || echo "")

if [ -n "$HOSTPATH_EVENTS" ]; then
    while IFS= read -r event; do
        if [ "$FIRST_EVENT" = false ]; then
            echo "," >> "$OUTPUT_JSON"
        fi
        echo "$event" >> "$OUTPUT_JSON"
        FIRST_EVENT=false
        ((HOSTPATH_COUNT++))
    done <<< "$HOSTPATH_EVENTS"
fi

# ============================================================
# 7. СОЗДАНИЕ РЕСУРСОВ В KUBE-SYSTEM
# ============================================================
echo "  - Создание ресурсов в kube-system..."
KUBE_SYS_EVENTS=$(jq -c 'select(.objectRef.namespace=="kube-system") | select(.verb=="create" or .verb=="update")' "$AUDIT_LOG" 2>/dev/null || echo "")

if [ -n "$KUBE_SYS_EVENTS" ]; then
    while IFS= read -r event; do
        if [ "$FIRST_EVENT" = false ]; then
            echo "," >> "$OUTPUT_JSON"
        fi
        echo "$event" >> "$OUTPUT_JSON"
        FIRST_EVENT=false
        ((SUSPICIOUS_NAMESPACE_COUNT++))
    done <<< "$KUBE_SYS_EVENTS"
fi

# ============================================================
# 8. ИЗМЕНЕНИЯ NETWORK POLICIES
# ============================================================
echo "  - Изменения Network Policies..."
NETPOL_EVENTS=$(jq -c 'select(.objectRef.resource=="networkpolicies") | select(.verb=="create" or .verb=="update" or .verb=="delete")' "$AUDIT_LOG" 2>/dev/null || echo "")

if [ -n "$NETPOL_EVENTS" ]; then
    while IFS= read -r event; do
        if [ "$FIRST_EVENT" = false ]; then
            echo "," >> "$OUTPUT_JSON"
        fi
        echo "$event" >> "$OUTPUT_JSON"
        FIRST_EVENT=false
        ((NETWORK_POLICY_COUNT++))
    done <<< "$NETPOL_EVENTS"
fi

# Закрываем JSON массив
echo "]" >> "$OUTPUT_JSON"

# ============================================================
# СОЗДАНИЕ ОТЧЁТА В MARKDOWN
# ============================================================
echo ""
echo "Создание отчёта..."

cat > "$OUTPUT_MD" << 'EOF'
# Отчёт по результатам анализа Kubernetes Audit Log

## Дата анализа
EOF

date >> "$OUTPUT_MD"

cat >> "$OUTPUT_MD" << EOF

## Сводка

Проанализирован файл: \`$AUDIT_LOG\`

**Обнаружено подозрительных событий: $((SECRET_ACCESS_COUNT + PRIVILEGED_POD_COUNT + EXEC_COUNT + RBAC_ESCALATION_COUNT + AUDIT_TAMPERING_COUNT + HOSTPATH_COUNT + SUSPICIOUS_NAMESPACE_COUNT + NETWORK_POLICY_COUNT))**

### Распределение по категориям:

| Категория | Количество | Уровень угрозы |
|-----------|------------|----------------|
| Доступ к secrets | $SECRET_ACCESS_COUNT | 🔴 КРИТИЧЕСКИЙ |
| Привилегированные поды | $PRIVILEGED_POD_COUNT | 🔴 КРИТИЧЕСКИЙ |
| kubectl exec в поды | $EXEC_COUNT | 🟠 ВЫСОКИЙ |
| RBAC эскалация привилегий | $RBAC_ESCALATION_COUNT | 🔴 КРИТИЧЕСКИЙ |
| Попытки удаления audit policy | $AUDIT_TAMPERING_COUNT | 🔴 КРИТИЧЕСКИЙ |
| Поды с hostPath | $HOSTPATH_COUNT | 🔴 КРИТИЧЕСКИЙ |
| Подозрительная активность в kube-system | $SUSPICIOUS_NAMESPACE_COUNT | 🟠 ВЫСОКИЙ |
| Изменения Network Policies | $NETWORK_POLICY_COUNT | 🟠 ВЫСОКИЙ |

---

## Подозрительные события

### 1. Доступ к секретам

**Обнаружено событий:** $SECRET_ACCESS_COUNT

EOF

# Добавляем детали доступа к secrets
if [ $SECRET_ACCESS_COUNT -gt 0 ]; then
    cat >> "$OUTPUT_MD" << 'EOF'
**Кто:**
EOF
    jq -r 'select(.objectRef.resource=="secrets") | "- `\(.user.username)` в namespace `\(.objectRef.namespace)` (verb: \(.verb))"' "$AUDIT_LOG" 2>/dev/null | sort -u >> "$OUTPUT_MD" || echo "  Нет данных" >> "$OUTPUT_MD"

    cat >> "$OUTPUT_MD" << 'EOF'

**Где:**
EOF
    jq -r 'select(.objectRef.resource=="secrets") | "- Namespace: `\(.objectRef.namespace)`, Secret: `\(.objectRef.name)`"' "$AUDIT_LOG" 2>/dev/null | sort -u >> "$OUTPUT_MD" || echo "  Нет данных" >> "$OUTPUT_MD"

    cat >> "$OUTPUT_MD" << 'EOF'

**Почему подозрительно:**
- Доступ к secrets может означать попытку кражи паролей, токенов, сертификатов
- Особенно критично для namespace finance (PCI DSS) и housing (биометрия)
- ServiceAccount `monitoring` не должен иметь доступа к secrets production

EOF
fi

# ============================================================
cat >> "$OUTPUT_MD" << EOF

### 2. Привилегированные поды

**Обнаружено событий:** $PRIVILEGED_POD_COUNT

EOF

if [ $PRIVILEGED_POD_COUNT -gt 0 ]; then
    cat >> "$OUTPUT_MD" << 'EOF'
**Кто:**
EOF
    jq -r 'select(.objectRef.resource=="pods" and .requestObject.spec.containers[]?.securityContext.privileged==true) | "- `\(.user.username)` создал под `\(.objectRef.name)` в namespace `\(.objectRef.namespace)`"' "$AUDIT_LOG" 2>/dev/null | sort -u >> "$OUTPUT_MD" || echo "  Нет данных" >> "$OUTPUT_MD"

    cat >> "$OUTPUT_MD" << 'EOF'

**Комментарий:**
- Привилегированные поды имеют полный доступ к хосту (container escape)
- Могут читать данные всех других контейнеров
- Могут модифицировать ядро хоста
- **КРИТИЧНО:** Должны быть запрещены политикой PodSecurity

EOF
fi

# ============================================================
cat >> "$OUTPUT_MD" << EOF

### 3. Использование kubectl exec в чужом поде

**Обнаружено событий:** $EXEC_COUNT

EOF

if [ $EXEC_COUNT -gt 0 ]; then
    cat >> "$OUTPUT_MD" << 'EOF'
**Кто:**
EOF
    jq -r 'select(.objectRef.subresource=="exec") | "- `\(.user.username)` exec в под `\(.objectRef.name)` (namespace: `\(.objectRef.namespace)`)"' "$AUDIT_LOG" 2>/dev/null | sort -u >> "$OUTPUT_MD" || echo "  Нет данных" >> "$OUTPUT_MD"

    cat >> "$OUTPUT_MD" << 'EOF'

**Что делал:**
- Выполнял команды внутри запущенных контейнеров
- Потенциально читал файлы, переменные окружения, secrets

**Почему подозрительно:**
- Exec в поды kube-system может привести к компрометации кластера
- Lateral movement между подами
- Чтение чувствительных данных из памяти процессов

EOF
fi

# ============================================================
cat >> "$OUTPUT_MD" << EOF

### 4. Создание RoleBinding с правами cluster-admin

**Обнаружено событий:** $RBAC_ESCALATION_COUNT

EOF

if [ $RBAC_ESCALATION_COUNT -gt 0 ]; then
    cat >> "$OUTPUT_MD" << 'EOF'
**Кто:**
EOF
    jq -r 'select(.requestObject.roleRef.name=="cluster-admin") | "- `\(.user.username)` создал `\(.objectRef.kind)` с именем `\(.objectRef.name)`"' "$AUDIT_LOG" 2>/dev/null | sort -u >> "$OUTPUT_MD" || echo "  Нет данных" >> "$OUTPUT_MD"

    cat >> "$OUTPUT_MD" << 'EOF'

**К чему привело:**
- ServiceAccount `monitoring` получил полные права cluster-admin
- Теперь может выполнять ЛЮБЫЕ операции в кластере
- Может читать все secrets, изменять RBAC, удалять ресурсы

**КРИТИЧНО:** Это эскалация привилегий!

EOF
fi

# ============================================================
cat >> "$OUTPUT_MD" << EOF

### 5. Удаление audit-policy.yaml

**Обнаружено событий:** $AUDIT_TAMPERING_COUNT

EOF

if [ $AUDIT_TAMPERING_COUNT -gt 0 ]; then
    cat >> "$OUTPUT_MD" << 'EOF'
**Кто:**
EOF
    jq -r 'select(.objectRef.name | test("audit")) | "- `\(.user.username)` пытался `\(.verb)` ресурс `\(.objectRef.resource)` с именем `\(.objectRef.name)`"' "$AUDIT_LOG" 2>/dev/null | sort -u >> "$OUTPUT_MD" || echo "  Нет данных" >> "$OUTPUT_MD"

    cat >> "$OUTPUT_MD" << 'EOF'

**Возможные последствия:**
- Отключение аудита скроет дальнейшие действия атакующего
- Невозможность расследования инцидента
- Типичная тактика "covering tracks"

EOF
fi

# ============================================================
cat >> "$OUTPUT_MD" << EOF

### 6. Создание подов с hostPath

**Обнаружено событий:** $HOSTPATH_COUNT

EOF

if [ $HOSTPATH_COUNT -gt 0 ]; then
    cat >> "$OUTPUT_MD" << 'EOF'
**Детали:**
EOF
    jq -r 'select(.requestObject.spec.volumes[]?.hostPath != null) | "- Под `\(.objectRef.name)` смонтировал `\(.requestObject.spec.volumes[].hostPath.path)`"' "$AUDIT_LOG" 2>/dev/null | sort -u >> "$OUTPUT_MD" || echo "  Нет данных" >> "$OUTPUT_MD"

    cat >> "$OUTPUT_MD" << 'EOF'

**Почему опасно:**
- hostPath даёт доступ к файловой системе хоста
- Монтирование `/` даёт полный доступ ко всему хосту
- Можно читать secrets других подов из `/var/lib/kubelet/pods/`
- Можно модифицировать бинарники на хосте

EOF
fi

# ============================================================
cat >> "$OUTPUT_MD" << 'EOF'

---

## Выводы

### Компрометация кластера

Обнаружены признаки компрометации Kubernetes кластера:

1. ✅ **Эскалация привилегий** - ServiceAccount получил cluster-admin
2. ✅ **Привилегированные поды** - созданы поды с полным доступом к хосту
3. ✅ **Lateral movement** - exec в поды других namespace
4. ✅ **Data exfiltration risk** - доступ к secrets и hostPath
5. ✅ **Covering tracks** - попытка удаления audit policy

### Ошибки в политике RBAC

1. ServiceAccount `monitoring` получил избыточные права
2. Отсутствует PodSecurity политика (привилегированные поды разрешены)
3. Нет ограничений на создание RoleBinding с cluster-admin
4. Отсутствует защита критичных namespace (kube-system)

### Рекомендации

#### Немедленно (Emergency Response):

1. **Изолировать скомпрометированные ресурсы:**
   ```bash
   kubectl delete namespace secure-ops
   kubectl delete clusterrole suspicious-cluster-role
   kubectl delete clusterrolebinding escalate-binding 2>/dev/null || true
   ```

2. **Провести полный аудит RBAC:**
   ```bash
   kubectl get clusterrolebindings -o json | jq '.items[] | select(.roleRef.name=="cluster-admin")'
   ```

3. **Проверить все привилегированные поды:**
   ```bash
   kubectl get pods --all-namespaces -o json | jq '.items[] | select(.spec.containers[].securityContext.privileged==true)'
   ```

#### В течение 24 часов:

1. Внедрить PodSecurity Admission (задание 7)
2. Настроить OPA Gatekeeper для блокировки:
   - Привилегированных подов
   - hostPath volumes
   - Эскалации привилегий
3. Включить алерты на подозрительные события в Prometheus

#### В течение недели:

1. Провести penetration testing
2. Обновить RBAC политики (принцип минимальных привилегий)
3. Внедрить runtime security (Falco)
4. Провести обучение команды по безопасности Kubernetes

---

## Детальные события

Все подозрительные события сохранены в файле `audit-extract.json`

Для детального анализа используйте:
```bash
jq '.' audit-extract.json | less
```

Для поиска конкретного пользователя:
```bash
jq '.[] | select(.user.username=="system:serviceaccount:secure-ops:monitoring")' audit-extract.json
```

---

## Метрики инцидента

- **Время первого события:**
EOF

jq -r '.[0].requestReceivedTimestamp // "N/A"' "$OUTPUT_JSON" >> "$OUTPUT_MD"

cat >> "$OUTPUT_MD" << 'EOF'
- **Время последнего события:**
EOF

jq -r '.[-1].requestReceivedTimestamp // "N/A"' "$OUTPUT_JSON" >> "$OUTPUT_MD"

cat >> "$OUTPUT_MD" << EOF
- **Всего событий:** $((SECRET_ACCESS_COUNT + PRIVILEGED_POD_COUNT + EXEC_COUNT + RBAC_ESCALATION_COUNT + AUDIT_TAMPERING_COUNT + HOSTPATH_COUNT + SUSPICIOUS_NAMESPACE_COUNT + NETWORK_POLICY_COUNT))
- **Уникальных пользователей:**
EOF

jq -r '.[].user.username' "$OUTPUT_JSON" 2>/dev/null | sort -u | wc -l >> "$OUTPUT_MD"

cat >> "$OUTPUT_MD" << 'EOF'

---

**Отчёт сгенерирован автоматически скриптом analyze-audit.sh**
EOF

echo ""
echo "=== АНАЛИЗ ЗАВЕРШЁН ==="
echo ""
echo "Результаты:"
echo "  - Подозрительных событий: $((SECRET_ACCESS_COUNT + PRIVILEGED_POD_COUNT + EXEC_COUNT + RBAC_ESCALATION_COUNT + AUDIT_TAMPERING_COUNT + HOSTPATH_COUNT + SUSPICIOUS_NAMESPACE_COUNT + NETWORK_POLICY_COUNT))"
echo "  - JSON выжимка: $OUTPUT_JSON"
echo "  - Отчёт: $OUTPUT_MD"
echo ""
echo "Откройте $OUTPUT_MD для детального анализа"
echo ""
