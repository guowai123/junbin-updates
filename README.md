# junbin-updates · 软件更新中心

所有自研软件的统一更新位置（公开仓库）。每个应用一个目录，客户端读
`version.json` 判断有没有新版，直接从本仓库 raw 文件下载安装包的
base64 文本，本地解码、校验通过后提示升级。

> 直连版说明（2026-12-25）：GitHub App 无 workflows 权限，
> `.github/workflows/release.yml` 推不进仓库，Release 发版链不可用，
> 故改走直连：客户端不依赖 GitHub Release / Actions，只读 raw 文件。
> `scripts/publish-release.sh` 与 workflow 文件仅作历史留档，不再是
> 发版必需环节。

## 结构

```
junbin-updates/
├── README.md
└── apps/
    └── affine-shell/                 # AFFiNE 原生壳
        ├── version.json              # 当前最新版清单（客户端检查更新读这个）
        └── releases/
            └── affine-shell-v1.2.1.apk.b64   # 安装包的 base64 文本
```

安装包以 base64 文本入仓：仓库内容全是文本，便于经 API 写入与逐行审查；
客户端下载 `.apk.b64` 后在本地解码还原为 APK 再校验安装。

## version.json 字段

| 字段 | 含义 |
| --- | --- |
| `app` | 应用标识，与目录名一致 |
| `version` | 版本名，如 `1.2.1` |
| `versionCode` | 递增整数，判断新旧只看它 |
| `minVersionCode` | 可直接覆盖升级的最低已装 `versionCode` |
| `asset` | APK 文件名，固定为 `<app>-v<version>.apk` |
| `b64Path` | b64 文件在仓内路径，固定为 `apps/<app>/releases/<app>-v<version>.apk.b64` |
| `sha256` | APK 文件（解码后）的 SHA-256（小写十六进制） |
| `sizeBytes` | APK 字节数（解码后） |
| `b64SizeBytes` | `.apk.b64` 文本字节数 |
| `tag` | 可选，历史字段，固定为 `<app>-v<version>`，不作下载依据 |
| `releaseNotes` | 中文更新说明，展示给用户 |

## 客户端检查更新（约定）

1. 拉取 `https://raw.githubusercontent.com/guowai123/junbin-updates/main/apps/<app>/version.json`。
2. **只升不降**：仅当 `versionCode` 严格大于已装版本、且已装版本不低于
   `minVersionCode` 时才提示升级；相等或更低一律忽略，永不降级。
3. 按 `b64Path` 直连下载：
   `https://raw.githubusercontent.com/guowai123/junbin-updates/main/<b64Path>`。
   客户端写死域名与路径前缀，不接受清单自带任意下载地址；
   `asset`/`b64Path` 与 `version` 对不上即拒绝。
4. **先解码校验再安装**：base64 解码后的 APK，其 SHA-256 与
   `version.json` 的 `sha256` 一致、包名与 `versionCode` 对得上，
   才进入安装；任一不一致立即丢弃并报错，绝不安装。
5. Android 系统本身要求覆盖升级同签名，签名不一致的包装不上。

## 发新版流程（直连版）

以 affine-shell 发布 `1.2.1`（`versionCode 4`）为例：

1. 本地构建并签名 APK，算校验值：
   `sha256sum affine-shell-v1.2.1.apk`
2. 编码入仓：
   `base64 -w 76 affine-shell-v1.2.1.apk > apps/affine-shell/releases/affine-shell-v1.2.1.apk.b64`
   旧版 `.b64` 可保留作历史（客户端只认 `version.json` 指向的那一份），
   仓体积介意时也可删除，只留最新版。
3. 更新 `apps/affine-shell/version.json`：`version`、`versionCode`（必须
   比上一版大）、`asset`、`b64Path`、`sha256`、`sizeBytes`、
   `b64SizeBytes`、`releaseNotes`。
4. 提交推送到 `main` 即完成发版：客户端下次检查更新读到新
   `version.json` 就会提示升级。无需打 tag、无需 Actions、无需 Release。

注意：**同一版本号绝不换包重发**。包有问题就升 `versionCode` 发新版；
客户端只认更大的 `versionCode`，同版换包不会被提示、也装不上。

## 新增一个应用

新建 `apps/<app>/version.json` 与
`apps/<app>/releases/<app>-v<version>.apk.b64`，其余流程与上相同；
客户端把查版与下载路径写死到该应用目录即可。

## 安全说明

- 本仓库公开，**只放发布产物与清单**：不放签名材料、凭据、私有数据；
  签名在本地完成，仓库里只有已签名的 APK（base64 形式）。
- 完整性靠 SHA-256 把关：客户端下载解码后校验不过即丢弃；
  `version.json` 里的校验值与 `.apk.b64` 必须始终对应同一文件。
- 只升不降：`versionCode` 单调递增，客户端拒绝相等或更低版本，防回滚
  到旧版。
- 下载域名与路径在客户端写死（raw.githubusercontent.com 本仓固定目录），
  清单被篡改指向外站也会被客户端拒绝。
