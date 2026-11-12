# Сервер PAM — этап запуска шаблона L5

Источник: `PAM - BackEnd (project example)-20261110.zip`, вложение `dart.zip`.
Выбран эталонный порт Dart + Shelf с SQLite. Исходные `bin/server.dart`
и `lib/*.dart` были импортированы без изменений; затем в `lib/files.dart`
исправлена обработка асинхронной ошибки multipart, выявленная собственными тестами.
Служебные файлы macOS и чужой
`.dart_tool` не переносились; зависимости получены заново для этого компьютера.

## Запуск на Windows

```powershell
cd C:\Users\SamirPula\campus_space\server
dart pub get
.\start.ps1
```

Терминал оставить открытым. Остановка — Ctrl+C. По умолчанию порт 8080;
можно использовать `./start.ps1 -Port 8081`. Данные находятся в `app.db`,
файлы в `uploads/`; они исключены из Git.

Для sqlite3 2.x на Windows нужна библиотека `sqlite3.dll` той же архитектуры,
что и Dart. На этом компьютере x64 DLL уже помещена в `server/.local/`
из установленной среды Python (каталог DLLs). Это локальная зависимость,
она не включается в Git. `start.ps1` временно добавляет этот каталог в PATH.
На другом компьютере нужно установить подходящую sqlite3.dll из официального
дистрибутива SQLite или указать каталог существующей библиотеки:

```powershell
.\start.ps1 -SqliteDirectory C:\tools\sqlite
```

Если SQLite уже доступна через PATH, достаточно `dart run bin/server.dart`.
В среде автоматической проверки использован прямой запуск
`dart bin/server.dart` с установленным SDK и временным каталогом рабочего задания.

## Проверки

Второй терминал:

```powershell
cd C:\Users\SamirPula\campus_space\server
curl.exe -i http://localhost:8080/health
curl.exe -i http://localhost:8080/notes
dart tool/smoke_test.dart
```

Ожидается: `/health` — 200 и `{"status":"ok"}`, `/notes` без JWT — 401.
Дополнительный smoke-тест прошёл **25 проверок** 11.11.2026: auth, ошибки,
CRUD, ID сервера, поиск на кириллице, пагинация, изоляция пользователей.
Он создаёт двух тестовых пользователей с уникальными email и удаляет созданную
заметку. Тестовые пользователи остаются в локальной базе.

**Это не набор соответствия курса.** В исходном архиве нет общих `openapi.yaml`
и `conformance/`. По согласованному решению они созданы самостоятельно в корне
репозитория. Новый набор прошёл **37/37 собственных проверок**; происхождение
и запуск описаны в [../conformance/README.md](../conformance/README.md).
После расширения сервера его нужно выполнить повторно.

## Доступные маршруты

| Метод | Путь | Назначение |
|---|---|---|
| GET | /health | Проверка запуска |
| POST | /auth/register | Регистрация: email, password, name |
| POST | /auth/login | Вход: email, password |
| GET | /me | Текущий пользователь, JWT |
| GET/POST | /notes | Список и создание, JWT |
| GET/PUT/DELETE | /notes/{id} | Операции с заметкой, JWT |
| POST | /files | Загрузка multipart, JWT |
| GET | /files/{id} | Получение файла |

Запросы списка поддерживают `page`, `limit`, `search`. Регистрация возвращает
JWT; защищённые маршруты принимают `Authorization: Bearer <token>`.
Upload/download не входят в старые 25 smoke-проверок, но проверяются новым набором conformance.

Добавлены помещения, бронирования и избранное. Маршруты, запуск seed,
назначение администратора и команды проверки — в [CAMPUS_API_RU.md](CAMPUS_API_RU.md).
Проверено: 30/30 сценариев CampusSpace и повторно 37/37 базового API.
Вход Flutter уже работает с JWT: см. [../L5_AUTH_GUIDE.md](../L5_AUTH_GUIDE.md).
Помещения и заявки во Flutter пока используют mock L4; далее — HTTP-репозитории.
