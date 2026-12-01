# Forma — щоденник харчування й тренувань з ШІ-помічником

Застосунок для iPhone (iOS 17+), SwiftUI. Дані зберігаються лише на телефоні.

## Що вміє

**Харчування**
- Щоденник за днями: сніданок, обід, вечеря, перекуси; кільце калорій і смуги БЖВ.
- Норма КБЖУ за формулою Міффліна — Сан-Жеора (стать, вік, зріст, вага, активність, мета) або власні цифри.
- Пошук продуктів: вбудована база (~110 поширених продуктів і страв), «Мої продукти», нещодавні, інтернет-база Open Food Facts.
- Сканер штрихкодів камерою → товар з Open Food Facts.
- Фото страви / продукту / етикетки → ШІ оцінює склад, вагу порцій і КБЖУ; результат можна відредагувати перед додаванням. Якщо на фото є штрихкод — товар шукається в базі.
- Опис текстом («2 яйця, тост з маслом») → ШІ рахує КБЖУ.
- Свої продукти, швидке додавання калорій, резервна копія даних.

**Тренування**
- Програми тренувань: свої, шаблони (Фулбаді, Верх/Низ, Push/Pull/Legs) або складені помічником.
- Бібліотека 46 вправ, зокрема на тренажерах, з фото початкової й кінцевої позиції (анімована демонстрація); можна додавати свої тренажери з нотатками.
- Запис тренування: вага × повтори для кожного підходу, автозаповнення з минулого разу, таймер відпочинку.
- Підказки прогресії під кожною вправою («усі підходи на верхній межі — додай 2,5 кг»).
- Прогрес по вправі: графік розрахункового 1ПМ, історія.

**Прогрес**: графік ваги, ІМТ, калорії за тиждень, силові показники, кількість тренувань.

**Помічник (Claude)**: бачить щоденник, норми, вагу, програму й останні тренування. Відповідає на питання,
оцінює страви на фото, пропонує записати їжу або зберегти нову / змінену програму (картка з кнопкою), пояснює техніку.

## Ключ для ШІ

Функції ШІ працюють через Claude API (Anthropic):
1. Зареєструйтесь на https://console.anthropic.com, поповніть баланс, створіть ключ у розділі **API Keys**.
2. У застосунку: **Профіль → Помічник ШІ** → вставте ключ → «Зберегти ключ».
3. Там же можна вибрати модель: Opus 5.5 (найточніша, за замовчуванням), Sonnet 5.5 або Haiku 5.5 (дешевші).

Без ключа працює все, крім помічника та оцінки страв за фото / описом.

## Акаунт і синхронізація між пристроями

Синхронізація працює через ваш власний безкоштовний проєкт Supabase (iCloud недоступний для застосунків,
встановлених через Sideloadly з безкоштовним Apple ID).

1. Зареєструйтесь на https://supabase.com і створіть проєкт (New project, регіон — найближчий).
2. **SQL Editor → New query**, вставте SQL нижче (у застосунку є кнопка «Скопіювати SQL») → **Run**.
3. (Необов'язково) **Authentication → Sign In / Providers → Email**: вимкніть *Confirm email*, щоб входити без листа.
4. **Project Settings → API Keys**: скопіюйте *Project URL* і *publishable (anon) key*.
5. У Forma: **Профіль → Акаунт** → вставте URL і ключ → зареєструйтесь поштою й паролем.
6. На другому пристрої: ті самі URL і ключ → «Вхід» з тією ж поштою.
7. Після реєстрації можна вимкнути реєстрацію нових користувачів (Authentication → Sign In / Providers → *Allow new users to sign up*).

```sql
create table if not exists public.forma_sync (
  user_id uuid primary key references auth.users (id) on delete cascade,
  data jsonb not null,
  version bigint not null default 1,
  updated_at timestamptz not null default now()
);
alter table public.forma_sync enable row level security;
grant select, insert, update, delete on public.forma_sync to authenticated;
create policy "forma own select" on public.forma_sync for select to authenticated using ((select auth.uid()) = user_id);
create policy "forma own insert" on public.forma_sync for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "forma own update" on public.forma_sync for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "forma own delete" on public.forma_sync for delete to authenticated using ((select auth.uid()) = user_id);
```

Синхронізуються щоденник, вага, програми, тренування, свої продукти й вправи, профіль. Записи зливаються
поштучно (зміни з обох пристроїв зберігаються), видалення теж синхронізуються. Ключ ШІ й чат — окремо на кожному пристрої.

## Збірка та встановлення

Збирає GitHub Actions: вкладка **Actions → Build Forma IPA → останній запуск → Artifacts → Forma-ipa**
(всередині zip лежить `Forma.ipa`). Встановлення — як і MultiTok: Sideloadly з безкоштовним Apple ID,
перепідписувати кожні 7 днів. Дані при перепідписуванні зберігаються (той самий Bundle ID `com.forma.app`),
але про всяк випадок робіть резервну копію: **Профіль → Експортувати резервну копію**.

## Джерела

Фото вправ — [Free Exercise DB](https://github.com/yuhonas/free-exercise-db) (Unlicense, суспільне надбання).
