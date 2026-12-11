---
name: spring
description: Use when working on a Java/Spring Boot app. Do not invoke this skill more than once per session.
---

## SDKMan

- If `.sdkmanrc` is found in the repo root, ensure `sdk env` is executed at least once

## Checkstyle

- Checkstyle is configured with `maven-checkstyle-plugin`
- Checkstyle can be executed via `mvn checkstyle:check`
- NEVER modify `checkstyle-suppressions.xml` or suppress the warning or error. Instead update the offending file.

## Unit Tests

- The test suite can be executed via `mvn test --no-transfer-progress -Dcheckstyle.skip=true -Dspring.main.banner-mode=off`
- When making changes to a single class, ensure the class test still passes `mvn test -Dtest=ClassName`
  - Address test failure root cause, instead of suppressing error
- See [UnitTests.md](./references/UnitTests.md) for additional Test specific guidance

## Code Coverage

- CodeCoverage is calculated via `javoco-maven-plugin`, use `mvn jacoco:report` to generate the report
- The Human Readable Coverage Report is located at `target/site/jacoco/index.html`
- Do not commit code that lowers overall coverage.
- All new code changes must have 100% line and branch coverage

## Spring Cloud Config Server

- Beans that read configuration via `@Value` and are expected to change at runtime **must** be annotated with `@RefreshScope`, otherwise they will not pick up refreshed values from Config Server.
- Prefer `@ConfigurationProperties` POJOs, which are rebound automatically and do not need `@RefreshScope`.
- See [SpringCloudConfig.md](./references/SpringCloudConfig.md) for when it is required, pitfalls, and verification guidance.

## Logging

- Use the Lombok `@Slf4j` annotation for logging — never manually declare `private static final Logger log = LoggerFactory.getLogger(...)`.
- Add meaningful info/error logs in request/response handling paths for production supportability (think: "what will on-call need to see?").
- Use structured placeholders `{}` in log messages — never string concatenation.

## Observability

- Add `@Observed` (from `io.micrometer.observation.annotation`) to service classes and controllers that warrant tracing and metrics. This generates tracing spans plus method-level metrics (call counts, success/failure rates) automatically.
- It can safely be added to any class, but use judgment — not every utility or helper needs it. Service classes, controllers, and classes making external calls are the primary candidates.

## XML / SOAP

- Use **Spring WS** (`spring-boot-starter-web-services`) with **JAXB** (`Jaxb2Marshaller`) for SOAP request construction and XML marshalling/unmarshalling.
- Never use direct string interpolation, text blocks, or `StringBuilder` to construct XML/SOAP payloads. JAXB handles escaping and namespace management correctly.
- Define JAXB model classes with `@XmlRootElement`, `@XmlElement`, `@XmlAccessorType(XmlAccessType.FIELD)` and Lombok `@Data @Builder @NoArgsConstructor @AllArgsConstructor`.
- Use a `package-info.java` with `@XmlSchema` for namespace declarations when dealing with namespaced XML (e.g., PMIX/NIEM).

## Exception Handling

- Catch specific exception types — never use a bare `catch (Exception e)` unless the enclosing method is a top-level error boundary that wraps into a domain-specific exception.
- When a method can legitimately return "no value", use `Optional<T>` instead of returning `null`. This applies especially to parsed fields and service responses.

## DTOs & Models

- Use Lombok `@Data` + `@Builder` for DTOs. Add `@NoArgsConstructor` and `@AllArgsConstructor` when JAXB or Jackson deserialization is needed.
- Avoid prefixing boolean fields with `is` in Lombok DTOs (e.g., use `error` not `isError`) — Lombok generates confusing accessors like `isIsError()`. If you must keep the `is` prefix, override the getter explicitly or use `@Getter(AccessLevel.NONE)` with a manual accessor.
- Use `@Builder.Default` to set default values (e.g., `Optional.empty()`) rather than relying on null initialization.

## Spring Boot 4 Migration

- When upgrading a service or library from Spring Boot 3.x to 4.x, use the dedicated `spring-boot-4-migration` skill.
