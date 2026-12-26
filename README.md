# Расчёт стоимости заказа цветочных композиций

Небольшой HTTP-сервис на Java 17. Стоимость указана в целых рублях. Доставка стоит 500 рублей, от 10 000 рублей включительно она бесплатна. Данные не сохраняются, база и внешние сервисы не нужны.

## Проверка на компьютере

Нужны JDK 17, Maven 3.9, Python 3 и Docker Engine. Из корня репозитория запустить:

```bash
mvn -B clean verify com.github.spotbugs:spotbugs-maven-plugin:4.9.3.0:check
java -jar target/quote.jar
```

По умолчанию порт 8080, другой можно задать переменной PORT. В соседнем терминале:

```bash
curl 'http://127.0.0.1:8080/health'
curl 'http://127.0.0.1:8080/quote?count=3&price=2000'
python3 tests/e2e.py
```

Второй запрос вернёт `{"subtotal":6000,"delivery":500,"total":6500}`. Допустимы count от 1 до 100, price от 1 до 100000. При ошибке данных возвращается 400, для неизвестного пути 404, для других методов 405.

## Проверка контейнера

```bash
docker build -t flower-quote:test .
docker run -d --name test-quote -p 127.0.0.1:18080:8080 flower-quote:test
BASE_URL=http://127.0.0.1:18080 python3 tests/e2e.py
IMAGE=flower-quote:test bash tests/scan.sh
docker rm -f test-quote
```

При первом сканировании Trivy загружает базы и кеширует их в томе flower-scan-cache. Список прямых и транзитивных зависимостей лежит в reports/runtime.txt, состав в формате CycloneDX — в reports/bom.json. Результаты проверок — в reports/*.json. Скрипт останавливается при обнаружении секретов или исправимых проблем HIGH и CRITICAL в зависимостях. Отчёт по образу информационный. Модульные тесты находятся в src/test, протоколы — в target/surefire-reports. Сквозные тесты проверяют и связку HTTP, расчёта и сериализации JSON.

## GitHub Actions

Поместить содержимое каталога вместе с .github в корень отдельного репозитория. До первого push в main настроить production. Workflow можно запустить вручную. Публикация и развёртывание разрешены только из main. Для защиты окружения стоит ограничить production веткой main.

1. verify выполняет Maven, SpotBugs, сборку Docker, HTTP-тесты и сканирование. Артефакт checks сохраняет доступные отчёты даже при ошибке. Проверенный образ передаётся между заданиями в архиве tested-image.
2. publish загружает этот архив без повторной сборки и отправляет его в GHCR с тегом `v1-<commit>-<run_id>-<attempt>`. Полный адрес образа выводится в сводке. Для нового пакета нужен доступ репозитория к GitHub Packages на запись и чтение. Используется временный GITHUB_TOKEN.
3. deploy вызывает Ansible по SSH дважды. При ошибке запроса к API или ненулевом changed во втором запуске задание завершится с ошибкой. Параллельное развёртывание двух версий запрещено.

## Отдельный сервер

Нужна Linux-машина ARM64 с Docker Engine, Python 3, пакетом python3-requests, SSH на порту 22 и доступом к GHCR. Пользователь развёртывания должен иметь права на Docker. Порт 8080 на loopback должен быть свободен. Сборка и публикация идут на стандартных ARM64-машинах GitHub. Развёртывание выполняет отдельный одноразовый runner с метками self-hosted, linux, ARM64 и flower-deploy. Ему нужны Python 3.12 с venv, Git, доступ к GitHub и соединение по SSH с сервером. В проверенной конфигурации используются две разные виртуальные машины Ubuntu в частной сети Multipass. Не подключайте к runner домашний каталог и не давайте ему задачи из внешних pull request. Перед повторным развёртыванием зарегистрируйте новый одноразовый runner. Для окружения production задать GitHub Secrets:

| Имя | Значение |
|---|---|
| DEPLOY_HOST | DNS-имя или адрес сервера |
| DEPLOY_USER | Имя отдельной учётной записи для развёртывания |
| SSH_KEY | Закрытый ключ пользователя развёртывания, открытая часть уже установлена на сервере |
| KNOWN_HOSTS | Проверенная запись ключа сервера OpenSSH для DEPLOY_HOST |

Ключи и пароли в файлы репозитория не добавлять. Инвентарь deploy/hosts.yml читает адрес и пользователя из окружения. Playbook при отсутствии образа создаёт временный каталог авторизации, выполняет вход с паролем через stdin и удаляет каталог даже при ошибке. Контейнер запускается от UID 10001, привязка порта только к loopback. Проверку можно выполнить в SSH-сессии на сервере:

```bash
docker inspect flower-quote --format '{{.Config.Image}} {{.State.Status}}'
curl -i 'http://127.0.0.1:8080/quote?count=3&price=2000'
```

Для отката можно повторно запустить playbook с полным адресом предыдущего образа в IMAGE. Для ручного запуска нужны переменные DEPLOY_HOST, DEPLOY_USER, REGISTRY_USER, REGISTRY_TOKEN с доступом на чтение пакета и настроенный SSH с проверкой ключа сервера.

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install ansible-core==2.18.6
ansible-galaxy collection install -r deploy/requirements.yml
ansible-playbook -i deploy/hosts.yml deploy/site.yml
```
