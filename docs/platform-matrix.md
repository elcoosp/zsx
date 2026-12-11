# Platform matrix (WP 11.8)

| Platform | Stub CI | Real backends |
|---|---|---|
| Linux x86_64 | yes (test job) | dvui via SDL3+freetype (build-only in CI) |
| macOS arm64 | yes (test job) | dvui + nanoui (build-only in CI) |
| Windows x86_64 | yes (test job) | dvui untested in CI (no SDL job yet) |
| Linux/macOS arm64 real | stub only | dvui/nanoui compile untested on arm64 CI runners today |

Windowed/GPU verification is compile-and-link only per the flake policy
(`AGENTS.md`); runtime windowed behaviour is covered by the headless +
stub conformance suites on every OS.
