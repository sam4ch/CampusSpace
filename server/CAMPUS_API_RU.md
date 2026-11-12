# L5, задание 2 — сущности CampusSpace

Реализовано 12.11.2026. Backend работает на Dart + Shelf + SQLite.
На этапе задания 2 Flutter ещё использовал mock L4. В задании 3 подключены
вход и JWT (см. `../L5_AUTH_GUIDE.md`). Данные помещений, заявок и избранного
во Flutter пока демонстрационные; следующий этап — HTTP-репозитории.

## Модель и правила

| Сущность | Поля |
|---|---|
| Room | id, name, building, floor, type, capacity, equipment[], description, opensAt, closesAt, createdAt |
| Booking | id, user_id, roomId, date, startTime, endTime, participants, purpose, status, createdAt |
| Favorite | user_id + room_id (составной первичный ключ), createdAt |
| AdminUser | user_id; назначается локальной командой оператора |

Все ID выдаёт сервер, это целые числа. `user_id` берётся из JWT, поле из
тела запроса не используется. В ответах бронирования чужие персональные
данные отсутствуют. `Room.isFavorite` вычисляется для текущего пользователя.

Каталог общий. Все авторизованные пользователи читают помещения;
только администратор создаёт, редактирует и удаляет их. Регистрация не может
назначить роль, даже если передать `role=admin` в JSON.

Заявки и избранное принадлежат пользователю. Чужая заявка через обычные
GET/PUT/DELETE отвечает 404, как отсутствующая. Администратор смотрит общую
очередь через отдельный `/admin/bookings` и меняет статус через отдельный маршрут.

Бронирование начинается в будущем, помещается в часы работы, число участников
от 1 до вместимости, цель непустая. Дата — реальная `YYYY-MM-DD`, время — `HH:mm`.
Интервал `[startTime, endTime)` не пересекается с pending/approved любого
пользователя. Соседние интервалы, например 10:00–11:00 и 11:00–12:00, разрешены.
Проверка и запись выполняются в одной SQLite-транзакции `BEGIN IMMEDIATE`.

Время заявки — местное время кампуса. Для этой локальной лабораторной сервер
должен работать в часовом поясе Кишинёва; UTC используется только в createdAt.
На Windows проверьте «Параметры → Время и язык → Дата и время → Кишинёв».
Дата и часы из API преобразуются в существующие строки интерфейса на этапе
HTTP-репозиториев; UI-модели L4 в этом задании не менялись.

Статусы:

- Создание: `pending` — «Ожидает».
- Пользователь редактирует поля только у pending; отменяет pending/approved.
- Администратор: pending → approved/rejected/cancelled;
  approved → completed/cancelled. Завершение разрешено после конца интервала.
- cancelled/rejected/completed не возвращаются в активное состояние.
- Активную заявку сначала отменяют, затем удаляют; повторное удаление — 404.
- Помещение с историей заявок удалить нельзя. Изменения часов/вместимости,
  нарушающие активную заявку, тоже отклоняются. Удаление свободного от истории
  помещения автоматически убирает связанные записи избранного.

## Маршруты

Везде нужен `Authorization: Bearer <token>`.

| Метод | Путь | Назначение |
|---|---|---|
| GET / POST | /rooms | Общий каталог / создать помещение (admin) |
| GET / PUT / DELETE | /rooms/{id} | Карточка / заменить поля / удалить (запись только admin) |
| GET | /rooms/{id}/availability?date=YYYY-MM-DD | Занятые интервалы без владельцев и целей заявок |
| GET / POST | /bookings | Мои заявки / создать |
| GET / PUT / DELETE | /bookings/{id} | Моя заявка / изменить или отменить / удалить |
| GET | /admin/bookings | Все заявки, только admin |
| PUT | /bookings/{id}/status | Решение администратора |
| GET | /favorites | Мои избранные помещения |
| PUT / DELETE | /favorites/{roomId} | Добавить без дублей / убрать из избранного |

Списки принимают `page=1`, `limit=20` (1–100), `search=` и возвращают
`{items, page, limit, total}`. `total` считается до ограничения страницы.
Помещения и избранное идут по id вверх, заявки — вниз. Поиск помещений
по name/building/type, заявок — по purpose/названию комнаты. Это поиск
подстроки на сервере: `%` и `_` считаются буквальными символами. SQLite LIKE
не различает регистр ASCII, но различает регистр кириллицы. Поиск заметок
оставлен в исходном виде шаблона.

Коды ошибок: 400 VALIDATION_ERROR; 401 UNAUTHORIZED; 403 FORBIDDEN;
404 NOT_FOUND; 409 BOOKING_CONFLICT / INVALID_STATUS / ROOM_IN_USE /
BOOKING_ACTIVE. Формат всегда `{"error":{"code":"...","message":"..."}}`.
Подробные JSON-схемы и ответы находятся в `../openapi.yaml`.

## Запуск и демонстрационные помещения

Первый терминал PowerShell:

```powershell
cd C:\Users\SamirPula\campus_space\server
# Если зависимости ещё не получены: dart pub get
$env:PATH = "$PWD\.local;$env:PATH"
dart tool/seed.dart
.\start.ps1
```

На чистой базе seed создаёт 24 демонстрационных помещения. Повторный запуск
не дублирует и не перезаписывает их. Названия первых восьми знакомы по L4,
но это отдельный серверный набор, часы 08:00–20:00, не расписание университета.
Seed не создаёт пользователей, избранное и заявки. Не удаляйте app.db ради
новых таблиц: они добавляются при запуске без удаления прежних пользователей/notes.

Если SQLite DLL не находится, используйте варианты из SETUP_RU.md.
Переменные `DB_PATH` и `UPLOAD_DIR` позволяют выбрать отдельные данные сервера;
без них используются `server/app.db` и `server/uploads` при запуске start.ps1.

## Проверка через PowerShell вместо Swagger

Второй терминал. Учебные пароли ниже — только примеры для локального стенда.
Не используйте пароль от реальной университетской почты.

```powershell
cd C:\Users\SamirPula\campus_space\server
$env:PATH = "$PWD\.local;$env:PATH"
$api = 'http://localhost:8080'

function Send-Json($method, $path, $body, $token) {
    $options = @{Method=$method; Uri="$api$path"}
    if ($token) { $options.Headers = @{Authorization="Bearer $token"} }
    if ($null -ne $body) {
        $options.ContentType = 'application/json; charset=utf-8'
        $options.Body = [Text.Encoding]::UTF8.GetBytes(($body | ConvertTo-Json -Depth 6))
    }
    Invoke-RestMethod @options
}

$student = Send-Json POST '/auth/register' @{
    email='student.l5@utm.md'; password='Campus-123'; name='Samir'
} $null
$manager = Send-Json POST '/auth/register' @{
    email='manager.l5@utm.md'; password='Manager-123'; name='Manager'
} $null
dart tool/grant_admin.dart manager.l5@utm.md
```

При повторной демонстрации аккаунты уже существуют (EMAIL_TAKEN).
Вместо двух register используйте login; повторное назначение admin безопасно:

```powershell
$student = Send-Json POST '/auth/login' @{
    email='student.l5@utm.md'; password='Campus-123'
} $null
$manager = Send-Json POST '/auth/login' @{
    email='manager.l5@utm.md'; password='Manager-123'
} $null
```

Создание своей тестовой комнаты гарантирует, что чужие демонстрации не заняли
интервал заранее. Переменные id берутся из ответа, номера не зашиты:

```powershell
$roomData = @{
    name='Аудитория для защиты L5'; building='Корпус 3'; floor=3
    type='Учебная аудитория'; capacity=30; equipment=@('Проектор', 'Wi-Fi')
    description='Проверка серверной части CampusSpace'
    opensAt='08:00'; closesAt='20:00'
}
$room = Send-Json POST '/rooms' $roomData $manager.token
$roomId = $room.id
$room | Format-List

Send-Json GET '/rooms?page=1&limit=20' $null $student.token
Send-Json GET '/rooms?page=2&limit=20' $null $student.token
$search = [Uri]::EscapeDataString('защиты L5')
Send-Json GET "/rooms?search=$search" $null $student.token

$roomData.description = 'Описание обновлено через PUT'
Send-Json PUT "/rooms/$roomId" $roomData $manager.token

Send-Json PUT "/favorites/$roomId" $null $student.token
Send-Json GET '/favorites' $null $student.token

$draft = @{
    roomId=$roomId; date=(Get-Date).AddDays(1).ToString('yyyy-MM-dd')
    startTime='10:00'; endTime='11:00'; participants=12
    purpose='Защита проекта PAM L5'
}
$booking = Send-Json POST '/bookings' $draft $student.token
$bookingId = $booking.id
$booking | Format-List

# Изменение pending-заявки и серверный поиск
$draft.purpose = 'Подготовка и защита проекта PAM L5'
Send-Json PUT "/bookings/$bookingId" $draft $student.token
$search = [Uri]::EscapeDataString('защита')
Send-Json GET "/bookings?search=$search" $null $student.token

# Другая сторона: администратор подтверждает
Send-Json GET '/admin/bookings' $null $manager.token
Send-Json PUT "/bookings/$bookingId/status" @{status='approved'} $manager.token
Send-Json GET "/bookings/$bookingId" $null $student.token
Send-Json GET "/rooms/$roomId/availability?date=$($draft.date)" $null $student.token
```

Для демонстрации ошибки повторите `Send-Json POST '/bookings' $draft $student.token`:
ожидается 409 BOOKING_CONFLICT. Чтобы увидеть 400, скопируйте draft, задайте
participants=31 и отправьте POST. PowerShell покажет ошибку HTTP — для этих
двух отрицательных примеров это ожидаемое поведение. Исходную заявку не меняют.

Завершение сценария CRUD (DELETE возвращает 204 без JSON):

```powershell
Send-Json PUT "/bookings/$bookingId" @{status='cancelled'} $student.token
Send-Json DELETE "/bookings/$bookingId" $null $student.token
Send-Json DELETE "/favorites/$roomId" $null $student.token
Send-Json DELETE "/rooms/$roomId" $null $manager.token
```

## Какие скриншоты сохранить для будущего отчёта L5

На этом этапе снимаем терминал, а не mock-экраны Flutter. JWT и пароли
в кадр не включайте; `$student.token`/`$manager.token` отдельно не печатайте.

1. **Каталог и страницы:** ответы GET /rooms с page=1 и page=2,
   limit=20, одинаковым total, разными items. После seed и создания своей
   комнаты на чистом стенде total=25, размеры страниц 20 и 5.
2. **Поиск и обновление:** результат поиска «защиты L5» с одной комнатой;
   в карточке description=`Описание обновлено через PUT`.
3. **Бронирование:** один и тот же id, сначала status=pending,
   затем approved после решения admin; roomId своей комнаты, завтра,
   10:00–11:00, participants=12.
4. **Ошибки:** 409 BOOKING_CONFLICT при повторе интервала и
   400 VALIDATION_ERROR при participants=31 для capacity=30.
5. **Избранное:** GET /favorites с созданной комнатой и isFavorite=true.
6. **Тесты:** последняя строка 30/30 CampusSpace, base API 37/37.

Если база использовалась раньше, total и ID могут быть другими — это нормально.
Отчёт L5 будет оформлен после подключения Flutter и выполнения следующих заданий.

## Автоматические проверки

```powershell
cd C:\Users\SamirPula\campus_space\server
dart analyze .
dart tool/campus_test.dart
```

Тест сам запускает сервер на свободном порту, создаёт отдельную базу в
`.local/campus-test-.../`, выдаёт admin только тестовому аккаунту, перезапускает
сервер и останавливает его в конце. Основной app.db не затрагивается.
Дополнительных Dart-пакетов не требуется. SQLite DLL берётся из .local или PATH.

Результат: **30/30 сценариев CampusSpace**, включая **37/37 проверок базового API**
внутри последнего сценария; оба набора самостоятельные, не официальный conformance
преподавателя. JSON-результаты: `../conformance/results-campus.json` и
`../conformance/results-base-after-campus.json`. OpenAPI 1.1.0 проверен валидатором.

Анализатор исходников сообщил `No issues found!`, но при последнем запуске
в среде автоматизации Dart завершился с кодом `-1073741816`, как и на
подготовительном этапе. Это не успешное завершение инструмента: повторите
`dart analyze .` в обычном терминале. Интеграционные тесты завершились с кодом 0.
