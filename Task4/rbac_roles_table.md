---
up:
  - "[[Task4]]"
---
# Таблица ролей и полномочий для PropDevelopment Kubernetes

## Контекст

PropDevelopment использует доменную структуру с 4 доменами:
- **sales** - Группа сервисов для продаж
- **housing** - Группа сервисов ЖКУ для собственников
- **finance** - Финансовые системы
- **data** - Системы обработки данных (BI, аналитика)

Большинство бизнес-сервисов развёрнуты в Kubernetes кластере.

---

## Таблица ролей и полномочий

| Роль | Права роли | Группы пользователей |
| --- | --- | --- |
| **developer-sales** | Управление подами, деплоями, сервисами и конфигами в namespace `sales`: get, list, watch, create, delete, update, patch на resources: pods, deployments, services, configmaps | sales-developers (команды: витрина продаж, онлайн-тур, онлайн-сделка) — 12 человек |
| **developer-housing** | Управление подами, деплоями, сервисами и конфигами в namespace `housing`: get, list, watch, create, delete, update, patch на resources: pods, deployments, services, configmaps | housing-developers (команды: мобильное приложение, умный дом) — 9 человек |
| **developer-finance** | Управление подами, деплоями, сервисами и конфигами в namespace `finance`: get, list, watch, create, delete, update, patch на resources: pods, deployments, services, configmaps | finance-developers (команда финансового учёта) — 3 человека |
| **developer-data** | Управление подами, деплоями, сервисами и конфигами в namespace `data`: get, list, watch, create, delete, update, patch на resources: pods, deployments, services, configmaps | data-developers (команда BI и аналитики) — 3 человека |
| **devops-engineer** | Полное управление рабочими нагрузками во всех namespaces: get, list, watch, create, delete, update, patch на resources: pods, deployments, services, replicasets, daemonsets, statefulsets, jobs, cronjobs (ClusterRole) | devops-team (DevOps инженеры) — 5 человек |
| **read-only-viewer** | Только чтение состояния кластера во всех namespaces: get, list, watch на resources: pods, deployments, services, nodes, namespaces (ClusterRole) | support-team (техническая поддержка) — 8 человек |
| **logs-reader** | Чтение логов подов во всех namespaces: get, list, watch на resources: pods, pods/log (ClusterRole) | support-team, monitoring-team (поддержка и мониторинг) — 10 человек |
| **secret-manager-finance** | Управление секретами в namespace `finance`: get, list, create, update, delete на resources: secrets | security-team (специалист по ИБ для финансовых данных, PCI DSS) — 1 человек |
| **secret-manager-housing** | Управление секретами в namespace `housing`: get, list, create, update, delete на resources: secrets | security-team (специалист по ИБ для биометрических данных, 152-ФЗ) — 1 человек |
| **secret-reader** | Чтение секретов в своём namespace: get, list на resources: secrets | application-services (ServiceAccounts приложений) — используется приложениями |
| **network-admin** | Управление сетевой безопасностью во всех namespaces: get, list, create, update, delete, patch на resources: networkpolicies, ingresses (ClusterRole) | network-admins (сетевые администраторы) — 2 человека |
| **pv-admin** | Управление хранилищами на уровне кластера: get, list, create, delete, update, patch на resources: persistentvolumes, persistentvolumeclaims, storageclasses (ClusterRole) | storage-admins (администраторы хранилищ) — 2 человека |
| **namespace-admin** | Полное управление всеми ресурсами в своём namespace: `*` (all verbs) на `*` (all resources) | domain-leads (лиды доменов: sales, housing, finance, data) — 4 человека |
| **cluster-admin** | Полное управление всем кластером: `*` (all verbs) на `*` (all resources) cluster-wide (ClusterRole) | platform-admins (CTO, главный архитектор, senior DevOps) — 3 человека |
| **monitoring-reader** | Чтение метрик и состояния для систем мониторинга во всех namespaces: get, list, watch на resources: pods, nodes, services, endpoints, namespaces (ClusterRole) | prometheus, grafana (ServiceAccounts систем мониторинга) — используется системами |
| **cicd-deployer** | Деплой приложений через CI/CD в namespaces sales, housing, finance, data: get, list, create, update, patch, delete на resources: pods, deployments, replicasets, services | ci-cd-system (GitLab CI Runner, Jenkins Agent, ArgoCD) — используется CI/CD |

---

## Принципы разграничения доступа

### 1. Принцип минимальных привилегий
- Каждая роль имеет только необходимые полномочия
- Разработчики не имеют доступа к секретам production
- DevOps не имеют прямого доступа к БД (только через kubectl exec при необходимости)

### 2. Изоляция по доменам
- Разработчики работают только в своих namespace
- Данные разных доменов изолированы
- Network Policies дополнительно изолируют трафик

### 3. Разделение обязанностей (Separation of Duties)
- Разработчики пишут код, DevOps деплоят в production
- Security team управляет секретами, но не деплоит приложения
- Никто не имеет полного доступа ко всему (кроме platform-admins)

### 4. Соответствие требованиям
- **152-ФЗ**: Доступ к биометрии (housing namespace) строго ограничен
- **PCI DSS**: Доступ к finance namespace максимально ограничен
- **Audit Log**: Все действия с секретами логируются

---

## Итоги

- **16 ролей** определено для разных групп пользователей
- **60+ человек** распределены по ролям с принципом минимальных привилегий
- **4 namespace** для изоляции доменов (sales, housing, finance, data)
- **Соответствие** 152-ФЗ и PCI DSS через ограничение доступа к критичным данным
