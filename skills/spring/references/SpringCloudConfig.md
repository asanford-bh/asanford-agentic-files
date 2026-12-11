# Spring Cloud Config Server

Services back their configuration with Spring Cloud Config Server, which can push updated property values at runtime (via `POST /actuator/refresh` or Spring Cloud Bus `/actuator/busrefresh`) **without a restart**. Beans only pick up those updated values if they participate in the refresh lifecycle.

## @RefreshScope

- Annotate any bean that reads configuration via `@Value` with `@RefreshScope` (`org.springframework.cloud.context.config.annotation.RefreshScope`). Without it, `@Value` fields are injected once at startup and **never** update on a config refresh.
- `@RefreshScope` wraps the bean in a lazy proxy. On a refresh event the target is disposed and re-created on next access, re-reading properties from the `Environment`.
- Prefer `@ConfigurationProperties` POJOs over scattered `@Value` fields. `@ConfigurationProperties` beans are **rebound automatically** on refresh by `ConfigurationPropertiesRebinder` and do **not** need `@RefreshScope`. Reserve `@RefreshScope` for the `@Value` cases it can't cover.

## When It Is Required

- A `@Component` / `@Service` / `@Configuration` bean injects a value with `@Value("${...}")` and that value is expected to change at runtime.
- A bean derives internal state (clients, thresholds, feature flags) from a property at construction time and must rebuild that state when the property changes.

## Pitfalls

- **Do not blanket-annotate every class.** `@RefreshScope` adds proxying overhead and can cause subtle issues on infrastructure beans (datasources, connection pools, beans consumed at startup).
- Values captured into a plain field of a non-refresh singleton, or read once in `@PostConstruct` / `@Bean` factory methods, will not update — the holding bean itself must be refresh-scoped.
- `@Scheduled` / `@Async` proxied beans combined with `@RefreshScope` can interact badly; verify behavior rather than assuming.

## Verification

- After adding config that should be dynamic, confirm the property updates by triggering `POST /actuator/refresh` and asserting the new value is served, rather than relying on the annotation being present.
