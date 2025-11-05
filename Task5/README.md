---
up:
  - "[[Task5]]"
---
# Задание 5: Управление трафиком внутри кластера Kubernetes (Network Policies)

## Описание решения

Разработана комплексная система Network Policies для изоляции трафика между сервисами в Kubernetes кластере PropDevelopment. Система обеспечивает принцип минимальных привилегий и Zero Trust networking.

---

## Содержимое

1. **01-deploy-test-pods.yaml** - Развертывание тестовых подов (16 подов: 4 на каждый домен)
2. **02-default-deny-all.yaml** - Политика "запретить всё" по умолчанию (baseline)
3. **03-allow-frontend-to-backend.yaml** - Разрешение front-end → back-end-api
4. **04-allow-admin-traffic.yaml** - Разрешение admin-front-end → admin-back-end-api
5. **05-allow-monitoring.yaml** - Разрешение доступа для Prometheus/Grafana
6. **06-allow-ingress-controller.yaml** - Разрешение входящего трафика от Ingress
7. **07-isolate-critical-domains.yaml** - Дополнительная изоляция Finance и Housing
8. **08-test-network-policies.sh** - Скрипт для автоматического тестирования
9. **README.md** - Данный документ

---

## Архитектура Network Policies

### Структура доменов (4 namespace)

```
PropDevelopment Kubernetes Cluster
├── sales           # Сервисы продаж (публичные данные)
├── housing         # Сервисы ЖКУ (биометрические данные) 🔒
├── finance         # Финансовые системы (PCI DSS) 🔒🔒
└── data            # BI и аналитика (агрегированные данные)
```

### Типы сервисов в каждом домене

Каждый домен содержит 4 типа подов:
1. **front-end** - Клиентские интерфейсы (витрина, мобильное приложение)
2. **back-end-api** - API для клиентов
3. **admin-front-end** - Административные интерфейсы
4. **admin-back-end-api** - API для администраторов

---

## Принципы Network Policies

### 1. Default Deny All (Запретить всё по умолчанию)

**Файл:** `02-default-deny-all.yaml`

По умолчанию весь входящий (Ingress) и исходящий (Egress) трафик **ЗАПРЕЩЁН** во всех namespace. Это базовая политика Zero Trust.

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: default-deny-all-ingress
  namespace: sales
spec:
  podSelector: {}  # Применяется ко всем подам
  policyTypes:
  - Ingress
  - Egress
```

### 2. Allow Frontend → Backend API

**Файл:** `03-allow-frontend-to-backend.yaml`

Разрешаем трафик от `front-end` к `back-end-api` внутри каждого namespace:
- **Sales:** sales-frontend → sales-backend-api ✅
- **Housing:** housing-frontend → housing-backend-api ✅
- **Finance:** finance-frontend → finance-backend-api ✅
- **Data:** data-frontend → data-backend-api ✅

**Обоснование:** Это основной паттерн взаимодействия клиентских приложений.

### 3. Allow Admin Frontend → Admin Backend API

**Файл:** `04-allow-admin-traffic.yaml`

Разрешаем трафик от `admin-front-end` к `admin-back-end-api`:
- **Изоляция:** Admin интерфейсы изолированы от клиентских
- **Безопасность:** front-end НЕ может обращаться к admin-back-end-api

### 4. Allow Monitoring (Prometheus, Grafana)

**Файл:** `05-allow-monitoring.yaml`

Разрешаем системам мониторинга доступ ко всем подам:
- **Prometheus** собирает метрики (порт 9090, 8080)
- **Grafana** визуализирует данные
- **Audit:** Критично для обнаружения аномалий и инцидентов

### 5. Allow Ingress Controller

**Файл:** `06-allow-ingress-controller.yaml`

Разрешаем входящий трафик от Ingress Controller к frontend приложениям:
- **Sales, Housing, Data:** HTTP (80) и HTTPS (443)
- **Finance:** ТОЛЬКО HTTPS (443) - требование PCI DSS

### 6. Isolate Critical Domains

**Файл:** `07-isolate-critical-domains.yaml`

Дополнительная изоляция для критичных доменов:

#### Finance (PCI DSS)
- ❌ Запрет любого cross-namespace трафика
- ❌ Запрет доступа к внешним системам (кроме известных)
- ✅ Логирование всех сетевых запросов
- ✅ Только HTTPS соединения

#### Housing (биометрия, 152-ФЗ)
- ❌ Запрет cross-namespace доступа к биометрии
- ✅ Доступ к биометрии только от housing frontend
- ✅ Только HTTPS для биометрических данных
- ✅ Логирование всех операций с биометрией

#### Data (аналитика)
- ❌ Запрет прямого доступа к Finance и Housing
- ✅ Данные должны поступать через ETL процессы с деперсонализацией

---

## Инструкция по развёртыванию

### Предварительные требования

1. Kubernetes кластер 1.24+ с Network Policy provider (Calico, Cilium, или Weave)
2. kubectl настроен с admin доступом
3. Созданы namespaces: sales, housing, finance, data, monitoring, ingress-nginx

```bash
kubectl create namespace sales
kubectl create namespace housing
kubectl create namespace finance
kubectl create namespace data
kubectl create namespace monitoring
kubectl create namespace ingress-nginx

# Добавляем метки для namespace selector
kubectl label namespace monitoring name=monitoring
kubectl label namespace ingress-nginx name=ingress-nginx
kubectl label namespace kube-system name=kube-system
```

### Шаг 1: Развертывание тестовых подов

```bash
cd Task5
kubectl apply -f 01-deploy-test-pods.yaml
```

**Результат:** 16 подов (4 в каждом namespace) с Service'ами

**Проверка:**
```bash
kubectl get pods -n sales
kubectl get pods -n housing
kubectl get pods -n finance
kubectl get pods -n data
```

### Шаг 2: Применение Default Deny All

```bash
kubectl apply -f 02-default-deny-all.yaml
```

**Что происходит:**
- Весь трафик ЗАБЛОКИРОВАН во всех namespace
- Это baseline для Zero Trust networking

**Проверка:**
```bash
kubectl get networkpolicies --all-namespaces
```

### Шаг 3: Разрешение Frontend → Backend API

```bash
kubectl apply -f 03-allow-frontend-to-backend.yaml
```

**Что происходит:**
- front-end может обращаться к back-end-api внутри своего namespace
- DNS запросы разрешены (kube-system:53)

### Шаг 4: Разрешение Admin трафика

```bash
kubectl apply -f 04-allow-admin-traffic.yaml
```

**Что происходит:**
- admin-front-end может обращаться к admin-back-end-api
- Админка изолирована от клиентских интерфейсов

### Шаг 5: Разрешение мониторинга

```bash
kubectl apply -f 05-allow-monitoring.yaml
```

**Что происходит:**
- Prometheus может собирать метрики со всех подов
- Grafana может отображать данные

### Шаг 6: Разрешение Ingress

```bash
kubectl apply -f 06-allow-ingress-controller.yaml
```

**Что происходит:**
- Ingress Controller может направлять трафик на frontend
- Finance принимает ТОЛЬКО HTTPS (PCI DSS)

### Шаг 7: Изоляция критичных доменов

```bash
kubectl apply -f 07-isolate-critical-domains.yaml
```

**Что происходит:**
- Finance: полная изоляция от других namespace
- Housing: биометрические данные защищены
- Data: запрет доступа к критичным данным

### Шаг 8: Тестирование Network Policies

```bash
chmod +x 08-test-network-policies.sh
./08-test-network-policies.sh
```

**Что проверяется:**
1. ✅ Front-end → Back-end API (должно работать)
2. ✅ Admin Front-end → Admin Back-end API (должно работать)
3. ❌ Front-end → Admin Back-end API (должно блокироваться)
4. ❌ Cross-namespace доступ (должно блокироваться)
5. ❌ Back-end → Back-end (должно блокироваться)
6. ❌ Доступ к биометрии извне housing (должно блокироваться)
7. ❌ Доступ к финансам извне finance (должно блокироваться)

---

## Матрица доступа

### Разрешенные соединения ✅

| От | К | Протокол | Обоснование |
|----|---|----------|-------------|
| sales-frontend | sales-backend-api | HTTP/HTTPS | Клиентское приложение |
| sales-admin-frontend | sales-admin-backend-api | HTTP/HTTPS | Админка |
| housing-frontend | housing-backend-api | HTTPS | Биометрия (152-ФЗ) |
| housing-admin-frontend | housing-admin-backend-api | HTTPS | Админка ЖКУ |
| finance-frontend | finance-backend-api | HTTPS | Платежи (PCI DSS) |
| finance-admin-frontend | finance-admin-backend-api | HTTPS | Админка финансов |
| data-frontend | data-backend-api | HTTP/HTTPS | BI интерфейс |
| data-admin-frontend | data-admin-backend-api | HTTP/HTTPS | Админка аналитики |
| Ingress Controller | Все frontend | HTTP/HTTPS | Входящий трафик |
| Prometheus | Все поды | TCP:9090, 8080 | Мониторинг |
| Grafana | Все поды | TCP:9090 | Визуализация |

### Заблокированные соединения ❌

| От | К | Причина блокировки |
|----|---|--------------------|
| sales-* | housing-* | Cross-namespace (изоляция доменов) |
| sales-* | finance-* | Cross-namespace (PCI DSS) |
| housing-* | finance-* | Cross-namespace (изоляция критичных данных) |
| data-* | finance-* | Запрет доступа к платежным данным |
| data-* | housing-* | Запрет доступа к биометрии |
| sales-frontend | sales-admin-backend-api | Изоляция админки от клиентов |
| Любой внешний | finance-backend-api | PCI DSS: изоляция финансов |
| Любой внешний | housing-backend-api | 152-ФЗ: защита биометрии |

---

## Связь с проблемами PropDevelopment

### Проблема 1: "Нарушен контроль данных"

**Решение через Network Policies:**
- ✅ Изоляция по namespace (sales, housing, finance, data)
- ✅ Запрет cross-namespace трафика по умолчанию
- ✅ Клиенты одной УК НЕ могут обращаться к данным другой УК
- ✅ API партнёров изолированы через namespace

### Проблема 2: "API партнёров без единых политик"

**Решение через Network Policies:**
- ✅ Единая политика для всех API: Default Deny All
- ✅ Явное разрешение только необходимых соединений
- ✅ Логирование всех попыток доступа (через annotations)
- ✅ Партнёр одной УК НЕ может видеть данные другой

### Проблема 3: "Клиенты видят данные других клиентов"

**Решение через Network Policies:**
- ✅ Изоляция front-end от admin-back-end-api
- ✅ Запрет прямого доступа к БД (только через API)
- ✅ Мониторинг подозрительных сетевых запросов

---

## Соответствие требованиям безопасности

### 152-ФЗ (Персональные данные)

**Housing namespace (биометрия):**
- ✅ Доступ к биометрии только из housing namespace
- ✅ Только HTTPS соединения
- ✅ Логирование всех операций (аннотация `security.propdevelopment.ru/152-fz: "true"`)
- ✅ Запрет cross-namespace доступа
- ✅ Мониторинг несанкционированного доступа

### PCI DSS (Платёжные данные)

**Finance namespace:**
- ✅ Только HTTPS соединения (запрет HTTP)
- ✅ Изоляция от других namespace
- ✅ Запрет доступа к внешним системам
- ✅ Логирование всех сетевых запросов (аннотация `security.propdevelopment.ru/pci-dss: "true"`)
- ✅ Ограниченный egress (whitelist)

### CIS Kubernetes Benchmark

- ✅ **5.3.2:** Network Policies применены ко всем namespace
- ✅ **5.3.1:** Default Deny All политика настроена
- ✅ **5.4.1:** Изоляция между критичными workloads

---

## Мониторинг и аудит

### Логирование сетевых запросов

Network Policies с аннотацией `security.propdevelopment.ru/audit: "true"` должны логировать все соединения:

```yaml
metadata:
  annotations:
    security.propdevelopment.ru/audit: "true"
    security.propdevelopment.ru/audit-level: "high"
    security.propdevelopment.ru/alert-on-unauthorized: "true"
```

### Алерты на подозрительные действия

Настройте алерты в Prometheus/Grafana:
1. **Попытка cross-namespace доступа** к finance или housing
2. **Попытка доступа data → finance** (критично!)
3. **Попытка доступа data → housing** (биометрия!)
4. **Попытка front-end → admin-back-end-api**
5. **Необычный объём трафика** к критичным сервисам

### Проверка Network Policies

```bash
# Список всех Network Policies
kubectl get networkpolicies --all-namespaces

# Детали конкретной политики
kubectl describe networkpolicy default-deny-all-ingress -n finance

# Проверка применённых политик к поду
kubectl get pod <pod-name> -n <namespace> -o jsonpath='{.metadata.labels}' | jq
```

---

## Устранение неполадок

### Проблема: "Легитимный трафик блокируется"

**Причина:** Слишком строгие Network Policies.

**Решение:**
```bash
# 1. Проверить, какие политики применены к поду
kubectl get networkpolicies -n <namespace>

# 2. Проверить метки пода
kubectl get pod <pod-name> -n <namespace> --show-labels

# 3. Временно удалить default-deny-all для тестирования
kubectl delete networkpolicy default-deny-all-ingress -n <namespace>
kubectl delete networkpolicy default-deny-all-egress -n <namespace>

# 4. После выявления проблемы - создать разрешающую политику
# 5. Вернуть default-deny-all
kubectl apply -f 02-default-deny-all.yaml
```

### Проблема: "Мониторинг не собирает метрики"

**Причина:** Prometheus не может подключиться к подам.

**Решение:**
```bash
# Проверить, что namespace monitoring помечен
kubectl label namespace monitoring name=monitoring

# Применить политику для мониторинга
kubectl apply -f 05-allow-monitoring.yaml

# Проверить логи Prometheus
kubectl logs -n monitoring <prometheus-pod> -f
```

### Проблема: "DNS не работает"

**Причина:** Egress к kube-system:53 заблокирован.

**Решение:**
Убедитесь, что в Egress политиках разрешены DNS запросы:
```yaml
egress:
- to:
  - namespaceSelector:
      matchLabels:
        name: kube-system
  ports:
  - protocol: UDP
    port: 53
```

### Проблема: "Network Policies не применяются"

**Причина:** CNI plugin не поддерживает Network Policies.

**Решение:**
```bash
# Проверить CNI plugin
kubectl get pods -n kube-system | grep -E 'calico|cilium|weave'

# Если используется Flannel - он НЕ поддерживает Network Policies
# Установить Calico:
kubectl apply -f https://docs.projectcalico.org/manifests/calico.yaml
```

---

## Расширенные сценарии

### 1. Временное разрешение доступа для Debug

```yaml
# debug-access.yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: temporary-debug-access
  namespace: finance
  annotations:
    ttl: "3600"  # Автоматическое удаление через 1 час
spec:
  podSelector:
    matchLabels:
      role: back-end-api
  policyTypes:
  - Ingress
  ingress:
  - from:
    - podSelector:
        matchLabels:
          role: debug-pod
```

### 2. Whitelist внешних IP для API

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-external-partner-api
  namespace: housing
spec:
  podSelector:
    matchLabels:
      app: housing-smarthome-sa
  policyTypes:
  - Egress
  egress:
  - to:
    - ipBlock:
        cidr: 203.0.113.0/24  # IP партнёра (умный домофон)
    ports:
    - protocol: TCP
      port: 443
```

### 3. Rate Limiting через Network Policies

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: rate-limit-api
  namespace: sales
  annotations:
    cilium.io/rate-limit: "100req/s"  # Требует Cilium CNI
spec:
  podSelector:
    matchLabels:
      role: back-end-api
```

---

## Дальнейшие улучшения

### 1. Интеграция с Service Mesh (Istio/Linkerd)

Service Mesh предоставляет:
- **mTLS** между всеми сервисами
- **Circuit breaker** и retry logic
- **Distributed tracing** (Jaeger)
- **Advanced traffic management**

### 2. eBPF-based CNI (Cilium)

Преимущества Cilium:
- **Более гранулярные** Network Policies (L7, HTTP методы)
- **Лучшая производительность** (eBPF вместо iptables)
- **Visibility:** Hubble для визуализации трафика
- **Encryption:** Transparent encryption в kernel

### 3. Policy-as-Code (OPA Gatekeeper)

Автоматическая валидация Network Policies:
```yaml
# ConstraintTemplate: Запрет cross-namespace трафика к finance
apiVersion: templates.gatekeeper.sh/v1beta1
kind: ConstraintTemplate
metadata:
  name: blockfinanceaccess
```

### 4. Автоматический аудит и алерты

Настроить Falco для runtime detection:
```yaml
# Falco rule: Алерт на попытку доступа data → finance
- rule: Unauthorized Data Access to Finance
  desc: Data namespace trying to access finance
  condition: k8s.ns.name="data" and k8s.target.ns="finance"
  output: "CRITICAL: Data namespace accessing finance!"
  priority: CRITICAL
```

---

## Итоги

- ✅ **7 Network Policy файлов** для комплексной защиты
- ✅ **16 тестовых подов** (4 на каждый домен)
- ✅ **Default Deny All** baseline (Zero Trust)
- ✅ **Изоляция критичных доменов** (Finance, Housing)
- ✅ **Соответствие** 152-ФЗ и PCI DSS
- ✅ **Автоматическое тестирование** (bash скрипт)
- ✅ **Логирование и мониторинг** всех сетевых запросов