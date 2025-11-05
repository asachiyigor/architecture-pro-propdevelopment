---
up:
  - "[[Task7]]"
---
# Задание 7: Политики безопасности контейнеров (PodSecurity + OPA Gatekeeper)

## 📋 Оглавление

1. [Описание задания](#описание-задания)
2. [Структура проекта](#структура-проекта)
3. [Теоретическая часть](#теоретическая-часть)
4. [Компоненты решения](#компоненты-решения)
5. [Тестирование](#тестирование)
6. [Мониторинг и аудит](#мониторинг-и-аудит)
7. [Соответствие стандартам](#соответствие-стандартам)
8. [PropDevelopment контекст](#propdevelopment-контекст)

---

## 📝 Описание задания

### Цель

Настроить **многоуровневую защиту** для предотвращения запуска небезопасных контейнеров в Kubernetes кластере PropDevelopment.

### Требования

1. **Нельзя использовать `privileged: true`**
   - Privileged контейнеры имеют полный доступ к хосту
   - Риск: container escape, компрометация node

2. **Только `runAsNonRoot: true`**
   - Запуск от root (UID 0) запрещён
   - Риск: эскалация привилегий, больший ущерб при компрометации

3. **`readOnlyRootFilesystem: true` обязательно**
   - Файловая система контейнера должна быть read-only
   - Риск: модификация бинарников, установка backdoors

4. **`hostPath` запрещён**
   - Доступ к файловой системе хоста запрещён
   - Риск: чтение secrets других подов, модификация системных файлов

5. **Дополнительно (best practices):**
   - `allowPrivilegeEscalation: false`
   - `capabilities.drop: ["ALL"]`
   - `seccompProfile.type: RuntimeDefault`
   - Resource limits для защиты от DoS

---

## 📁 Структура проекта

```
Task7/
├── 01-create-namespace.yaml       # Namespace с PodSecurity restricted
│
├── insecure-manifests/            # Примеры НЕБЕЗОПАСНЫХ конфигураций
│   ├── 01-privileged-pod.yaml     # ❌ privileged: true
│   ├── 02-hostpath-pod.yaml       # ❌ hostPath volume
│   └── 03-root-user-pod.yaml      # ❌ runAsUser: 0
│
├── secure-manifests/              # Примеры БЕЗОПАСНЫХ конфигураций
│   ├── 01-secure.yaml             # ✅ Без privileged
│   ├── 02-secure.yaml             # ✅ PVC вместо hostPath
│   └── 03-secure.yaml             # ✅ Non-root user
│
├── gatekeeper/                    # OPA Gatekeeper политики
│   ├── constraint-templates/      # Шаблоны политик (Rego)
│   │   ├── privileged.yaml        # Template для блокировки privileged
│   │   ├── hostpath.yaml          # Template для блокировки hostPath
│   │   └── runasnonroot.yaml     # Template для требования non-root
│   └── constraints/               # Применение политик
│       ├── privileged.yaml        # Constraint для audit-zone и domains
│       ├── hostpath.yaml          # Constraint для audit-zone и domains
│       └── runasnonroot.yaml     # Constraint для audit-zone и domains
│
├── verify/                        # Скрипты проверки
│   ├── verify-admission.sh        # Проверка блокировки небезопасных подов
│   └── validate-security.sh       # Валидация существующих подов
│
└── README.md                      # Эта документация
```

---

## 📚 Теоретическая часть

### PodSecurity Admission

**PodSecurity Admission** — встроенный в Kubernetes 1.25+ механизм для контроля безопасности подов.

#### 3 уровня безопасности:

| Уровень | Описание | Использование |
|---------|----------|---------------|
| **privileged** | Без ограничений | Только для системных namespaces (kube-system) |
| **baseline** | Минимальная защита, блокирует самые опасные практики | Для development окружений |
| **restricted** | Максимальная защита, соответствует best practices | Для production приложений (finance, housing, sales, data) |

#### 3 режима enforcement:

| Режим | Действие | Когда использовать |
|-------|----------|-------------------|
| **enforce** | БЛОКИРУЕТ создание | Production (audit-zone, finance, housing) |
| **audit** | Логирует нарушения | Мониторинг существующих ресурсов |
| **warn** | Показывает warning | Плавная миграция на restricted |

#### Что проверяет restricted level:

```yaml
# ✅ Требования restricted level:
- runAsNonRoot: true              # Обязательно non-root
- allowPrivilegeEscalation: false # Запрет эскалации
- seccompProfile: RuntimeDefault  # Обязательный seccomp
- capabilities: drop ALL          # Сброс всех capabilities
- volumes: Запрещены hostPath, hostIPC, hostPID, hostNetwork
```

### OPA Gatekeeper

**Open Policy Agent (OPA) Gatekeeper** — policy engine для Kubernetes, позволяющий писать кастомные политики на языке **Rego**.

#### Архитектура:

```
┌──────────────────┐
│ kubectl apply    │
└────────┬─────────┘
         │
         ▼
┌──────────────────────────────────┐
│ Kubernetes API Server            │
│                                  │
│  ┌────────────────────────────┐  │
│  │ Admission Webhooks         │  │
│  │                            │  │
│  │  1. Validating Webhook ─── ┼─-┼───► ┌─────────────────┐
│  │  2. Mutating Webhook       │  │     │ OPA Gatekeeper  │
│  └────────────────────────────┘  │     │                 │
│                                  │     │ ┌─────────────┐ │
└──────────────────────────────────┘     │ │Constraints  │ │
                                   │ └─────────────┘ │
                                   │ ┌─────────────┐ │
                                   │ │   Rego      │ │
                                   │ │  Policies   │ │
                                   │ └─────────────┘ │
                                   └─────────────────┘
```

#### Компоненты:

1. **ConstraintTemplate** (шаблон политики):
   - Описывает ЧТО проверять
   - Содержит Rego код с логикой
   - Создаётся один раз, используется многократно

2. **Constraint** (применение политики):
   - Описывает ГДЕ применять (namespaces, kinds)
   - Задаёт параметры (exemptions, allowed values)
   - Enforcement action (deny/warn/dryrun)

3. **Rego** (язык политик):
   - Декларативный язык запросов
   - Логика на основе правил
   - Violation срабатывает, когда все условия true

#### Пример Rego политики:

```rego
package k8spspprivilegedcontainer

# Violation: контейнер с privileged: true
violation[{"msg": msg}] {
    c := input_containers[_]        # Получить контейнер
    c.securityContext.privileged    # Проверить privileged == true
    msg := sprintf("Privileged container: %v", [c.name])
}

# Получение всех контейнеров
input_containers[c] {
    c := input.review.object.spec.containers[_]
}
```

### Defense in Depth (Эшелонированная оборона)

Мы используем **ДВА слоя защиты**:

```
┌─────────────────────────────────────────────────────┐
│ Layer 1: PodSecurity Admission (встроенный)         │
│   ✅ Быстрая проверка                               │
│   ✅ Не требует дополнительной установки            │
│   ❌ Ограниченная кастомизация                      │
└─────────────────────────────────────────────────────┘
                          │
                          ▼
┌─────────────────────────────────────────────────────┐
│ Layer 2: OPA Gatekeeper (кастомные политики)        │
│   ✅ Гибкие правила на Rego                         │
│   ✅ Exemptions по образам/namespaces               │
│   ✅ Audit существующих ресурсов                    │
│   ✅ Prometheus metrics                             │
└─────────────────────────────────────────────────────┘
```

**Почему оба?**
- PodSecurity — базовая защита (работает даже если Gatekeeper упадёт)
- Gatekeeper — продвинутая защита (кастомные правила, детальный контроль)
- Если атакующий обойдёт один слой, второй его остановит

---

## 🔧 Компоненты решения

### 1. Namespace с PodSecurity

**Файл:** `01-create-namespace.yaml`

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: audit-zone
  labels:
    # PodSecurity Admission
    pod-security.kubernetes.io/enforce: restricted
    pod-security.kubernetes.io/audit: restricted
    pod-security.kubernetes.io/warn: restricted
```

**Что это делает:**
- Создаёт namespace `audit-zone`
- Устанавливает PodSecurity на уровень `restricted`
- Все 3 режима (enforce/audit/warn) на restricted

### 2. Insecure Manifests (антипаттерны)

Примеры **НЕБЕЗОПАСНЫХ** конфигураций для демонстрации нарушений:

#### 01-privileged-pod.yaml
```yaml
securityContext:
  privileged: true  # ❌ УЯЗВИМОСТЬ
```
**Риск:** Полный доступ к хосту, container escape

#### 02-hostpath-pod.yaml
```yaml
volumes:
- name: host-root
  hostPath:
    path: /  # ❌ УЯЗВИМОСТЬ
```
**Риск:** Чтение secrets других подов, модификация системных файлов

#### 03-root-user-pod.yaml
```yaml
securityContext:
  runAsUser: 0  # ❌ УЯЗВИМОСТЬ
```
**Риск:** Эскалация привилегий, больший ущерб при компрометации

### 3. Secure Manifests (правильные примеры)

#### 01-secure.yaml — Безопасный под без privileged
```yaml
spec:
  securityContext:
    runAsNonRoot: true
    runAsUser: 1000
    fsGroup: 2000
    seccompProfile:
      type: RuntimeDefault

  containers:
  - name: nginx
    securityContext:
      privileged: false              # ✅
      runAsNonRoot: true
      runAsUser: 101
      allowPrivilegeEscalation: false
      readOnlyRootFilesystem: true
      capabilities:
        drop: ["ALL"]
```

#### 02-secure.yaml — PVC вместо hostPath
```yaml
volumes:
- name: secure-storage
  persistentVolumeClaim:           # ✅ PVC вместо hostPath
    claimName: secure-storage-pvc
```

#### 03-secure.yaml — Non-root nginx
```yaml
containers:
- name: nginx
  image: nginxinc/nginx-unprivileged:1.25-alpine  # ✅ Non-root образ
  ports:
  - containerPort: 8080  # ✅ Unprivileged port
  securityContext:
    runAsNonRoot: true
    runAsUser: 101
```

### 4. Gatekeeper ConstraintTemplates

#### privileged.yaml
Блокирует `privileged: true`

**Rego логика:**
```rego
violation[{"msg": msg}] {
    c := input_containers[_]
    c.securityContext.privileged
    msg := sprintf("Privileged container: %v", [c.name])
}
```

#### hostpath.yaml
Блокирует `hostPath`, `hostNetwork`, `hostIPC`, `hostPID`

**Rego логика:**
```rego
violation[{"msg": msg}] {
    volume := input.review.object.spec.volumes[_]
    volume.hostPath
    msg := sprintf("hostPath volume: %v", [volume.name])
}
```

#### runasnonroot.yaml
Требует `runAsNonRoot: true` и `allowPrivilegeEscalation: false`

**Rego логика:**
```rego
violation[{"msg": msg}] {
    not input_run_as_non_root_required(input.review.object.spec)
    msg := "runAsNonRoot должен быть true"
}
```

### 5. Gatekeeper Constraints

Применяют шаблоны к конкретным namespaces:

```yaml
spec:
  enforcementAction: deny  # Блокировать нарушения
  match:
    namespaces:
      - audit-zone
      - finance
      - housing
      - sales
      - data
```

---

## 🧪 Тестирование

### Автоматизированное тестирование

#### 1. Проверка блокировки небезопасных подов

```bash
# Сделать скрипт исполняемым
chmod +x verify/verify-admission.sh

# Запустить тесты
./verify/verify-admission.sh
```

**Что проверяет:**
- ✅ Блокировка `privileged: true`
- ✅ Блокировка `hostPath` volumes
- ✅ Блокировка `runAsUser: 0`
- ✅ Блокировка отсутствия `runAsNonRoot: true`
- ✅ Блокировка `hostNetwork/hostIPC/hostPID`
- ✅ Блокировка отсутствия `allowPrivilegeEscalation: false`
- ✅ Принятие secure pod

**Ожидаемый результат:**
```
============================================================
✅ ВСЕ ТЕСТЫ ПРОЙДЕНЫ УСПЕШНО!
============================================================

Admission control работает корректно:
✅ Privileged контейнеры блокируются
✅ hostPath volumes блокируются
✅ Root containers блокируются
✅ Host namespaces блокируются
✅ Secure pods принимаются
```

#### 2. Валидация существующих подов

```bash
# Сделать скрипт исполняемым
chmod +x verify/validate-security.sh

# Запустить валидацию
./verify/validate-security.sh
```

**Что проверяет:**
- ✅ Все поды в audit-zone, finance, housing, sales, data
- ✅ Pod-level и container-level security contexts
- ✅ Compliance с CIS Benchmark
- ✅ Best practices (capabilities, seccomp, resource limits)

**Ожидаемый результат:**
```
============================================================
✅ ВСЕ ПОДЫ СООТВЕТСТВУЮТ ТРЕБОВАНИЯМ БЕЗОПАСНОСТИ!
============================================================

Проверенные параметры:
✅ privileged: false
✅ runAsNonRoot: true
✅ allowPrivilegeEscalation: false
✅ hostPath не используется
✅ hostNetwork/hostIPC/hostPID: false
```

### Ручное тестирование

#### Тест 1: Попытка создать privileged pod

```bash
kubectl apply -f insecure-manifests/01-privileged-pod.yaml -n audit-zone
```

**Ожидается:**
```
Error from server (Forbidden): admission webhook denied the request:
[psp-privileged-container] Privileged container запрещён: nginx
```

#### Тест 2: Попытка использовать hostPath

```bash
kubectl apply -f insecure-manifests/02-hostpath-pod.yaml -n audit-zone
```

**Ожидается:**
```
Error from server (Forbidden): admission webhook denied the request:
[psp-host-filesystem] hostPath volume запрещён: host-root (path: /)
```

#### Тест 3: Попытка запустить от root

```bash
kubectl apply -f insecure-manifests/03-root-user-pod.yaml -n audit-zone
```

**Ожидается:**
```
Error from server (Forbidden): admission webhook denied the request:
[psp-run-as-nonroot] runAsUser: 0 (root) запрещён
```

#### Тест 4: Создание secure pod

```bash
kubectl apply -f secure-manifests/01-secure.yaml -n audit-zone
```

**Ожидается:**
```
pod/secure-pod-01 created
```

#### Тест 5: Проверка UID процесса

```bash
kubectl exec secure-pod-01 -n audit-zone -- id
```

**Ожидается:**
```
uid=101(nginx) gid=101(nginx) groups=101(nginx)
```

✅ UID != 0 (не root)

---

## 📊 Мониторинг и аудит

### Gatekeeper Metrics (Prometheus)

Gatekeeper экспортирует метрики для Prometheus:

```promql
# Количество активных constraints
gatekeeper_constraints{enforcement_action="deny", status="active"}

# Количество violations
gatekeeper_violations{enforcement_action="deny"}

# Латентность admission webhook
gatekeeper_validation_request_duration_seconds

# Количество запросов
gatekeeper_validation_request_count{admission_status="deny"}
```

### Alerts для PropDevelopment

#### Alert 1: Попытка создания privileged контейнера

```yaml
alert: PrivilegedContainerAttempt
expr: |
  increase(gatekeeper_validation_request_count{
    constraint_name="psp-privileged-container",
    admission_status="deny"
  }[5m]) > 0
for: 1m
labels:
  severity: critical
  domain: security
annotations:
  summary: "Попытка создания privileged контейнера"
  description: "{{ $labels.namespace }} пытался создать privileged pod"
```

#### Alert 2: Попытка использования hostPath

```yaml
alert: HostPathViolationAttempt
expr: |
  increase(gatekeeper_validation_request_count{
    constraint_name="psp-host-filesystem",
    admission_status="deny"
  }[5m]) > 0
for: 1m
labels:
  severity: critical
  domain: security
annotations:
  summary: "Попытка использования hostPath volumes"
  description: "{{ $labels.namespace }} пытался использовать hostPath"
```

#### Alert 3: Попытка запуска от root

```yaml
alert: RootContainerAttempt
expr: |
  increase(gatekeeper_validation_request_count{
    constraint_name="psp-run-as-nonroot",
    admission_status="deny"
  }[5m]) > 0
for: 1m
labels:
  severity: high
  domain: security
annotations:
  summary: "Попытка запуска root контейнера"
  description: "{{ $labels.namespace }} пытался запустить pod с runAsUser: 0"
```

### Интеграция с Audit Log (Task 6)

Audit log из Задания 6 будет содержать информацию о блокировках:

```json
{
  "verb": "create",
  "objectRef": {
    "resource": "pods",
    "namespace": "audit-zone",
    "name": "privileged-pod-insecure"
  },
  "responseStatus": {
    "code": 403,
    "message": "Privileged container запрещён: nginx"
  },
  "user": {
    "username": "developer@propdevelopment.com"
  }
}
```

**Это позволяет:**
- Идентифицировать, кто пытался создать небезопасный под
- Провести расследование (случайность или атака?)
- Обучение команды (если случайность)
- Incident response (если атака)

### Проверка Gatekeeper violations

```bash
# Посмотреть все violations для privileged
kubectl get k8spspprivilegedcontainer psp-privileged-container -o yaml

# Секция status.violations покажет:
status:
  totalViolations: 0
  violations: []
```

Если `totalViolations > 0`, это означает, что в кластере уже есть небезопасные поды (созданные до применения политики).

**Действия:**
1. Просмотреть список violations
2. Исправить или удалить небезопасные поды
3. Пересоздать в соответствии с secure-manifests/

---

## ✅ Соответствие стандартам

### CIS Kubernetes Benchmark

| Контроль | Требование | Реализация |
|----------|-----------|------------|
| **5.2.1** | Minimize admission of privileged containers | ✅ PodSecurity + Gatekeeper блокируют privileged |
| **5.2.4** | Minimize admission of containers with hostPath | ✅ Gatekeeper блокирует hostPath |
| **5.2.6** | Minimize admission of root containers | ✅ PodSecurity + Gatekeeper требуют non-root |
| **5.2.7** | Minimize admission of containers with immutable FS | ✅ Рекомендация readOnlyRootFilesystem: true |
| **5.2.8** | Minimize admission of containers with capabilities | ✅ Рекомендация drop ALL capabilities |
| **5.2.9** | Minimize admission with privilege escalation | ✅ PodSecurity требует allowPrivilegeEscalation: false |

### PCI DSS (для Finance domain)

| Требование | Описание | Реализация |
|------------|----------|------------|
| **2.2** | Develop configuration standards | ✅ secure-manifests/ как стандарты |
| **2.2.4** | Limit administrative capabilities | ✅ Non-root, dropped capabilities |
| **3.4** | Render cardholder data unreadable | ✅ Изоляция через запрет hostPath |
| **10.2** | Implement automated audit trails | ✅ Интеграция с Task 6 (Audit Log) |

### 152-ФЗ (для Housing domain — биометрия)

| Статья | Требование | Реализация |
|--------|-----------|------------|
| **19** | Технические меры защиты ПДн | ✅ Non-root, изоляция, audit |
| **19** | Принцип минимальных привилегий | ✅ Dropped capabilities, non-root |
| **19** | Изоляция персональных данных | ✅ Запрет hostPath (нет доступа к данным других подов) |

### OWASP Container Security Top 10

| Риск | Описание | Реализация |
|------|----------|------------|
| **CS01** | Insecure container runtime config | ✅ PodSecurity restricted |
| **CS02** | Vulnerabilities in container images | ✅ Рекомендация: Image scanning (Trivy) |
| **CS03** | Insecure network communication | ✅ Интеграция с Task 5 (Network Policies) |
| **CS04** | Insufficient access controls | ✅ Интеграция с Task 4 (RBAC) |

---

## 🏢 PropDevelopment контекст

### Проблемы из аудита

Из исходного аудита PropDevelopment:

> **Проблема 1:** "Нарушен контроль данных"
> - **Риск:** Клиенты видят данные других клиентов
> - **Причина:** Возможно использование hostPath с доступом к shared storage
> - **Решение:** ✅ Запрет hostPath через Gatekeeper

> **Проблема 2:** "API партнёров без единых политик"
> - **Риск:** Небезопасные интеграции
> - **Решение:** ✅ Все интеграции должны соответствовать secure-manifests/

> **Проблема 3:** "Единственный специалист по ИБ"
> - **Риск:** Нет времени на ручную проверку всех подов
> - **Решение:** ✅ Автоматическая проверка через admission control

### Применение по доменам

#### Finance Domain (PCI DSS)
```yaml
# Строгие требования для payment-api
spec:
  securityContext:
    runAsNonRoot: true
    runAsUser: 2000  # Finance domain: 2000-2999
    fsGroup: 2000
    seccompProfile:
      type: RuntimeDefault

  containers:
  - name: payment-api
    securityContext:
      runAsNonRoot: true
      runAsUser: 2000
      allowPrivilegeEscalation: false
      readOnlyRootFilesystem: true
      capabilities:
        drop: ["ALL"]
```

**Compliance:**
- ✅ PCI DSS 2.2.4: Ограничение administrative capabilities
- ✅ PCI DSS 3.4: Изоляция cardholder data

#### Housing Domain (152-ФЗ — биометрия)
```yaml
# Строгие требования для biometric-api
spec:
  securityContext:
    runAsNonRoot: true
    runAsUser: 3000  # Housing domain: 3000-3999
    fsGroup: 3000
    seccompProfile:
      type: RuntimeDefault

  containers:
  - name: biometric-api
    securityContext:
      runAsNonRoot: true
      runAsUser: 3000
      allowPrivilegeEscalation: false
      readOnlyRootFilesystem: true
      capabilities:
        drop: ["ALL"]
```

**Compliance:**
- ✅ 152-ФЗ Статья 19: Технические меры защиты ПДн
- ✅ 152-ФЗ: Изоляция биометрических данных

#### Sales Domain (CRM данные)
```yaml
# UID range: 4000-4999
runAsUser: 4000
```

#### Data Domain (BI/аналитика)
```yaml
# UID range: 5000-5999
runAsUser: 5000
```

### Интеграция с другими заданиями

#### Task 1: Data Classification
- **Secret data** → требует non-root, dropped capabilities
- **Confidential data** → требует readOnlyRootFilesystem

#### Task 4: RBAC
- RBAC ограничивает **КТО** может создавать поды
- PodSecurity/Gatekeeper ограничивает **КАКИЕ** поды можно создавать
- Defense in depth: двойная защита

#### Task 5: Network Policies
- Network Policies изолируют трафик
- Gatekeeper предотвращает `hostNetwork: true` (bypass Network Policies)

#### Task 6: Audit Log
- Audit log записывает все попытки создания
- Gatekeeper блокирует нарушения
- Полная трассировка: кто, что, когда, результат

---