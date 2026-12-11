# Unit Tests

## Requirements

- All unit tests must be JUnit 5, or higher.
- If unit tests are found to be using a version less than JUnit 5, prompt the user to convert these tests to JUnit 5

## General Rules

- Use `MockitoExtension` for unit tests — no Spring context unless testing integration.
- Prefer `@Mock` / `@Spy` over manual `Mockito.mock()`.
- One logical assertion per `@Test` method. Multiple related assertions (e.g., asserting fields of the same object) are acceptable.
- Do not create test utility classes for one-off helpers — inline them in the test class.
- Avoid `@Disabled` tests — delete or fix them.

## Integration Tests (Testcontainers / Spring Boot)

- Use `@SpringBootTest` with Testcontainers for repository and context-load tests.
- Share the container lifecycle via a `@TestConfiguration` class (e.g., `TestcontainersConfiguration`).
- Use `@Import(TestcontainersConfiguration.class)` on integration test classes.
- Annotate repository tests with `@DataJpaTest` + `@AutoConfigureTestDatabase(replace = NONE)` when only the persistence layer is needed.

## Structure

### @Nested Classes

Organize tests using JUnit 5 `@Nested` classes that mirror the method-under-test and scenario hierarchy:

```java
@ExtendWith(MockitoExtension.class)
class FooServiceTest {

  // shared mocks, fields, @BeforeEach at top level

  @Nested
  class MethodName {

    @Nested
    class WhenSomeCondition {

      @BeforeEach
      void setUp() { /* arrange for this scenario */ }

      @Test
      void expectedOutcome() { }
    }

    @Nested
    class WhenAnotherCondition {

      @Test
      void expectedOutcome() { }
    }
  }
}
```

- Top-level `@Nested` class = public method name (e.g., `Process`, `Save`).
- Second-level `@Nested` class = scenario (e.g., `WhenInputIsInvalid`, `Success`, `Error`).
- Third-level nesting is allowed for sub-scenarios (e.g., `Success > Gateway > WhenAllApis`).
- Use `@BeforeEach` at the narrowest scope that applies — shared setup goes in the outer class, scenario-specific setup in the inner class.
- Keep `@Test` methods short — ideally a single assertion or verify call. The `@Nested` class name + `@BeforeEach` should carry the context.

## Naming

- `@Nested` class names: PascalCase, descriptive (`WhenRecordIsNull`, `WhenFirehoseThrows`).
- `@Test` method names: camelCase, state the expected outcome (`throwsInternalServerError`, `returnsEmptyList`, `callsExternalApi`).
- Test class name: `<ClassUnderTest>Test`.

## Test Helpers & Fixtures

### Builder Pattern

Place reusable test builders in a `testhelpers` package at the module test root:

```
src/test/java/com/bamboohealth/<service>/testhelpers/
  FooBuilder.java
  BarBuilder.java
```

Builders follow a fluent API:

```java
public class FooBuilder {
  private final ObjectMapper mapper;
  private Foo foo;

  public FooBuilder() {
    foo = new Foo();
    mapper = new ObjectMapper();
  }

  public FooBuilder withField(String value) {
    foo.setField(value);
    return this;
  }

  public FooBuilder fromFixture(String fileName) throws IOException {
    var json = Files.readString(Path.of(FIXTURE_BASE + fileName));
    foo = mapper.readValue(json, Foo.class);
    return this;
  }

  public Foo build() {
    return foo;
  }
}
```

- One builder per domain object that appears in multiple test classes.
- Builders load JSON fixtures from `src/test/resources/fixtures/` when the object is complex.
- Keep a `private String readFile(String path)` helper with a `basePath` constant for fixture loading.

### FixtureLoader Utility

Provide a `FixtureLoader` class in the `testhelpers` package for loading JSON fixture files:

```java
public final class FixtureLoader {
  private static final String BASE_PATH = "src/test/resources/fixtures/";

  private FixtureLoader() {}

  public static String load(String relativePath) {
    try {
      return Files.readString(Path.of(BASE_PATH + relativePath));
    } catch (IOException e) {
      throw new RuntimeException("Failed to load fixture: " + relativePath, e);
    }
  }
}
```

### XML Fixtures

For services that produce or consume XML (e.g., SOAP request builders, response parsers), store XML fixtures in separate `requests/` and `responses/` subdirectories:

```
src/test/resources/fixtures/
  requests/
    vendor-some-request.xml
  responses/
    vendor-some-response.xml
```

- Include request fixtures alongside response fixtures so both sides of an integration are testable from fixtures.
- Use XMLUnit (`DiffBuilder.compare(...).withTest(...).ignoreWhitespace().checkForSimilar()`) for structural XML comparison in tests.

### JSON Fixtures

Store fixture files under `src/test/resources/fixtures/` organized by module, then by domain entity, with deeply nested directories for ease of browsing:

```
src/test/resources/fixtures/
  admin/
    deployments/
      single.json
      multiple.json
    executions/
      single.json
    historic/
      process-instances/
        single.json
      tasks/
        single.json
    tables/
      list.json
      metadata.json
  workflows/
    definitions/
      single.json
```

- One directory per domain entity — never dump all fixtures flat in one folder.
- Name files by what they represent: `single.json`, `multiple.json`, `list.json`, `metadata.json`.
- Fixtures represent realistic but non-PHI data.
- Load fixtures via `FixtureLoader.load("admin/deployments/single.json")`.
- Fixture JSON should match the exact serialization output of the production code (including null fields if the `ObjectMapper` is default-configured).
- Use `JSONAssert.assertEquals()` (from `spring-boot-starter-test`) to compare service output against fixtures structurally, not string equality.
- Use `JSONCompareMode.LENIENT` when array order is non-deterministic (e.g., results from `Map` iteration).

## File Organization

- Each production class gets its own test file: `FooService` → `FooServiceTests.java`.
- Do not combine tests for multiple classes into a single test file.
- Test file location mirrors the source package: `src/test/java/.../service/FooServiceTests.java`.

## Required Test Varieties

Every test class should cover all applicable branches:

- **Happy path** — expected output for valid input, verified against a static fixture when the method returns structured data.
- **Empty/no results** — behavior when the underlying query or data source returns nothing.
- **Multiple results** — verify correct handling of collections with more than one element.
- **Boundary/edge inputs** — off-by-one values, pagination offsets, zero-length input, etc.
- **Error propagation** — exceptions from dependencies surface correctly (not swallowed silently).
- Test null/missing input handling where the production code has explicit checks.
- For services that catch and rethrow exceptions, verify the wrapping behavior.

## Test Determinism (No Flicker)

Tests must produce the same result on every run regardless of timing, ordering, or environment.

### Time-dependent code

- Never call `LocalDate.now()`, `Instant.now()`, `System.currentTimeMillis()`, or similar directly in a test assertion path.
- If production code uses wall-clock time, inject `java.time.Clock` and pin it with `Clock.fixed(...)` in tests.
- Never assert against a value computed from a separate `now()` call — a midnight boundary or slow CI runner will eventually cause a mismatch.

### Randomness & ordering

- Do not assert on iteration order of `HashMap`, `HashSet`, or unordered query results without sorting first or using order-agnostic matchers (e.g., `containsInAnyOrder`).
- If production code uses `UUID.randomUUID()` or `SecureRandom`, provide a seeded or injectable source for tests.

### External state

- Tests must not depend on network availability, filesystem state outside `src/test/resources`, or environment variables not set in `surefire-plugin` config.
- Use Testcontainers or in-memory fakes for databases, Redis, and other I/O services.

### Thread safety

- Surefire is configured with `parallel=methods`. Ensure tests do not share mutable static state. Use instance fields or `@BeforeEach` setup.
