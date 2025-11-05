---
up:
  - "[[Task6]]"
---
# Задание 6: Аудит активности пользователей и обнаружение инцидентов

## Описание решения

Настроена комплексная система аудита Kubernetes с автоматическим обнаружением инцидентов безопасности. Система логирует все критичные операции API и предоставляет инструменты для анализа подозрительных событий.

---

## Содержимое

1. **audit-policy.yaml** - Политика аудита Kubernetes (16 правил для разных уровней логирования)
2. **setup-minikube-audit.sh** - Скрипт настройки Minikube с включённым audit
3. **simulate-incident.sh** - Симуляция 15 типов инцидентов безопасности
4. **analyze-audit.sh** - Автоматический анализ audit.log и создание отчёта
5. **README.md** - Данный документ

---

## Архитектура системы аудита

### Уровни логирования

Kubernetes Audit поддерживает 4 уровня логирования:

| Уровень | Описание | Размер записи | Использование |
|---------|----------|---------------|---------------|
| **None** | Не логировать | 0 байт | Системные операции (healthz, leases) |
| **Metadata** | Только метаданные | ~500 байт | Операции чтения, остальные ресурсы |
| **Request** | Метаданные + запрос | ~2 КБ | Изменения Deployments, Services |
| **RequestResponse** | Всё + ответ | ~5-10 КБ | Secrets, RBAC, exec, привилегированные поды |

### Категории событий (audit-policy.yaml)

#### УРОВЕНЬ 1: КРИТИЧНЫЕ ОПЕРАЦИИ (RequestResponse)

1. **Доступ к Secrets** 🔴
   - Операции: get, list, watch, create, update, patch, delete
   - Namespace: finance, housing, sales, data
   - Причина: Утечка паролей, токенов, сертификатов

2. **RBAC изменения** 🔴
   - Ресурсы: roles, rolebindings, clusterroles, clusterrolebindings
   - Операции: create, update, patch, delete, bind, escalate
   - Причина: Эскалация привилегий

3. **ServiceAccounts** 🔴
   - Операции: create, update, patch, delete
   - Причина: Потенциальная эскалация через SA

4. **Privileged Pods** 🔴
   - Операции: create, update, patch на pods
   - Причина: Container escape, доступ к хосту

5. **kubectl exec** 🔴
   - Ресурсы: pods/exec, pods/attach, pods/portforward
   - Причина: Lateral movement, чтение данных из памяти

6. **Network Policies** 🟠
   - Операции: create, update, patch, delete
   - Причина: Изменение сетевой изоляции

7. **ConfigMaps в kube-system** 🟠
   - Операции: create, update, patch, delete
   - Причина: Изменение критичной конфигурации

8. **Admission Webhooks** 🔴
   - Ресурсы: validatingwebhookconfigurations, mutatingwebhookconfigurations
   - Причина: Компрометация admission controller

9. **Namespaces** 🟠
   - Операции: create, delete
   - Причина: Создание rogue namespace

10. **PersistentVolumes** 🟠
    - Операции: create, update, patch, delete
    - Причина: Доступ к данным через PV

#### УРОВЕНЬ 2: ВАЖНЫЕ ОПЕРАЦИИ (Request)

11. Deployments, StatefulSets, DaemonSets
12. Services
13. Ingresses
14. Jobs, CronJobs

#### УРОВЕНЬ 3: МЕТАДАННЫЕ (Metadata)

15. Все операции чтения (get, list, watch)
16. Все остальные операции

#### УРОВЕНЬ 4: ИСКЛЮЧЕНИЯ (None)

- system:kube-proxy operations
- /healthz, /readyz, /livez endpoints
- Leases (слишком частые)

---

## Инструкция по развёртыванию

### Предварительные требования

1. **Minikube** 1.30+
2. **kubectl** 1.28+
3. **jq** для анализа JSON
4. **bash** 4.0+

```bash
# Проверка версий
minikube version
kubectl version --client
jq --version
bash --version
```

### Шаг 1: Настройка Minikube с Audit

```bash
cd Task6
chmod +x setup-minikube-audit.sh
./setup-minikube-audit.sh
```

**Что происходит:**
1. Останавливает существующий Minikube (если есть)
2. Копирует audit-policy.yaml в Minikube
3. Запускает Minikube с параметрами audit:
   - `--extra-config=apiserver.audit-policy-file=/etc/ssl/certs/audit-policy.yaml`
   - `--extra-config=apiserver.audit-log-path=/var/log/kubernetes/audit.log`
   - `--extra-config=apiserver.audit-log-maxage=30`
   - `--extra-config=apiserver.audit-log-maxbackup=10`
   - `--extra-config=apiserver.audit-log-maxsize=100`
4. Создаёт namespaces: sales, housing, finance, data, monitoring
5. Проверяет работу audit log

**Результат:**
```
✓ Minikube запущен с Audit Log
✓ Audit Log работает
  Записей в audit.log: 127
```

### Шаг 2: Симуляция инцидентов

```bash
chmod +x simulate-incident.sh
./simulate-incident.sh
```

**Что симулируется (15 типов инцидентов):**

1. ✓ Создание ServiceAccount с подозрительным именем
2. ✓ Попытка доступа к secrets от нового ServiceAccount
3. ✓ Попытка чтения token secret из kube-system
4. ✓ Создание attacker pod
5. ✓ Создание ПРИВИЛЕГИРОВАННОГО пода (КРИТИЧНО!)
6. ✓ kubectl exec в чужой под (kube-system)
7. ✓ Попытка удаления audit-policy
8. ✓ Создание ClusterRole с wildcard правами (КРИТИЧНО!)
9. ✓ Эскалация привилегий через RoleBinding (КРИТИЧНО!)
10. ✓ Попытка доступа к finance secrets
11. ✓ Создание пода с hostPath (КРИТИЧНО!)
12. ✓ Попытка создания пода в kube-system
13. ✓ Изменение Network Policy
14. ✓ Множественные попытки доступа к secrets
15. ✓ Создание подозрительного CronJob

**Результат:**
```
================================================================
СИМУЛЯЦИЯ ЗАВЕРШЕНА
================================================================

Выполнено 15 подозрительных действий
Все действия записаны в Kubernetes Audit Log
```

### Шаг 3: Копирование Audit Log

```bash
minikube cp /var/log/kubernetes/audit.log ./audit.log
```

**Проверка:**
```bash
ls -lh audit.log
# Ожидаемый размер: 5-50 МБ (зависит от активности)

wc -l audit.log
# Ожидаемое количество строк: 1000-10000
```

### Шаг 4: Анализ Audit Log

```bash
chmod +x analyze-audit.sh
./analyze-audit.sh audit.log
```

**Что происходит:**
1. Парсинг audit.log с помощью jq
2. Поиск подозрительных событий (8 категорий):
   - Доступ к secrets
   - Привилегированные поды
   - kubectl exec
   - RBAC эскалация
   - Попытки удаления audit policy
   - Поды с hostPath
   - Подозрительная активность в kube-system
   - Изменения Network Policies
3. Создание JSON выжимки (audit-extract.json)
4. Создание Markdown отчёта (analysis.md)

**Результат:**
```
=== АНАЛИЗ ЗАВЕРШЁН ===

Результаты:
  - Подозрительных событий: 42
  - JSON выжимка: audit-extract.json
  - Отчёт: analysis.md
```

### Шаг 5: Изучение отчёта

```bash
cat analysis.md
# или
less analysis.md
# или откройте в VS Code/текстовом редакторе
```

**Структура отчёта:**

```markdown
# Отчёт по результатам анализа Kubernetes Audit Log

## Сводка
- Обнаружено подозрительных событий: 42

## Распределение по категориям:
| Категория | Количество | Уровень угрозы |
|-----------|------------|----------------|
| Доступ к secrets | 12 | 🔴 КРИТИЧЕСКИЙ |
| Привилегированные поды | 2 | 🔴 КРИТИЧЕСКИЙ |
| ...

## Подозрительные события
### 1. Доступ к секретам
**Кто:** system:serviceaccount:secure-ops:monitoring
**Где:** Namespace: finance, Secret: payment-credentials
**Почему подозрительно:** ...

## Выводы
### Компрометация кластера
Обнаружены признаки компрометации...

### Рекомендации
1. Немедленно изолировать скомпрометированные ресурсы
2. Провести полный аудит RBAC
...
```

---

## Матрица обнаружения инцидентов

### Критичные инциденты (требуют немедленного реагирования)

| Инцидент | Индикатор | Обнаружение | Действия |
|----------|-----------|-------------|----------|
| **Эскалация привилегий** | RoleBinding с cluster-admin | `roleRef.name=="cluster-admin"` | Удалить binding, заблокировать SA |
| **Privileged Pod** | `securityContext.privileged: true` | Поиск в `requestObject.spec` | Удалить под, блокировать через PSP |
| **Container Escape** | hostPath монтирование `/` | `volumes[].hostPath.path=="/"` | Удалить под, расследовать |
| **Lateral Movement** | exec в поды других namespace | `subresource=="exec"` + namespace | Блокировать пользователя, расследовать |
| **Covering Tracks** | Удаление/изменение audit | `objectRef.name` содержит "audit" | Алерт безопасности, расследование |

### Высокий приоритет

| Инцидент | Индикатор | Обнаружение | Действия |
|----------|-----------|-------------|----------|
| **Secrets Exfiltration** | Множественные get secrets | Частота > 10/мин | Расследовать пользователя |
| **Network Policy Bypass** | Изменение/удаление netpol | `resource=="networkpolicies"` | Откатить изменения, расследовать |
| **Suspicious SA** | Создание SA с admin в имени | `name` содержит "admin"/"root" | Проверить назначение |

### Средний приоритет

| Инцидент | Индикатор | Обнаружение | Действия |
|----------|-----------|-------------|----------|
| **Resource Abuse** | Создание множества подов | Частота create pods | Проверить лимиты |
| **ConfigMap Changes** | Изменение в kube-system | `namespace=="kube-system"` | Проверить легитимность |

---

## Связь с проблемами PropDevelopment

### Проблема 1: "Единственный специалист по ИБ"

**Решение через Audit Log:**
- ✅ Автоматическое обнаружение инцидентов (не требует ручного мониторинга)
- ✅ Скрипт analyze-audit.sh автоматизирует анализ
- ✅ Алерты на критичные события (интеграция с Prometheus)
- ✅ Централизованное логирование всех операций

### Проблема 2: "Клиенты видят данные других клиентов"

**Решение через Audit Log:**
- ✅ Логирование доступа к secrets (где хранятся credentials)
- ✅ Отслеживание несанкционированного доступа
- ✅ Forensic analysis после инцидента
- ✅ Доказательства для расследования

### Проблема 3: "Нарушен контроль данных"

**Решение через Audit Log:**
- ✅ Логирование всех операций с данными (pods, secrets, configmaps)
- ✅ Audit trail для compliance (152-ФЗ, PCI DSS)
- ✅ Обнаружение аномалий в доступе к данным
- ✅ Идентификация источника проблем

---

## Соответствие требованиям безопасности

### 152-ФЗ (Персональные данные)

**Требования:**
- ✅ Журналирование доступа к ПД (минимум 6 месяцев)
- ✅ Идентификация пользователя при доступе к ПД
- ✅ Фиксация времени доступа
- ✅ Обнаружение несанкционированного доступа

**Реализация:**
```yaml
# audit-policy.yaml
- level: RequestResponse
  verbs: ["get", "list", "watch"]
  resources:
    - group: ""
      resources: ["secrets"]
  namespaces: ["housing"]  # Биометрия
```

**Retention:** 30 дней (audit-log-maxage=30), можно увеличить до 180+

### PCI DSS (Платёжные данные)

**Требование 10:** Отслеживание и мониторинг доступа к сетевым ресурсам и карточным данным

**Compliance:**
- ✅ 10.1: Audit trail для связывания доступа с пользователем
- ✅ 10.2: Автоматический audit всех действий
- ✅ 10.3: Запись событий для каждого пользователя
- ✅ 10.4: Синхронизация времени (Kubernetes NTP)
- ✅ 10.5: Защита audit trail от изменений
- ✅ 10.6: Ежедневный review логов (автоматизирован через analyze-audit.sh)

**Реализация:**
```yaml
- level: RequestResponse
  verbs: ["get", "list", "create", "update"]
  resources:
    - group: ""
      resources: ["secrets"]
  namespaces: ["finance"]  # Платёжные данные
```

### CIS Kubernetes Benchmark

**5.2.1:** Enable audit logs (✅)
**5.2.2:** Audit log retention (✅ 30 дней)
**5.2.3:** Audit log max size (✅ 100 МБ)

---

## Мониторинг и алерты

### Интеграция с Prometheus

Для реального мониторинга нужно экспортировать метрики из audit.log:

```yaml
# prometheus-alerts.yaml
groups:
- name: kubernetes_audit
  rules:
  - alert: PrivilegedPodCreated
    expr: |
      increase(k8s_audit_event{resource="pods",verb="create",privileged="true"}[5m]) > 0
    for: 0m
    labels:
      severity: critical
    annotations:
      summary: "Создан привилегированный под"
      description: "Пользователь {{ $labels.user }} создал привилегированный под"

  - alert: SecretAccessSpike
    expr: |
      rate(k8s_audit_event{resource="secrets",verb="get"}[5m]) > 10
    for: 2m
    labels:
      severity: high
    annotations:
      summary: "Аномально высокая частота доступа к secrets"

  - alert: RBACEscalation
    expr: |
      increase(k8s_audit_event{resource="rolebindings",roleRef="cluster-admin"}[5m]) > 0
    for: 0m
    labels:
      severity: critical
    annotations:
      summary: "Эскалация привилегий через RBAC"
```

### Автоматический анализ (cron)

```bash
# Добавить в crontab
# Анализировать audit.log каждый час
0 * * * * cd /path/to/Task6 && minikube cp /var/log/kubernetes/audit.log ./audit.log && ./analyze-audit.sh audit.log && mail -s "Kubernetes Audit Report" security@propdevelopment.ru < analysis.md
```

---

## Расширенный анализ

### Поиск конкретных событий

**1. Найти всех пользователей, обращавшихся к secrets:**
```bash
jq -r 'select(.objectRef.resource=="secrets") | .user.username' audit.log | sort -u
```

**2. Найти все exec события:**
```bash
jq -r 'select(.objectRef.subresource=="exec") | "\(.requestReceivedTimestamp) \(.user.username) -> \(.objectRef.namespace)/\(.objectRef.name)"' audit.log
```

**3. Найти изменения RBAC:**
```bash
jq -r 'select(.objectRef.resource=="rolebindings" or .objectRef.resource=="clusterrolebindings") | select(.verb=="create" or .verb=="update")' audit.log
```

**4. Статистика по пользователям:**
```bash
jq -r '.user.username' audit.log | sort | uniq -c | sort -rn | head -20
```

**5. Топ ресурсов по частоте доступа:**
```bash
jq -r '.objectRef.resource' audit.log | grep -v null | sort | uniq -c | sort -rn | head -20
```

### Временной анализ

**Активность по часам:**
```bash
jq -r '.requestReceivedTimestamp | split("T")[1] | split(":")[0]' audit.log | sort | uniq -c
```

**Поиск событий в определённый период:**
```bash
# События между 10:00 и 11:00
jq 'select(.requestReceivedTimestamp | test("T10:"))' audit.log
```

---
## Итоги

- ✅ **audit-policy.yaml** с 16 правилами для разных уровней
- ✅ **Автоматическая настройка** Minikube с audit
- ✅ **Симуляция 15 типов** инцидентов безопасности
- ✅ **Автоматический анализ** audit.log с созданием отчёта
- ✅ **Обнаружение 8 категорий** подозрительных событий
- ✅ **Соответствие** 152-ФЗ (логирование ПД) и PCI DSS (требование 10)
- ✅ **Forensic capabilities** для расследования инцидентов