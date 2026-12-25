# junbin-updates · 软件更新中心

所有自研软件的统一更新位置（公开仓库）。每个应用一个目录，客户端读
`version.json` 判断有没有新版，从 GitHub Release 下载安装包，校验通过后
提示升级。

## 结构

```
junbin-updates/
├── README.md
├── .github/workflows/release.yml     # 打 tag / 手动触发 → 解码、校验、建 Release
├── scripts/publish-release.sh        # 发布逻辑（workflow 与本地模拟共用同一份）
└── apps/
    └── affine-shell/                 # AFFiNE 原生壳
        ├── version.json              # 当前最新版清单（客户端检查更新读这个）
        └── releases/
            └── affine-shell-v1.2.0.apk.b64   # 安装包的 base64 文本
```

安装包以 base64 文本入仓：仓库内容全是文本，便于经 API 写入与逐行审查；
GitHub Actions 在发布时解码还原为 APK，作为 Release 资产上传，用户下载的
始终是正常 APK 文件。

## version.json 字段

| 字段 | 含义 |
| --- | --- |
| `app` | 应用标识，与目录名一致 |
| `version` | 版本名，如 `1.2.0` |
| `versionCode` | 递增整数，判断新旧只看它 |
| `minVersionCode` | 可直接覆盖升级的最低已装 `versionCode` |
| `asset` | Release 资产文件名，固定为 `<app>-v<version>.apk` |
| `sha256` | APK 文件的 SHA-256（小写十六进制） |
| `sizeBytes` | APK 字节数 |
| `tag` | 对应 Release 的 tag，固定为 `<app>-v<version>` |
| `releaseNotes` | 中文更新说明，展示给用户并写入 Release |

## 客户端检查更新（约定）

1. 拉取 `apps/<app>/version.json`（raw 文件）。
2. **只升不降**：仅当 `versionCode` 严格大于已装版本、且已装版本不低于
   `minVersionCode` 时才提示升级；相等或更低一律忽略，永不降级。
3. 从 tag 对应的 Release 下载 `asset`。
4. **先校验再安装**：下载文件的 SHA-256 与 `version.json` 的 `sha256`
   一致才进入安装；不一致立即丢弃并报错，绝不安装。
5. Android 系统本身要求覆盖升级同签名，签名不一致的包装不上。

## 发新版流程

以 affine-shell 发布 `1.2.0`（`versionCode 3`）为例：

1. 本地构建并签名 APK，算校验值：
   `sha256sum affine-shell-v1.2.0.apk`
2. 编码入仓（旧版 `.b64` 可保留作历史，也可删除，只留最新版）：
   `base64 -w 76 affine-shell-v1.2.0.apk > apps/affine-shell/releases/affine-shell-v1.2.0.apk.b64`
3. 更新 `apps/affine-shell/version.json`：`version`、`versionCode`（必须
   比上一版大）、`asset`、`sha256`、`sizeBytes`、`tag`、`releaseNotes`。
4. 提交推送，然后打 tag 触发发布（tag 格式 `<app>-v<version>`）：
   `git tag affine-shell-v1.2.0 && git push origin affine-shell-v1.2.0`
   也可以在 Actions 页面手动运行 Release workflow，填应用名即可。
5. workflow 自动执行：读 `version.json` → 解码 `.b64` → SHA-256 与
   `version.json` 比对（不一致直接失败、不发布）→ 用仓库自带凭据建
   Release 并上传 APK。同一 tag 重跑是幂等的：Release 与资产已存在则
   跳过，资产缺失才补传。

注意：**同一版本号绝不换包重发**。包有问题就升 `versionCode` 发新版；
复用旧 tag 换二进制会被幂等跳过挡住，客户端也只认更大的 `versionCode`。

## 新增一个应用

新建 `apps/<app>/version.json` 与 `apps/<app>/releases/<app>-v<version>.apk.b64`，
其余流程与上相同，workflow 无需改动。

## 安全说明

- 本仓库公开，**只放发布产物与清单**：不放签名材料、凭据、私有数据；
  签名在本地完成，仓库里只有已签名的 APK（base64 形式）。
- 完整性靠 SHA-256 双重把关：发布时 workflow 校验不过即失败；客户端
  下载后校验不过即丢弃。`version.json` 里的校验值与 Release 资产必须
  始终对应同一文件。
- 只升不降：`versionCode` 单调递增，客户端拒绝相等或更低版本，防回滚
  到旧版。
- workflow 权限最小化：仅 `contents: write`（建 Release 必需），不持有
  任何额外凭据；发布脚本与 workflow 都在本仓内，可逐行审查。
