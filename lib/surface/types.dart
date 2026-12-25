/// L3 交互层 · **类型门面**（UI 唯一允许接触逻辑层类型的地方）。
///
/// ## 为什么需要它
/// 四层纪律里，交互层**不允许直接取用逻辑层的能力**（服务、客户端、缓存…），
/// 但页面确实需要**数据形状**（DTO）与**异常类型**才能渲染与提示。
/// 若页面直接 `import '../../domain/gh/gh_models.dart'`，纪律就变成"口头约定"，
/// 谁都能顺手把 `GhAuthService` 拽进页面。
///
/// 因此这里把"允许交互层看到的类型"**显式列出**：
/// - 保留：DTO / 枚举 / 异常；
/// - **隐藏**：一切服务与实现（`GhClient` / `GhAuthService` / `IxDownloadManager` …），
///   它们只能通过 `SurfaceBridge` 取用。
///
/// 新增页面若要暴露新的领域类型，**请改这个文件**，而不是把 domain 路径写进页面。
library;

/// 账户：仅暴露状态枚举与账户 DTO，**隐藏** `GhAuthService`。
export '../domain/gh/gh_auth.dart' show GhAccount, GhAuthState, GhToken;

/// 客户端：仅暴露异常类型，**隐藏** `GhClient` 与限流快照的内部构造。
export '../domain/gh/gh_client.dart'
    show
        GhAuthException,
        GhNotFoundException,
        GhRateLimitException,
        GhUnmergeableException,
        GhWriteConflict,
        GhWriteResult;
export '../domain/gh/gh_draft.dart' show GhDraft, GhDraftRecord;
export '../domain/gh/gh_models.dart'
    show
        GhAsset,
        GhBranch,
        GhCommit,
        GhContent,
        GhRelease,
        GhRepo,
        GhTag,
        GhTree,
        GhTreeEntry,
        GhUser;

/// 用户主页 / 组织 DTO（`GhUserProfile` / `GhOrg`）。
export '../domain/gh/gh_models_user.dart' show GhUserProfile;
export '../domain/gh/oauth/gh_oauth.dart'
    show
        GhOAuthWebFlow,
        // 登录页用 `const String clientId = kOgLGitHubClientId;`
        // 必须是编译期常量（String.fromEnvironment），故必须显式导出。
        kOgLGitHubClientId,
        kOgLGitHubClientSecret; // 显式白名单（A-09）：其余符号不得自动进入页面可见面

/// 仓库文件操作：暴露结果 / 进度 / 阶段 / 逐项明细，**隐藏**服务实现。
export '../domain/gh/repo_file_service.dart'
    show RepoFileItemResult, RepoFilePhase, RepoFileProgress, RepoFileResult;

/// 下载：暴露任务 / 分类 / 状态，**隐藏**下载管理器。
export '../domain/ix/ix_download.dart'
    show IxDownloadCategory, IxDownloadStatus, IxDownloadTask;

/// 下载失败的结构化分类（页面按 kind 映射本地化文案，而不是回显域层中文）。
export '../domain/ix/download/ix_download_error.dart'
    show IxDownloadError, IxDownloadErrorKind;

/// 运行告警（通知中心）的**数据形状**：页面只读 `title` / `message` / `level` /
/// `dismissible`，**隐藏** `IxNotificationCenter` 本体（它只能经
/// `SurfaceBridge.domain.notifications` 取用，页面不得自行 new）。
export '../domain/ix/ix_notify.dart' show IxNotification, IxNotificationLevel;

/// 第一跳解析：页面用它把「需认证的地址」换成短期签名地址（令牌不出设备）。
export '../domain/ix/presign/ix_presign.dart' show IxPresign;

/// 内核契约：写冲突异常（HTTP 409 / 422 的结构化形态）。
/// 页面据此把「冲突」翻译成明确原因（如"同名文件已存在"），而不是原样展示报错。
export '../kernel/contract/disk_types.dart' show RemoteConflictException;
