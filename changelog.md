## [3.0.0](https://github.com/emptylight370/jq-action/compare/v2.0.1...3.0.0) (2026-12-27)

### 🐛 Bug Fixes | 问题修复

- 布尔值强制小写 ([a3c6ee2](https://github.com/emptylight370/jq-action/commit/a3c6ee2128ba22fc56c452ba8fafcc6d35e3398b))

### 🔨 Refactor | 重构

- **(action)** 将运行脚本从 bash 迁移至 pwsh ([8c4c234](https://github.com/emptylight370/jq-action/commit/8c4c23426eaa5ebc735c90a1edc29fc55a2eeb49))

## [2.0.1](https://github.com/emptylight370/jq-action/compare/v2.0.0...v2.0.1) (2026-12-10)

### 🐛 Bug Fixes | 问题修复

- error when using sha to pin version ([1485770](https://github.com/emptylight370/jq-action/commit/1485770762d1e78a79546f6179c037ccb650868f))

### 📄 Documentation | 文档

- update readme ([ded369d](https://github.com/emptylight370/jq-action/commit/ded369d6f06888e89073c2c3f793fa484ef0be38))

### 🛠️ Build system | 构建系统

- **(fix)** stage prettier change file ([6f64265](https://github.com/emptylight370/jq-action/commit/6f642656a80035b1ee1f538f3416baf73912a793))
- **(fix)** 静态断言版本号错误 ([7d1a7f4](https://github.com/emptylight370/jq-action/commit/7d1a7f4947d4793d5249a343694650bf3fc13208))

## [2.0.0](https://github.com/emptylight370/jq-action/compare/v1.3.0...v2.0.0) (2026-11-30)

### ✨ Features | 功能

- 转发jq错误到GitHub输出 ([7954ca7](https://github.com/emptylight370/jq-action/commit/7954ca7f5c5d6d5beb5258244cd99c99bd126e2d))
- 支持jq输出到文件 ([bcbc83f](https://github.com/emptylight370/jq-action/commit/bcbc83fefa1f84c4c5931a4f3b7422d8845845cc))
- 支持多文件输入 ([e401f13](https://github.com/emptylight370/jq-action/commit/e401f13f9e9b49c7f50bbef2cef661944f399e71))
- 支持arg输入（JSON） ([3f619d7](https://github.com/emptylight370/jq-action/commit/3f619d747d96cadea2567bf3bed15322e709f46a))

### 🐛 Bug Fixes | 问题修复

- 行尾统一转LF输出 ([2ea1b64](https://github.com/emptylight370/jq-action/commit/2ea1b641b86959190fac483cb530d229b807f0d2))

### 📄 Documentation | 文档

- add comprehensive design documentation with baseline architecture ([38fc18d](https://github.com/emptylight370/jq-action/commit/38fc18dd6e5bbc3ddb7706546daaabc92e43cfc6))
- rename Chinese readme filename ([0830561](https://github.com/emptylight370/jq-action/commit/083056132605d686e934c136f47641de2d23a513))
- update skill ([de43624](https://github.com/emptylight370/jq-action/commit/de4362494089671dbcaa6b06f7c37496b4222da4))

### ⏪ Reverts | 回退

- 降级bash语法兼容macOS bash3.x ([19d9c0c](https://github.com/emptylight370/jq-action/commit/19d9c0c3121980b1b2fe4510e2e76ee3c4126463))

### 🔨 Refactor | 重构

- extract script to sh file ([bc5328d](https://github.com/emptylight370/jq-action/commit/bc5328dbe1ff37b90bec2b526f93926e9e391162))
- 统一使用多行格式输出 ([69b1e70](https://github.com/emptylight370/jq-action/commit/69b1e70deaf227a8a663f8f7a77a7d84a734f796))

### 🛠️ Build system | 构建系统

- 安装issue处理skill ([55c8175](https://github.com/emptylight370/jq-action/commit/55c8175833a337dde8d965c1a65c4b57e8e22e00))

## [1.3.0](https://github.com/emptylight370/jq-action/compare/v1.2.1...v1.3.0) (2026-09-07)

### 🐛 Bug Fixes | 问题修复

- harden shell quoting and input handling in composite action ([a74691a](https://github.com/emptylight370/jq-action/commit/a74691adf072b8e78cbfc43b0316368544808214))

### 📄 Documentation | 文档

- Add AGENTS.md ([4ca3e1e](https://github.com/emptylight370/jq-action/commit/4ca3e1e5411d8336186e04026441ea046180dccc))
- 更新jq版本说明 ([d3e63e7](https://github.com/emptylight370/jq-action/commit/d3e63e7b31767444995509458f989fb80b32a844))

### 🛠️ Build system | 构建系统

- **(fix)** Fix release log generation ([6d8c290](https://github.com/emptylight370/jq-action/commit/6d8c290c4a6f0b55a19b10d3722774fc277149f0))

## [1.2.1](https://github.com/emptylight370/jq-action/compare/v1.2.0...v1.2.1) (2026-07-03)

### 🐛 Bug Fixes | 问题修复

- Bump major version resolution ([cccc847](https://github.com/emptylight370/jq-action/commit/cccc84783348fd64a423d08c6621a13442ecc79c))
- **(cr)** Fix some security issues ([96573a0](https://github.com/emptylight370/jq-action/commit/96573a0307ffe27cc120ff07b9d9dbbd85b83a47))

### 📄 Documentation | 文档

- Update actions/checkout ([baa70b8](https://github.com/emptylight370/jq-action/commit/baa70b814b1791dbf4e68a7c7ade921ba0a3460a))

### 🛠️ Build system | 构建系统

- 迁移到conventional-changelog ([bb32d90](https://github.com/emptylight370/jq-action/commit/bb32d90efbe64d149477c982cf0b73dcf9deba65))
- 通过git-cliff生成变更日志 ([3574376](https://github.com/emptylight370/jq-action/commit/3574376a6b5491a083c42febf52516414f672b20))
- Pin actions version and setup dependabot ([d2c972f](https://github.com/emptylight370/jq-action/commit/d2c972f9ee6127845371f48eb022525179530a9c))
- **(deps)** bump actions/checkout from 6.0.3 to 7.0.0 ([04977f6](https://github.com/emptylight370/jq-action/commit/04977f6c5ce0fd6d2fa5e78fd2027d3a2f04efef))
- **(deps)** bump softprops/action-gh-release from 3.0.0 to 3.0.1 ([4e3cace](https://github.com/emptylight370/jq-action/commit/4e3cace7d2a7eb9d4b39aa668e06d7170eb4e07c))
- **(fix)** 调用工具前先安装工具 ([22abcc8](https://github.com/emptylight370/jq-action/commit/22abcc83b0a2ad3541eb155302d63fef91f7e278))

## [1.2.0](https://github.com/emptylight370/jq-action/compare/v1.1.1...v1.2.0) (2026-04-07)

### ⚠ BREAKING CHANGES

- REMOVE multiline input; ADD multiline output

### ✨ Features | 功能

- Always detect multiline output ([7b69e6f](https://github.com/emptylight370/jq-action/commit/7b69e6fe89d68aaf1c8a331ae5965a7046bc47cd))

### 🐛 Bug Fixes | 问题修复

- jq command error ([a67af02](https://github.com/emptylight370/jq-action/commit/a67af0220c1d3ce80726adf3c21070ebebf2fd13))

### ⚡ Performance | 性能优化

- refactor jq command arguments ([74b7906](https://github.com/emptylight370/jq-action/commit/74b7906c68a38ebff3ca5eb26fa7f9e367d977de))

## [1.1.1](https://github.com/emptylight370/jq-action/compare/v1.1.0...v1.1.1) (2026-04-04)

### ✨ Features | 功能

- 生成随机多行分隔符 ([36e9927](https://github.com/emptylight370/jq-action/commit/36e992798b3e1f803829749395d9ad5b70df9e3d))

### 📄 Documentation | 文档

- 空输入 ([4761ff8](https://github.com/emptylight370/jq-action/commit/4761ff83f260437c3100c4157bc255177fe1bb30))
- 处理表格内文本 ([0bd2f09](https://github.com/emptylight370/jq-action/commit/0bd2f098f2a8825ea289b2c6738476a9c38de82a))

## [1.1.0](https://github.com/emptylight370/jq-action/compare/v1.0.3...v1.1.0) (2026-03-30)

### ✨ Features | 功能

- 添加多行输出 ([88d9efd](https://github.com/emptylight370/jq-action/commit/88d9efd65c5c9f78aa9faeaa63315d99896a92cb))

### 📄 Documentation | 文档

- Add badge ([af3b1c0](https://github.com/emptylight370/jq-action/commit/af3b1c0328f0c7e244e55bc9afe0ef05ee322cc0))

## [1.0.3](https://github.com/emptylight370/jq-action/compare/v1.0.2...v1.0.3) (2026-03-28)

### 📄 Documentation | 文档

- Update usage documentation ([c904e26](https://github.com/emptylight370/jq-action/commit/c904e2600938513071301fee1e87a2c0f2896ef0))
- Update docs ([5a5e862](https://github.com/emptylight370/jq-action/commit/5a5e862bc4098de6e706540597025e6679af1449))

### 🛠️ Build system | 构建系统

- Auto create release on push tag ([68ea63a](https://github.com/emptylight370/jq-action/commit/68ea63a50d45fad2b173bc9492d7af6e212b854b))
- Fix workflow permission ([91d7b58](https://github.com/emptylight370/jq-action/commit/91d7b58b405ed413df934c6d5b0d51c350e3b578))

## [1.0.2](https://github.com/emptylight370/jq-action/compare/v1.0.1...v1.0.2) (2026-03-28)

### 🛠️ Build system | 构建系统

- Auto tag and push task ([1390798](https://github.com/emptylight370/jq-action/commit/13907982fd21c75d26e763bf94d4b30103a887f7))
- Recreate major version tag and push ([aa14f2c](https://github.com/emptylight370/jq-action/commit/aa14f2c86826f2c58d5435eb5bcfd120bc2db080))

## [1.0.1](https://github.com/emptylight370/jq-action/compare/v1.0.0...v1.0.1) (2026-03-28)

### ✨ Features | 功能

- Generate changelog ([ff218d6](https://github.com/emptylight370/jq-action/commit/ff218d6953d4e859d4f877187f54b640e1a061b0))

### 🐛 Bug Fixes | 问题修复

- Correct error message ([cf4a102](https://github.com/emptylight370/jq-action/commit/cf4a102918764c6a4480e1d49af4a1374077dcf3))
- wrong quote ([061928d](https://github.com/emptylight370/jq-action/commit/061928d483c79cac5ee2dac1ea48be02d822dd37))

### 🔨 Refactor | 重构

- Rewrite input check ([ff0218a](https://github.com/emptylight370/jq-action/commit/ff0218ab95a84e1450a16d884139fde4767d1e48))

### 🛠️ Build system | 构建系统

- Add lefthook ([f3a3c02](https://github.com/emptylight370/jq-action/commit/f3a3c02c18b421ad8acb411fc05db04006bcd7f3))

## [1.0.0](https://github.com/emptylight370/jq-action/compare/504efa63e72021ca8a909ba14a39a0f567734980...v1.0.0) (2026-03-28)

### ✨ Features | 功能

- Initial commit ([504efa6](https://github.com/emptylight370/jq-action/commit/504efa63e72021ca8a909ba14a39a0f567734980))

### ⏪ Reverts | 回退

- Remove auto tag task ([e17202e](https://github.com/emptylight370/jq-action/commit/e17202e65362241ca00869c975e6038c9486e84d))

### 🛠️ Build system | 构建系统

- Setup local development environment ([578fe0a](https://github.com/emptylight370/jq-action/commit/578fe0ae91e71349dc424467e7372a23defaeebe))
