# Testing

Three layers: unit tests (`zig build test`), the cross-backend conformance
corpus (`zig build conformance`, 320 cases × 5 backends), and visual
regression (`zig build visual`). For app-level tests, the Testing-Library
style harness in `zsx.testing` drives the headless backend with role/name
queries and user-like actions — see the [testing cookbook](../testing.md).

Back to [The ZSX Book](README.md).
