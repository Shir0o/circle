# Changelog

## [1.15.1](https://github.com/Shir0o/circle/compare/v1.15.0...v1.15.1) (2027-01-01)


### Bug Fixes

* **mcp:** bump ws override to ^8.23.4 (alert [#2](https://github.com/Shir0o/circle/issues/2)) ([#139](https://github.com/Shir0o/circle/issues/139)) ([203f4f8](https://github.com/Shir0o/circle/commit/203f4f8ee18e5e0f64af161f9f4c984218294c62))

## [1.15.0](https://github.com/Shir0o/circle/compare/v1.14.3...v1.15.0) (2026-12-31)


### Features

* **privacy:** sync MCP snapshot on edit/delete and add cloud erase ([#137](https://github.com/Shir0o/circle/issues/137)) ([1c1a501](https://github.com/Shir0o/circle/commit/1c1a5018f8605273cf2c55731dbd730a3a5cb10f))


### Bug Fixes

* **ui:** fix Settings helper text and Quick Add CTA contrast ([#136](https://github.com/Shir0o/circle/issues/136)) ([364cbe1](https://github.com/Shir0o/circle/commit/364cbe19241fb0f21293e1707f0c874f6fc9bca1))

## [1.14.3](https://github.com/Shir0o/circle/compare/v1.14.2...v1.14.3) (2026-12-31)


### Bug Fixes

* **privacy:** import constantTimeMatches in MCP worker auth ([#134](https://github.com/Shir0o/circle/issues/134)) ([2df6436](https://github.com/Shir0o/circle/commit/2df64364f6123ccffa782b01258f49242ffb1dbb))

## [1.14.2](https://github.com/Shir0o/circle/compare/v1.14.1...v1.14.2) (2026-12-28)


### Bug Fixes

* **privacy:** clear damaged plaintext, harden worker, pin Maestro ([#129](https://github.com/Shir0o/circle/issues/129)) ([eee3526](https://github.com/Shir0o/circle/commit/eee352632d36e31ccbcc5db4a22e4a0504cc9189))
* **ui:** left-align stacked profile detail rows ([#131](https://github.com/Shir0o/circle/issues/131)) ([d7040d7](https://github.com/Shir0o/circle/commit/d7040d7add6692cd544c6c60dfd40114ea28e30b))

## [1.14.1](https://github.com/Shir0o/circle/compare/v1.14.0...v1.14.1) (2026-12-27)


### Bug Fixes

* **privacy:** encrypt damaged legacy circle backups before saving ([#126](https://github.com/Shir0o/circle/issues/126)) ([af2ccfa](https://github.com/Shir0o/circle/commit/af2ccfa0f37ac6f222580e6ffc4a904640bde937))

## [1.14.0](https://github.com/Shir0o/circle/compare/v1.13.5...v1.14.0) (2026-12-25)


### Features

* **privacy:** erase published MCP data and revoke grants on delete all ([#123](https://github.com/Shir0o/circle/issues/123)) ([ca7108a](https://github.com/Shir0o/circle/commit/ca7108a157c6b86c782817efb66d50d7aa4abb6c))

## [1.13.5](https://github.com/Shir0o/circle/compare/v1.13.4...v1.13.5) (2026-12-25)


### Bug Fixes

* **privacy:** make policy URL selectable and clarify local erase scope ([#121](https://github.com/Shir0o/circle/issues/121)) ([57b7706](https://github.com/Shir0o/circle/commit/57b7706658da0ad6da9934711bf448c4a19cc537))

## [1.13.4](https://github.com/Shir0o/circle/compare/v1.13.3...v1.13.4) (2026-12-25)


### Bug Fixes

* **mcp:** update hono to &gt;=4.13.26 (alert [#1](https://github.com/Shir0o/circle/issues/1)) ([#118](https://github.com/Shir0o/circle/issues/118)) ([e82538d](https://github.com/Shir0o/circle/commit/e82538dc75e5e16735a71d7145c97fd6a2118708))

## [1.13.3](https://github.com/Shir0o/circle/compare/v1.13.2...v1.13.3) (2026-12-24)


### Bug Fixes

* **ui:** raise filter chip contrast and tap targets to WCAG AA ([#116](https://github.com/Shir0o/circle/issues/116)) ([278056f](https://github.com/Shir0o/circle/commit/278056f2389b056302d2cf17647e597e138e0eaa))

## [1.13.2](https://github.com/Shir0o/circle/compare/v1.13.1...v1.13.2) (2026-12-24)


### Bug Fixes

* **mcp:** keep a sync going after a dropped connection ([#114](https://github.com/Shir0o/circle/issues/114)) ([fd5eca8](https://github.com/Shir0o/circle/commit/fd5eca83d8c2e566366d5105e3340ee98c876a2e))

## [1.13.1](https://github.com/Shir0o/circle/compare/v1.13.0...v1.13.1) (2026-12-23)


### Bug Fixes

* **ui:** trim the empty gap above the form and profile headers ([#110](https://github.com/Shir0o/circle/issues/110)) ([e9f4248](https://github.com/Shir0o/circle/commit/e9f42483019a8b2bec5d83e9b74bd6c443772464))

## [1.13.0](https://github.com/Shir0o/circle/compare/v1.12.2...v1.13.0) (2026-12-23)


### Features

* read where people live in quick add ([#111](https://github.com/Shir0o/circle/issues/111)) ([6770c80](https://github.com/Shir0o/circle/commit/6770c80e3901e4689af0a9e2a554052fe86c3b99))

## [1.12.2](https://github.com/Shir0o/circle/compare/v1.12.1...v1.12.2) (2026-12-22)


### Bug Fixes

* **privacy:** add quick-add notice and drop unkeyed IP hash ([#108](https://github.com/Shir0o/circle/issues/108)) ([869146c](https://github.com/Shir0o/circle/commit/869146c99833151ccedf3195353adaa5916eea91))

## [1.12.1](https://github.com/Shir0o/circle/compare/v1.12.0...v1.12.1) (2026-12-21)


### Bug Fixes

* **ui:** align profile edit button to trailing edge ([#104](https://github.com/Shir0o/circle/issues/104)) ([c58028d](https://github.com/Shir0o/circle/commit/c58028df1578c98bc1f1e6b80275f641dfa7ca45))

## [1.12.0](https://github.com/Shir0o/circle/compare/v1.11.0...v1.12.0) (2026-12-20)


### Features

* show the Working life stage as Adult ([#102](https://github.com/Shir0o/circle/issues/102)) ([d4f011b](https://github.com/Shir0o/circle/commit/d4f011bf54d7f8f2dcc3f261e8f26f1a064d9ee2))

## [1.11.0](https://github.com/Shir0o/circle/compare/v1.10.1...v1.11.0) (2026-12-20)


### Features

* quick add people from one line ([#100](https://github.com/Shir0o/circle/issues/100)) ([b0f20fa](https://github.com/Shir0o/circle/commit/b0f20fa3b14c23a86bbc42d8a0881ee26fb0868e))

## [1.10.1](https://github.com/Shir0o/circle/compare/v1.10.0...v1.10.1) (2026-12-19)


### Bug Fixes

* **privacy:** hash rate-limit IPs and align privacy notices ([#98](https://github.com/Shir0o/circle/issues/98)) ([9e9fbf0](https://github.com/Shir0o/circle/commit/9e9fbf0c51bc0a51cc5f3c0a66e4efe128ef72d4))

## [1.10.0](https://github.com/Shir0o/circle/compare/v1.9.2...v1.10.0) (2026-12-18)


### Features

* mark age-only birth years as estimates ([#96](https://github.com/Shir0o/circle/issues/96)) ([8858287](https://github.com/Shir0o/circle/commit/8858287aae591e988179c2656c3078528b644cd6))

## [1.9.2](https://github.com/Shir0o/circle/compare/v1.9.1...v1.9.2) (2026-12-17)


### Bug Fixes

* **privacy:** revoke MCP grants and close notice gaps (closes [#89](https://github.com/Shir0o/circle/issues/89)) ([#94](https://github.com/Shir0o/circle/issues/94)) ([a67d42e](https://github.com/Shir0o/circle/commit/a67d42e4505fdfb209154bb44eb6cb6824592e50))

## [1.9.1](https://github.com/Shir0o/circle/compare/v1.9.0...v1.9.1) (2026-12-17)


### Bug Fixes

* **privacy:** never regenerate the key over encrypted data ([#88](https://github.com/Shir0o/circle/issues/88)) ([6cf73a2](https://github.com/Shir0o/circle/commit/6cf73a2b8119e8459f22483df0c3887deeb4151a))

## [1.9.0](https://github.com/Shir0o/circle/compare/v1.8.2...v1.9.0) (2026-12-16)


### Features

* **privacy:** add privacy policy, encrypt local data, rate-limit /authorize (closes [#82](https://github.com/Shir0o/circle/issues/82)) ([#86](https://github.com/Shir0o/circle/issues/86)) ([a2d0d31](https://github.com/Shir0o/circle/commit/a2d0d31ee053a97b67c0fd4e8d830c768ef223c9))


### Bug Fixes

* **privacy:** move MCP Worker URL out of tracked files ([#84](https://github.com/Shir0o/circle/issues/84)) ([46c39bf](https://github.com/Shir0o/circle/commit/46c39bfa081eda495bad0774acd1306fb1150045))

## [1.8.2](https://github.com/Shir0o/circle/compare/v1.8.1...v1.8.2) (2026-12-15)


### Bug Fixes

* **privacy:** enforce HTTPS MCP, bundle fonts, harden CORS ([#81](https://github.com/Shir0o/circle/issues/81)) ([b85a053](https://github.com/Shir0o/circle/commit/b85a05329412ed44c6ab961c78657c98188a79ad))

## [1.8.1](https://github.com/Shir0o/circle/compare/v1.8.0...v1.8.1) (2026-12-15)


### Bug Fixes

* **ui:** theme stage pills for dark mode ([#79](https://github.com/Shir0o/circle/issues/79)) ([1339bb4](https://github.com/Shir0o/circle/commit/1339bb436bdfb0ec9b840a9c238c04d5810344e8))

## [1.8.0](https://github.com/Shir0o/circle/compare/v1.7.0...v1.8.0) (2026-12-15)


### Features

* add a years-old field that derives birth year ([#77](https://github.com/Shir0o/circle/issues/77)) ([fa3ab43](https://github.com/Shir0o/circle/commit/fa3ab4392ecf84f1b384fefdd57df8faf73638f7))

## [1.7.0](https://github.com/Shir0o/circle/compare/v1.6.1...v1.7.0) (2026-12-12)


### Features

* drop the Birthdays tab and add a Recent sort to the Directory ([#73](https://github.com/Shir0o/circle/issues/73)) ([78c2088](https://github.com/Shir0o/circle/commit/78c2088976dcdb6e90730450cac0aa82e0ac3b21))

## [1.6.1](https://github.com/Shir0o/circle/compare/v1.6.0...v1.6.1) (2026-12-12)


### Bug Fixes

* **form:** stop rewriting location case while typing ([#71](https://github.com/Shir0o/circle/issues/71)) ([51cd139](https://github.com/Shir0o/circle/commit/51cd1394ad13fba6146603c0ec1b6116d8129380))

## [1.6.0](https://github.com/Shir0o/circle/compare/v1.5.0...v1.6.0) (2026-12-12)


### Features

* floating pill bottom nav bar ([#68](https://github.com/Shir0o/circle/issues/68)) ([b5d97b6](https://github.com/Shir0o/circle/commit/b5d97b6cb3943ba23e1300756069877098cf5bf4))

## [1.5.0](https://github.com/Shir0o/circle/compare/v1.4.1...v1.5.0) (2026-12-11)


### Features

* **mcp:** queue read-write changes for review ([#66](https://github.com/Shir0o/circle/issues/66)) ([4051aa3](https://github.com/Shir0o/circle/commit/4051aa308b4b5eea9c4843ee2de73287e123d1e1))

## [1.4.1](https://github.com/Shir0o/circle/compare/v1.4.0...v1.4.1) (2026-12-11)


### Bug Fixes

* accept the MCP connection URL when publishing ([#62](https://github.com/Shir0o/circle/issues/62)) ([00e8824](https://github.com/Shir0o/circle/commit/00e882428385f1b47b8c652f1168e53480510c9e))

## [1.4.0](https://github.com/Shir0o/circle/compare/v1.3.3...v1.4.0) (2026-12-11)


### Features

* add backup/restore and read-only Circle MCP ([#60](https://github.com/Shir0o/circle/issues/60)) ([dfd664d](https://github.com/Shir0o/circle/commit/dfd664d39e5cf7012a551478462a8631f8b573cd))

## [1.3.3](https://github.com/Shir0o/circle/compare/v1.3.2...v1.3.3) (2026-12-09)


### Bug Fixes

* **ui:** add horizontal spacing between bottom tab labels ([#58](https://github.com/Shir0o/circle/issues/58)) ([679e1e8](https://github.com/Shir0o/circle/commit/679e1e8ba2298bfb8270e0b8947883faf02ff6bb))

## [1.3.2](https://github.com/Shir0o/circle/compare/v1.3.1...v1.3.2) (2026-12-02)


### Bug Fixes

* **ui:** stack overview stat tiles at compact width ([#55](https://github.com/Shir0o/circle/issues/55)) ([c92732c](https://github.com/Shir0o/circle/commit/c92732c32a44fe0067d41e4cd1d5e65111b7cc73))

## [1.3.1](https://github.com/Shir0o/circle/compare/v1.3.0...v1.3.1) (2026-11-27)


### Bug Fixes

* **ui:** improve directory search affordance and filter recovery ([#52](https://github.com/Shir0o/circle/issues/52)) ([eb61814](https://github.com/Shir0o/circle/commit/eb61814e85d23e9b766ed97d1b3be6eb50ae2cfb))

## [1.3.0](https://github.com/Shir0o/circle/compare/v1.2.2...v1.3.0) (2026-11-20)


### Features

* **ui:** add Circle app icon ([#47](https://github.com/Shir0o/circle/issues/47)) ([f4988bb](https://github.com/Shir0o/circle/commit/f4988bb6acabec745c42be3cfbab21e242de4e1b))


### Bug Fixes

* **ui:** adapt form and profile layouts for narrow widths ([#49](https://github.com/Shir0o/circle/issues/49)) ([00ceb51](https://github.com/Shir0o/circle/commit/00ceb513d13b2729752aa6e9d76fad7b9d64e8a0))

## [1.2.2](https://github.com/Shir0o/circle/compare/v1.2.1...v1.2.2) (2026-11-13)


### Bug Fixes

* **ui:** wrap person card stage badge and fix form section overflow ([#44](https://github.com/Shir0o/circle/issues/44)) ([6c5d956](https://github.com/Shir0o/circle/commit/6c5d9568caede9e8eba1307aae01077e6a47921a))

## [1.2.1](https://github.com/Shir0o/circle/compare/v1.2.0...v1.2.1) (2026-11-11)


### Bug Fixes

* **ci:** format Play Store release notes without leading spaces or excess blank lines ([#34](https://github.com/Shir0o/circle/issues/34)) ([716d7a8](https://github.com/Shir0o/circle/commit/716d7a86edc30fdb36e239fb8d9ca6c6ac398c96))
* **ci:** pin action SHAs to immutable hashes ([#3](https://github.com/Shir0o/circle/issues/3)) ([#39](https://github.com/Shir0o/circle/issues/39)) ([1c8103e](https://github.com/Shir0o/circle/commit/1c8103ebccb97cce0b10a8da242ab68a1e8afa31))
* **ui:** audit and improve accessibility, contrast, and scaling ([#43](https://github.com/Shir0o/circle/issues/43)) ([d4527e8](https://github.com/Shir0o/circle/commit/d4527e89f8fa1b8043341016dfbf261e09ddcc4a))

## [1.2.0](https://github.com/Shir0o/circle/compare/v1.1.0...v1.2.0) (2026-09-29)


### Features

* follow system theme and remove manual toggle ([#30](https://github.com/Shir0o/circle/issues/30)) ([0fec6f0](https://github.com/Shir0o/circle/commit/0fec6f07cf7936b89a42d7e93db0feca4eac5252))
* optional birthdays, name-only add form, title-cased name and location ([#32](https://github.com/Shir0o/circle/issues/32)) ([#33](https://github.com/Shir0o/circle/issues/33)) ([c5cd39c](https://github.com/Shir0o/circle/commit/c5cd39c16de385b615b112a96bfec179c28d1dc2))

## [1.1.0](https://github.com/Shir0o/circle/compare/v1.0.0...v1.1.0) (2026-09-28)


### Features

* add design tokens, Nunito typeface & typed life stage (prefactor) ([#15](https://github.com/Shir0o/circle/issues/15)) ([32cc237](https://github.com/Shir0o/circle/commit/32cc2377bc931e57bc5a08ceac2c568ce4a30ad6)), closes [#5](https://github.com/Shir0o/circle/issues/5)
* form flows and birthday validation ([#23](https://github.com/Shir0o/circle/issues/23)) ([8bf6b47](https://github.com/Shir0o/circle/commit/8bf6b477ea9a502fc79fe259e1527805d41ec66a))
* initial scaffold of Circle organization member tracking app ([c60dad2](https://github.com/Shir0o/circle/commit/c60dad23006b4c962186325fe1c8b4799f5c7718))
* rebuild Add/Edit form layout to match design ([#20](https://github.com/Shir0o/circle/issues/20)) ([a0ccc98](https://github.com/Shir0o/circle/commit/a0ccc98742911bb1dbe21cde1060c7bdbb8e0680))
* rebuild Birthdays screen to match design ([#21](https://github.com/Shir0o/circle/issues/21)) ([22dbc5c](https://github.com/Shir0o/circle/commit/22dbc5c7d9482e4ab0a58d93fc38fc61da3402b3))
* rebuild Directory screen to match design ([#18](https://github.com/Shir0o/circle/issues/18)) ([a1a7cee](https://github.com/Shir0o/circle/commit/a1a7cee336ee75cbc693265cea1689c8ff59a8ea)), closes [#8](https://github.com/Shir0o/circle/issues/8)
* rebuild Overview screen to match design ([#22](https://github.com/Shir0o/circle/issues/22)) ([4dc32a7](https://github.com/Shir0o/circle/commit/4dc32a738461493afa97c7ba77db143db3f7b090)), closes [#13](https://github.com/Shir0o/circle/issues/13)
* rebuild Profile screen to match design ([#19](https://github.com/Shir0o/circle/issues/19)) ([9322601](https://github.com/Shir0o/circle/commit/932260167f0fc952321813670f2bbbfea1d87446)), closes [#9](https://github.com/Shir0o/circle/issues/9)
* replace app frame with design text/dot tab bar and theme toggle ([#17](https://github.com/Shir0o/circle/issues/17)) ([c25c3c7](https://github.com/Shir0o/circle/commit/c25c3c767c13081880a045393a5e2c0432c6c3cc))
* run circle on the user's own data with an injected clock ([#16](https://github.com/Shir0o/circle/issues/16)) ([ff1e187](https://github.com/Shir0o/circle/commit/ff1e18731f63006f680a8449bcea19c086985b67)), closes [#6](https://github.com/Shir0o/circle/issues/6)
* setup release automation mirroring attd ([#26](https://github.com/Shir0o/circle/issues/26)) ([94e3f9c](https://github.com/Shir0o/circle/commit/94e3f9ce0fb8112786f6146688a660ca31404b83))


### Bug Fixes

* close remaining gaps with the Circle design ([#24](https://github.com/Shir0o/circle/issues/24)) ([dfdd72c](https://github.com/Shir0o/circle/commit/dfdd72c32b0f49d18b1b1a0cb2c4bf25953fcd68))
