# Граф знань для рекомендаційної системи

Домашнє завдання №3 з дисципліни **NoSQL and Vector Databases**.

Датасет: **MovieLens 1M**.

---

# Частина 1 — Проєктування графової схеми

## 1.1. Схема графа

У графі використано три типи вузлів:

- `User {userId, gender, age, occupation}`
- `Movie {movieId, title, year}`
- `Genre {name}`

та два основні типи зв'язків:

- `(User)-[:RATED {rating, timestamp}]->(Movie)`
- `(Movie)-[:HAS_GENRE]->(Genre)`

Вузлами стали сутності `User`, `Movie` і `Genre`, оскільки вони мають власну ідентичність та властивості. Ребрами стали `RATED` і `HAS_GENRE`, оскільки вони описують взаємодії між цими сутностями: оцінювання фільму користувачем і належність фільму до жанру.

ASCII-схема:

```text
(User {
    userId,
    gender,
    age,
    occupation
})
        |
        | RATED {
        |   rating,
        |   timestamp
        | }
        v
(Movie {
    movieId,
    title,
    year
})
        |
        | HAS_GENRE
        v
(Genre {
    name
})
```

## 1.2. Чому `Rating` — це relationship, а не окремий node?

Оцінка в MovieLens описує взаємодію конкретного користувача з конкретним фільмом. Вона не має самостійного змісту без пари `User`–`Movie`, тому природно моделюється як relationship `RATED`. Значення оцінки та час її створення зберігаються як властивості зв'язку: `rating` і `timestamp`.

Такий підхід робить типові запити простішими: можна без додаткового проміжного вузла переходити від користувача до оцінених ним фільмів або від фільму до користувачів, які його оцінили.

Альтернативою був би окремий вузол `Rating`, пов'язаний з `User` і `Movie`. Такий підхід був би доцільним, якби оцінка мала власні складні зв'язки, версії, коментарі або інші пов'язані сутності. Однак у MovieLens оцінка є характеристикою взаємодії конкретної пари `User`–`Movie`, тому окремий вузол лише ускладнив би схему та додав проміжний крок до найчастіших обходів графа. Для цього датасету `RATED` з властивостями `rating` і `timestamp` є простішим і природнішим рішенням.

## 1.3. Чому жанр винесено в окремий node?

Один фільм може належати до кількох жанрів, а один жанр пов'язаний із великою кількістю фільмів. Тому між `Movie` і `Genre` існує природний many-to-many зв'язок.

Окремий вузол `Genre` дозволяє виконувати графові обходи `Movie → Genre → Movie`, знаходити всі фільми певного жанру, агрегувати оцінки за жанрами та аналізувати структуру зв'язків. Для цього використовується relationship `HAS_GENRE`.

Альтернативою було б зберігати жанри як список у властивості `Movie`. Це компактніше для простого зберігання і фільтрації, але тоді жанр не є повноцінною сутністю графа і не може безпосередньо брати участь у графових обходах та аналізі. Недолік окремих `Genre` nodes полягає в тому, що популярні жанри можуть мати дуже високий degree і перетворюватися на супервузли; цей ефект окремо аналізується в Частині 4.

## 1.4. Які властивості залишено на вузлах і зв'язках та чому?

Ідентифікаційні й описові характеристики сутностей зберігаються на вузлах:

- `User`: `userId`, `gender`, `age`, `occupation`;
- `Movie`: `movieId`, `title`, `year`;
- `Genre`: `name`.

Характеристики самої взаємодії користувача з фільмом зберігаються на relationship `RATED`:

- `rating`;
- `timestamp`.

Таке розділення відповідає семантиці даних: властивості сутності належать вузлу, а властивості взаємодії — зв'язку.

---

# Частина 2 — Завантаження даних

Файл Cypher-запитів цієї частини: `queries/part2_load.cypher`.

## 2.1. Підготовка даних

Для роботи використано повний датасет **MovieLens 1M**:

- 3 883 фільми;
- 6 040 користувачів;
- 1 000 209 оцінок.

Оригінальні файли MovieLens використовують роздільник `::` і кодування Latin-1. Перед завантаженням у Neo4j вони конвертуються скриптом `convert.py` у CSV з кодуванням UTF-8:

- `movies.dat` → `import/movies.csv`;
- `users.dat` → `import/users.csv`;
- `ratings.dat` → `import/ratings.csv`.

Для `movies.csv` рік випуску додатково виділяється з назви фільму в окреме поле `year`, оскільки в обраній схемі графа `year` є властивістю вузла `Movie`.

Після конвертації отримано:

```text
movies.csv: 3883 (очікується 3883) [OK]
users.csv: 6040 (очікується 6040) [OK]
ratings.csv: 1000209 (очікується 1000209) [OK]
Фільмів без розпізнаного року: 0
```

Структура CSV-файлів:

```text
movies.csv:
movieId,title,year,genres

users.csv:
userId,gender,age,occupation

ratings.csv:
userId,movieId,rating,timestamp
```

Перед фактичним імпортом було перевірено, що Neo4j коректно читає всі три CSV через `LOAD CSV`.

## 2.2. Constraints та індекси

До завантаження зв'язків створено uniqueness constraints для ключових властивостей вузлів:

```cypher
CREATE CONSTRAINT user_id_unique IF NOT EXISTS
FOR (u:User)
REQUIRE u.userId IS UNIQUE;

CREATE CONSTRAINT movie_id_unique IF NOT EXISTS
FOR (m:Movie)
REQUIRE m.movieId IS UNIQUE;

CREATE CONSTRAINT genre_name_unique IF NOT EXISTS
FOR (g:Genre)
REQUIRE g.name IS UNIQUE;
```

Constraints виконують дві функції. По-перше, вони не дозволяють створити два вузли з однаковим `userId`, `movieId` або `Genre.name`. По-друге, Neo4j створює для uniqueness constraints backing indexes, які прискорюють пошук відповідних вузлів під час подальшого створення зв'язків.

Фактична перевірка через `SHOW CONSTRAINTS` показала три constraints:

```text
User(userId)   — UNIQUE
Movie(movieId) — UNIQUE
Genre(name)    — UNIQUE
```

## 2.3. Завантаження користувачів

Користувачі завантажуються з `users.csv`:

```cypher
LOAD CSV WITH HEADERS FROM 'file:///users.csv' AS row
MERGE (u:User {userId: toInteger(row.userId)})
SET
    u.gender = row.gender,
    u.age = toInteger(row.age),
    u.occupation = toInteger(row.occupation);
```

`MERGE` використовується замість `CREATE`, щоб повторний запуск запиту не створював дублікати користувачів. `userId`, `age` та `occupation` перетворюються на цілі числа, оскільки `LOAD CSV` початково читає значення як рядки.

Перевірка:

```cypher
MATCH (u:User)
RETURN count(u) AS users;
```

Фактичний результат:

```text
users
6040
```

## 2.4. Завантаження фільмів

Фільми завантажуються з `movies.csv`:

```cypher
LOAD CSV WITH HEADERS FROM 'file:///movies.csv' AS row
MERGE (m:Movie {movieId: toInteger(row.movieId)})
SET
    m.title = row.title,
    m.year = toInteger(row.year);
```

`movieId` використовується як унікальний ідентифікатор вузла `Movie`, а `title` та `year` зберігаються як його властивості.

Поле `genres` навмисно не зберігається як список у вузлі `Movie`, оскільки жанри моделюються окремими вузлами `Genre`.

Перевірка:

```cypher
MATCH (m:Movie)
RETURN count(m) AS movies;
```

Фактичний результат:

```text
movies
3883
```

## 2.5. Завантаження жанрів і зв'язків `HAS_GENRE`

Поле `genres` у MovieLens містить список жанрів, розділених символом `|`, наприклад:

```text
Animation|Children's|Comedy
```

Для перетворення такого списку на окремі вузли використано `split()` та `UNWIND`:

```cypher
LOAD CSV WITH HEADERS FROM 'file:///movies.csv' AS row
MATCH (m:Movie {movieId: toInteger(row.movieId)})
UNWIND split(row.genres, '|') AS genreName
MERGE (g:Genre {name: genreName})
MERGE (m)-[:HAS_GENRE]->(g);
```

`UNWIND` створює окремий рядок для кожного жанру фільму. `MERGE` гарантує, що один жанр представлений лише одним вузлом `Genre`, а повторне виконання імпорту не створить дублікати зв'язків `HAS_GENRE`.

У базі отримано всі 18 жанрів MovieLens 1M:

```text
Action
Adventure
Animation
Children's
Comedy
Crime
Documentary
Drama
Fantasy
Film-Noir
Horror
Musical
Mystery
Romance
Sci-Fi
Thriller
War
Western
```

Перевірка кількості жанрів:

```cypher
MATCH (g:Genre)
RETURN count(g) AS genres;
```

Результат:

```text
genres
18
```

Перевірка кількості зв'язків:

```cypher
MATCH (:Movie)-[r:HAS_GENRE]->(:Genre)
RETURN count(r) AS hasGenreRelationships;
```

Результат:

```text
hasGenreRelationships
6408
```

Кількість `HAS_GENRE` більша за кількість фільмів, оскільки один фільм може належати одночасно до кількох жанрів.

## 2.6. Завантаження зв'язків `RATED`

`ratings.csv` містить 1 000 209 оцінок. Завантажувати таку кількість зв'язків однією великою транзакцією недоцільно, тому використано `apoc.periodic.iterate`, який розбиває імпорт на батчі:

```cypher
CALL apoc.periodic.iterate(
    "
    LOAD CSV WITH HEADERS FROM 'file:///ratings.csv' AS row
    RETURN
        toInteger(row.userId) AS userId,
        toInteger(row.movieId) AS movieId,
        toInteger(row.rating) AS rating,
        toInteger(row.timestamp) AS timestamp
    ",
    "
    MATCH (u:User {userId: userId})
    MATCH (m:Movie {movieId: movieId})
    MERGE (u)-[r:RATED]->(m)
    SET
        r.rating = rating,
        r.timestamp = timestamp
    ",
    {
        batchSize: 10000,
        parallel: false,
        retries: 3
    }
)
YIELD
    batches,
    total,
    timeTaken,
    committedOperations,
    failedOperations,
    failedBatches,
    retries,
    errorMessages
RETURN
    batches,
    total,
    timeTaken,
    committedOperations,
    failedOperations,
    failedBatches,
    retries,
    errorMessages;
```

У першій частині `apoc.periodic.iterate` CSV читається і значення перетворюються на потрібні типи. У другій частині за індексованими `userId` та `movieId` знаходяться відповідні вузли, після чого між ними створюється `RATED`.

Оцінка та Unix timestamp зберігаються як властивості самого зв'язку:

```text
(User)-[:RATED {rating, timestamp}]->(Movie)
```

Використано:

```text
batchSize: 10000
parallel: false
```

`batchSize=10000` дозволяє обробити великий файл невеликими транзакціями. `parallel:false` залишено навмисно, щоб кілька транзакцій одночасно не працювали з тими самими вузлами `User` і `Movie`.

`MERGE` робить імпорт ідемпотентним: повторний запуск не створює додатковий `RATED` для тієї самої пари `User`–`Movie`.

Фактичний результат імпорту:

```text
batches:             101
total:                1000209
timeTaken:            24 s
committedOperations:  1000209
failedOperations:     0
failedBatches:        0
retries:              0
errorMessages:        {}
```

Отже, всі 1 000 209 рядків були успішно оброблені, а помилкових операцій і батчів не було.

## 2.7. Перевірка результату

Кількість `RATED` перевірено окремим запитом:

```cypher
MATCH (:User)-[r:RATED]->(:Movie)
RETURN count(r) AS ratings;
```

Результат:

```text
ratings
1000209
```

Додатково перевірено відсутність кількох `RATED` між тією самою парою `User`–`Movie`:

```cypher
MATCH (u:User)-[r:RATED]->(m:Movie)
WITH u, m, count(r) AS relationshipCount
WHERE relationshipCount > 1
RETURN count(*) AS duplicatedUserMoviePairs;
```

Результат:

```text
duplicatedUserMoviePairs
0
```

Також перевірено, що всі `RATED` мають обидві необхідні властивості:

```cypher
MATCH (:User)-[r:RATED]->(:Movie)
WHERE r.rating IS NULL OR r.timestamp IS NULL
RETURN count(r) AS ratingsWithMissingProperties;
```

Результат:

```text
ratingsWithMissingProperties
0
```

Підсумковий склад вузлів:

```text
Genre   18
Movie   3883
User    6040
```

Підсумковий склад зв'язків:

```text
HAS_GENRE   6408
RATED       1000209
```

Таким чином, повний MovieLens 1M успішно завантажено в Neo4j: усі користувачі, фільми та жанри створені, 1 000 209 оцінок представлені зв'язками `RATED`, дублікати відсутні, а властивості зв'язків завантажені повністю.


---

# Частина 3 — Запити різної складності

Файл усіх Cypher-запитів цієї частини: `queries/part3.cypher`.

Для перевірки запитів використано повний граф MovieLens 1M з 6 040 користувачами, 3 883 фільмами та 1 000 209 зв'язками `RATED`.

## 3.1. Query 1 — Thriller-фільми із середнім рейтингом вище 4.0

```cypher
MATCH (m:Movie)-[:HAS_GENRE]->(:Genre {name: 'Thriller'})
MATCH (:User)-[r:RATED]->(m)
WITH
    m,
    avg(r.rating) AS avgRating,
    count(r) AS ratingCount
WHERE avgRating > 4.0
RETURN
    m.movieId AS movieId,
    m.title AS title,
    m.year AS year,
    round(avgRating, 3) AS avgRating,
    ratingCount
ORDER BY avgRating DESC, ratingCount DESC, title;
```

Перший `MATCH` залишає лише фільми, пов'язані з жанром `Thriller`. Другий знаходить усі оцінки цих фільмів. Після групування за фільмом `avg(r.rating)` обчислює середній рейтинг, а `WHERE avgRating > 4.0` залишає тільки результати, що відповідають умові.

Додатково повертається `ratingCount`, оскільки середній рейтинг доцільно інтерпретувати разом із кількістю оцінок.

Серед перших результатів:

```text
Close Shave, A              4.521   657 ratings
Usual Suspects, The         4.517   1783 ratings
Rear Window                 4.476   1050 ratings
Third Man, The              4.452   480 ratings
Sixth Sense, The            4.406   2459 ratings
```

Наприклад, `The Matrix` має середню оцінку `4.316`, яка базується на 2 590 оцінках, тому високий рейтинг не є наслідком лише невеликої кількості голосів.

![Query 1 — Thriller movies](screenshots/part3_query1_thriller_avg_rating.png)

## 3.2. Query 2 — користувачі, які поставили оцінку 5 більш ніж 50 фільмам

```cypher
MATCH (u:User)-[r:RATED]->(:Movie)
WHERE r.rating = 5
WITH
    u,
    count(r) AS fiveStarRatings
WHERE fiveStarRatings > 50
RETURN
    u.userId AS userId,
    u.gender AS gender,
    u.age AS age,
    u.occupation AS occupation,
    fiveStarRatings
ORDER BY fiveStarRatings DESC, userId;
```

Спочатку відбираються лише зв'язки `RATED` із `rating = 5`. Після цього кількість таких оцінок агрегується окремо для кожного користувача. Фільтрація `fiveStarRatings > 50` виконується вже після агрегації.

Найбільшу кількість оцінок `5` серед отриманих користувачів поставили:

```text
userId 4277 — 571
userId 4169 — 476
userId 3032 — 466
userId 4448 — 434
userId 5100 — 424
```

![Query 2 — Users with more than 50 five-star ratings](screenshots/part3_query2_users_50_fives.png)

## 3.3. Query 3 — фільми, які обидва користувачі оцінили високо

Для прикладу використано `userId=1` та `userId=2`, а високою вважається оцінка `>= 4`.

```cypher
MATCH (u1:User {userId: 1})-[r1:RATED]->(m:Movie)
MATCH (u2:User {userId: 2})-[r2:RATED]->(m)
WHERE r1.rating >= 4
  AND r2.rating >= 4
RETURN
    m.movieId AS movieId,
    m.title AS title,
    m.year AS year,
    r1.rating AS user1Rating,
    r2.rating AS user2Rating
ORDER BY title;
```

Два `MATCH` використовують один і той самий вузол `m:Movie`, тому результат містить лише фільми, оцінені обома користувачами. Окремі умови для `r1.rating` і `r2.rating` гарантують, що обидві оцінки не нижчі за 4.

Для користувачів 1 і 2 знайдено 6 таких фільмів:

```text
Awakenings                       5 / 4
Dead Poets Society               4 / 5
Driving Miss Daisy               4 / 5
One Flew Over the Cuckoo's Nest  5 / 5
Saving Private Ryan              5 / 4
To Kill a Mockingbird            4 / 4
```

![Query 3 — Common highly rated movies](screenshots/part3_query3_common_high_rated_movies.png)

## 3.4. Query 4 — жанри зі стабільно високими оцінками

```cypher
MATCH (g:Genre)<-[:HAS_GENRE]-(m:Movie)<-[r:RATED]-(:User)
WITH
    g,
    avg(r.rating) AS avgRating,
    count(r) AS ratingCount
RETURN
    g.name AS genre,
    round(avgRating, 3) AS avgRating,
    ratingCount
ORDER BY avgRating DESC, ratingCount DESC;
```

Запит проходить шляхом `Genre ← Movie ← RATED ← User` і збирає оцінки всіх фільмів кожного жанру. Для кожного `Genre` обчислюється середній рейтинг та кількість оцінок.

Кількість оцінок важлива для інтерпретації стабільності результату: однакове або близьке середнє значення має різну вагу при декількох тисячах і декількох сотнях тисяч оцінок.

Найвищі середні значення отримано для:

```text
Film-Noir     4.075    18 261 ratings
Documentary   3.933     7 910 ratings
War           3.893    68 527 ratings
Drama         3.766   354 529 ratings
Crime         3.709    79 541 ratings
```

Одна оцінка може враховуватися в статистиці кількох жанрів, якщо відповідний фільм належить до кількох `Genre`, що відповідає many-to-many моделі `Movie`–`Genre`.

![Query 4 — Genre ratings](screenshots/part3_query4_genre_high_ratings.png)

## 3.5. Query 5 — рекомендація «користувачі зі схожими смаками також дивилися»

Для прикладу рекомендації формуються для `userId=1`.

```cypher
MATCH (target:User {userId: 1})-[r1:RATED]->(liked:Movie)
WHERE r1.rating >= 4

MATCH (similar:User)-[r2:RATED]->(liked)
WHERE similar <> target
  AND r2.rating >= 4

WITH
    target,
    similar,
    count(DISTINCT liked) AS commonLikedMovies
ORDER BY commonLikedMovies DESC
LIMIT 50

MATCH (similar)-[rec:RATED]->(candidate:Movie)
WHERE rec.rating >= 4
  AND NOT EXISTS {
      MATCH (target)-[:RATED]->(candidate)
  }

WITH
    candidate,
    count(DISTINCT similar) AS supportingUsers,
    avg(rec.rating) AS avgSimilarUserRating,
    sum(commonLikedMovies) AS similaritySupport

RETURN
    candidate.movieId AS movieId,
    candidate.title AS title,
    candidate.year AS year,
    supportingUsers,
    round(avgSimilarUserRating, 3) AS avgSimilarUserRating,
    similaritySupport
ORDER BY
    supportingUsers DESC,
    similaritySupport DESC,
    avgSimilarUserRating DESC,
    title;
```

Схожість користувачів визначено через кількість фільмів, які і цільовий, і інший користувач оцінили не нижче 4. Після цього беруться 50 користувачів із найбільшою кількістю таких спільних фільмів.

Кандидатами для рекомендації є фільми, які схожі користувачі оцінили `>= 4`, але для яких у цільового користувача немає зв'язку `RATED`. У контексті MovieLens відсутність `RATED` використовується як доступний у датасеті індикатор того, що фільм не входить до історії оцінювання користувача; сам датасет не містить окремої інформації про перегляд без оцінки.

Для ранжування використовуються:

- `supportingUsers` — кількість схожих користувачів, які високо оцінили кандидат;
- `avgSimilarUserRating` — їхня середня оцінка;
- `similaritySupport` — сумарна сила схожості користувачів, які підтримують рекомендацію.

Перші результати для `userId=1`:

```text
The Shawshank Redemption           47 users   avg 4.702
The Silence of the Lambs           46 users   avg 4.826
Raiders of the Lost Ark            46 users   avg 4.696
Star Wars: Episode VI              45 users   avg 4.467
Star Wars: Episode V               45 users   avg 4.689
```

Такий підхід реалізує просту graph-based collaborative filtering рекомендацію. Водночас він може мати схильність піднімати популярні фільми, оскільки вони частіше зустрічаються серед оцінок великої кількості схожих користувачів.

![Query 5 — Recommendations](screenshots/part3_query5_recommendations.png)

## 3.6. Query 6 — найкоротший ланцюжок між двома користувачами

Для перевірки використано `userId=1` та `userId=6040`.

```cypher
MATCH (u1:User {userId: 1}),
      (u2:User {userId: 6040})
MATCH p = shortestPath((u1)-[:RATED*..6]-(u2))
RETURN
    u1.userId AS user1,
    u2.userId AS user2,
    length(p) AS pathLength,
    [n IN nodes(p) |
        CASE
            WHEN n:User THEN 'User ' + toString(n.userId)
            WHEN n:Movie THEN n.title
            ELSE 'Unknown'
        END
    ] AS path;
```

Оскільки `RATED` у патерні використовується без напрямку, обхід може переходити від `User` до `Movie`, а потім від цього `Movie` до іншого `User`. `shortestPath()` знаходить шлях із мінімальною кількістю ребер, а `*..6` обмежує максимальну довжину пошуку шістьма ребрами.

Фактичний результат:

```text
user1:      1
user2:      6040
pathLength: 2

User 1
→ Saving Private Ryan
→ User 6040
```

Отже, два вибрані користувачі мають прямий зв'язок через спільно оцінений фільм `Saving Private Ryan`.

![Query 6 — Shortest path](screenshots/part3_query6_shortest_path.png)

## 3.7. Інтерпретація довжини шляху

**Що означає довжина шляху в цьому графі?**

Довжина шляху — це кількість ребер `RATED`, які потрібно пройти між двома вузлами. Оскільки базовий граф `User`–`Movie` є двочастковим, шлях від одного `User` до іншого `User` завжди має парну довжину: між користувачами обов'язково знаходяться вузли `Movie`.

**Що означає один hop?**

Один hop — це один перехід через одне ребро `RATED`. Наприклад, шлях довжини 2:

```text
User A → Movie X ← User B
```

означає, що два користувачі оцінювали один і той самий фільм.

**Як інтерпретувати шлях довжини 4?**

```text
User A
→ Movie X
→ User C
→ Movie Y
→ User B
```

Між початковими користувачами є один проміжний користувач: `User A` має спільний фільм із `User C`, а `User C` — інший спільний фільм із `User B`.

**Як інтерпретувати шлях довжини 6?**

```text
User A
→ Movie X
→ User C
→ Movie Y
→ User D
→ Movie Z
→ User B
```

У цьому випадку між початковими користувачами є вже два проміжні користувачі та три фільми. Тобто їхні смаки не перетинаються безпосередньо, але вони залишаються пов'язаними через короткий ланцюжок спільних оцінок.

Фактичний шлях між користувачами 1 і 6040 має довжину лише 2, що демонструє високу зв'язність графа MovieLens для цієї конкретної пари. Робити загальний висновок про середню довжину шляхів у всьому графі лише з однієї пари не можна; це питання додатково досліджується алгоритмами графового аналізу в Частині 5.


---

# Частина 4 — Виявлення супервузлів

Файл Cypher-запитів цієї частини: `queries/part4_supernodes.cypher`.

Супервузлом у графі є вузол з аномально великою кількістю зв'язків порівняно з типовими вузлами того самого типу. Для MovieLens було проаналізовано degree вузлів `User`, `Movie` та `Genre`, а також середнє значення, 95-й перцентиль і максимальний degree для кожного label.

## 4.1. Вузли з найбільшим degree

Для пошуку найбільш зв'язаних вузлів використано:

```cypher
MATCH (n)
WITH
    n,
    labels(n)[0] AS label,
    COUNT { (n)--() } AS degree
RETURN
    label,
    CASE
        WHEN n:User THEN 'User ' + toString(n.userId)
        WHEN n:Movie THEN n.title
        WHEN n:Genre THEN n.name
        ELSE toString(elementId(n))
    END AS node,
    degree
ORDER BY degree DESC
LIMIT 20;
```

Запит рахує всі вхідні та вихідні зв'язки кожного вузла незалежно від їхнього типу, після чого сортує вузли за degree.

Найбільші значення отримано переважно для популярних фільмів:

```text
American Beauty                              3430
Star Wars: Episode IV - A New Hope           2995
Star Wars: Episode V - The Empire Strikes Back 2995
Star Wars: Episode VI - Return of the Jedi   2888
Jurassic Park                                2675
Saving Private Ryan                          2656
Terminator 2: Judgment Day                   2652
Matrix, The                                  2593
Back to the Future                           2585
Silence of the Lambs, The                    2580
```

У TOP-20 також потрапив `User 4169` з degree `2314`.

![Top nodes by degree](screenshots/part4_supernodes_top_degree.png)

## 4.2. Розподіл degree за типами вузлів

Для порівняння degree між різними типами вузлів використано:

```cypher
MATCH (n)
WITH
    labels(n)[0] AS label,
    COUNT { (n)--() } AS degree
RETURN
    label,
    count(*) AS nodeCount,
    round(avg(degree), 2) AS avgDegree,
    percentileCont(degree, 0.95) AS p95Degree,
    max(degree) AS maxDegree
ORDER BY maxDegree DESC;
```

Фактичний результат:

```text
Label    Nodes   Avg degree   P95 degree   Max degree
Movie     3883      259.24       1035.9        3430
User      6040      165.60        556.0        2314
Genre       18      356.00       1260.45       1603
```

Для `Movie` максимальний degree `3430` більш ніж у 13 разів перевищує середній `259.24`. Для `User` максимальний degree `2314` приблизно у 14 разів перевищує середній `165.6`.

Це показує, що зв'язність графа розподілена нерівномірно: невелика кількість дуже популярних фільмів та дуже активних користувачів мають значно більше ребер, ніж типовий вузол.

![Degree statistics](screenshots/part4_degree_statistics.png)

## 4.3. Жанри як потенційні супервузли

Окремо перевірено degree вузлів `Genre`:

```cypher
MATCH (g:Genre)<-[:HAS_GENRE]-(m:Movie)
RETURN
    g.name AS genre,
    count(m) AS degree
ORDER BY degree DESC;
```

Найбільші значення:

```text
Drama        1603
Comedy       1200
Action        503
Thriller      492
Romance       471
Horror        343
Adventure     283
Sci-Fi        276
Children's    251
Crime         211
```

`Drama` є найбільш вираженим жанровим супервузлом: він пов'язаний з `1603` із `3883` фільмів датасету. Це також вище за 95-й перцентиль degree для `Genre`, який становить приблизно `1260.45`.

`Comedy` з degree `1200` також значно перевищує середній degree жанру `356`, хоча формально знаходиться трохи нижче обчисленого 95-го перцентиля.

Жанрові вузли особливо важливі для продуктивності багатокрокових обходів. Наприклад, у Частині 3 для жанру `Drama` було знайдено `354529` оцінок. Отже, перехід

```text
Genre Drama
→ Movie
→ RATED
→ User
```

може породжувати сотні тисяч проміжних результатів.

![Genre supernodes](screenshots/part4_genre_supernodes.png)

## 4.4. Найактивніші користувачі

Окремо проаналізовано degree користувачів:

```cypher
MATCH (u:User)-[r:RATED]->(:Movie)
RETURN
    u.userId AS userId,
    count(r) AS degree
ORDER BY degree DESC
LIMIT 10;
```

Результат:

```text
User 4169   2314
User 1680   1850
User 4277   1743
User 1941   1595
User 1181   1521
User 889    1518
User 3618   1344
User 2063   1323
User 1150   1302
User 1015   1286
```

Найактивніший `User 4169` має `2314` зв'язків `RATED`, тоді як середній degree для користувачів становить лише `165.6`.

![Users with highest degree](screenshots/part4_top_users_degree.png)

## 4.5. Найбільш зв'язані фільми

Для `Movie` додатково розділено загальний degree на `RATED` та `HAS_GENRE`:

```cypher
MATCH (m:Movie)
RETURN
    m.movieId AS movieId,
    m.title AS title,
    COUNT { (m)--() } AS degree,
    COUNT { (:User)-[:RATED]->(m) } AS ratingDegree,
    COUNT { (m)-[:HAS_GENRE]->(:Genre) } AS genreDegree
ORDER BY degree DESC
LIMIT 10;
```

Отримано:

```text
American Beauty
degree = 3430
ratingDegree = 3428
genreDegree = 2

Star Wars: Episode V - The Empire Strikes Back
degree = 2995
ratingDegree = 2990
genreDegree = 5

Star Wars: Episode IV - A New Hope
degree = 2995
ratingDegree = 2991
genreDegree = 4
```

Аналогічна картина спостерігається для інших популярних фільмів: майже весь їхній degree формується зв'язками `RATED`, тоді як кількість `HAS_GENRE` зазвичай становить лише 2–5.

Отже, супервузли типу `Movie` у цьому графі виникають насамперед через популярність фільму серед користувачів, а не через кількість жанрів.

![Movies with highest degree](screenshots/part4_top_movies_degree.png)

## 4.6. Чому запит через супервузол працює повільніше навіть за наявності індексів?

Індекс допомагає швидко знайти початковий вузол за властивістю, наприклад `Movie.movieId`, `User.userId` або `Genre.name`. Однак після того, як вузол знайдено, індекс вже не зменшує кількість його сусідніх ребер, які потрібно обійти.

Наприклад, після швидкого знаходження `American Beauty` Neo4j потенційно має обробити `3428` зв'язків `RATED`. Для `Drama` лише перший крок через `HAS_GENRE` дає `1603` фільми, а наступний перехід до `RATED` у цьому датасеті відповідає сотням тисяч оцінок.

Тому основна проблема супервузла полягає не в пошуку самого вузла, а у високому branching factor під час traversal. Для багатокрокового запиту кількість проміжних шляхів може зростати дуже швидко, що збільшує витрати CPU, пам'яті та час виконання.

## 4.7. Яку стратегію застосувати для цього датасету?

Для MovieLens доцільно не починати широкі обходи з супервузлів, якщо запит можна спочатку звузити за більш селективною умовою. Наприклад, варто спочатку знайти конкретного користувача, фільм або обмежену множину кандидатів за індексованими властивостями, і лише після цього виконувати traversal.

Для частих аналітичних запитів через жанри можливий також контрольований елемент денормалізації: залишити `Genre` як вузол для графового аналізу, але додатково зберігати або попередньо обчислювати потрібні жанрові агрегати чи списки кандидатів для запитів, які не потребують повного обходу `Genre → Movie → User`.

Повністю прибирати вузли `Genre` у цій роботі недоцільно, оскільки вони корисні для графових запитів і подальшого аналізу. Натомість оптимізація повинна полягати в обмеженні traversal, ранньому застосуванні селективних фільтрів і, для часто повторюваних агрегатів, їх попередньому обчисленні.

Таким чином, у MovieLens супервузлами можуть бути різні типи сутностей: популярні `Movie`, дуже активні `User` та окремі масові `Genre`. Їхня небезпека для продуктивності визначається не лише самим degree, а й тим, наскільки широкий багатокроковий обхід починається або проходить через такий вузол.


---

# Частина 5 — Графові алгоритми через Neo4j GDS

Файл Cypher-запитів цієї частини: `queries/part5_gds.cypher`.

Для аналізу використано бібліотеку Neo4j Graph Data Science. Оскільки алгоритми GDS працюють із графовими проєкціями в пам'яті, для кожного експерименту спочатку створювалися необхідні тимчасові зв'язки та відповідна GDS-проєкція.

## 5.1. PageRank на графі фільмів

Для PageRank побудовано граф `Movie–Movie`. Два фільми з'єднуються тимчасовим зв'язком `CO_RATED`, якщо одні й ті самі користувачі поставили обом фільмам оцінку не нижче 4.

Вага зв'язку дорівнює кількості таких спільних користувачів:

```text
Movie A --CO_RATED {weight}-- Movie B
```

Для обмеження розміру графа залишено 50 000 найсильніших пар.

Фактична статистика створених зв'язків:

```text
CO_RATED relationships: 50000
minWeight:                 157
avgWeight:               262.10
maxWeight:                1960
```

Створення 50 000 `CO_RATED` на повному MovieLens 1M зайняло приблизно 464 секунди.

Після цього створено GDS-проєкцію:

```text
graphName:          movieGraph
nodeCount:          3883
relationshipCount: 100000
```

Кількість relationships у GDS дорівнює 100 000, оскільки 50 000 фізичних `CO_RATED` було спроєктовано як `UNDIRECTED`, тобто для обходу вони доступні в обох напрямках.

PageRank запущено з урахуванням `CO_RATED.weight`:

```cypher
CALL gds.pageRank.stream(
    'movieGraph',
    {
        relationshipWeightProperty: 'weight',
        maxIterations: 20,
        dampingFactor: 0.85
    }
)
YIELD nodeId, score
```

TOP-10:

```text
1.  American Beauty                             9.658810
2.  Star Wars: Episode IV - A New Hope          9.136298
3.  Star Wars: Episode V - The Empire Strikes Back
                                                9.100464
4.  Raiders of the Lost Ark                     7.938506
5.  Fargo                                       7.031704
6.  Silence of the Lambs, The                   6.714219
7.  Godfather, The                              6.313969
8.  Shawshank Redemption, The                   6.294812
9.  Matrix, The                                 6.287615
10. Sixth Sense, The                            6.245878
```

![PageRank TOP-10](screenshots/part5_pagerank_top10.png)

### Що означає високий PageRank у цьому графі?

Високий PageRank тут не означає просто «найпопулярніший фільм». Алгоритм працює не на початкових `RATED`, а на графі `CO_RATED`, тому він показує центральність фільму в мережі спільних високих оцінок.

Наприклад, `American Beauty` має найвищий PageRank `9.658810`, 3428 оцінок та 672 сусіди `CO_RATED`. Отже, цей фільм не тільки часто оцінювали, але він також сильно пов'язаний з великою кількістю інших фільмів через спільні позитивні оцінки користувачів.

Водночас у результатах помітний зв'язок PageRank із загальною популярністю: більшість TOP-10 фільмів також мають велику кількість оцінок. Тому в цьому графі PageRank можна інтерпретувати як поєднання популярності та структурної центральності у мережі спільних уподобань.

---

## 5.2. Виявлення спільнот користувачів алгоритмом Louvain

Для Louvain необхідно було побудувати граф схожості користувачів.

Початкова спроба визначати схожість через усі спільні високі оцінки:

```text
rating >= 4
```

на повному MovieLens 1M перевищила доступний ліміт пам'яті Neo4j:

```text
Neo.TransientError.General.MemoryPoolOutOfMemoryError
transaction memory limit: approximately 1.4 GiB
```

Тому критерій було звужено до спільних оцінок рівно `5`.

Два користувачі вважаються схожими, якщо вони обидва поставили оцінку `5` одним і тим самим фільмам. Вага `SIMILAR` дорівнює кількості таких фільмів.

Для контролю розміру графа залишено 50 000 найсильніших пар.

Фактична статистика:

```text
SIMILAR relationships: 50000
minWeight:                32
avgWeight:             42.78
maxWeight:               223
```

Створення зв'язків зайняло приблизно 93 секунди.

GDS-проєкція:

```text
graphName:          userSimilarity
nodeCount:          6040
relationshipCount: 100000
```

Louvain запущено як weighted algorithm з `SIMILAR.weight`:

```cypher
CALL gds.louvain.write(
    'userSimilarity',
    {
        relationshipWeightProperty: 'weight',
        writeProperty: 'louvainCommunity'
    }
)
```

Фактичний результат:

```text
communityCount:         4573
modularity:             0.1675624683
modularities:           [0.1646386836, 0.1675624683]
ranLevels:              2
nodePropertiesWritten:  6040
```

![Louvain summary](screenshots/part5_louvain_summary.png)

### Розмір communities

Найбільші спільноти:

```text
community 4168   844 users
community 5681   343 users
community 4343   283 users
```

Після них у рейтингу вже з'являються communities розміру 1.

![Louvain largest communities](screenshots/part5_louvain_top10_communities.png)

Додаткова перевірка показала:

```text
total communities:           4573
singleton communities:       4570
non-singleton communities:      3

users in singletons:         4570
users in non-singletons:     1470
```

Окремо було перевірено degree за зв'язками `SIMILAR`:

```text
isolatedUsers:   4570
connectedUsers:  1470
```

Отже, у побудованому `SIMILAR`-графі є лише три нетривіальні спільноти, а 4570 singleton communities справді відповідають ізольованим користувачам без жодного `SIMILAR`-зв'язку. Це є наслідком того, що граф було навмисно обмежено 50 000 найсильнішими similarity-зв'язками.

Це важливий trade-off: глобальний `LIMIT 50000` робить обчислення практично можливим, але концентрує граф навколо найбільш сильно пов'язаних користувачів і залишає значну частину користувачів поза зв'язаними компонентами.

### Жанрові профілі спільнот

За буквальною вимогою завдання у `queries/part5_gds.cypher` додано повний запит, який визначає три найпопулярніші жанри **для кожної знайденої Louvain-community** на основі фільмів, яким її учасники поставили `rating >= 4`. У цьому експерименті таких communities 4573, тому повний результат містить тисячі рядків: 4570 communities є singleton і лише 3 містять більше одного користувача.

Для змістовної інтерпретації та компактного скриншота окремим запитом показано жанрові профілі трьох нетривіальних communities. Саме вони дозволяють порівнювати групові смаки, тоді як профіль singleton-community фактично описує лише одного користувача.

Результат для нетривіальних communities:

```text
Community 4168 — 844 users
Drama    65075
Comedy   50024
Action   32696

Community 5681 — 343 users
Comedy   32572
Drama    29152
Action   28166

Community 4343 — 283 users
Drama      38033
Comedy     28364
Thriller   13450
```

![Louvain top genres](screenshots/part5_louvain_top_genres.png)

### Чи відповідають кластери інтуїтивним групам смаків?

Результат не показав чітких груп на кшталт «тільки любителі бойовиків» або «тільки любителі артхаусу».

У всіх трьох великих communities серед домінантних жанрів присутні `Drama` та `Comedy`. У community `4168` і `5681` третім жанром є `Action`, тоді як у `4343` — `Thriller`.

Отже, певні відмінності між спільнотами присутні, але жанрові профілі трьох великих communities відрізняються відносно слабко. Окремо значення modularity `0.16756` свідчить, що структурний поділ самого `SIMILAR`-графа на communities також є не дуже вираженим; modularity не вимірює жанрові відмінності безпосередньо.

На результат також впливає спосіб побудови similarity-графа: через обмеження пам'яті схожість визначалася тільки за спільними оцінками `5`, а до графа потрапили лише 50 000 найсильніших пар. Тому отримані communities слід інтерпретувати як структуру саме цього розрідженого графа, а не як повне кластерування всіх смакових профілів MovieLens.

---

## 5.3. Dijkstra — найкоротші шляхи між користувачами

Dijkstra запущено на тій самій проєкції `userSimilarity`.

Властивість `SIMILAR.weight` не використовувалася як вартість ребра. У цій моделі велике `weight` означає сильнішу схожість, а Dijkstra мінімізує суму вартостей, тому безпосереднє використання `weight` як distance дало б неправильну семантику.

Для аналізу «тісного світу» кожне ребро `SIMILAR` вважається одним hop.

### Приклад одного шляху

Для двох детерміновано вибраних користувачів із найбільшої community отримано:

```text
sourceUser:        17
targetUser:        6040
pathLength:        2
intermediateUsers: 1

path:
17 → 1741 → 6040
```

![Dijkstra shortest path](screenshots/part5_dijkstra_path.png)

Отже, між цими користувачами є один проміжний користувач і два переходи `SIMILAR`.

### Перевірка кількох пар

Щоб не робити висновок за однією парою, було взято по три детерміновані пари з кожної з трьох нетривіальних Louvain communities.

Отримані довжини:

```text
Community 4168:
2, 2, 2

Community 4343:
2, 2, 1

Community 5681:
2, 2, 2
```

![Dijkstra multiple pairs](screenshots/part5_dijkstra_multiple_pairs.png)

Для дев'яти пар:

```text
minimum path length: 1
maximum path length: 2
average path length: 17 / 9 ≈ 1.89
```

### Наскільки «тісний світ» у цьому датасеті?

Для перевірених пар у трьох зв'язаних Louvain-спільнотах шляхи виявилися дуже короткими: середня довжина становить приблизно `1.89` hop, а максимальна серед перевірених пар — лише `2`.

Це узгоджується з інтуїцією «тісного світу» всередині цих компонентів, але не є формальною перевіркою small-world property для всього графа. Для такого висновку потрібно було б систематично оцінити довжини шляхів у зв'язаних компонентах і додаткові структурні характеристики, а не лише дев'ять вибраних пар.

Результат також не можна безпосередньо поширювати на всіх 6040 користувачів: окрема перевірка показала 4570 ізольованих користувачів без `SIMILAR`-зв'язків і лише 1470 користувачів у зв'язаній частині similarity-графа. Тому експеримент демонструє дуже короткі шляхи саме всередині зв'язаних компонентів, але не доводить універсальну «гіпотезу шести рукостискань» для всього MovieLens 1M.

Практичний експеримент також показав важливий компроміс між повнотою графа й обчислювальними ресурсами: більш широкий критерій схожості `rating >= 4` був змістовно багатшим, але перевищив доступну transaction memory; критерій `rating = 5` дозволив виконати аналіз, проте зробив similarity-граф значно розрідженішим.


## 5.4. Візуалізація графа

Для наочного представлення результатів було візуалізовано кілька фрагментів побудованого графа схожості користувачів.

### Найкоротший шлях Dijkstra

Отриманий алгоритмом шлях між `User 17` та `User 6040` проходить через одного проміжного користувача:

```text
17 → 1741 → 6040
```

![Dijkstra path graph](screenshots/part5_dijkstra_path_graph.png)

Ця візуалізація відповідає табличному результату GDS Dijkstra: довжина шляху дорівнює `2`, а проміжним вузлом є `User 1741`.

### Локальне similarity-оточення

Для `User 17` візуалізовано 10 найсильніших зв'язків `SIMILAR`. Такий фрагмент показує локальну структуру similarity-графа без перевантаження візуалізації всіма наявними ребрами.

![Similarity neighborhood](screenshots/part5_similarity_neighborhood.png)

### Фрагмент найбільшої Louvain-community

Для найбільшої нетривіальної Louvain-community `4168` показано фрагмент із 15 найсильнішими внутрішніми зв'язками `SIMILAR`.

![Louvain community graph](screenshots/part5_louvain_community_graph.png)

У Neo4j зв'язки `SIMILAR` фізично збережені з напрямком, щоб одна пара користувачів не дублювалася двома relationships. У GDS-проєкції вони використовувалися як `UNDIRECTED`, оскільки схожість користувачів у цій моделі є симетричною.

Таким чином, візуалізації підтверджують результати алгоритмів: Dijkstra знаходить короткі шляхи всередині зв'язаних компонентів, локальне оточення демонструє сильні similarity-зв'язки окремого користувача, а фрагмент Louvain-community показує щільно пов'язану частину найбільшого нетривіального кластера.


---

# Частина 6 — Аналіз і висновки

## 6.1. Граф vs SQL

Більшість запитів із Частини 3 технічно можна реалізувати і в реляційній базі даних. Перевага графової моделі полягає не в тому, що SQL взагалі не здатний виконати такі задачі, а в тому, що запити, основані на ланцюжках зв'язків і змінній довжині шляху, у графі виражаються природніше.

Прості агрегатні запити, навпаки, не демонструють великої переваги графа. Наприклад, пошук Thriller-фільмів із середнім рейтингом вище 4 або пошук користувачів із більш ніж 50 оцінками `5` у SQL реалізуються цілком природно через `JOIN`, `GROUP BY` та `HAVING`.

Наприклад, аналог Query 1 для реляційної схеми з таблицями `movies`, `ratings`, `genres` і `movie_genres` міг би виглядати так:

```sql
SELECT
    m.movie_id,
    m.title,
    m.year,
    AVG(r.rating) AS avg_rating,
    COUNT(r.rating) AS rating_count
FROM movies AS m
JOIN movie_genres AS mg
    ON mg.movie_id = m.movie_id
JOIN genres AS g
    ON g.genre_id = mg.genre_id
JOIN ratings AS r
    ON r.movie_id = m.movie_id
WHERE g.name = 'Thriller'
GROUP BY
    m.movie_id,
    m.title,
    m.year
HAVING AVG(r.rating) > 4.0
ORDER BY
    avg_rating DESC,
    rating_count DESC;
```

За складністю цей варіант порівнянний з Cypher-запитом, тому для такого типу аналітики графова модель не має очевидної переваги.

Інша ситуація виникає в Query 5 — рекомендації «користувачі зі схожими смаками також дивилися». У графі логіку можна виразити безпосередньо як обхід:

```text
target User
→ високо оцінені Movie
→ інші User
→ інші високо оцінені Movie
```

У реляційній моделі для цього потрібно кілька разів приєднувати таблицю `ratings` саму до себе, окремо відкидати фільми, які цільовий користувач уже оцінював, рахувати кількість користувачів, що підтримують рекомендацію, та агрегувати їхні оцінки. SQL-варіант можливий, але стає значно громіздкішим.

У спрощеному вигляді він міг би виглядати так:

```sql
WITH target_likes AS (
    SELECT movie_id
    FROM ratings
    WHERE user_id = 1
      AND rating >= 4
),

similar_users AS (
    SELECT
        r.user_id,
        COUNT(*) AS common_likes
    FROM ratings AS r
    JOIN target_likes AS t
        ON t.movie_id = r.movie_id
    WHERE r.user_id <> 1
      AND r.rating >= 4
    GROUP BY r.user_id
    ORDER BY common_likes DESC
    LIMIT 50
),

already_rated AS (
    SELECT movie_id
    FROM ratings
    WHERE user_id = 1
)

SELECT
    m.movie_id,
    m.title,
    COUNT(DISTINCT r.user_id) AS supporting_users,
    AVG(r.rating) AS avg_similar_user_rating,
    SUM(s.common_likes) AS similarity_support
FROM similar_users AS s
JOIN ratings AS r
    ON r.user_id = s.user_id
JOIN movies AS m
    ON m.movie_id = r.movie_id
LEFT JOIN already_rated AS a
    ON a.movie_id = m.movie_id
WHERE r.rating >= 4
  AND a.movie_id IS NULL
GROUP BY
    m.movie_id,
    m.title
ORDER BY
    supporting_users DESC,
    similarity_support DESC
LIMIT 10;
```

Тобто SQL-рішення існує, але графова форма краще відображає саму предметну логіку рекомендації через зв'язки між користувачами та фільмами.

Найбільша відмінність проявляється в Query 6 — пошуку найкоротшого ланцюжка між користувачами через спільні фільми. У Cypher шлях змінної довжини є безпосереднім елементом мови:

```cypher
MATCH p = shortestPath(
    (u1:User)-[:RATED*]-(u2:User)
)
RETURN p;
```

У SQL для довільної довжини шляху довелося б використовувати рекурсивний CTE, зберігати вже відвідані вершини, контролювати цикли та окремо визначати мінімальну глибину. Такий запит можливий у СУБД із підтримкою рекурсивних CTE, але він суттєво складніший і менш природно описує задачу обходу графа.

Отже, графова модель найбільше виграє там, де головним об'єктом запиту є не окремий запис або агрегат, а **ланцюжок взаємозв'язків, сусідство, рекомендація або шлях змінної довжини**.

## 6.2. Де граф програє?

Для MovieLens реляційна модель була б зручнішою для масових агрегатних операцій, звітності та експорту даних. Наприклад, обчислення середнього рейтингу по всіх фільмах, кількості оцінок по роках, розподілу користувачів за віком або професією та інших табличних звітів природно виражається через `GROUP BY`, агрегатні функції та звичайні індекси SQL.

Це було помітно і в наших експериментах. Query 1, Query 2 та Query 4 у Частині 3 фактично виконують агрегації над великою кількістю `RATED`. Наявність графових relationships робить модель зручною для навігації, але не усуває необхідність обробити всі потрібні оцінки для `AVG()` або `COUNT()`.

Ще один недолік проявився під час побудови допоміжних графів у Частині 5. Для створення `CO_RATED` необхідно було зіставити велику кількість пар фільмів через спільних користувачів. Створення 50 000 найсильніших зв'язків зайняло приблизно 464 секунди. При спробі побудувати `SIMILAR` між користувачами за всіма спільними оцінками `>= 4` Neo4j перевищив доступний transaction-memory limit приблизно `1.4 GiB`, тому критерій довелося звузити до оцінок `5`.

Цей експеримент показує, що графова модель особливо ефективна, коли потрібні зв'язки вже існують і по них виконується traversal. Якщо ж для аналітики необхідно спочатку матеріалізувати величезну кількість нових pairwise-зв'язків, така операція може бути дорогою за часом і пам'яттю.

Для задач на кшталт регулярної BI-звітності, повного експорту таблиць, великих агрегатів або пакетної статистичної обробки реляційна СУБД часто була б простішою. Для рекомендацій, аналізу сусідства, спільнот і шляхів графова модель є природнішою.

Тому вибір між графом і SQL у цьому датасеті не є вибором «кращої бази взагалі». Вони оптимізовані під різні типи операцій: реляційна модель — під табличні агрегати й звітність, графова — під аналіз структури взаємозв'язків.

## 6.3. Як можна покращити схему?

Поточна схема:

```text
(User)-[:RATED {rating, timestamp}]->(Movie)
(Movie)-[:HAS_GENRE]->(Genre)
```

є компактною та добре відповідає вихідним даним MovieLens. Однак частина запитів повторно обчислює одні й ті самі агрегати або створює дорогі багатокрокові обходи. Для системи, де такі запити виконувалися б регулярно, доцільно було б додати контрольовану денормалізацію та попередньо обчислені властивості або relationships.

### Покращення для Query 1

Query 1 шукає Thriller-фільми із середнім рейтингом вище 4 і для кожного фільму щоразу обчислює:

```text
AVG(r.rating)
COUNT(r)
```

Якщо середній рейтинг і кількість оцінок часто використовуються в рекомендаційній системі, їх можна підтримувати як властивості `Movie`:

```text
(Movie {
    movieId,
    title,
    year,
    avgRating,
    ratingCount
})
```

Тоді після знаходження жанру `Thriller` не потрібно щоразу обходити всі `RATED` цього фільму для обчислення середнього рейтингу:

```cypher
MATCH (m:Movie)-[:HAS_GENRE]->(:Genre {name: 'Thriller'})
WHERE m.avgRating > 4.0
RETURN
    m.movieId,
    m.title,
    m.avgRating,
    m.ratingCount
ORDER BY m.avgRating DESC;
```

Ціна такого рішення — необхідність оновлювати `avgRating` і `ratingCount` при додаванні або зміні оцінок. Для MovieLens як статичного навчального датасету це нескладно, але в реальній системі така денормалізація потребувала б механізму підтримання узгодженості.

### Покращення для Query 2

Query 2 кожного разу обходить усі `RATED` користувача та рахує кількість relationships із `rating = 5`.

Для часто використовуваного показника можна зберігати:

```text
(User {
    userId,
    gender,
    age,
    occupation,
    fiveStarRatings
})
```

Тоді запит перетворюється на просту фільтрацію:

```cypher
MATCH (u:User)
WHERE u.fiveStarRatings > 50
RETURN
    u.userId,
    u.gender,
    u.age,
    u.occupation,
    u.fiveStarRatings
ORDER BY u.fiveStarRatings DESC;
```

Таке рішення суттєво зменшує кількість relationships, які потрібно обробляти для повторюваного запиту.

### Покращення для Query 5

Найбільший потенціал оптимізації має рекомендаційний Query 5. Поточний запит щоразу знаходить користувачів зі схожими смаками через спільно високо оцінені фільми:

```text
User
→ RATED
→ Movie
← RATED
← User
```

а потім через цих користувачів шукає нові фільми.

Якщо такі рекомендації виконуються часто, можна періодично попередньо обчислювати similarity-зв'язки:

```text
(User)-[:SIMILAR {
    commonHighRatings,
    similarityScore
}]-(User)
```

Після цього рекомендаційний запит починався б не з повторного зіставлення всіх `RATED`, а безпосередньо з найбільш схожих користувачів:

```cypher
MATCH (target:User {userId: 1})-[s:SIMILAR]-(other:User)
MATCH (other)-[r:RATED]->(m:Movie)
WHERE r.rating >= 4
  AND NOT EXISTS {
      MATCH (target)-[:RATED]->(m)
  }
RETURN
    m.movieId,
    m.title,
    count(DISTINCT other) AS supportingUsers,
    avg(r.rating) AS avgRating
ORDER BY supportingUsers DESC
LIMIT 10;
```

Саме експеримент Частини 5 показав і недолік такого підходу: повне pairwise-обчислення similarity може бути дорогим. Тому в практичній системі такі relationships доцільно обчислювати офлайн, оновлювати періодично та зберігати лише достатньо сильні зв'язки.

### Покращення для Query 4

Query 4 обчислює середній рейтинг і кількість оцінок для кожного жанру. Через те, що жанр `Drama` пов'язаний із 1603 фільмами і через них із сотнями тисяч оцінок, такий запит проходить через дуже велику кількість `RATED`.

Якщо жанрова статистика потрібна регулярно, для `Genre` можна підтримувати агреговані властивості:

```text
(Genre {
    name,
    avgRating,
    ratingCount
})
```

або зберігати окремі попередньо обчислені аналітичні агрегати. Це особливо корисно для супервузлів на кшталт `Drama` та `Comedy`, де повний traversal коштує значно дорожче, ніж читання вже підготовленої статистики.

При цьому я б не замінювала `Genre` звичайним списком у `Movie`. Окремі genre-вузли корисні для графових обходів, аналізу супервузлів і майбутніх рекомендацій. Оптимальнішим є поєднання нормальної графової структури з контрольованою денормалізацією лише тих агрегатів, які дійсно часто використовуються.

Таким чином, основні покращення схеми полягають не у повній перебудові графа, а у попередньому обчисленні найбільш дорогих повторюваних характеристик: рейтингів фільмів, активності користувачів, жанрових агрегатів та similarity-зв'язків. Це дозволило б зберегти переваги графової моделі для traversal, одночасно зменшивши вартість повторюваних агрегатних і рекомендаційних запитів.

