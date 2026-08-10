// ============================================================
// Homework 3 — Part 2
// Loading MovieLens 1M into Neo4j
// ============================================================


// ------------------------------------------------------------
// 1. Constraints / indexes
// ------------------------------------------------------------

// Унікальний userId також створює backing index,
// який прискорює пошук User під час створення RATED.
CREATE CONSTRAINT user_id_unique IF NOT EXISTS
FOR (u:User)
REQUIRE u.userId IS UNIQUE;

// Те саме для Movie.
CREATE CONSTRAINT movie_id_unique IF NOT EXISTS
FOR (m:Movie)
REQUIRE m.movieId IS UNIQUE;

// Один вузол Genre на кожну унікальну назву жанру.
CREATE CONSTRAINT genre_name_unique IF NOT EXISTS
FOR (g:Genre)
REQUIRE g.name IS UNIQUE;


// ------------------------------------------------------------
// 2. User nodes
// ------------------------------------------------------------

LOAD CSV WITH HEADERS FROM 'file:///users.csv' AS row
MERGE (u:User {userId: toInteger(row.userId)})
SET
    u.gender = row.gender,
    u.age = toInteger(row.age),
    u.occupation = toInteger(row.occupation);


// ------------------------------------------------------------
// 3. Movie nodes
// ------------------------------------------------------------

LOAD CSV WITH HEADERS FROM 'file:///movies.csv' AS row
MERGE (m:Movie {movieId: toInteger(row.movieId)})
SET
    m.title = row.title,
    m.year = toInteger(row.year);


// ------------------------------------------------------------
// 4. Genre nodes and HAS_GENRE relationships
// ------------------------------------------------------------

LOAD CSV WITH HEADERS FROM 'file:///movies.csv' AS row
MATCH (m:Movie {movieId: toInteger(row.movieId)})
UNWIND split(row.genres, '|') AS genreName
MERGE (g:Genre {name: genreName})
MERGE (m)-[:HAS_GENRE]->(g);


// ------------------------------------------------------------
// 5. RATED relationships
// ------------------------------------------------------------

// ratings.csv contains 1,000,209 rows, therefore the import
// is divided into batches with apoc.periodic.iterate.
//
// parallel:false is intentional: multiple parallel transactions
// could modify relationships connected to the same User/Movie
// nodes and create unnecessary contention.
//
// MERGE makes the import idempotent: repeating this block does
// not create duplicate RATED relationships.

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


// ------------------------------------------------------------
// 6. Verification
// ------------------------------------------------------------

MATCH (u:User)
RETURN count(u) AS users;

MATCH (m:Movie)
RETURN count(m) AS movies;

MATCH (g:Genre)
RETURN count(g) AS genres;

MATCH (:Movie)-[r:HAS_GENRE]->(:Genre)
RETURN count(r) AS hasGenreRelationships;

MATCH (:User)-[r:RATED]->(:Movie)
RETURN count(r) AS ratings;


// Перевірка, що повторний запуск не створив дублікати
// для однієї пари User–Movie.
MATCH (u:User)-[r:RATED]->(m:Movie)
WITH u, m, count(r) AS relationshipCount
WHERE relationshipCount > 1
RETURN count(*) AS duplicatedUserMoviePairs;


// Перевірка, що всі RATED мають обидві властивості.
MATCH (:User)-[r:RATED]->(:Movie)
WHERE r.rating IS NULL OR r.timestamp IS NULL
RETURN count(r) AS ratingsWithMissingProperties;


// Загальний стан графа.
MATCH (n)
RETURN labels(n)[0] AS label, count(n) AS count
ORDER BY label;

MATCH ()-[r]->()
RETURN type(r) AS relationshipType, count(r) AS count
ORDER BY relationshipType;