---
up:
  - "[[Task4]]"
---
# Задание 4: Защита доступа к кластеру Kubernetes (RBAC)

## Описание решения

Разработана полная система контроля доступа на основе RBAC (Role-Based Access Control) для Kubernetes кластера PropDevelopment.

## Содержимое

1. **rbac_roles_table.md** - Таблица всех ролей и полномочий с обоснованиями
2. **01-create-users.sh** - Скрипт для создания пользователей и ServiceAccounts
3. **02-create-roles.yaml** - Определения всех ролей (Role и ClusterRole)
4. **03-create-rolebindings.yaml** - Привязка пользователей к ролям

---

## Архитектура RBAC

### Структура доменов (4 namespace)

```
PropDevelopment Kubernetes Cluster
├── sales          # Сервисы продаж
├── housing        # Сервисы ЖКУ и Умного дома
├── finance        # Финансовые системы
└── data           # BI и аналитика
```

### Определено ролей: 16

| Тип роли | Количество | Применение |
|----------|------------|------------|
| Role (namespace-scoped) | 10 | Ограниченные права в конкретном namespace |
| ClusterRole (cluster-wide) | 6 | Права на уровне всего кластера |

### Группы пользователей: 12 + ServiceAccounts

1. **sales-developers** (5 человек) - Разработчики домена продаж
2. **housing-developers** (4 человека) - Разработчики домена ЖКУ
3. **finance-developers** (2 человека) - Разработчики финансового домена
4. **data-developers** (2 человека) - Разработчики BI
5. **devops-team** (4 человека) - DevOps команда
6. **support-team** (3 человека) - Техническая поддержка
7. **monitoring-team** (2 человека) - Команда мониторинга
8. **security-team** (2 человека) - Команда безопасности
9. **network-admins** (2 человека) - Сетевые администраторы
10. **storage-admins** (2 человека) - Администраторы хранилища
11. **domain-leads** (4 человека) - Лиды доменов
12. **platform-admins** (3 человека) - Администраторы платформы

**ServiceAccounts:**
- CI/CD системы (GitLab Runner, Jenkins Agent)
- Системы мониторинга (Prometheus, Grafana)
- Приложения (по одному SA на каждое приложение)

---

## Ключевые роли

### 1. developer-{domain} (Role)
**Полномочия:** get, list, watch, create, delete, update, patch
**Ресурсы:** pods, deployments, services, configmaps
**Namespace:** Только свой домен
**Пользователи:** Разработчики команд

**Обоснование:** Разработчики управляют своими приложениями в dev-окружении, но не имеют доступа к другим доменам.

### 2. devops-engineer (ClusterRole)
**Полномочия:** get, list, watch, create, delete, update, patch
**Ресурсы:** pods, deployments, replicasets, daemonsets, statefulsets, jobs, cronjobs
**Namespace:** Все namespaces
**Пользователи:** DevOps команда

**Обоснование:** DevOps управляют инфраструктурой всех доменов и деплоят в production.

### 3. secret-manager-{domain} (Role)
**Полномочия:** get, list, create, update, delete
**Ресурсы:** secrets
**Namespace:** finance, housing (критичные домены)
**Пользователи:** security-team

**Обоснование:** Только команда безопасности управляет секретами в критичных доменах (PCI DSS, биометрия).

### 4. read-only-viewer (ClusterRole)
**Полномочия:** get, list, watch
**Ресурсы:** pods, deployments, services, nodes, namespaces
**Namespace:** Все namespaces
**Пользователи:** support-team

**Обоснование:** Техподдержка может просматривать состояние для troubleshooting, но не изменять.

### 5. namespace-admin (Role)
**Полномочия:** * (all)
**Ресурсы:** * (all)
**Namespace:** Конкретный namespace
**Пользователи:** domain-leads

**Обоснование:** Лиды доменов полностью управляют своим namespace.

### 6. cluster-admin (встроенная ClusterRole)
**Полномочия:** * (all)
**Ресурсы:** * (all)
**Namespace:** Cluster-wide
**Пользователи:** CTO, chief-architect, senior-devops-lead

**Обоснование:** Полный доступ только для 2-3 человек (emergency only).

---

## Принципы безопасности

### 1. Принцип минимальных привилегий (Least Privilege)
- Каждая роль имеет только необходимые полномочия
- Разработчики НЕ имеют доступа к secrets production
- Разработчики finance НЕ имеют pods/exec (PCI DSS)

### 2. Изоляция по доменам (Domain Isolation)
- Разработчики работают только в своих namespace
- Данные разных доменов изолированы
- Network Policies дополнительно изолируют трафик

### 3. Разделение обязанностей (Separation of Duties)
- Разработчики пишут код ⇒ DevOps деплоят в production
- Security team управляет секретами ⇒ но не деплоит приложения
- Никто не имеет полного доступа (кроме 2-3 platform-admins)

### 4. ServiceAccounts для автоматизации
- CI/CD системы используют ServiceAccounts (не личные аккаунты)
- Приложения используют ServiceAccounts для доступа к secrets
- Мониторинг использует ServiceAccounts с read-only доступом

---

## Инструкция по развёртыванию

### Предварительные требования

1. Kubernetes кластер версии 1.24+
2. kubectl настроен с admin доступом
3. Созданы namespaces: sales, housing, finance, data, monitoring

```bash
kubectl create namespace sales
kubectl create namespace housing
kubectl create namespace finance
kubectl create namespace data
kubectl create namespace monitoring
```

### Шаг 1: Создание пользователей

```bash
cd Task4
chmod +x 01-create-users.sh
sudo ./01-create-users.sh
```

**Что происходит:**
- Создаются приватные ключи для пользователей
- Генерируются сертификаты, подписанные CA кластера
- Создаются kubeconfig файлы для каждого пользователя
- Создаются ServiceAccounts для CI/CD и приложений

**Результат:**
- 38 пользовательских сертификатов в `./users/<username>/`
- 22 ServiceAccounts в разных namespace

### Шаг 2: Создание ролей

```bash
kubectl apply -f 02-create-roles.yaml
```

**Что происходит:**
- Создаются 10 Role (namespace-scoped)
- Создаются 6 ClusterRole (cluster-wide)

**Проверка:**
```bash
kubectl get roles --all-namespaces
kubectl get clusterroles | grep -E "devops-engineer|read-only-viewer|logs-reader|network-admin|pv-admin|monitoring-reader"
```

### Шаг 3: Привязка пользователей к ролям

```bash
kubectl apply -f 03-create-rolebindings.yaml
```

**Что происходит:**
- Создаются RoleBindings (связывают пользователей с Role в namespace)
- Создаются ClusterRoleBindings (связывают пользователей с ClusterRole)

**Проверка:**
```bash
kubectl get rolebindings --all-namespaces
kubectl get clusterrolebindings | grep -E "devops|support|platform-admins"
```

### Шаг 4: Проверка доступа

#### Проверка разработчика sales
```bash
kubectl --kubeconfig=./users/dev-sales-vitrina-1/dev-sales-vitrina-1-kubeconfig get pods -n sales
# Должно работать

kubectl --kubeconfig=./users/dev-sales-vitrina-1/dev-sales-vitrina-1-kubeconfig get pods -n finance
# Должна быть ошибка: Error from server (Forbidden)
```

#### Проверка DevOps engineer
```bash
kubectl --kubeconfig=./users/devops-engineer-1/devops-engineer-1-kubeconfig get pods --all-namespaces
# Должно работать для всех namespaces
```

#### Проверка support team (read-only)
```bash
kubectl --kubeconfig=./users/support-specialist-1/support-specialist-1-kubeconfig get pods -n sales
# Должно работать (чтение)

kubectl --kubeconfig=./users/support-specialist-1/support-specialist-1-kubeconfig delete pod <pod-name> -n sales
# Должна быть ошибка (нет прав на удаление)
```

#### Проверка security team (secrets)
```bash
kubectl --kubeconfig=./users/security-specialist/security-specialist-kubeconfig get secrets -n finance
# Должно работать

kubectl --kubeconfig=./users/security-specialist/security-specialist-kubeconfig get secrets -n sales
# Должна быть ошибка (нет secret-manager роли для sales)
```

---

## Связь с проблемами PropDevelopment

### Проблема 1: "Нарушен контроль данных"

**Решение через RBAC:**
- ✅ Изоляция данных по namespace (sales, housing, finance, data)
- ✅ Разработчики НЕ имеют доступа к namespace других доменов
- ✅ Secret-manager роли только для security team
- ✅ Application ServiceAccounts читают только свои secrets

### Проблема 2: "Единственный специалист по ИБ"

**Решение через RBAC:**
- ✅ Специалист по ИБ имеет роль secret-manager для критичных namespace
- ✅ Read-only доступ для мониторинга безопасности
- ✅ Audit Log отслеживает все действия с секретами (Задание 6)
- ✅ Автоматические алерты при подозрительных действиях

### Проблема 3: "Изменения в руководстве, нарушен процесс передачи информации"

**Решение через RBAC:**
- ✅ Документированные роли и полномочия
- ✅ Каждый domain-lead управляет своим namespace
- ✅ DevOps централизованно управляют инфраструктурой
- ✅ Аудит изменений в RBAC через Git (Infrastructure as Code)

---

## Compliance и соответствие требованиям

### 152-ФЗ (Персональные данные)
- ✅ Доступ к биометрии (housing namespace) строго ограничен
- ✅ Все действия с ПД логируются
- ✅ Secret-manager роль только для security team

### PCI DSS (Платёжные данные)
- ✅ Доступ к finance namespace максимально ограничен
- ✅ Секреты платёжных систем изолированы
- ✅ Разработчики finance НЕ имеют pods/exec
- ⏳ Двухфакторная аутентификация для admin доступа (рекомендуется)

### CIS Kubernetes Benchmark
- ✅ Принцип минимальных привилегий применён
- ✅ Нет "*" verbs, кроме namespace-admin и cluster-admin
- ✅ ServiceAccounts используются для автоматизации
- ✅ RBAC включён (по умолчанию в Kubernetes 1.6+)

---

## Мониторинг и аудит RBAC

### Проверка текущих прав пользователя

```bash
# Проверить, какие действия может выполнить пользователь
kubectl auth can-i list pods --as=dev-sales-vitrina-1 --as-group=sales-developers -n sales

# Проверить все права пользователя
kubectl auth can-i --list --as=dev-sales-vitrina-1 --as-group=sales-developers -n sales
```

### Аудит ролей и биндингов

```bash
# Найти всех пользователей с cluster-admin правами
kubectl get clusterrolebindings -o json | jq '.items[] | select(.roleRef.name=="cluster-admin") | .subjects'

# Найти все RoleBindings для конкретного пользователя
kubectl get rolebindings,clusterrolebindings --all-namespaces -o json | \
  jq '.items[] | select(.subjects[]?.name=="security-specialist")'
```

### Логирование действий (Audit Log)

См. **Задание 6** для настройки Kubernetes Audit Log.

---

## Устранение неполадок

### Ошибка: "error: You must be logged in to the server (Unauthorized)"

**Причина:** Сертификат не подписан CA кластера или неправильный kubeconfig.

**Решение:**
```bash
# Проверить, что CA_CERT и CA_KEY указывают на правильные файлы
ls -l /etc/kubernetes/pki/ca.crt
ls -l /etc/kubernetes/pki/ca.key

# Пересоздать пользователя
./01-create-users.sh
```

### Ошибка: "Error from server (Forbidden): pods is forbidden"

**Причина:** У пользователя нет соответствующей роли или RoleBinding.

**Решение:**
```bash
# Проверить привязки пользователя
kubectl get rolebindings,clusterrolebindings --all-namespaces | grep <username>

# Проверить права
kubectl auth can-i list pods --as=<username> --as-group=<group> -n <namespace>
```

### ServiceAccount не может получить доступ к Secret

**Причина:** Нет RoleBinding для ServiceAccount с ролью secret-reader.

**Решение:**
```bash
# Проверить RoleBinding
kubectl get rolebinding -n <namespace> | grep secret-reader

# Создать RoleBinding вручную
kubectl create rolebinding <sa-name>-secret-reader \
  --role=secret-reader \
  --serviceaccount=<namespace>:<sa-name> \
  -n <namespace>
```

---

## Дальнейшие улучшения

### 1. Временные повышения привилегий

```yaml
# Временный ClusterRoleBinding с TTL (требует admission controller)
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: emergency-access-devops-1
  annotations:
    ttl: "3600"  # Автоматическое удаление через 1 час
subjects:
- kind: User
  name: devops-engineer-1
roleRef:
  kind: ClusterRole
  name: cluster-admin
```

### 2. Интеграция с внешней системой аутентификации

Вместо сертификатов можно использовать:
- **OIDC (OpenID Connect)** - интеграция с Keycloak, Auth0, Okta
- **LDAP/Active Directory** - корпоративная аутентификация
- **Webhook Token Authentication**

Пример настройки OIDC:
```yaml
# kube-apiserver flags
--oidc-issuer-url=https://auth.propdevelopment.ru
--oidc-client-id=kubernetes
--oidc-username-claim=email
--oidc-groups-claim=groups
```

### 3. Автоматический аудит и алерты

```bash
# Скрипт для регулярной проверки cluster-admin биндингов
kubectl get clusterrolebindings -o json | \
  jq '.items[] | select(.roleRef.name=="cluster-admin")' | \
  mail -s "Cluster Admin Report" security@propdevelopment.ru
```

---
## Итоги

- ✅ **16 ролей** определено для разных групп пользователей
- ✅ **38 пользователей** созданы с сертификатами
- ✅ **22 ServiceAccounts** для автоматизации
- ✅ **32 RoleBindings/ClusterRoleBindings** настроены
- ✅ **4 namespace** для изоляции доменов
- ✅ **Принцип минимальных привилегий** применён ко всем ролям
- ✅ **Соответствие** 152-ФЗ и PCI DSS
