# 组织名下 GitHub OAuth App（标准 Web Flow）配置指引

> **更新时间 / Last Updated**：2026-12-20　**对应版本 / Version**：v26.3.2

本应用使用 GitHub OAuth App 的**标准 Web Flow**（Authorization Code + PKCE）：
浏览器打开 `https://github.com/login/oauth/authorize` → 用户点 Authorize →
GitHub 回跳本地回环 `http://127.0.0.1:<随机端口>/callback?code=…` → 应用向
`https://github.com/login/oauth/access_token` POST `client_id` + `client_secret`
+ `code` + `redirect_uri` + `code_verifier` 换取 `gho_…` 令牌。

**不再使用 Device Flow**（不需要勾选 Enable Device Flow）。

## 一、为何置于组织名下

- 授权确认页显示「by OGL-Teams」，而非个人用户名，可信度更高；
- 凭证归组织所有，与个人账号解耦；人员变动时只需在组织内管理应用；
- 组织自己拥有的 OAuth App 通常不受「第三方应用访问限制」的额外审批约束。

## 二、OAuth App 设置（必须）

打开 **https://github.com/organizations/OGL-Teams/settings/applications**
（组织管理员），选中本应用（或点 **New OAuth App** 新建）：

| 字段 | 值 |
| --- | --- |
| Application name | `OhGithubLost` |
| Homepage URL | `https://github.com/OGL-Teams/OhGithubLost` |
| **Authorization callback URL** | **`http://127.0.0.1/callback`** |

> **为什么必须是 loopback**：OAuth App 的 `redirect_uri` 必须匹配注册的回调
> URL（host + path；端口按 GitHub 的 loopback 规则**无需匹配**）。Web Flow
> 回跳的是 `http://127.0.0.1:<随机端口>/callback`，所以注册的回调 URL 必须是
> `http://127.0.0.1/callback`——填仓库地址会被拒（redirect_uri mismatch）。
> 详见 GitHub 官方「Loopback redirect urls」。

随后在该应用的 **Client secrets** 区点 **Generate a new client secret**，
复制生成的 **Client secret**（只显示一次）。

> Client ID（`Ov23li…`）是公开值，可以写进客户端；
> **Client secret 不能编进安装包**（GitHub 的 OAuth App token 端点对 Web Flow
> **必须**校验 client_secret——实测不带或仅带 PKCE 均返回
> `incorrect_client_credentials`）。因此 code→token 交换由 Netlify Function
> 中继完成：`netlify/functions/oauth-exchange.mjs`，secret 只保存在 Netlify
> 站点的环境变量里。

## 三、注入构建

### 3.1 客户端（公开值，构建注入）

- `build.yml` 的「Inject OAuth relay URL」步骤把公开的
  `OGL_OAUTH_EXCHANGE_URL=https://oghapp.344977.xyz/.netlify/functions/oauth-exchange`
  写进各构建腿的 `dart_define.json`（`--dart-define-from-file` 注入）。
- `OGL_GITHUB_CLIENT_ID` 仍由 `build.yml` 的「生成并注入 .dart_define.json」
  写进上传的 boot-manifest 产物（公开值）。
- 未配置时登录页自动隐藏「使用 GitHub 授权登录」按钮，不影响令牌登录。

### 3.2 中继（Netlify 站点环境变量，含 secret）

Netlify 站点（`oghapp.344977.xyz` 对应站点）→ **Site configuration →
Environment variables** 添加（Functions 作用域）：

| 变量名 | 值 |
| --- | --- |
| `OGL_GITHUB_CLIENT_ID` | OAuth App 的 **Client ID**（`Ov23li…`） |
| `OGL_GITHUB_CLIENT_SECRET` | 上一步生成的 **Client secret** |
| `OGL_OAUTH_ALLOWED_ORIGIN`（可选） | 默认 `https://oghapp.344977.xyz` |

- 中继只接受 POST、只允许 loopback 的 `redirect_uri`、不记录 code/token；
- 仓库里**不需要**再配置 `OGL_GITHUB_CLIENT_SECRET` 这个 GitHub Actions
  Secret（可删除，避免误注入）；本地开发仍可通过 `--dart-define` 注入前者
  走直连回退路径。

## 四、组织侧放行（若有限制）

- 组织若启用「OAuth App access restrictions」或 SAML SSO，管理员可批准该应用；
- 本应用请求的范围为 `repo read:user`（仓库读写、账号资料读取），由代码
  `lib/domain/gh/gh_oauth_webflow_io.dart` 写死，应用所有者无法单方面扩大。

## 五、验证

- 发布版登录页应出现「使用 GitHub 授权登录」；
- 点击后打开浏览器授权页（应用名 OhGithubLost / OGL-Teams），点 Authorize 后
  回到应用即完成登录；浏览器页面显示「✓ 授权成功，请回到应用」；
- 登录后令牌仅入本机安全存储（`DiskVault`），退出登录即删除；
- Web 版为独立分支，`gh_oauth_stub.dart` 明确不支持，仍使用令牌登录。
- 中继健康检查：`curl -X POST https://oghapp.344977.xyz/.netlify/functions/oauth-exchange -d '{}'` 应返回 `400 missing_parameters`（而非 404）。

## 六、声明

应用内「隐私与协议声明」§ 八 已载明：开发者无主观意愿植入后门或暗中提取、
回传用户资料之机制；此为对开发意图之说明，不构成担保，使用者可审阅公开的
源代码与构建配置自行核验。该声明为说明性文本，不产生法律效力；唯一具法律
效力之文件为随程序发布之 Apache License 2.0。
