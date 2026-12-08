# StockControl — Умная система складского учёта

Кроссплатформенное приложение (Android, Web, Windows) на единой кодовой базе **Flutter + Dart** с облачным бэкендом **Supabase** (PostgreSQL, Auth, Storage, Realtime, RLS, RPC).

## Роли пользователей
- **Руководитель (`manager`)**: аналитический дашборд из БД, закупочные цены, доступ сотрудников к складам, подтверждение инвентаризаций.
- **Кладовщик (`storekeeper`)**: сканер штрихкодов (камера + ручной ввод), приёмка с фото накладной в Storage, выдача, списание, возврат, перемещение, выдача по заявкам и пересчёт остатков.
- **Снабженец (`buyer`)**: рекомендации по закупке (средний расход за 30 дней без учёта перемещений), поставщики, заказы поставщикам (5 статусов), приёмка поставок.
- **Сотрудник (`employee`)**: создание заявок на материалы, отслеживание статусов и собственной истории без доступа к закупочным ценам.

## Быстрый старт

### 1. Развёртывание базы данных в Supabase
1. Создайте проект в [Supabase](https://supabase.com).
2. В **SQL Editor** выполните по очереди:
   - `supabase/migrations/202612090001_initial_schema.sql`
   - `supabase/migrations/202612090002_rls_and_rpc.sql`
3. Создайте 12 тестовых аккаунтов через локальный скрипт (не коммитьте `service_role` и пароли!):
   ```bash
   python scripts/create_test_users.py
   ```
4. В **SQL Editor** выполните `supabase/seed.sql` (загрузит 3 склада, 8 категорий, 100 товаров, 180 остатков, 12 поставщиков, 520 движений, 25 закупок, 6 инвентаризаций, 30 заявок).
5. Загрузите 30 изображений товаров в Storage:
   ```bash
   python scripts/upload_product_images.py
   ```

### 2. Запуск Flutter-приложения
В корне проекта выполните генерацию нативных раннеров под ваши платформы:
```bash
flutter create --platforms=android,web,windows .
flutter pub get
```
Запустите приложение (замените URL и anon-ключ на свои):
```bash
flutter run -d chrome --dart-define=SUPABASE_URL=https://YOUR_REF.supabase.co --dart-define=SUPABASE_ANON_KEY=YOUR_ANON_KEY
flutter run -d windows --dart-define=SUPABASE_URL=https://YOUR_REF.supabase.co --dart-define=SUPABASE_ANON_KEY=YOUR_ANON_KEY
flutter run -d android --dart-define=SUPABASE_URL=https://YOUR_REF.supabase.co --dart-define=SUPABASE_ANON_KEY=YOUR_ANON_KEY
```

### 3. Тестирование и сборка Web
```bash
flutter analyze
flutter test
flutter build web --release --base-href "/YOUR_REPO_NAME/" --dart-define=SUPABASE_URL=https://YOUR_REF.supabase.co --dart-define=SUPABASE_ANON_KEY=YOUR_ANON_KEY
```

### 4. Web-версия
- Ссылка на опубликованную Web-версию: `<добавьте ссылку после публикации на GitHub Pages или Vercel>`
- Скриншоты: `<добавьте скриншоты в папку docs/screenshots/ перед защитой>`
