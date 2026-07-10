# book-service-mongodb

Spring Boot REST API with full CRUD operations backed by MongoDB. Demonstrates the document-store approach: schema-less storage, ObjectId primary keys, and Spring Data MongoDB auditing.

---

## Architecture

```
HTTP Request
    └── BookController              (REST layer — validates input, maps HTTP verbs)
            └── BookService         (interface)
                    └── BookServiceImpl   (business logic, duplicate ISBN guard)
                            └── BookRepository        (Spring Data MongoDB)
                                    └── MongoDB (bookdb / books collection)
```

`Book` is a `@Document` (not a JPA `@Entity`). There is no schema — MongoDB creates the collection and database on the first write. Timestamps (`createdAt`, `updatedAt`) are managed by Spring Data's `@EnableMongoAuditing`.

ISBN uniqueness is enforced at two levels: in the service layer (explicit check before save) and at the database level via a unique index on the `isbn` field.

---

## Tech Stack

| Component | Library |
|-----------|---------|
| Framework | Spring Boot 3.2.5 |
| Language | Java 25 |
| Persistence | Spring Data MongoDB |
| Validation | Jakarta Bean Validation |
| Boilerplate | Lombok 1.18.38 |
| Observability | Spring Boot Actuator |
| Integration tests | Testcontainers |
| Build | Maven 3.8+ |

---

## Prerequisites

- Java 25+
- Maven 3.8+
- Docker (for MongoDB and integration tests)

---

## Database Setup

```bash
docker run --name mongodb \
  -e MONGO_INITDB_DATABASE=bookdb \
  -p 27017:27017 \
  -d mongo:7
```

The `bookdb` database and `books` collection are created automatically on first write. No migration scripts required.

---

## Run

```bash
# Build
mvn clean install

# Run
mvn spring-boot:run

# Or via JAR
java -jar target/book-service-mongodb-1.0.0.jar
```

App starts on `http://localhost:8080`. Three books are seeded automatically on first startup.

### Tests

Docker must be running (Testcontainers spins up a real MongoDB instance).

```bash
mvn test
```

---

## API Reference

Base path: `/api/v1/books`

> IDs are MongoDB ObjectId strings (e.g. `"6a1ac4b95a345a7b189bdbd4"`), not integers.

| Method | Path | Status | Description |
|--------|------|--------|-------------|
| `POST` | `/api/v1/books` | 201 | Create a book |
| `GET` | `/api/v1/books` | 200 | Get all books |
| `GET` | `/api/v1/books/{id}` | 200 | Get book by ID |
| `PUT` | `/api/v1/books/{id}` | 200 | Update a book |
| `DELETE` | `/api/v1/books/{id}` | 200 | Delete a book |

### Request body

```json
{
  "title": "Clean Code",
  "author": "Robert C. Martin",
  "isbn": "9780132350884",
  "price": 39.99,
  "publishedYear": 2008
}
```

### Response envelope

```json
{
  "success": true,
  "message": "Book created successfully",
  "data": {
    "id": "6a1ac4b95a345a7b189bdbd4",
    "title": "Clean Code",
    "author": "Robert C. Martin",
    "isbn": "9780132350884",
    "price": 39.99,
    "publishedYear": 2008,
    "createdAt": "2026-05-30T10:00:00",
    "updatedAt": "2026-05-30T10:00:00"
  },
  "timestamp": "2026-05-30T10:00:00"
}
```

---

## curl Examples

> Get the ObjectId from a GET or POST response and substitute it for `{id}` below.

```bash
# Create
curl -s -X POST http://localhost:8080/api/v1/books \
  -H "Content-Type: application/json" \
  -d '{"title":"Domain-Driven Design","author":"Eric Evans","isbn":"9780321125217","price":54.99,"publishedYear":2003}' | jq

# Get all
curl -s http://localhost:8080/api/v1/books | jq

# Get by ID
curl -s http://localhost:8080/api/v1/books/{id} | jq

# Update
curl -s -X PUT http://localhost:8080/api/v1/books/{id} \
  -H "Content-Type: application/json" \
  -d '{"title":"Domain-Driven Design (Updated)","author":"Eric Evans","isbn":"9780321125217","price":59.99,"publishedYear":2003}' | jq

# Delete
curl -s -X DELETE http://localhost:8080/api/v1/books/{id} | jq

# Error — 404
curl -s http://localhost:8080/api/v1/books/000000000000000000000000 | jq

# Error — 409 duplicate ISBN
curl -s -X POST http://localhost:8080/api/v1/books \
  -H "Content-Type: application/json" \
  -d '{"title":"Dup","author":"A","isbn":"9780132350884","price":9.99,"publishedYear":2020}' | jq

# Error — 400 validation failure
curl -s -X POST http://localhost:8080/api/v1/books \
  -H "Content-Type: application/json" \
  -d '{"author":"A","isbn":"bad-isbn","price":-5}' | jq
```

### Verify data in MongoDB directly

```bash
docker exec -it mongodb mongosh bookdb
```

```js
db.books.find({}, { title: 1, author: 1, isbn: 1 }).pretty()
db.books.countDocuments()
db.books.getIndexes()   // confirms the unique index on isbn
exit
```

---

## Actuator

```bash
curl -s http://localhost:8080/actuator/health | jq
curl -s http://localhost:8080/actuator/info | jq
```

---

## H2 vs PostgreSQL vs MongoDB

| | H2 | PostgreSQL | MongoDB (this project) |
|---|---|---|---|
| Setup | None | Docker required | Docker required |
| Data persistence | None (resets on restart) | Full | Full |
| Schema management | `ddl-auto=create-drop` | Flyway migrations | Schema-less |
| ID type | `Long` (auto-increment) | `Long` (auto-increment) | `String` (ObjectId) |
| Transactions | Full JPA | Full JPA | Single-document only |
| Best for | Development, tests | Production relational workloads | Production document workloads |

See [`book-service`](../book-service) (H2) and [`book-service-postgres`](../book-service-postgres) for the other variants.

---

## Lessons Learned

**`@Indexed(unique = true)` does nothing without opt-in.** Spring Data MongoDB 4.x (used by Spring Boot 3.x) disables automatic index creation by default. The `@Indexed` annotation on `isbn` is silently ignored unless you add the following to `application.properties`:

```properties
spring.data.mongodb.auto-index-creation=true
```

Without it, the database-level uniqueness constraint is never created, and only the service-layer check protects against duplicates.

**`@EnableMongoAuditing` must be explicit.** Unlike JPA, MongoDB auditing (`@CreatedDate` / `@LastModifiedDate`) is not active by default. A `@Configuration` class annotated with `@EnableMongoAuditing` is required, otherwise timestamps are always `null`.

**ObjectId strings are not integers.** Consumers of this API must treat IDs as opaque strings. Using a 24-character hex ObjectId as a path parameter (e.g. `/api/v1/books/6a1ac4b95a345a7b189bdbd4`) is different from an integer-based API — clients cannot predict or increment IDs.

**MongoDB's `DuplicateKeyException` is a separate code path from `DuplicateIsbnException`.** If two concurrent requests pass the service-layer ISBN check simultaneously, MongoDB's unique index is the last line of defence. The `GlobalExceptionHandler` maps `DuplicateKeyException` to a 409 response independently of the application-level check.
