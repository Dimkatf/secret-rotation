# Автоматическая ротация секретов

## Что это
DevOps-проект: автоматическая ротация секретов (паролей/токенов) с проверкой,
что сервисы-потребители реально подхватили новое значение, и автоматическим
откатом при сбое.

## Архитектура

Git (GitHub)
   -> push / Jenkinsfile
Jenkins (Pipeline Job secret-rotation)
   -> вызывает rotate.sh
rotate.sh -> secrets/db_password (файл секрета)
   -> app-api (Docker-контейнер, метка secrets=db_password)
   -> проверка /whoami: версия секрета = sha256[:8]

Компоненты:
- secrets/db_password — текущий секрет, secrets/db_password.prev — предыдущий (для отката).
- app-api — Python HTTP-сервис: /health -> 200, /whoami -> {"secret_version": "..."}.
  Читает секрет при старте (как реальное приложение).
- rotator/rotate.sh — оркестратор: rotate, rollback, status.
- Jenkinsfile — Pipeline с параметрами ACTION, SECRET_NAME, DRY_RUN.
- Docker-метка secrets=db_password — по ней ротатор находит потребителей.

## Как работает ротация
1. rotate.sh rotate db_password:
   - сохраняет текущий секрет в db_password.prev;
   - генерирует новый (openssl rand -hex 16);
   - находит контейнеры с меткой secrets=db_password;
   - пересоздаёт их (docker compose up -d --force-recreate app-api);
   - ждёт /health = 200;
   - сверяет /whoami с новой версией секрета;
   - при несовпадении — откатывает секрет к .prev, пересоздаёт контейнер обратно,
     пишет ошибку в logs/rotations.log, завершается с кодом 1.

## Запуск
docker compose up -d --build
curl -s http://127.0.0.1:18082/health
curl -s http://127.0.0.1:18082/whoami
./rotator/rotate.sh status
./rotator/rotate.sh rotate db_password
./rotator/rotate.sh rollback db_password

## Jenkins
Job secret-rotation (Pipeline from SCM, https://github.com/Dimkatf/secret-rotation.git,
ветка */main, Jenkinsfile). Параметры: ACTION (status/rotate/rollback),
SECRET_NAME (db_password), DRY_RUN (false).

## Контрольные сценарии
А. Штатная ротация: Jenkins ACTION=rotate -> SUCCESS, /whoami = новая версия.
Б. Негативный: в app.py читать .prev, ACTION=rotate -> FAILURE, откат секрета,
   file = app = старая версия.
В. Повторный запуск после исправления: вернуть app.py, ACTION=rotate -> SUCCESS,
   версия сменилась.
Г. Идемпотентность: дважды ACTION=status -> версии не меняются, контейнер не пересоздаётся.
Д. Ручной откат: ACTION=rollback -> версия возвращается к .prev, SUCCESS.

## Почему выбраны инструменты
- Docker — изоляция сервиса-потребителя, метки для обнаружения, пересоздание контейнера.
- Bash — оркестрация ротации; логика читается построчно.
- Jenkins — привычный Pipeline со стадиями и параметрами; тонкая обёртка над rotate.sh.
- Git/GitHub — хранение кода автоматизации и Jenkinsfile.

Тяжёлые Nexus/SonarQube не использовались: задание разрешает лёгкие решения
при ограниченных ресурсах (4–6 ГБ ОЗУ).
