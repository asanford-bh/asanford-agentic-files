---
name: spring-boot-4-migration
description: Use when upgrading a Java/Spring Boot service or library from Spring Boot 3.x to 4.x. Do not invoke this skill more than once per session.
---

# Spring Boot 4 Migration

Follow this checklist when upgrading a service or library from Spring Boot 3.x to 4.x. For general Spring Boot conventions (build, tests, coverage, Config Server), use the `spring` skill.

## pom.xml Changes

- Spring Boot parent: 3.x → 4.1.0
- Java version: 17/21 → 25
- Spring Cloud: → 2025.1.2
- spring-cloud-aws-dependencies: → 4.0.2
- spring-request-logging: → 2.0.0
- spring-logging-config: → 3.0.0
- Remove `disruptor` dependency (not needed with Logback)
- Remove `spring-boot-starter-aop` → use `spring-aspects` instead (starter removed in Boot 4)
- Add `maven-compiler-plugin` with Lombok `annotationProcessorPaths` (JDK 23+ requires explicit annotation processor declaration)
- JaCoCo report phase: `prepare-package` → `test` (so CI generates XML during `mvn test`)
- Add `spring-boot-starter-webmvc-test` for `@AutoConfigureMockMvc` (moved from test-autoconfigure in Boot 4)

## Jackson 3 Migration

- Package rename: `com.fasterxml.jackson` → `tools.jackson`
- `ObjectMapper` → `JsonMapper.shared()` (immutable singleton)
- `JsonProcessingException` → `JacksonException` (unchecked in Jackson 3)
- `TypeReference` moves from `com.fasterxml.jackson.core.type` → `tools.jackson.core.type`

## .sdkmanrc

- `java=25.0.2-amzn`

## CI / Docker

- `.cicd/testsPod.yaml`: `amazoncorretto-21` → `amazoncorretto-25`
- `Dockerfile`: BASE_IMAGE comment and reference → `amazoncorretto-25`
- `docker-compose.yml`: BASE_IMAGE → `amazoncorretto-25`
- `Jenkinsfile`: BASE_IMAGE → `amazoncorretto-25`
- `.github/workflows/codeql-analysis.yml`: `java_version: 21` → `java_version: 25`

## IntelliJ

- `.idea/misc.xml`: `JDK_21` → `JDK_25`, `corretto-21` → `corretto-25`

## Known Issues

- Netty native access warning on JDK 25 — cosmetic, ignore it. Don't add `--enable-native-access` flags.
- `spring-boot-starter-aop` removed in Boot 4 — use `spring-aspects` directly.
- `@AutoConfigureMockMvc` moved to `org.springframework.boot.webmvc.test.autoconfigure` package.
