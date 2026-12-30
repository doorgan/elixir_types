# Changelog

## [0.4.0](https://github.com/doorgan/elixir_types/compare/v0.3.0...v0.4.0) (2026-12-30)


### Features

* add map_fetch and return the variables of generated functions ([923f910](https://github.com/doorgan/elixir_types/commit/923f910003e59de7d814b034a5a99bb04a7a6a25))
* add variables_at and keep module data in the cache until forget ([b15b322](https://github.com/doorgan/elixir_types/commit/b15b3225f0b9a7efac392ea7cad9ab4a0b78e5e7))


### Bug Fixes

* return only written variables for code outside a function ([1f3a515](https://github.com/doorgan/elixir_types/commit/1f3a515e19c9afe577a53d5a66ecc614db7260f3))

## [0.3.0](https://github.com/doorgan/elixir_types/compare/v0.2.0...v0.3.0) (2026-12-30)


### Features

* add a cache source for signatures and the atoms, keyword keys and union of types ([2399773](https://github.com/doorgan/elixir_types/commit/23997735f89aef539880b99d6e08d03a420e3e76))

## [0.2.0](https://github.com/doorgan/elixir_types/compare/v0.1.1...v0.2.0) (2026-12-29)


### Features

* add Cache.warm/2 ([03f3ea7](https://github.com/doorgan/elixir_types/commit/03f3ea7fbaa21083bb5ded5ace73bc5310ee906a))


### Bug Fixes

* infer only the functions a query needs and keep definitions out of the cache ([dcf1b7b](https://github.com/doorgan/elixir_types/commit/dcf1b7b2d24d0448cde1468e77f1ec8d521ac618))

## [0.1.1](https://github.com/doorgan/elixir_types/compare/v0.1.0...v0.1.1) (2026-12-29)


### Bug Fixes

* infer the signatures of other modules one function at a time ([7443c06](https://github.com/doorgan/elixir_types/commit/7443c06385b27808e18a76d2d351a1670c3c179a))

## 0.1.0 (2026-12-29)


### ⚠ BREAKING CHANGES

* keep the signatures of other modules in the cache

### Features

* initial commit ([8830ba8](https://github.com/doorgan/elixir_types/commit/8830ba8522eed5e91e1511e505e04c7d7112e0db))
* keep the signatures of other modules in the cache ([205a41a](https://github.com/doorgan/elixir_types/commit/205a41a9ca6576a9d5fff15a3f3b9152c403150f))


### Bug Fixes

* port the expander and the type checker from Elixir main ([8251433](https://github.com/doorgan/elixir_types/commit/8251433a750f67e469a8de2b5e3148ba5127d40a))
* print function types on Elixir 1.15 and 1.16 ([838f7c1](https://github.com/doorgan/elixir_types/commit/838f7c15e404d8a7f4b371a82c3b0dc7f17ce0f8))

## Changelog
